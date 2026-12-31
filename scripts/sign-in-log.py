"""Print only coarse milestones. XCTest output can include OAuth parameters."""
import re
import sys


def milestones(lines):
    passed = False
    seen = set()
    for line in lines:
        match = re.fullmatch(r"BlotCheck ([a-z-]+)", line.strip())
        if match and match[1] in {
            "draft-restored", "browser-presented", "login-page", "browser-dismissed",
            "challenge", "provider-error", "invalid-request", "access-denied", "routing-error",
            "app-alert", "keychain", "callback", "verification", "browser-controls",
            "page-inaccessible", "load-failed",
        }:
            seen.add(match[1])
            print("BlotCheck", match[1], flush=True)
        if line.startswith("Test Case ") and "testSignedOutHandoff" in line:
            if " started" in line:
                print("Signed-out UI test started", flush=True)
            if " passed " in line:
                passed = True
        if re.search(r"Executed 1 test, with 0 failures", line):
            passed = True
        location = re.search(r"/([a-zA-Z]+[.]swift):([0-9]+):(?:[0-9]+:)? error:", line)
        if location:
            print("Error in", location[1], "at line", location[2], flush=True)
        if line.strip() in {"** BUILD FAILED **", "** TEST FAILED **"}:
            print(line.strip(), flush=True)
    return passed and {"draft-restored", "login-page", "browser-dismissed"} <= seen


if __name__ == "__main__":
    if not milestones(sys.stdin):
        raise SystemExit("No passing signed-out test reported")
    print("Signed-out UI test passed")
