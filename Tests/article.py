"""Offline DOM check with Playwright and Chromium. Does not exercise Safari's extension bridge."""
from pathlib import Path
from shutil import which

from playwright.sync_api import sync_playwright

script = Path("Share/Article.js").read_text()
with sync_playwright() as playwright:
    browser = playwright.chromium.launch(executable_path=which("chromium"))
    page = browser.new_page()
    page.route("**/*", lambda route: route.fulfill(body="<html></html>", content_type="text/html"))

    def read(markup, address="https://example.org/story?token=x#heading", select=None):
        page.goto(address)
        page.set_content(markup)
        page.add_script_tag(content=script)
        if select:
            page.evaluate("""selector => {
                const range = document.createRange();
                range.selectNodeContents(document.querySelector(selector));
                window.getSelection().removeAllRanges();
                window.getSelection().addRange(range);
            }""", select)
        return page.evaluate("""() => {
            const replies = [];
            ExtensionPreprocessingJS.run({completionFunction: result => replies.push(result)});
            if (replies.length !== 1) throw Error("Expected one reply");
            return replies[0];
        }""")

    article = """<p>Outside</p><article><h2>Headline</h2>
        <form><p>Private</p></form><p>Private <input value="value"></p>
        <p contenteditable>Secret</p><aside><p>Related</p></aside>
        <div hidden><p>Hidden</p></div><p style="display:none">Hidden</p>
        <p style="opacity:0">Invisible</p><p aria-hidden="true">Secret</p>
        <p>Read <a href="https://example.com/private">this</a>.</p></article>"""
    assert read(article) == {
        "address": "https://example.org/story?token=x#heading",
        "excerpt": "Headline\n\nRead this.",
    }
    for markup in [article * 2, "<main>No article</main>", "<article><p>" + "a" * 8001 + "</p></article>"]:
        assert set(read(markup)) == {"address"}
    assert read(article, "http://example.org/") == {}
    assert read(article, select="a") == {
        "address": "https://example.org/story?token=x#heading",
        "selection": "this",
    }
    for selector in ["article", "form p", "[contenteditable]", "aside p", "body > p", "[aria-hidden]"]:
        assert set(read(article, select=selector)) == {"address"}, selector
    nested = '<article><p>Visible<span style="opacity:0">Secret</span></p><p>OK</p></article>'
    assert read(nested)["excerpt"] == "OK"
    assert set(read(nested, select="span")) == {"address"}
    assert set(read("<article><p>" + "🌱" * 4001 + "</p></article>", select="p")) == {"address"}
    assert read("<article><p>Café <b>🌱</b></p></article>", select="p")["selection"] == "Café 🌱"
    browser.close()
print("Offline article extraction, omissions, size and ambiguity checks passed")
