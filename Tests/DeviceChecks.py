# Keep the device walkthrough complete and the sign-in runbook consistent
# with the private session launcher.
from pathlib import Path
import re
import runpy

# Every release check that existed before the grouped walkthrough.
BASELINE = [
    "Sign-in without a phone", "Verify just the connection", "Observe a private session",
    "Public documentation without an account", "Optional cited search check",
    "Check the signed-out browser handoff", "Before sending", "A role of your own", "Keep a specialist",
    "Move a conversation", "Review in Calendar", "Search across channels", "Catch Up",
    "Finish one open response", "Keep two open replies together", "Prepare a waiting device result",
    "Optional alert while away", "Foreground work", "Local behavior", "Domain briefs",
    "Repeating a report by hand", "Returning from a reminder", "Review continuity", "Alerts during editing",
    "One result alert", "Review while work continues", "Find a passage in an earlier answer",
    "Plan the next day", "Update a prepared draft", "Review a saved page",
    "Open a local review from the first conversation", "Choose between similar tasks", "Reply to a comparison",
    "Share from another app", "Retry a comparison reply", "Public read across a channel switch", "Plan my day",
    "Check a public source on return", "Check a weekly public source", "Verify a public change alert",
    "Verify a background public read", "Read aloud", "Reuse a brief", "Saved drafts", "Repeating follow-ups",
    "Review a question while another draft is open", "Review text from a photo", "Save a draft with an alert",
    "Plan acknowledgement and model choice", "Scan a private invitation",
    "Return to a different channel during a private browser read", "An uncertain browser result",
    "Temporary browser disconnect", "Independent scheduled read", "One scheduled browser read",
    "Compare two page copies", "Reuse instructions from an earlier version", "Reuse a report outline",
    "Choose a screen while a second job runs", "Return to a private browser question (Debug)",
    "Catch up on a busy public source", "Reuse the format of a saved version", "Find an example by weekday",
    "Remember a correction in one channel", "Catch up in a private channel", "Return from the channel list",
    "Review a complete list and attach a subset",
]


def prose(text):
    return re.sub(r"^```.*?^```", "", text, flags=re.M | re.S)


def headings(text):
    return re.findall(r"^(#{1,6}) (.+)$", prose(text), re.M)


def slug(title):
    return re.sub(r"[^a-z0-9 _-]", "", title.lower()).replace(" ", "-")


checks_path = Path("docs/device-checks.md")
runbook_path = Path("docs/verify-sign-in.md")
checks = checks_path.read_text()
runbook = runbook_path.read_text()
anchors = {p.resolve(): {slug(t) for _, t in headings(p.read_text())} for p in (checks_path, runbook_path)}

# Every heading is unique so links and results rows are unambiguous.
titles = [t for _, t in headings(checks)]
assert len(titles) == len(set(titles)), "Duplicate heading in device-checks.md"

# Checks live under numbered groups, each with an estimate, and none were dropped.
groups, walkthrough = 0, []
for level, title in headings(checks):
    if level == "##" and title.startswith("Group "):
        groups += 1
        assert title.startswith(f"Group {groups}: "), title
    elif level == "##":
        groups = -1 if title == "Results" else groups
    elif groups > 0 and level in ("###", "####"):
        walkthrough.append((groups, title))
missing = set(BASELINE) - {t for _, t in walkthrough}
assert not missing, f"Device checks dropped: {sorted(missing)}"
for number in range(1, max(g for g, _ in walkthrough) + 1):
    section = checks.split(f"## Group {number}: ", 1)[1]
    assert section.split("\n\n", 1)[1].startswith("Estimate: "), f"Group {number} needs an estimate"

# The results table lists every check once, in walkthrough order.
rows = re.findall(r"^\| (\d+) \| (\d+) \| \[([^\]]+)\]\(#([^)]+)\) \|", checks.split("\n## Results\n", 1)[1], re.M)
assert [(int(g), t) for _, g, t, _ in rows] == walkthrough, "Results table doesn't match the walkthrough"
assert [int(n) for n, _, _, _ in rows] == list(range(1, len(rows) + 1))
assert all(slug(t) == a for _, _, t, a in rows)

# Links into either document resolve to a heading.
for page in Path(".").rglob("*.md"):
    if ".build" in page.parts or "node_modules" in page.parts:
        continue
    for target, anchor in re.findall(r"\]\(([^):#]*)#([^)]+)\)", page.read_text()):
        path = (page.parent / target).resolve() if target else page.resolve()
        if path in anchors:
            assert anchor in anchors[path], f"{page}: missing anchor {target}#{anchor}"

# The runbook names only milestones and options the launcher supports.
launcher = runpy.run_path("scripts/sign-in.py")
inline = re.findall(r"`([^`\n]+)`", prose(runbook))
for token in inline:
    if re.fullmatch(r"[a-z]+(-[a-z]+)+", token):
        assert token in launcher["EVENTS"], f"Unknown milestone in runbook: {token}"
for flag in set(re.findall(r"--verify-[a-z-]+", runbook)):
    assert launcher["verification_args"]([flag]) == [flag], flag
for event in ("callback", "plan-granted", "models-loaded", "text-delta", "answer-complete", "clock-round-trip",
              "revocation-confirmed"):
    assert f"`{event}`" in runbook, f"Runbook should check {event}"
assert "python3 scripts/sign-in.py --verify-session" in runbook
