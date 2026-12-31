"""Offline project and tour consistency checks. Run from the repository root."""
import json
import plistlib
from pathlib import Path
import re
import runpy
from xml.etree import ElementTree

project = Path("Blot.xcodeproj/project.pbxproj").read_text()
for source in [*Path("Blot").glob("*.swift"), *Path("BlotUITests").glob("*.swift")]:
    assert project.count(f"path = {source};") == 1, f"Check target membership for {source}"

ElementTree.parse("Blot.xcodeproj/xcshareddata/xcschemes/Blot.xcscheme")
ElementTree.parse("Design/Blot.svg")
privacy = plistlib.loads(Path("Blot/PrivacyInfo.xcprivacy").read_bytes())
assert privacy["NSPrivacyTracking"] is False
assert "CA92.1" in privacy["NSPrivacyAccessedAPITypes"][0]["NSPrivacyAccessedAPITypeReasons"]
assert "Blot/PrivacyInfo.xcprivacy" in project
for catalog in Path("Blot/Assets.xcassets").rglob("Contents.json"):
    for image in json.loads(catalog.read_text()).get("images", []):
        assert (catalog.parent / image["filename"]).is_file(), catalog

steps = runpy.run_path("scripts/tour.py")["STEPS"]
tour = Path("BlotUITests/BlotUITests.swift").read_text()
assert tuple(re.findall(r'capture\("([^"]+)"', tour)) == steps, "Tour and exporter disagree"
for document in [*Path().glob("*.md"), *Path("docs").glob("*.md")]:
    for relative in re.findall(r"\]\(([^#:)]+)(?:#[^)]*)?\)", document.read_text()):
        assert (document.parent / relative).exists(), f"Broken link {relative} in {document}"
print("Project references, asset catalog, tour steps and local links passed")
