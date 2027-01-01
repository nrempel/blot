"""Run from repository root. Python 3.10+, Xcode 26+ for image export."""
import argparse
import base64
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time
import urllib.request
import uuid

ROOT = Path(".tours")
API = "https://api.appstoreconnect.apple.com/v1/"
STEPS = (
    "01-thread",
    "02-reply",
    "03-general",
    "04-suggestion",
    "05-permission",
    "06-selection",
    "07-finance",
    "08-design",
    "09-attention",
    "10-version",
    "11-create",
    "12-compare",
    "13-channels",
)


def token():
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import ec, utils
    def enc(data):
        return base64.urlsafe_b64encode(data).rstrip(b"=")
    now = int(time.time())
    header = dict(alg="ES256", kid=os.environ["ASC_KEY_ID"], typ="JWT")
    claims = dict(iss=os.environ["ASC_ISSUER_ID"], aud="appstoreconnect-v1", iat=now, exp=now+600)
    unsigned = b".".join(enc(json.dumps(x).encode()) for x in (header, claims))
    key = serialization.load_pem_private_key(Path(os.environ["ASC_KEY_PATH"]).read_bytes(), None)
    r, s = utils.decode_dss_signature(key.sign(unsigned, ec.ECDSA(hashes.SHA256())))
    return (unsigned+b"."+enc(r.to_bytes(32,"big")+s.to_bytes(32,"big"))).decode()


def request(url, body=None):
    if not url.startswith(API):
        raise ValueError("Unexpected API host")
    headers = {"Authorization": "Bearer "+token(), "Content-Type": "application/json"}
    req = urllib.request.Request(url, json.dumps(body).encode() if body else None, headers)
    with urllib.request.urlopen(req, timeout=45) as response:
        return json.load(response)


def items(path):
    url = API+path
    while url:
        page = request(url)
        yield from page["data"]
        url = page.get("links", {}).get("next")


def export(bundle, out):
    raw = out/"raw"
    subprocess.run(["xcrun","xcresulttool","export","attachments","--path",str(bundle),
                    "--output-path",str(raw)], check=True)
    images = []
    for test in json.loads((raw/"manifest.json").read_text()):
        for entry in test["attachments"]:
            label = entry.get("suggestedHumanReadableName") or entry.get("name","")
            step = next((s for s in STEPS if "BlotTour-"+s in label), None)
            if not step:
                continue
            source = raw/Path(entry["exportedFileName"]).name
            if source.suffix.lower() not in (".png",".jpg",".jpeg",".heic"):
                raise ValueError("Unexpected screenshot type")
            dest = out/(step+source.suffix.lower())
            if dest.exists():
                raise ValueError("Duplicate screen. Use one simulator and disable test retries.")
            shutil.copyfile(source, dest)
            images.append(step)
    if sorted(images) != list(STEPS):
        raise ValueError(f"Incomplete screenshot tour {images}")


def run_cloud(args):
    run = args.run
    if not run:
        def link(kind, value):
            return {"data":{"type":kind, "id":value}}
        rel = {"workflow":link("ciWorkflows",os.environ["XC_WORKFLOW_ID"]),
               "sourceBranchOrTag":link("scmGitReferences",os.environ["XC_REF_ID"])}
        run = request(API+"ciBuildRuns", {"data":{"type":"ciBuildRuns","relationships":rel}})["data"]["id"]
    run = str(uuid.UUID(run))
    print("Xcode Cloud run",run,flush=True)
    deadline = time.monotonic()+3000
    while True:
        info = request(API+"ciBuildRuns/"+run)["data"]["attributes"]
        if info.get("completionStatus"):
            break
        if time.monotonic() >= deadline:
            raise TimeoutError("Resume with --run "+run)
        time.sleep(25)
    print(info["completionStatus"], info.get("sourceCommit",{}))
    if (info.get("sourceCommit") or {}).get("commitSha") != args.sha:
        raise RuntimeError("Run does not match expected commit")
    count = 0
    for action in items(f"ciBuildRuns/{run}/actions"):
        for item in items("ciBuildActions/"+action["id"]+"/artifacts"):
            if item["attributes"]["fileType"] != "RESULT_BUNDLE":
                continue
            url = item["attributes"].get("downloadUrl") or request(API+"ciArtifacts/"+item["id"])["data"]["attributes"]["downloadUrl"]
            if not url.startswith("https://"):
                raise ValueError("Unexpected download scheme")
            out = ROOT/run/str(uuid.UUID(item["id"]))
            out.mkdir(parents=True, exist_ok=True)
            with tempfile.TemporaryDirectory() as d:
                archive = Path(d)/"bundle.zip"
                with urllib.request.urlopen(url, timeout=180) as src, archive.open("wb") as dst:
                    shutil.copyfileobj(src,dst)
                subprocess.run(["ditto","-x","-k",str(archive),d],check=True)
                for bundle in Path(d).rglob("*.xcresult"):
                    export(bundle,out)
                    count += 1
                    print("Screenshots",out)
    if not count or info["completionStatus"] != "SUCCEEDED":
        raise RuntimeError("Check Xcode Cloud Test action and result bundle availability")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--run", help="Resume existing Xcode Cloud run instead of starting one")
    p.add_argument("--sha", help="Expected full source commit")
    p.add_argument("--local", help="Local simulator UDID")
    args = p.parse_args()
    if args.local:
        out = ROOT/str(uuid.uuid4())
        out.mkdir(parents=True)
        bundle = out/"Blot.xcresult"
        test = subprocess.run([
            "xcodebuild", "test", "-project", "Blot.xcodeproj", "-scheme", "Blot",
            "-destination", "platform=iOS Simulator,id=" + args.local,
            "-parallel-testing-enabled", "NO", "-resultBundlePath", str(bundle),
            "CODE_SIGNING_ALLOWED=NO",
        ])
        # Preserve explicitly named fictional captures on a late test failure.
        # A partial export must never turn a failed test into a passing tour.
        if bundle.exists():
            try:
                export(bundle, out)
            finally:
                test.check_returncode()
        else:
            test.check_returncode()
            raise RuntimeError("No simulator result bundle")
        print("Screenshots", out)
    elif re.fullmatch("[0-9a-f]{40}", args.sha or ""):
        run_cloud(args)
    else:
        p.error("Provide --sha or --local")


if __name__ == "__main__":
    main()
