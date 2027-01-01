#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p .build
bundle="$PWD/.build/e2e.xcresult"
screens="$PWD/.build/e2e-screenshots"
rm -rf "$bundle" "$screens"

device=$(xcrun simctl list devices available --json | python3 -c '
import json, re, sys

phones = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    version = re.fullmatch(r"com\.apple\.CoreSimulator\.SimRuntime\.iOS-([\d-]+)", runtime)
    if not version:
        continue
    os_version = tuple(map(int, version[1].split("-")))
    if os_version[0] < 26:
        continue
    for device in devices:
        model = re.search(r"\.iPhone-(\d+)(.*)$", device.get("deviceTypeIdentifier", ""))
        if model and device["isAvailable"]:
            priority = (device["state"] == "Booted", os_version, int(model[1]), model[2])
            phones.append((priority, device["udid"]))
if not phones:
    sys.exit("No available iOS 26+ iPhone Simulator. Install an iOS runtime in Xcode.")
print(max(phones)[1])
')

server_log=$(mktemp "$PWD/.build/e2e-server.XXXXXX")
python3 scripts/fake-responses.py --port 0 --scenarios-dir Tests/scenarios >"$server_log" 2>&1 &
server=$!
cleanup() {
    kill "$server" 2>/dev/null || true
    wait "$server" 2>/dev/null || true
    rm -f "$server_log"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

url=""
for ((attempt = 0; attempt < 100; attempt++)); do
    if IFS= read -r url <"$server_log"; then break; fi
    if ! kill -0 "$server" 2>/dev/null; then break; fi
    sleep 0.1
done
if [[ ! "$url" =~ ^http://127\.0\.0\.1:[0-9]+$ ]]; then
    echo "Fake Responses server did not print a loopback URL:" >&2
    sed -n '1,30p' "$server_log" >&2
    exit 1
fi

echo "Testing on $device with $url"
status=0
TEST_RUNNER_BLOT_FAKE_RESPONSES_URL="$url" xcodebuild test \
    -project Blot.xcodeproj -scheme Blot -configuration Debug \
    -destination "platform=iOS Simulator,id=$device" \
    -derivedDataPath .build/e2e-derived -resultBundlePath "$bundle" \
    -parallel-testing-enabled NO -only-testing:BlotUITests/FakeResponsesUITests \
    CODE_SIGNING_ALLOWED=NO || status=$?

if [[ -d "$bundle" ]]; then
    xcrun xcresulttool get test-results summary --path "$bundle" || status=1
    xcrun xcresulttool export attachments --path "$bundle" --output-path "$screens/raw" || status=1
    if [[ -f "$screens/raw/manifest.json" ]]; then
        python3 - "$screens" "$status" <<'PYTHON' || status=1
import json
import pathlib
import re
import shutil
import sys

out = pathlib.Path(sys.argv[1])
raw = out / "raw"
screenshots = []
for test in json.loads((raw / "manifest.json").read_text()):
    for attachment in test["attachments"]:
        label = attachment.get("suggestedHumanReadableName") or attachment.get("name", "")
        name = re.match(r"^(E2E-[a-z0-9-]+)", label)
        source = raw / pathlib.Path(attachment["exportedFileName"]).name
        if name and source.suffix.lower() == ".png":
            dest = out / (name[1] + ".png")
            if dest.exists():
                raise SystemExit(f"Duplicate screenshot: {dest.name}")
            shutil.copyfile(source, dest)
            screenshots.append(dest.relative_to(pathlib.Path.cwd()))
shutil.rmtree(raw)
print("Exported E2E screenshots:")
for path in sorted(screenshots):
    print(path)
if not screenshots:
    print("(none)")
    if sys.argv[2] == "0":
        sys.exit(1)
PYTHON
    fi
fi
exit "$status"
