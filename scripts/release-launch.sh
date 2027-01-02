#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

phone=$(python3 - <<'PYTHON'
import json
import runpy
import subprocess
from uuid import UUID, uuid4

sim = ["xcrun", "simctl"]
inventory = json.loads(subprocess.check_output(sim + ["list", "devices", "available", "--json"]))
existing, create = runpy.run_path("scripts/sign-in.py")["target"](
    inventory["devices"], name=f"Blot Release Launch {uuid4()}"
)
if existing or not create:
    raise SystemExit("Only a new simulator can run the Release launch checks.")
print(str(UUID(subprocess.check_output(sim + ["create", *create], text=True).strip())).upper())
PYTHON
)
cleanup() {
    xcrun simctl shutdown "$phone" 2>/dev/null || true
    xcrun simctl delete "$phone"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

architecture=$(uname -m)

run_test() {
    local test="$1" derived_data="$2"
    shift 2
    echo "Testing $test on $phone (Release)"
    time xcodebuild test -project Blot.xcodeproj -scheme Blot -configuration Release \
        -destination "platform=iOS Simulator,id=$phone,arch=$architecture" -derivedDataPath "$derived_data" \
        -parallel-testing-enabled NO -only-testing:"BlotUITests/ReleaseLaunchTests/$test" \
        -collect-test-diagnostics never \
        ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO "$@"
    echo "Passed $test"
}

settings=()
if [[ -n ${MODULE_CACHE_DIR:-} ]]; then
    settings+=("MODULE_CACHE_DIR=$MODULE_CACHE_DIR")
fi

run_test testSignedOutLaunch "${RELEASE_LAUNCH_SIGNED_OUT_DERIVED_DATA:-.build/release-launch-signed-out}" \
    ${settings[@]+"${settings[@]}"}
run_test testPopulatedWorkspaceLaunch "${RELEASE_LAUNCH_POPULATED_DERIVED_DATA:-.build/release-launch-populated}" \
    ${settings[@]+"${settings[@]}"} 'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) DEBUG'
