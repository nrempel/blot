"""Keep the delegation decision document honest: linked, complete and never claiming hosted workers are enabled."""
import re
from pathlib import Path

document = Path("docs/delegation.md").read_text()
assert "(docs/delegation.md)" in Path("ARCHITECTURE.md").read_text(), "ARCHITECTURE.md must link the decision document"
assert "Nothing here is implemented or enabled" in document
headings = re.findall(r"^#{2,3} (.+)$", document, re.M)
for required in ["What already exists", "The ChatGPT plan boundary for unattended work", "Comparison",
                 "Who pays and consent", "Isolation and credentials",
                 "Continuing after the app closes, and coming back", "Take control and hand back", "Costs",
                 "Open-source requirements", "Recommendation", "Minimal first slice",
                 "Decisions for the maintainer", "Verified and unverified"]:
    assert required in headings, f"Missing section: {required}"

# Every provider claim needs an official source, and nothing may look like a credential or private host.
links = set(re.findall(r"\]\((https://[^)\s]+)\)", document))
for host in ["openai.com/policies/sign-in-with-chatgpt-terms", "developers.openai.com/siwc", "e2b.dev/pricing",
             "browserbase.com/pricing", "steel.dev/pricing", "github.com/e2b-dev/runtime", "github.com/apple/container"]:
    assert any(host in link for link in links), f"Missing official source: {host}"
assert not re.search(r"sk-[A-Za-z0-9]{8,}|e2b_[A-Za-z0-9]{8,}|\.ts\.net|localhost:\d+", document)

# The app must not gain a hosted provider while this remains a decision document.
for source in Path("Blot").rglob("*.swift"):
    assert not re.search(r"e2b\.dev|browserbase\.com|steel\.dev", source.read_text()), source
print("Delegation decision document is linked, sourced and not presented as enabled")
