"""Launch Blot for manual sign-in on a dedicated local iPhone simulator."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from uuid import UUID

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
    if not arguments or arguments == ["--verify-web-search"]:
        return arguments
    raise SystemExit("Usage: python3 scripts/sign-in.py [--verify-web-search]")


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
    subprocess.run(sim + ["bootstatus", device, "-b"], check=True)
    subprocess.run(["open", "-a", "Simulator", "--args", "-CurrentDeviceUDID", device], check=True)
    subprocess.run(sim + ["install", device, str(app)], check=True)
    return sim, device


def main():
    if sys.platform != "darwin" or os.getenv("CI"):
        raise SystemExit("Use a private Mac with Xcode 26 or later. Live sign-in requires your interaction.")
    flags = verification_args(sys.argv[1:])
    sim, device = install(NAME)
    subprocess.run(sim + ["launch", device, "com.nrempel.blot"] + flags, check=True)
    print("In Blot Sign-In, choose Continue with ChatGPT. See docs/device-checks.md.")
    print("The simulator keeps your session and history. Sign out when finished.")


if __name__ == "__main__":
    main()
