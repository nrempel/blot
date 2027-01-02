#!/usr/bin/env bash
set -euo pipefail

fail() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
}

usage() {
    printf '%s\n' 'Usage: scripts/testflight.sh [--no-upload] [--wait] [--group NAME] [--notes TEXT]'
}

upload=1
wait_for_build=0
group=
notes=
while (($#)); do
    case "$1" in
        --no-upload) upload=0 ;;
        --wait) wait_for_build=1 ;;
        --group|--notes)
            [[ -n ${2:-} && $2 != --* ]] || fail "$1 requires a value."
            if [[ $1 == --group ]]; then group=$2; else notes=$2; fi
            wait_for_build=1
            shift
            ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; fail 'Unknown option.' ;;
    esac
    shift
done

repo=$(git rev-parse --show-toplevel) || fail 'Run this script from the Blot checkout.'
branch=$(git symbolic-ref --quiet --short HEAD || true)
status=$(git status --porcelain)
[[ -z $status ]] || fail 'The working tree must be clean.'
[[ $branch == main || ${ALLOW_BRANCH:-0} == 1 ]] ||
    fail 'Check out main, or set ALLOW_BRANCH=1 to intentionally use another revision.'
[[ -d $repo/Blot.xcodeproj ]] || fail 'Run this script from the Blot checkout.'

for variable in ASC_API_KEY_ID ASC_ISSUER_ID DEVELOPMENT_TEAM BLOT_BUNDLE_ID; do
    [[ -n ${!variable:-} ]] || fail "Set $variable."
done
[[ -n ${ASC_API_KEY_PATH:-} || -n ${ASC_API_KEY_P8_BASE64:-} ]] ||
    fail 'Set ASC_API_KEY_PATH or ASC_API_KEY_P8_BASE64.'
for dependency in python3 xcodebuild; do
    command -v "$dependency" >/dev/null || fail "Install $dependency."
done
if ((upload && wait_for_build)); then
    command -v openssl >/dev/null || fail 'Install openssl.'
fi

umask 077
work=$(mktemp -d "${TMPDIR:-/tmp}/blot-testflight.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
key="$work/AuthKey.p8"
python3 - "$key" "$work/ExportOptions.plist" <<'PY'
import base64
import os
import plistlib
import sys
from pathlib import Path

key_path = os.environ.get("ASC_API_KEY_PATH")
try:
    if key_path:
        key = Path(key_path).expanduser().read_bytes()
    else:
        key = base64.b64decode("".join(os.environ["ASC_API_KEY_P8_BASE64"].split()), validate=True)
except (OSError, ValueError):
    source = "ASC_API_KEY_PATH" if key_path else "ASC_API_KEY_P8_BASE64"
    sys.exit(f"ERROR: Could not read a key from {source}.")
if not key.strip():
    sys.exit("ERROR: The App Store Connect key is empty.")
Path(sys.argv[1]).write_bytes(key)
with open(sys.argv[2], "wb") as output:
    plistlib.dump({
        "method": "app-store-connect",
        "destination": "upload",
        "teamID": os.environ["DEVELOPMENT_TEAM"],
        "signingStyle": "automatic",
        "manageAppVersionAndBuildNumber": False,
    }, output)
PY
chmod 600 "$key"
unset ASC_API_KEY_PATH ASC_API_KEY_P8_BASE64
cd "$repo"

build=$(date -u +%Y%m%d%H%M)
printf 'Archiving build %s from %s.\n' "$build" "$(git rev-parse HEAD)"
auth=(-allowProvisioningUpdates -authenticationKeyPath "$key"
    -authenticationKeyID "$ASC_API_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
run_xcodebuild() {
    xcodebuild "$@" "${auth[@]}" 2>&1 | python3 -u -c '
import os
import sys

for line in sys.stdin:
    for name in ("ASC_API_KEY_ID", "ASC_ISSUER_ID"):
        line = line.replace(os.environ[name], "[REDACTED]")
    sys.stdout.write(line)
'
}

run_xcodebuild archive -project Blot.xcodeproj -scheme Blot -configuration Release \
    -destination 'generic/platform=iOS' -archivePath "$work/Blot.xcarchive" \
    "DEVELOPMENT_TEAM=$DEVELOPMENT_TEAM" "BLOT_BUNDLE_ID=$BLOT_BUNDLE_ID" \
    "BLOT_FREE_TEAM=NO" "CURRENT_PROJECT_VERSION=$build"

if ((!upload)); then
    printf 'Dry run: archived build %s; would upload it to App Store Connect.\n' "$build"
    if ((wait_for_build)); then printf 'Would wait for processing.\n'; fi
    if [[ -n $notes ]]; then printf 'Would set en-US What to Test notes.\n'; fi
    if [[ -n $group ]]; then printf 'Would grant beta group access: %s\n' "$group"; fi
    exit 0
fi

run_xcodebuild -exportArchive -archivePath "$work/Blot.xcarchive" \
    -exportPath "$work/export" -exportOptionsPlist "$work/ExportOptions.plist"
printf 'Uploaded build %s to App Store Connect.\n' "$build"
if ((!wait_for_build)); then exit 0; fi

python3 -u - "$key" "$build" "$group" "$notes" <<'PY'
import base64
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

key, version, group, notes = sys.argv[1:]
origin = "https://api.appstoreconnect.apple.com"


def encode(value):
    if isinstance(value, dict):
        value = json.dumps(value, separators=(",", ":")).encode()
    return base64.urlsafe_b64encode(value).rstrip(b"=")


def token():
    now = int(time.time())
    message = b".".join([
        encode({"alg": "ES256", "kid": os.environ["ASC_API_KEY_ID"], "typ": "JWT"}),
        encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": now,
                "exp": now + 300, "aud": "appstoreconnect-v1"}),
    ])
    der = subprocess.run(
        ["openssl", "dgst", "-sha256", "-sign", key], input=message,
        capture_output=True, check=True,
    ).stdout
    if len(der) < 8 or der[0] != 0x30 or der[1] != len(der) - 2:
        raise ValueError("Unexpected DER signature")
    offset, parts = 2, []
    for _ in range(2):
        if der[offset] != 0x02 or not 1 <= der[offset + 1] <= 33:
            raise ValueError("Expected P-256 signature")
        end = offset + 2 + der[offset + 1]
        parts.append(int.from_bytes(der[offset + 2:end], "big").to_bytes(32, "big"))
        offset = end
    if offset != len(der):
        raise ValueError("Unexpected DER signature length")
    return b".".join([message, encode(b"".join(parts))]).decode()


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


opener = urllib.request.build_opener(NoRedirect)


def api(path, query=None, method="GET", data=None):
    url = urllib.parse.urljoin(origin, path)
    if not url.startswith(origin + "/"):
        sys.exit("ERROR: Unexpected App Store Connect API URL.")
    if query:
        url += "?" + urllib.parse.urlencode(query)
    headers = {"Authorization": "Bearer " + token(), "Content-Type": "application/json"}
    request = urllib.request.Request(
        url, data=None if data is None else json.dumps({"data": data}).encode(),
        headers=headers, method=method,
    )
    try:
        with opener.open(request, timeout=30) as response:
            body = response.read()
            return json.loads(body) if body else {}
    except urllib.error.HTTPError as error:
        endpoint = urllib.parse.urlsplit(url).path
        sys.exit(f"ERROR: App Store Connect {method} {endpoint} failed (HTTP {error.code}).")


def records(path, query=None):
    while path:
        page = api(path, query)
        yield from page["data"]
        path, query = page.get("links", {}).get("next"), None


def release():
    app_id = os.environ.get("ASC_APP_ID")
    if not app_id:
        app = next(records("/v1/apps", {"filter[bundleId]": os.environ["BLOT_BUNDLE_ID"]}), None)
        if app is None:
            sys.exit("ERROR: No App Store Connect app matches BLOT_BUNDLE_ID.")
        app_id = app["id"]

    query = {"filter[app]": app_id, "filter[version]": version}
    deadline = time.monotonic() + 30 * 60
    print(f"Waiting for build {version} to finish processing (up to 30 minutes).")
    while True:
        build = next(records("/v1/builds", query), None)
        state = build["attributes"]["processingState"] if build else "NOT_VISIBLE"
        if state == "VALID":
            print(f"Build {version} processing state: {state}.")
            break
        if state not in ("NOT_VISIBLE", "PROCESSING"):
            sys.exit(f"ERROR: Build {version} processing state: {state}.")
        if time.monotonic() >= deadline:
            sys.exit(f"ERROR: Timed out waiting for build {version} ({state}).")
        time.sleep(30)

    build_id = build["id"]
    build_ref = {"type": "builds", "id": build_id}
    if notes:
        localization = next((
            item for item in records(f"/v1/builds/{build_id}/betaBuildLocalizations")
            if item["attributes"]["locale"] == "en-US"
        ), None)
        data = {"type": "betaBuildLocalizations", "attributes": {"whatsNew": notes}}
        if localization:
            data["id"] = localization["id"]
            api(f"/v1/betaBuildLocalizations/{data['id']}", method="PATCH", data=data)
        else:
            data["attributes"]["locale"] = "en-US"
            data["relationships"] = {"build": {"data": build_ref}}
            api("/v1/betaBuildLocalizations", method="POST", data=data)
        print("Set en-US What to Test notes.")

    if group:
        beta_group = next((
            item for item in records(f"/v1/apps/{app_id}/betaGroups")
            if item["attributes"]["name"] == group
        ), None)
        if beta_group is None:
            sys.exit(f"ERROR: No beta group named {group}.")
        group_id, attributes = beta_group["id"], beta_group["attributes"]
        if attributes.get("isInternalGroup") and attributes.get("hasAccessToAllBuilds"):
            if not any(item["id"] == build_id for item in records(f"/v1/betaGroups/{group_id}/builds")):
                sys.exit(f"ERROR: Build {version} is not yet visible in beta group {group}.")
        else:
            api(f"/v1/betaGroups/{group_id}/relationships/builds", method="POST", data=[build_ref])
        print(f"Beta group {group} has access to build {version}.")


try:
    release()
except subprocess.CalledProcessError:
    sys.exit("ERROR: OpenSSL could not sign with the App Store Connect key.")
except (OSError, KeyError, IndexError, ValueError, OverflowError):
    sys.exit("ERROR: Could not complete the App Store Connect API request.")
PY
