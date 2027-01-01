"""One reviewed HTML document per networkless Chromium container."""
import base64
from datetime import datetime, timezone
import json
import signal
import sys
import runpy
from pathlib import Path

from playwright.sync_api import sync_playwright


def render():
    signal.alarm(45)
    page_url = "https://snapshot.invalid/"
    document = Path("/document.html").read_bytes()
    if not 0 < len(document) <= 2_000_000:
        raise ValueError("Invalid snapshot size")
    with sync_playwright() as engine:
        browser = engine.chromium.launch(executable_path="/usr/bin/chromium")
        context = browser.new_context(
            java_script_enabled=False, accept_downloads=False, service_workers="block",
            viewport={"width": 1280, "height": 900},
        )
        page = context.new_page()
        page.set_default_timeout(10000)
        served = False

        def intercept(route):
            nonlocal served
            if not served and route.request.url == page_url and route.request.is_navigation_request():
                served = True
                route.fulfill(
                    content_type="text/html; charset=utf-8", body=document,
                    headers={"Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'"},
                )
            else:
                route.abort()

        context.route("**/*", intercept)
        page.goto(page_url)
        if not served or page.url != page_url:
            raise ValueError("Unexpected navigation")
        chosen = None
        if sys.argv[1:] == ["inspect"]:
            chosen = runpy.run_path("/opt/inspection.py")["inspect_page"](page)
            signal.alarm(45)
        title = page.title().strip()[:300]
        main = page.locator("main").first
        content = (main if main.count() else page.locator("body")).inner_text().strip()
        if not content or page.url != page_url:
            raise ValueError("No readable document")
        result = {"title": title, "text": content[:8000], "truncated": len(content) > 8000}
        image = None if chosen else page.screenshot(type="png", animations="disabled", full_page=False)
        if page.url != page_url:
            raise ValueError("Unexpected navigation")
        if chosen:
            result["viewport"] = chosen
        elif len(image) <= 131072:
            result["viewport"] = {
                "png": base64.b64encode(image).decode("ascii"),
                "captured": datetime.now(timezone.utc).isoformat(timespec="microseconds"),
            }
        browser.close()
    return result


if __name__ == "__main__":
    print(json.dumps(render(), ensure_ascii=False))
