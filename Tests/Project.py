"""Offline project and tour consistency checks. Run from the repository root."""
from fnmatch import fnmatchcase
import json
import os
import plistlib
from pathlib import Path
import re
import runpy
import subprocess
from xml.etree import ElementTree

ElementTree.parse("Blot.xcodeproj/xcshareddata/xcschemes/Blot.xcscheme")
ElementTree.parse("Design/Blot.svg")
info = plistlib.loads(Path("Blot/Info.plist").read_bytes())
suggester = Path("Blot/OnDeviceSuggester.swift").read_text()
assert "SystemLanguageModel.default" in suggester and suggester.count("canImport(FoundationModels)") == 2
models = [path.name for path in Path(".").glob("*/*.swift") if "FoundationModels" in path.read_text()]
assert models == ["OnDeviceSuggester.swift"], "Keep Apple model use in one reviewed file"
for banned in ("PrivateCloudCompute", "URLSession", "URLRequest", "Network"):
    assert banned not in suggester, "Channel suggestions must stay on device"
assert info["BGTaskSchedulerPermittedIdentifiers"] == [
    "$(PRODUCT_BUNDLE_IDENTIFIER).public-history", "$(PRODUCT_BUNDLE_IDENTIFIER).task.*"
]
assert info["UIBackgroundModes"] == ["fetch"]
assert info["NSSupportsLiveActivities"] is True
assert info["BLOT_APP_GROUP"] == "$(BLOT_APP_GROUP)"
assert [scheme for item in info["CFBundleURLTypes"] for scheme in item["CFBundleURLSchemes"]] == ["blot"]
assert Path("Blot/Info.plist").read_text().count("<key>NSMicrophoneUsageDescription</key>") == 1
assert "on this iPhone" in info["NSMicrophoneUsageDescription"]
# Dictation and voice conversations need only the microphone, and audio never leaves the iPhone.
assert "NSSpeechRecognitionUsageDescription" not in info
assert not any("SFSpeechRecognizer" in source.read_text() for source in Path("Blot").glob("*.swift"))
# The maintainer supplies the GitHub registration at build time. Never commit a real one.
assert info["BlotGitHubClientID"] == "$(BLOT_GITHUB_CLIENT_ID)"
assert info["BlotGitHubAppSlug"] == "$(BLOT_GITHUB_APP_SLUG)"
github = Path("Config/Base.xcconfig").read_text().splitlines()
assert "BLOT_GITHUB_CLIENT_ID =" in github and "BLOT_GITHUB_APP_SLUG =" in github
assert "BLOT_GITHUB" not in Path("Blot.xcodeproj/project.pbxproj").read_text()
assert Path("Blot.xcodeproj/project.pbxproj").read_text().count("INFOPLIST_FILE = Blot/Info.plist;") == 2
camera = [line for line in Path("Blot.xcodeproj/project.pbxproj").read_text().splitlines()
          if "INFOPLIST_KEY_NSCameraUsageDescription" in line]
assert len(camera) == 2 and all("Blot/Info.plist" in line for line in camera)
assert any("name = Debug;" in line for line in camera) and any("name = Release;" in line for line in camera)
# The invitation scanner is Debug-only, so the Release text must not mention it.
assert not any("invitation" in line for line in camera if "name = Release;" in line)
share_info = plistlib.loads(Path("Share/Info.plist").read_bytes())
assert share_info["BLOT_APP_GROUP"] == "$(BLOT_APP_GROUP)"
share = share_info["NSExtension"]
assert share["NSExtensionPointIdentifier"] == "com.apple.share-services"
assert share["NSExtensionPrincipalClass"] == "$(PRODUCT_MODULE_NAME).ShareViewController"
assert share["NSExtensionAttributes"]["NSExtensionJavaScriptPreprocessingFile"] == "Article"
assert share["NSExtensionAttributes"]["NSExtensionActivationRule"] == {
    "NSExtensionActivationSupportsWebPageWithMaxCount": 1,
    "NSExtensionActivationSupportsText": True,
    "NSExtensionActivationSupportsWebURLWithMaxCount": 1,
}
entitlements = plistlib.loads(Path("Share/Blot.entitlements").read_bytes())
assert entitlements == {"com.apple.security.application-groups": ["$(BLOT_APP_GROUP)"]}
widgets = plistlib.loads(Path("Widgets/Info.plist").read_bytes())
assert widgets["NSExtension"] == {"NSExtensionPointIdentifier": "com.apple.widgetkit-extension"}
assert widgets["BLOT_APP_GROUP"] == "$(BLOT_APP_GROUP)"
assert plistlib.loads(Path("Widgets/BlotWidgets.entitlements").read_bytes()) == entitlements
base = Path("Config/Base.xcconfig").read_text().splitlines()
assert "BLOT_APP_GROUP = group.$(BLOT_BUNDLE_ID)" in base
assert "BLOT_ICLOUD_CONTAINER = iCloud.$(BLOT_BUNDLE_ID)" in base
assert base[-1] == '#include? "Local.xcconfig"'
local_example = Path("Config/Local.xcconfig.example").read_text().splitlines()
assert "DEVELOPMENT_TEAM = YOUR_TEAM_ID" in local_example
assert "// BLOT_FREE_TEAM = YES" in local_example
assert "/Config/Local.xcconfig" in Path(".gitignore").read_text().splitlines()
assert os.access("scripts/doctor.sh", os.X_OK)
assert info["ITSAppUsesNonExemptEncryption"] is False
# iCloud sync is opt-in at build time. A fresh clone builds without an iCloud capability or container.
assert "BLOT_ICLOUD_SYNC = NO" in base
assert "BLOT_ENTITLEMENTS_NO = Share/Blot.entitlements" in base
assert "BLOT_APP_ENTITLEMENTS_NO = $(BLOT_ENTITLEMENTS)" in base
project_text = Path("Blot.xcodeproj/project.pbxproj").read_text()
assert project_text.count('CODE_SIGN_ENTITLEMENTS = "$(BLOT_APP_ENTITLEMENTS)";') == 2
assert project_text.count('CODE_SIGN_ENTITLEMENTS = "$(BLOT_ENTITLEMENTS)";') == 2
assert "BLOT_CLOUD_YES = $(BLOT_CLOUD_TEAM_$(BLOT_FREE_TEAM))" in base
assert not any(line.startswith("BLOT_CLOUD_NO") for line in base)
assert info["BlotCloudContainer"] == "$(BLOT_CLOUD_$(BLOT_ICLOUD_SYNC))"
cloud = plistlib.loads(Path("Blot/Cloud.entitlements").read_bytes())
assert cloud == {
    "com.apple.security.application-groups": ["$(BLOT_APP_GROUP)"],
    "com.apple.developer.icloud-container-identifiers": ["$(BLOT_ICLOUD_CONTAINER)"],
    "com.apple.developer.icloud-services": ["CloudKit"],
}
for source in Path("Blot").glob("*.swift"):
    assert "iCloud.com." not in source.read_text(), source
# Content fields go only into encrypted CloudKit values, and the transport stays behind the protocol.
transport = Path("Blot/CloudSync.swift").read_text()
assert transport.count('encryptedValues["payload"]') == 2 and 'stored["payload"]' not in transport
assert "import CloudKit" not in Path("Blot/Sync.swift").read_text()
privacy = plistlib.loads(Path("Blot/PrivacyInfo.xcprivacy").read_bytes())
assert privacy["NSPrivacyTracking"] is False and privacy["NSPrivacyTrackingDomains"] == []
assert {row["NSPrivacyAccessedAPIType"]: row["NSPrivacyAccessedAPITypeReasons"]
        for row in privacy["NSPrivacyAccessedAPITypes"]} == {"NSPrivacyAccessedAPICategoryUserDefaults": ["CA92.1"]}
# OpenAI Docs searches carry no account or identifier, so only they are unlinked.
assert {row["NSPrivacyCollectedDataType"]: row["NSPrivacyCollectedDataTypeLinked"]
        for row in privacy["NSPrivacyCollectedDataTypes"]} == {
    "NSPrivacyCollectedDataTypeOtherUserContent": True, "NSPrivacyCollectedDataTypePhotosorVideos": True,
    "NSPrivacyCollectedDataTypeDeviceID": True,
    "NSPrivacyCollectedDataTypeSearchHistory": False}
for row in privacy["NSPrivacyCollectedDataTypes"]:
    assert row["NSPrivacyCollectedDataTypeTracking"] is False
    assert row["NSPrivacyCollectedDataTypePurposes"] == ["NSPrivacyCollectedDataTypePurposeAppFunctionality"]
# Common names from Apple's required-reason list. A match needs a manifest entry and a docs/release.md update.
undeclared = re.compile(
    r"systemUptime|mach_absolute_time|activeInputModes|attributesOfItem|attributesOfFileSystem|"
    r"(?:contentModification|fileModification|creation|modification)Date(?:Key)?\b|volumeAvailableCapacity|"
    r"volumeTotalCapacity|systemFreeSize|systemSize|\b[fl]?stat(?:at|v?fs)?\(|\bf?getattrlist")
for source in [*Path("Blot").glob("*.swift"), *Path("Share").glob("*.swift")]:
    assert not undeclared.search(source.read_text()), f"Undeclared required-reason API in {source}"
assert not any("UserDefaults" in source.read_text() for source in Path("Share").glob("*.swift"))
for catalog in Path("Blot/Assets.xcassets").rglob("Contents.json"):
    for image in json.loads(catalog.read_text()).get("images", []):
        assert (catalog.parent / image["filename"]).is_file(), catalog

steps = runpy.run_path("scripts/tour.py")["STEPS"]
tour = "\n".join(source.read_text() for source in sorted(Path("BlotUITests").glob("*.swift"))
                 if re.search(r"(?:class|extension) BlotUITests\b", source.read_text()))
assert tuple(sorted(re.findall(r'capture\("([^"]+)"', tour))) == steps, "Tour and exporter disagree"
for document in [*Path().glob("*.md"), *Path("docs").glob("*.md"), *Path("Design").glob("*.md")]:
    content = document.read_text()
    links = re.findall(r"\]\(([^#:)]+)(?:#[^)]*)?\)", content)
    links += re.findall(r'<(?:a|img)\s+[^>]*?(?:href|src)="([^#":]+)(?:#[^"]*)?"', content)
    for relative in links:
        assert (document.parent / relative).exists(), f"Broken link {relative} in {document}"
print("Asset catalog, tour steps and local links passed")

# Ensure the runner will retain every named capture even after step 09.

for workflow in ["simulator", "tour"]:
    yaml = Path(f".github/workflows/{workflow}.yml").read_text()
    patterns = [line.strip().split("/")[-1] for line in yaml.splitlines()
                if line.strip().startswith(".tours/")]
    for step in steps:
        assert any(fnmatchcase(step + ".png", glob) for glob in patterns), (workflow, step)
    assert not any(fnmatchcase("Screenshot.png", glob) for glob in patterns)
print("Named screenshots covered by both artifact filters")

# Pull requests run the unsigned macOS build without secrets when build-relevant paths change.
# The Release launch check runs on main pushes and manual dispatches, not pull requests.
native = Path(".github/workflows/native.yml").read_text()
native_events = native.split("\non:\n", 1)[1].split("\npermissions:", 1)[0]
assert re.findall(r"^  (\w+):", native_events, re.MULTILINE) == ["pull_request", "push", "workflow_dispatch"]
assert "  push:\n    branches: [main]\n" in native_events
compile_job, release_launch_job = native.split("\n  release-launch:\n", 1)
assert "  compile:\n    if: github.event_name != 'push'\n" in compile_job
assert "(github.event_name == 'push' && github.ref == 'refs/heads/main')" in release_launch_job
assert "(github.event_name == 'workflow_dispatch' && inputs.checks_only != true)" in release_launch_job
assert "    paths:\n" in native_events
for path in ("Blot/**", "Share/**", "BlotShare/**", "BlotUITests/**", "Blot.xcodeproj/**", ".github/workflows/native.yml"):
    assert path in native_events, path
assert "      - 'Widgets/**'\n" in native_events.split("  workflow_dispatch:", 1)[0]
assert "secrets." not in native and "CODE_SIGNING_ALLOWED=NO" in native
assert "cancel-in-progress: true" in native and "swift-format lint --strict" in native
for workflow in ["simulator", "tour", "sign-in"]:
    definition = Path(f".github/workflows/{workflow}.yml").read_text()
    events = definition.split("\non:\n", 1)[1].split("\npermissions:", 1)[0]
    assert re.findall(r"^  (\w+):", events, re.MULTILINE) == ["workflow_dispatch"], workflow
assert "secrets." not in Path(".github/workflows/portable.yml").read_text()
print("PR macOS build is path-filtered, secretless and unsigned; simulator tours and Xcode Cloud require manual dispatch")

portable_list = subprocess.check_output(["scripts/portable-files.sh"], text=True).splitlines()
assert portable_list == sorted(set(portable_list)), "The portable file list must be sorted and unique"
assert {"Blot/Router.swift", "Blot/Storage.swift", "Blot/Store.swift", "Blot/Workspace.swift"} <= set(portable_list)
assert not {"Blot/Account.swift", "Blot/Conversation.swift", "Blot/Intents.swift"} & set(portable_list)
assert "scripts/portable-files.sh" in Path("scripts/test.sh").read_text()
suite_block = Path("Tests/main.swift").read_text().split(
    "// Registered suites — one call per line, sorted alphabetically by symbol.\n", 1
)[1].split("\n\n", 1)[0].splitlines()
suite_symbols = [re.sub(r"^(?:try\s+)?(?:await\s+)?", "", line) for line in suite_block]
assert suite_symbols and suite_symbols == sorted(set(suite_symbols)), "Tests/main.swift suite block must stay sorted"
print("Portable file list and test suite registration order passed")

# The surface budget in docs/design.md. Lower a number when a surface goes away. Never raise one.
surface = {
    "sheets": (r"\.(?:sheet|fullScreenCover)\(", 29),
    "alerts": (r"\.alert\(", 42),
    "confirmation dialogs": (r"\.confirmationDialog\(", 27),
    "toggles": (r"\bToggle\(", 36),
}
app = {source: source.read_text() for source in Path("Blot").rglob("*.swift")}
for surface_name, (pattern, budget) in surface.items():
    found = sum(len(re.findall(pattern, source)) for source in app.values())
    assert found <= budget, f"{found} {surface_name} exceed the surface budget of {budget}. See docs/design.md."
    assert found == budget, f"Lower the {surface_name} budget to {found} in Tests/Project.py."
conversation = "".join(text for source, text in app.items()
                       if re.search(r"(?:struct|extension) Conversation\b", text))
assert len(re.findall(r"\.sheet\(", conversation)) == 1, "Present conversation sheets through Router"
assert len(re.findall(r"\.fullScreenCover\(", conversation)) == 1, "Present full-screen covers through Router"
# Budget leading-dot modifier continuations in each launch-time Conversation chain.
conversation_source = app[Path("Blot/Conversation.swift")]
for member, budgets in (
    ("body", {12: 11}),
    ("presentations", {12: 7}),
    ("conversationNavigation", {8: 2, 16: 7}),
    ("timeline", {8: 16}),
):
    declaration = re.search(
        rf"^    (?:private )?(?:var {member}: some View|func {member}\b[^\n]*? -> some View) \{{\n(.*?)^    \}}",
        conversation_source, re.MULTILINE | re.DOTALL,
    )
    assert declaration, f"Update the Conversation modifier budget for {member}"
    for indent, budget in budgets.items():
        count = len(re.findall(rf"^ {{{indent}}}\.\w+\s*[(\{{]", declaration[1], re.MULTILINE))
        assert count <= budget, (
            f"Conversation.{member} has {count} modifier continuations at indent {indent} (budget: {budget}). "
            "Keep Router presentations consolidated and split long SwiftUI chains to protect launch stack depth."
        )
print("Conversation modifier-chain depth guard passed")
# The stack only opens Route values. SwiftUI ignores a link to anything else without an error.
assert not [source for source, text in app.items() if re.search(r"NavigationLink\(\s*value:\s*WorkerRoute\b", text)], \
    "Link to worker threads with Route.worker"
assert len(app[Path("Blot/Blot.swift")].splitlines()) < 200, "Keep Blot.swift to the app and its lifecycle"
for view in ("Conversation", "Composer", "Sidebar", "ChannelPage", "NewChannel", "FollowUp", "Settings", "Consent",
             "AccountNotices", "BrowserLab", "Reminders"):
    assert len(app[Path(f"Blot/{view}.swift")].splitlines()) <= 1300, f"Split Blot/{view}.swift"
print("Surface budget and file sizes passed")

launcher = runpy.run_path("scripts/sign-in.py")
target = launcher["target"]
flags = launcher["verification_args"]
assert flags([]) == []
assert flags(["--verify-web-search"]) == ["--verify-web-search"]
for unsupported in (["--verify-web-search", "--tour"], ["--verify-continuation"]):
    try:
        flags(unsupported)
    except SystemExit:
        pass
    else:
        raise AssertionError("Unexpected launch arguments")
runtime = "com.apple.CoreSimulator.SimRuntime.iOS-26-2"
phone = "com.apple.CoreSimulator.SimDeviceType.iPhone-17"
udid = "53212b39-07ed-4e05-a671-475daaed0238"
personal = dict(name="Personal", deviceTypeIdentifier=phone, isAvailable=True, udid=udid)
dedicated = dict(personal, name="Blot Sign-In")
inventory = {
    "com.apple.CoreSimulator.SimRuntime.iOS-18-6": [dedicated],
    runtime: [personal, dict(dedicated, isAvailable=False)],
    "com.apple.CoreSimulator.SimRuntime.iOS-26-10": [dict(personal, deviceTypeIdentifier="iPad")],
}
assert target(inventory) == (None, ("Blot Sign-In", phone, runtime))
inventory[runtime].append(dedicated)
assert target(inventory) == (udid, None)
assert target(inventory, "Blot Browser") == (None, ("Blot Browser", phone, runtime))
inventory[runtime].append(dict(personal, name="Blot Browser"))
assert target(inventory, "Blot Browser") == (udid, None)
for invalid in [{}, {runtime: [dedicated, dedicated]}]:
    try:
        target(invalid)
    except SystemExit:
        continue
    raise AssertionError("Missing or ambiguous sign-in simulator")
print("Private sign-in simulator selection and reuse passed")

handoff = Path(".github/workflows/sign-in.yml").read_text()
assert "github.ref == 'refs/heads/main'" in handoff
assert "if existing or not create:" in handoff and '["create", *create]' in handoff
assert "secrets." not in handoff and "upload-artifact" not in handoff
assert "-configuration Release" in handoff
assert "SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) BLOT_SIGN_IN_CHECK'" in handoff
assert "SWIFT_OPTIMIZATION_LEVEL=-Onone" in handoff and "timeout-minutes: 14" in handoff
build, test = handoff.split("test-without-building")
assert build.index("python3 - <<'PY' &") < build.index("setup_pid=$!") < build.index("build-for-testing")
assert build.index("|| build_status=$?") < build.index('wait "$setup_pid"') < build.index('exit "$build_status"')
assert build.index('exit "$build_status"') < build.index('simctl bootstatus "$PHONE" -b')
assert '["boot", phone]' not in handoff and "timeout-minutes: 8" in handoff
for phase in (build, test):
    assert phase.count('-derivedDataPath "$RUNNER_TEMP/Handoff"') == 1
assert "-destination 'generic/platform=iOS Simulator'" in build
assert '-destination "platform=iOS Simulator,id=$PHONE"' in test
assert re.findall(r"-only-testing:(\S+)", handoff) == ["BlotUITests/BlotUITests/testSignedOutHandoff"]
probe = tour.split("#if BLOT_SIGN_IN_CHECK && targetEnvironment(simulator)", 1)[1].split("#endif", 1)[0]
assert "testSignedOutHandoff" in probe and "capture(" not in probe
assert ".typeText(" not in probe.split("proceed.tap()", 1)[1]
assert "session.prefersEphemeralWebBrowserSession = false" in Path("Blot/Browser.swift").read_text()
assert 'XCUIApplication(bundleIdentifier: "com.apple.SafariViewService")' in probe
assert "let close = safari.coordinate(" in probe
dismissal = probe.split("close.tap()", 1)[1].split('print("BlotCheck browser-dismissed")', 1)[0]
assert "signIn.wait(for: \\.isHittable" in dismissal
assert "assertSignedOutGate(app)" in dismissal
print("Signed-out handoff uses a fresh simulator, one isolated test and no uploaded artifacts")

from contextlib import redirect_stdout
from io import StringIO

milestones = runpy.run_path("scripts/sign-in-log.py")["milestones"]
observations = [
    f"BlotProbe {tree} {state} {bucket}"
    for tree in ("app", "safari")
    for state in ("page", "page-gone", "label-match", "no-field", "field-with-continue", "field-without-continue")
    for bucket in ("under-15s", "15-30s", "30-60s", "60s-plus")
]
output = StringIO()
with redirect_stdout(output):
    assert not milestones(observations + [
        "BlotProbe other page under-15s", "BlotProbe app private 15-30s", "BlotProbe safari page 12345",
        "BlotProbe safari page 30-60s https://example.org/private", "BlotProbe app page /Private.swift:99: error:",
        "BlotProbe app label-match Executed 1 test, with 0 failures",
    ])
assert output.getvalue().splitlines() == observations
with redirect_stdout(StringIO()):
    assert not milestones(observations + ["BlotCheck gate-restored", "BlotCheck browser-dismissed",
                                          "Executed 1 test, with 0 failures"])
    assert not milestones(["BlotCheck gate-restored", "BlotCheck login-page", "BlotCheck browser-dismissed",
                           "BlotProbe app label-match Executed 1 test, with 0 failures"])
output = StringIO()
with redirect_stdout(output):
    assert not milestones(["BlotCheck page-inaccessible", "BlotCheck load-failed", "BlotCheck unknown"])
    assert not milestones(["BlotCheck login-page", "BlotCheck private", "https://example.org/private"])
    assert not milestones(["/project/BlotUITests.swift:17: error: private", "Executed 1 test, with 0 failures"])
assert output.getvalue().splitlines() == [
    "BlotCheck page-inaccessible", "BlotCheck load-failed", "BlotCheck login-page",
    "Error in BlotUITests.swift at line 17",
]
with redirect_stdout(StringIO()):
    assert milestones(["BlotCheck gate-restored", "BlotCheck login-page", "BlotCheck browser-dismissed",
                       "Executed 1 test, with 0 failures"])
    assert not milestones(["BlotCheck gate-restored", "BlotCheck browser-dismissed",
                           "Executed 1 test, with 0 failures"])
print("Signed-out test logs suppress browser output and require restoration, login, dismissal and a pass")

import tempfile
from unittest.mock import patch

assert flags(["--verify-session"]) == ["--verify-session"]
assert flags(["--verify-connection"]) == ["--verify-connection"]
events = launcher["EVENTS"]
swift_events = Path("Blot/Session.swift").read_text().split("enum SessionMilestone:", 1)[1].split("func record(", 1)[0]
assert tuple(label or name for name, label in re.findall(r'case (\w+)(?: = "([a-z-]+)")?', swift_events)) == events
with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    (root / "tmp").mkdir()
    bundle = "org.example.Blot-local"
    info = {"CFBundleExecutable": "Blot", "CFBundlePackageType": "APPL", "CFBundleIdentifier": bundle}
    (root / "Info.plist").write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))
    assert launcher["product_id"](root) == bundle
    for invalid in ["--flag", "../other", "", None]:
        (root / "Info.plist").write_bytes(plistlib.dumps(dict(info, CFBundleIdentifier=invalid), fmt=plistlib.FMT_BINARY))
        try:
            launcher["product_id"](root)
        except SystemExit:
            continue
        raise AssertionError("Invalid application identifier")
    def observe(command, **kwargs):
        assert command[:-1] == ["simctl", "launch", udid, bundle, "--verify-session"]
        folder = root / "tmp" / ("blot-check-" + command[-1])
        assert folder.stat().st_mode & 0o777 == 0o700
        (folder / "callback").write_text("PRIVATE")
        (folder / "models-unavailable").touch()
        (folder / "models-loaded").touch()
        (folder / "PRIVATE").touch()
        launcher["report"](folder, set())
        (folder / "PRIVATE").unlink()
        raise KeyboardInterrupt()
    output = StringIO()
    with (patch("subprocess.check_output", return_value=str(root)), patch("subprocess.run", side_effect=observe),
          redirect_stdout(output)):
        launcher["verify_session"](["simctl"], udid, bundle)
    assert set(output.getvalue().splitlines()) == {"Observed callback", "Observed models-unavailable", "Observed models-loaded"}
    assert not list((root / "tmp").iterdir())
    for fresh in (False, True):
        def connect(command, **kwargs):
            folder = root / "tmp" / ("blot-check-" + command[-1])
            for name in ("models-loaded", "callback", "plan-granted"):
                (folder / name).touch()
            if fresh:
                (folder / "plan-connected").touch()
        with (patch("subprocess.check_output", return_value=str(root)), patch("subprocess.run", side_effect=connect),
              patch("time.sleep", side_effect=KeyboardInterrupt), redirect_stdout(StringIO())):
            assert launcher["verify_session"](["simctl"], udid, bundle, connection_only=True) == fresh
        assert not list((root / "tmp").iterdir())
print("Custom simulator product identifiers, private milestone filtering and cleanup passed")
