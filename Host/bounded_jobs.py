"""Durable single-owner jobs on a user-controlled runtime."""
import argparse
from contextlib import contextmanager
from datetime import datetime, timezone
import fcntl
import hashlib
import hmac
from http.client import HTTPException
import ipaddress
import json
import os
from pathlib import Path
import re
import secrets
import subprocess
import sys
import time
from uuid import UUID, uuid4

import jobs
import host_signin
from loopback import PairingCodes, serving, transport
from private_phone import pairing_text, tls


TERMINAL = {"done", "failed", "stopped"}
DAY = 86400
MAX_TEXT = 16_384
MAX_REQUESTS = 128
DOCKER_ERRORS = (OSError, subprocess.SubprocessError, ValueError)


class PairingClosed(Exception):
    pass


def require_access(still_authorized):
    if still_authorized is not None and not still_authorized():
        raise PairingClosed


def encoded(value):
    return json.dumps(value, sort_keys=True, ensure_ascii=True, allow_nan=False,
                      separators=(",", ":")).encode()


def identifier(value):
    if not isinstance(value, (str, UUID)):
        raise ValueError("Expected a UUID")
    return str(UUID(str(value)))


def valid_text(value):
    return isinstance(value, str) and 0 < len(value.encode("utf-8")) <= MAX_TEXT


def validated_steps(steps):
    if not isinstance(steps, list) or not 1 <= len(steps) <= 16:
        raise ValueError("Choose 1 to 16 explicit steps")
    used = set()
    for step in steps:
        if not isinstance(step, dict):
            raise ValueError("Expected a step object")
        kind, step_id = step.get("kind"), step.get("stepId")
        if not isinstance(step_id, str) or not re.fullmatch(r"[a-zA-Z0-9_-]{1,64}", step_id) or step_id in used:
            raise ValueError("Expected a unique step ID")
        used.add(step_id)
        fields = set(step) - {"kind", "stepId"}
        if kind == "read" and fields == {"url"} and jobs.supported(step["url"]):
            continue
        if (kind == "model_call" and fields in ({"prompt"}, {"prompt", "runOn"})
                and step.get("runOn", "phone") in ("phone", "host") and valid_text(step["prompt"])):
            continue
        if (kind == "write" and fields == {"action", "destination", "payload"}
                and step["action"] == "save-note" and isinstance(step["destination"], str)
                and re.fullmatch(r"[a-zA-Z0-9_-]{1,64}\.json", step["destination"])
                and isinstance(step["payload"], dict) and set(step["payload"]) == {"text"}
                and valid_text(step["payload"]["text"])):
            continue
        raise ValueError("Unsupported step or unexpected fields")
    return steps


def sync_dir(folder):
    fd = os.open(folder, os.O_RDONLY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


@contextmanager
def locked(root, job_id, *, create=False):
    folder = Path(root) / identifier(job_id)
    if create:
        folder.mkdir(mode=0o700, exist_ok=True)
        sync_dir(folder.parent)
    with os.fdopen(os.open(folder / "job.lock", os.O_CREAT | os.O_WRONLY, 0o600), "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield folder


def journal(folder, state, *, after=None, sync=False):
    last = state["lastEvent"]
    path = folder / "events.jsonl"
    with os.fdopen(os.open(path, os.O_CREAT | os.O_RDWR, 0o600), "r+b") as stream:
        events = []
        cursor = 0
        for line in stream:
            if not line.endswith(b"\n"):
                if cursor != last["cursor"] - 1:
                    raise ValueError("Incomplete event log")
                stream.seek(stream.tell() - len(line))
                stream.truncate()
                break
            event = json.loads(line)
            cursor += 1
            if (event["cursor"] != cursor or event["jobId"] != state["id"]
                    or cursor > last["cursor"] or (cursor == last["cursor"] and event != last)):
                raise ValueError("Event log does not match the job")
            if after is not None and cursor > after:
                events.append(event)
        if cursor == last["cursor"] - 1:
            stream.write(encoded(last) + b"\n")
            stream.flush()
            sync = True
            if after is not None and last["cursor"] > after:
                events.append(last)
        elif cursor != last["cursor"]:
            raise ValueError("Missing job events")
        if sync:
            os.fsync(stream.fileno())
            sync_dir(folder)
        return events


def load(folder):
    state = json.loads((folder / "job.json").read_text(encoding="utf-8"))
    journal(folder, state)
    return state


def commit(folder, state, kind, **payload):
    if "lastEvent" in state:
        journal(folder, state, sync=True)
    state["lastEvent"] = {
        "cursor": state.get("lastEvent", {}).get("cursor", 0) + 1,
        "timestamp": datetime.now(timezone.utc).isoformat(),
        "type": kind, "jobId": state["id"], "payload": payload,
    }
    jobs.persist(folder / "job.json", state)
    sync_dir(folder)
    journal(folder, state)


def read_events(root, job_id, after_cursor=0):
    if type(after_cursor) is not int or after_cursor < 0:
        raise ValueError("Expected a nonnegative cursor")
    with locked(root, job_id) as folder:
        state = json.loads((folder / "job.json").read_text(encoding="utf-8"))
        return {"events": journal(folder, state, after=after_cursor),
                "nextCursor": state["lastEvent"]["cursor"], "status": state["status"]}


def submit_job(root, job_id, steps, *, deadline=None, pairing_id=None):
    job_id = identifier(job_id)
    spec = {"steps": validated_steps(steps), "deadline": deadline,
            "pairingId": None if pairing_id is None else identifier(pairing_id)}
    if spec["pairingId"] is None and any(
            step["kind"] == "write" or (step["kind"] == "model_call" and step.get("runOn") != "host")
            for step in steps):
        raise ValueError("Write and phone model steps require a paired job")
    if deadline is not None and type(deadline) is not int:
        raise ValueError("Expected a Unix deadline")
    with locked(root, job_id, create=True) as folder:
        if (folder / "job.json").exists():
            state = load(folder)
            if encoded(spec) != encoded(state["spec"]):
                raise ValueError("Job ID already has a different specification")
            return state
        now = int(time.time())
        if deadline is not None and not now < deadline <= now + DAY:
            raise ValueError("Choose a deadline within the next day")
        state = {"id": job_id, "spec": spec, "deadline": deadline or now + DAY,
                 "status": "queued", "stepIndex": 0, "resumeRequests": [],
                 "usedApprovalTokens": [], "results": {}}
        commit(folder, state, "job.queued", deadline=state["deadline"])
        return state


def update_status(folder, state, status, reason=None, **details):
    state["status"] = status
    state.pop("reason", None)
    if reason is not None:
        state["reason"] = reason
    commit(folder, state, "job." + status, **({"reason": reason} if reason else {}), **details)


def confirm(folder, state, step, result):
    for field in ("intent", "pendingApproval", "pendingModelRequest", "reason"):
        state.pop(field, None)
    state["results"][step["stepId"]] = result
    state["stepIndex"] += 1
    state["status"] = "queued"
    commit(folder, state, "step.confirmed", stepId=step["stepId"], result=result)


def issue_approval_token(pairing_secret, job_id, approval_id, preview_hash):
    if not isinstance(pairing_secret, bytes) or len(pairing_secret) < 32:
        raise ValueError("Expected a paired session secret")
    message = encoded(["blot-bounded-approval-v1", identifier(job_id), approval_id, preview_hash])
    return hmac.new(pairing_secret, message, hashlib.sha256).hexdigest()


def digest(value):
    return hashlib.sha256(encoded(value)).hexdigest()


def preview_for(step):
    preview = {k: step[k] for k in ("stepId", "action", "destination", "payload")}
    return {**preview, "previewHash": digest(preview)}


def reject_approval(folder, state):
    commit(folder, state, "approval.rejected")
    raise ValueError("Approval is invalid, stale or already used")


def inspect_browser(browser, intent):
    try:
        container, info = jobs.inspect(browser)
    except subprocess.CalledProcessError as error:
        missing = r"No such (?:object|container): blot-" + re.escape(browser.name)
        if re.search(missing + r"(?:\s|$)", error.stderr or ""):
            return None
        raise
    if intent.get("containerId", container) != container:
        raise ValueError("Worker identity changed")
    return container, info


def remove_browser(container, info):
    if info["Running"]:
        jobs.docker("stop", "--time=3", container)
    jobs.docker("container", "rm", container)


def archive_read(browser, container):
    artifact = browser / "bounded-result.json"
    if artifact.is_file():
        return json.loads(artifact.read_text(encoding="utf-8"))
    result = jobs.evidence(jobs.docker("logs", container))
    jobs.persist(artifact, result)
    sync_dir(browser)
    return result


def confirm_read(folder, state, step, result):
    confirm(folder, state, step, {"untrusted": True, "source": step["url"], "data": result})


def maybe_end(folder, state):
    if "stopRequested" not in state and time.time() < state["deadline"]:
        return False
    intent = state.get("intent", {})
    if intent.get("kind") == "read":
        browser = folder / intent["browserId"]
        inspected = inspect_browser(browser, intent)
        result = None
        if (browser / "bounded-result.json").is_file() or (
                inspected is not None and inspected[1].get("Status") == "exited" and inspected[1]["ExitCode"] == 0):
            try:
                result = archive_read(browser, inspected[0] if inspected else None)
            except ValueError:
                pass
        if inspected is not None:
            remove_browser(*inspected)
        if result is None:
            state.pop("intent")
        else:
            confirm_read(folder, state, state["spec"]["steps"][state["stepIndex"]], result)
    for field in ("pendingApproval", "pendingModelRequest"):
        state.pop(field, None)
    if state.pop("stopRequested", False):
        update_status(folder, state, "stopped")
    else:
        update_status(folder, state, "failed", "deadline_exceeded")
    return True


def reconcile_read(folder, state, step):
    intent = state["intent"]
    browser = folder / intent["browserId"]
    artifact = browser / "bounded-result.json"
    inspected = inspect_browser(browser, intent)
    if artifact.is_file():
        result = json.loads(artifact.read_text(encoding="utf-8"))
    elif inspected is None:
        state.pop("intent")
        update_status(folder, state, "failed", "read_interrupted")
        return
    else:
        container, info = inspected
        if info["Status"] == "created" and "containerId" not in intent:
            start_browser(folder, state, step, container)
            return
        if info["Status"] not in ("created", "exited", "dead"):
            return
        if info["Status"] != "exited" or info["ExitCode"] != 0:
            remove_browser(*inspected)
            state.pop("intent")
            update_status(folder, state, "failed", "read_interrupted")
            return
        try:
            result = archive_read(browser, container)
        except ValueError:
            remove_browser(*inspected)
            state.pop("intent")
            update_status(folder, state, "failed", "invalid_read_evidence")
            return
    if inspected is not None:
        remove_browser(*inspected)
    confirm_read(folder, state, step, result)


def launch_read(folder, state, step):
    browser_id = str(uuid4())
    browser = folder / browser_id
    browser.mkdir(mode=0o700)
    state["status"] = "running"
    state["intent"] = {"kind": "read", "stepId": step["stepId"], "browserId": browser_id}
    commit(folder, state, "step.intended", stepId=step["stepId"], source=step["url"])

    def before_container():
        if time.time() >= state["deadline"]:
            raise TimeoutError("Job deadline expired before Docker launch")

    try:
        container = jobs.launch(browser, step["url"], before_container=before_container, create_only=True)
    except HTTPException:
        state.pop("intent")
        update_status(folder, state, "failed", "source_unavailable")
        return
    except DOCKER_ERRORS:
        return
    if container:
        start_browser(folder, state, step, container)


def start_browser(folder, state, step, container):
    # Docker create cannot execute the browser. A lost start reply is never retried.
    state["intent"]["containerId"] = container
    commit(folder, state, "step.browser_created", stepId=step["stepId"])
    if not maybe_end(folder, state):
        try:
            jobs.docker("start", container)
        except (OSError, subprocess.SubprocessError):
            pass


def pause_model(folder, state, reason):
    if state.get("reason") != reason:
        update_status(folder, state, "paused", reason, modelRequest=state["pendingModelRequest"])


def host_model_step(folder, state, step, pending, host_model):
    if state.get("reason") == "host_model_requested":
        pause_model(folder, state, "host_model_outcome_unknown")
    if state.get("reason") == "host_model_outcome_unknown":
        return
    try:
        with host_signin.background_grant(folder.parent) as (grant, reason):
            if reason is not None:
                pause_model(folder, state, reason)
                return
            if host_model is None:
                pause_model(folder, state, "host_model_unavailable")
                return
            pause_model(folder, state, "host_model_requested")
            if maybe_end(folder, state):
                return
            text = host_model(dict(pending), grant)
            if not valid_text(text):
                raise ValueError("Expected a bounded host model response")
    except host_signin.SignInRejected:
        pause_model(folder, state, "host_signin_revoked")
        return
    except (OSError, ValueError, HTTPException):
        reason = "host_model_outcome_unknown" if state.get("reason") == "host_model_requested" else "host_signin_unavailable"
        pause_model(folder, state, reason)
        return
    if not maybe_end(folder, state):
        confirm(folder, state, step, {"untrusted": True, "source": "host-model", "data": text})


def model_step(folder, state, step, model_response, phone_bridge, request_id, host_model):
    pending = state.get("pendingModelRequest")
    on_host = step.get("runOn") == "host"
    if pending is None:
        if model_response is not None:
            raise ValueError("No matching pending model request")
        pending = {"jobId": state["id"], "stepId": step["stepId"], "requestId": str(uuid4()),
                   "prompt": step["prompt"]}
        state["pendingModelRequest"] = pending
        reason = "host_model_pending" if on_host else ("phone_unreachable" if phone_bridge is None else "awaiting_phone")
        update_status(folder, state, "paused", reason, modelRequest=pending)
    if on_host and model_response is None and phone_bridge is None:
        host_model_step(folder, state, step, pending, host_model)
        return
    if model_response is None and phone_bridge is not None:
        try:
            model_response = phone_bridge(dict(pending))
        except (ConnectionError, TimeoutError, OSError):
            pass
    if model_response is None and not on_host and state["reason"] != "phone_unreachable":
        update_status(folder, state, "paused", "phone_unreachable")
    if model_response is not None:
        if (not isinstance(model_response, dict) or set(model_response) != {"requestId", "text"}
                or model_response["requestId"] != pending["requestId"] or not valid_text(model_response["text"])):
            raise ValueError("Expected bounded text for the pending model request")
        if maybe_end(folder, state):
            return
        remember(state, request_id)
        confirm(folder, state, step, {"untrusted": True, "source": "paired-phone-model",
                                      "data": model_response["text"]})


def execute_write(folder, state, step, token, secret, request_id, still_authorized):
    pending = state.get("pendingApproval")
    if pending is None:
        if token is not None:
            reject_approval(folder, state)
        pending = {"approvalId": str(uuid4()), "preview": preview_for(step)}
        state["pendingApproval"] = pending
        update_status(folder, state, "needs-you", "approval_required", **pending)
        return
    if token is None:
        return
    preview = preview_for(step)
    if (state["spec"]["pairingId"] is None or pending["preview"] != preview
            or pending["approvalId"] in [entry["id"] for entry in state["usedApprovalTokens"]]):
        reject_approval(folder, state)
    if not isinstance(secret, bytes) or len(secret) < 32:
        reject_approval(folder, state)
    expected = issue_approval_token(secret, state["id"], pending["approvalId"], preview["previewHash"])
    if not hmac.compare_digest(token, expected):
        reject_approval(folder, state)
    if maybe_end(folder, state):
        reject_approval(folder, state)
    remember(state, request_id)
    state["usedApprovalTokens"].append({"id": pending["approvalId"], "digest": digest(token)})
    state.pop("pendingApproval")
    state["status"] = "running"
    state["intent"] = {"kind": "write", "stepId": step["stepId"], "preview": preview}
    commit(folder, state, "step.intended", stepId=step["stepId"], preview=preview)
    try:
        notes = folder / "notes"
        notes.mkdir(mode=0o700, exist_ok=True)
        sync_dir(folder)
        if maybe_end(folder, state):
            return
        require_access(still_authorized)
        jobs.persist(notes / preview["destination"], preview["payload"])
        sync_dir(notes)
    except PairingClosed:
        state.pop("intent")
        pending = {"approvalId": str(uuid4()), "preview": preview}
        state["pendingApproval"] = pending
        update_status(folder, state, "needs-you", "approval_required", **pending)
        raise
    except OSError:
        update_status(folder, state, "needs-you", "uncertain_side_effect")
        return
    confirm(folder, state, step, {"destination": preview["destination"]})


def remember(state, request_id):
    if request_id is not None:
        if len(state["resumeRequests"]) >= MAX_REQUESTS:
            raise ValueError("Too many resume requests")
        state["resumeRequests"].append(request_id)


def advance(folder, state, *, request_id=None, approval_token=None, model_response=None,
            pairing_secret=None, phone_bridge=None, still_authorized=None, host_model=None):
    if state["status"] in TERMINAL or maybe_end(folder, state):
        return
    steps = state["spec"]["steps"]
    if state["status"] == "running":
        if state["intent"]["kind"] == "write":
            update_status(folder, state, "needs-you", "uncertain_side_effect")
            return
        reconcile_read(folder, state, steps[state["stepIndex"]])
    if state.get("reason") == "uncertain_side_effect" or state["status"] in TERMINAL | {"running"}:
        return
    while state["stepIndex"] < len(steps):
        if maybe_end(folder, state):
            return
        step = steps[state["stepIndex"]]
        if step["kind"] == "read":
            launch_read(folder, state, step)
            return
        if step["kind"] == "write":
            execute_write(folder, state, step, approval_token, pairing_secret, request_id, still_authorized)
        else:
            model_step(folder, state, step, model_response, phone_bridge, request_id, host_model)
        if state["status"] != "queued":
            return
        request_id = approval_token = model_response = None
    update_status(folder, state, "done")


def resume_job(root, job_id, *, request_id=None, approval_token=None, model_response=None,
               pairing_secret=None, phone_bridge=None, still_authorized=None):
    """The calling transport supplies its authenticated pairing secret, never the request body."""
    if request_id is not None:
        request_id = identifier(request_id)
    if approval_token is not None and (not isinstance(approval_token, str)
                                       or not re.fullmatch("[0-9a-f]{64}", approval_token)):
        raise ValueError("Expected an approval token")
    if approval_token is not None and model_response is not None:
        raise ValueError("Submit one response at a time")
    with locked(root, job_id) as folder:
        state = load(folder)
        require_access(still_authorized)
        if approval_token is not None and (any(x["digest"] == digest(approval_token)
                                               for x in state["usedApprovalTokens"])
                                           or state.get("reason") != "approval_required"):
            reject_approval(folder, state)
        if request_id in state["resumeRequests"] or state["status"] in TERMINAL:
            return state
        if model_response is not None and "pendingModelRequest" not in state:
            raise ValueError("No matching pending model request")
        if request_id is not None and approval_token is None and model_response is None:
            remember(state, request_id)
            commit(folder, state, "job.resume_requested")
            request_id = None
        if state["status"] == "running":
            return state
        advance(folder, state, request_id=request_id, approval_token=approval_token,
                model_response=model_response, pairing_secret=pairing_secret, phone_bridge=phone_bridge,
                still_authorized=still_authorized)
        return state


def stop_job(root, job_id, *, still_authorized=None):
    with locked(root, job_id) as folder:
        state = load(folder)
        require_access(still_authorized)
        if state["status"] not in TERMINAL:
            if not state.get("stopRequested"):
                state["stopRequested"] = True
                commit(folder, state, "job.stop_requested")
            maybe_end(folder, state)
        return state


def recover_jobs(root, *, job_id=None, host_model=None):
    recovered = []
    paths = (Path(root) / identifier(job_id) / "job.json",) if job_id else sorted(Path(root).glob("*/job.json"))
    for path in paths:
        with locked(root, path.parent.name) as folder:
            state = load(folder)
            try:
                advance(folder, state, host_model=host_model)
            except (OSError, subprocess.SubprocessError):
                # Leave the durable intent in place while the Docker outcome is unknown.
                state = load(folder)
            recovered.append(state)
    return recovered


def local_bind(address="127.0.0.1"):
    ip = ipaddress.IPv4Address(address)
    if ip != ipaddress.IPv4Address("127.0.0.1") and not any(
        ip in ipaddress.IPv4Network(network)
        for network in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "100.64.0.0/10")
    ):
        raise ValueError("Expected loopback, an RFC1918 address or a private tailnet address")
    return str(ip)


def invitation(host, address, pairing_id, code, expires):
    local_bind(address)
    return pairing_text(host, identifier(pairing_id), code, expires)


@contextmanager
def paired_listener(root, job_id, host, address, context, code, *, port=8443):
    job_id = identifier(job_id)
    address = local_bind(address)
    if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9.-]{0,252}", host):
        raise ValueError("Expected the exact TLS host name")
    if not re.fullmatch(r"[0-9]{8}", code):
        raise ValueError("Expected an eight-digit invitation")
    with locked(root, job_id) as folder:
        state = load(folder)
    pairing_id = state["spec"]["pairingId"]
    if pairing_id != job_id:
        raise ValueError("This job has no matching pairing invitation")
    deadline = state["deadline"]
    expires = min(deadline, int(time.time()) + 600)
    if time.time() >= expires:
        raise ValueError("Job has expired")
    challenge = PairingCodes([code], expires)
    secret = secrets.token_urlsafe(32)
    approval_secret = secrets.token_urlsafe(32)
    authorization = ("Bearer " + secret).encode()
    path = "/v1/bounded-jobs/" + job_id
    Listener, Request = transport((host, address, context))

    class Handler(Request):
        def body(self):
            lengths = self.headers.get_all("Content-Length", [])
            if len(lengths) != 1 or not re.fullmatch("[1-9][0-9]{0,5}", lengths[0]):
                raise ValueError("Expected a bounded request body")
            size = int(lengths[0])
            if size > 120_000:
                raise ValueError("Oversized request")
            content = self.rfile.read(size)
            if len(content) != size:
                raise ValueError("Incomplete request")
            return content

        def authenticated(self):
            headers = self.headers.get_all("Authorization", [])
            return (not self.server.closing and self.direct() and len(headers) == 1
                    and hmac.compare_digest(headers[0].encode(), authorization)
                    and time.time() < deadline)

        def do_GET(self):
            if not self.authenticated():
                return self.reply(403)
            match = re.fullmatch(re.escape(path) + r"/events(?:\?after=([0-9]{1,18}))?", self.path)
            if match is None:
                return self.reply(404)
            try:
                result = read_events(root, job_id, int(match[1] or 0))
            except (OSError, ValueError):
                return self.reply(503)
            self.reply(200, result)

        def do_POST(self):
            if self.path == "/v1/pair":
                if (self.server.closing or not self.direct() or time.time() >= expires
                        or self.headers.get_all("Content-Length") != ["8"]):
                    return self.reply(403)
                provided = self.rfile.read(8)
                if self.server.closing or challenge.claim(provided) is None:
                    return self.reply(403)
                return self.reply(200, {"id": job_id, "secret": secret, "approvalSecret": approval_secret,
                                        "expires": deadline, "host": host, "port": self.server.server_port})
            if not self.authenticated():
                return self.reply(403)
            if self.path != path + "/resume":
                return self.reply(404)
            try:
                data = json.loads(self.body())
                if not isinstance(data, dict) or not {"requestId"} <= set(data) <= {
                        "requestId", "approvalToken", "modelResponse"}:
                    raise ValueError("Unexpected resume fields")
                response = resume_job(root, job_id, request_id=identifier(data["requestId"]),
                                      approval_token=data.get("approvalToken"),
                                      model_response=data.get("modelResponse"),
                                      pairing_secret=approval_secret.encode(), still_authorized=self.authenticated)
            except PairingClosed:
                return self.reply(403)
            except (ValueError, RecursionError):
                return self.reply(409)
            except (OSError, subprocess.SubprocessError):
                return self.reply(503)
            self.reply(200, {"status": response["status"], "nextCursor": response["lastEvent"]["cursor"]})

        def do_DELETE(self):
            if not self.authenticated():
                return self.reply(403)
            if self.path != path:
                return self.reply(404)
            try:
                result = stop_job(root, job_id, still_authorized=self.authenticated)
            except PairingClosed:
                return self.reply(403)
            except (OSError, ValueError, subprocess.SubprocessError):
                return self.reply(503)
            self.reply(200, {"status": result["status"], "nextCursor": result["lastEvent"]["cursor"]})

    with Listener((address, port), Handler) as listener, serving(listener):
        yield invitation(host, address, pairing_id, code, expires), listener.server_port


def run(root, *, paired_job=None, host_model=None):
    while True:
        states = recover_jobs(root, job_id=paired_job, host_model=host_model)
        if all(state["status"] in TERMINAL and (not paired_job or time.time() >= state["deadline"])
               for state in states):
            return
        time.sleep(1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path.home() / ".blot-bounded-jobs")
    commands = parser.add_subparsers(dest="command", required=True)
    submit = commands.add_parser("submit")
    submit.add_argument("job_id", type=identifier)
    submit.add_argument("spec", type=Path, help="JSON file with reviewed steps")
    submit.add_argument("--deadline", type=int)
    submit.add_argument("--pairable", action="store_true")
    commands.add_parser("run")
    events = commands.add_parser("events")
    events.add_argument("job_id", type=identifier)
    events.add_argument("--after", type=int, default=0)
    stop = commands.add_parser("stop")
    stop.add_argument("job_id", type=identifier)
    pair = commands.add_parser("pair")
    pair.add_argument("job_id", type=identifier)
    pair.add_argument("--host", required=True)
    pair.add_argument("--address", type=local_bind, default="127.0.0.1")
    pair.add_argument("--cert", type=Path, required=True)
    pair.add_argument("--key", type=Path, required=True)
    commands.add_parser("prepare-host")
    commands.add_parser("consent-background")
    commands.add_parser("disable-background")
    commands.add_parser("forget-host-signin")
    args = parser.parse_args()
    os.umask(0o077)
    args.root.mkdir(mode=0o700, exist_ok=True)
    sync_dir(args.root.parent)
    if args.command == "submit":
        result = submit_job(args.root, args.job_id, json.loads(args.spec.read_text(encoding="utf-8")),
                            deadline=args.deadline, pairing_id=args.job_id if args.pairable else None)
        print(result["id"])
    elif args.command == "prepare-host":
        print(json.dumps(host_signin.prepare_host(args.root)))
    elif args.command == "consent-background":
        if not (sys.stdin.isatty() and sys.stdout.isatty()) or os.getenv("CI"):
            parser.error("Confirm background use in a private, interactive terminal")
        host = host_signin.prepare_host(args.root)
        print(f"Allow Blot on {host['hostName']} (host ID {host['extAgentHostId']}) to use your ChatGPT plan "
              "for locally approved host model steps when your iPhone is offline?")
        name = input("Type the exact host name to allow background use: ")
        host_signin.consent_background(args.root, name)
    elif args.command == "disable-background":
        host_signin.disable_background(args.root)
    elif args.command == "forget-host-signin":
        host_signin.forget_host_signin(args.root)
    elif args.command == "events":
        print(json.dumps(read_events(args.root, args.job_id, args.after)))
    elif args.command == "stop":
        print(stop_job(args.root, args.job_id)["status"])
    elif args.command == "pair":
        if not sys.stdout.isatty() or os.getenv("CI"):
            parser.error("Pair only in a private terminal")
        code = f"{secrets.randbelow(100_000_000):08d}"
        with paired_listener(args.root, args.job_id, args.host, args.address,
                             tls(args.cert, args.key), code) as (payload, _):
            print(payload, flush=True)
            run(args.root, paired_job=args.job_id)
    else:
        run(args.root)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
