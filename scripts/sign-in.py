"""Launch Blot for manual sign-in on a dedicated local iPhone simulator."""
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import time
from uuid import UUID, uuid4

NAME = "Blot Sign-In"
ROOT = Path(__file__).resolve().parents[1]


def target(devices, name=NAME):
    phones = []
    for runtime, group in devices.items():
        match = re.fullmatch(r"com.apple.CoreSimulator.SimRuntime.iOS-(\d+)((?:-\d+)*)", runtime)
        if not match or int(match[1]) < 26:
            continue
        version = tuple(map(int, (match[1] + match[2]).split("-")))
        for device in group:
            kind = device.get("deviceTypeIdentifier", "")
            if device.get("isAvailable") and kind.startswith("com.apple.CoreSimulator.SimDeviceType.iPhone-"):
                phones.append((version, runtime, device))
    existing = [phone for phone in phones if phone[2]["name"] == name]
    if len(existing) > 1:
        raise SystemExit("Multiple matching simulators. Rename the extras in Xcode before continuing.")
    if existing:
        return str(UUID(existing[0][2]["udid"])), None
    if not phones:
        raise SystemExit("Create an iPhone simulator running iOS 26 or later in Xcode first.")
    _, runtime, template = max(phones, key=lambda phone: phone[0])
    return None, (name, template["deviceTypeIdentifier"], runtime)


def verification_args(arguments):
    if arguments in ([], ["--verify-web-search"], ["--verify-session"], ["--verify-connection"], ["--verify-continuation"]):
        return arguments
    raise SystemExit("Usage: python3 scripts/sign-in.py [--verify-web-search | --verify-session | --verify-connection | --verify-continuation]")


def product_id(app):
    info = plistlib.loads((app / "Info.plist").read_bytes())
    bundle = info.get("CFBundleIdentifier")
    if (info.get("CFBundlePackageType") != "APPL" or info.get("CFBundleExecutable") != "Blot"
            or not isinstance(bundle, str) or not re.fullmatch(r"[A-Za-z0-9-]+(?:[.][A-Za-z0-9-]+)+", bundle)):
        raise SystemExit("Expected the built Blot application.")
    return bundle


def install(name):
    os.chdir(ROOT)
    sim = ["xcrun", "simctl"]
    inventory = json.loads(subprocess.check_output(sim + ["list", "devices", "available", "--json"]))
    device, create = target(inventory["devices"], name)
    if create:
        device = str(UUID(subprocess.check_output(sim + ["create", *create], text=True).strip()))
    build = ROOT / ".build" / "sign-in"
    subprocess.run([
        "xcodebuild", "build", "-quiet", "-project", "Blot.xcodeproj", "-scheme", "Blot",
        "-configuration", "Release", "-destination", f"platform=iOS Simulator,id={device.upper()}",
        "-derivedDataPath", str(build),
    ], check=True)
    app = build / "Build/Products/Release-iphonesimulator/Blot.app"
    bundle = product_id(app)
    subprocess.run(sim + ["bootstatus", device, "-b"], check=True)
    subprocess.run(["open", "-a", "Simulator", "--args", "-CurrentDeviceUDID", device], check=True)
    subprocess.run(sim + ["install", device, str(app)], check=True)
    return sim, device, bundle


# Check only fixed filenames. Never read app logs, preferences or workspace files.
EVENTS = (
    "browser-closed", "cancelled-draft", "callback", "identity-only", "plan-granted",
    "models-unavailable", "models-loaded", "plan-connected", "session-renewed",
    "text-delta", "answer-complete", "clock-round-trip", "two-tool-round-trip",
    "pair-responding", "pair-restored", "steering-restored", "answer-restored", "revision-restored", "evidence-restored",
    "investigation-restored", "revocation-confirmed",
)


def report(folder, seen):
    for name in EVENTS:
        if name not in seen and (folder / name).is_file():
            print("Observed", name, flush=True)
            seen.add(name)


def verify_session(sim, device, bundle, *, connection_only=False):
    data = subprocess.check_output(sim + ["get_app_container", device, bundle, "data"], text=True)
    session = str(uuid4()).upper()
    folder = Path(data.strip()) / "tmp" / ("blot-check-" + session)
    folder.mkdir(mode=0o700)
    seen = set()
    try:
        subprocess.run(sim + ["launch", device, bundle, "--verify-session", session], check=True)
        print("Observing this launch for 15 minutes. Press Control-C to end the check.", flush=True)
        if connection_only:
            print("Sign in with ChatGPT and allow plan access. No message is needed.", flush=True)
            print("A previously saved session alone cannot verify a new sign-in.", flush=True)
        else:
            print("Sign in manually. Sending a question is optional and uses your plan.", flush=True)
        deadline = time.monotonic() + 900
        while time.monotonic() < deadline:
            report(folder, seen)
            if connection_only and "plan-connected" in seen:
                break
            time.sleep(0.5)
    except KeyboardInterrupt:
        pass
    finally:
        # Close the write path before collecting the final observations.
        if folder.exists():
            folder = folder.rename(folder.with_name("closed-" + session))
        report(folder, seen)
        for name in EVENTS:
            (folder / name).unlink(missing_ok=True)
        if folder.exists():
            folder.rmdir()
        if not seen:
            print("No milestones observed. Check that Blot launched in the dedicated simulator.")
    return "plan-connected" in seen


def main():
    if sys.platform != "darwin" or os.getenv("CI"):
        raise SystemExit("Use a private Mac with Xcode 26 or later. Live sign-in requires your interaction.")
    flags = verification_args(sys.argv[1:])
    sim, device, bundle = install(NAME)
    if flags in (["--verify-session"], ["--verify-connection"]):
        connection_only = flags == ["--verify-connection"]
        connected = verify_session(sim, device, bundle, connection_only=connection_only)
        if connection_only:
            if not connected:
                raise SystemExit("Fresh connection unverified. The simulator retains local data and any saved session.")
            print("Verified a fresh ChatGPT plan grant and model discovery.")
    else:
        subprocess.run(sim + ["launch", device, bundle] + flags, check=True)
        print("In Blot Sign-In, choose Continue with ChatGPT. See docs/device-checks.md.")
    print("The simulator keeps your session and history. Sign out when finished.")


if __name__ == "__main__":
    main()
