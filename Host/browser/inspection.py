"""One paused Chromium page. A private socket inside this container only."""
import base64
from datetime import datetime, timezone
import json
import signal
import socket
import sys
import time

PATH = "/tmp/blot-inspection.sock"


def frame(page):
    image = page.screenshot(type="png", animations="disabled", full_page=False)
    if len(image) > 131072:
        raise ValueError(f"Image too large to inspect ({len(image)} bytes)")
    return {
        "png": base64.b64encode(image).decode("ascii"),
        "captured": datetime.now(timezone.utc).isoformat(timespec="microseconds"),
    }


def inspect_page(page):
    signal.alarm(300)
    # Use a narrow reading column for legibility and bounded image sizes.
    page.evaluate("""() => {
        const style = document.createElement('style');
        style.textContent = `
        body { margin: 0 auto !important; max-width: 19em !important;
               font: 28px/1.85 sans-serif !important; overflow-wrap: anywhere; }
        `;
        document.head.appendChild(style);
    }""")
    # External styles are blocked. Skip navigation where the document identifies its main content.
    page.evaluate("""() => {
        const prose = Array.from(document.querySelectorAll('article p, main p'))
            .find(p => p.innerText.trim().length >= 100 && p.getBoundingClientRect().height > 0);
        const start = prose || document.querySelector('main h1, article h1') ||
                      document.querySelector('main, article, h1');
        if (start) start.scrollIntoView({behavior: 'instant'});
    }""")
    deadline = time.monotonic() + 240
    expires = int(time.time()) + 240
    revision = 0
    with socket.socket(socket.AF_UNIX) as listener:
        listener.bind(PATH)
        listener.listen(1)
        while True:
            position = page.evaluate("() => [Math.round(scrollY), Math.max(0, document.scrollingElement.scrollHeight - innerHeight)]")
            top, maximum = position
            # A short reading aid, separate from the extracted evidence. Never execute page code.
            excerpt = page.evaluate("""() => {
                const blocks = document.querySelectorAll('h1,h2,h3,p,li,blockquote');
                const lines = [];
                for (const block of blocks) {
                    const rect = block.getBoundingClientRect();
                    if (rect.bottom <= 0 || rect.top >= innerHeight || rect.width <= 0 ||
                        rect.right <= 0 || rect.left >= innerWidth || block.querySelector('li,p')) continue;
                    const text = block.innerText.trim();
                    if (text) lines.push(Array.from(text).slice(0, 480).join(''));
                    if (lines.join(' ').length >= 480 || lines.length >= 6) break;
                }
                return Array.from(lines.join(' ')).slice(0, 480).join('');
            }""")
            viewport = frame(page)
            viewport["offset"] = top
            receipt = {"excerpt": excerpt, "revision": revision, "down": top < maximum, "expires": expires, "viewport": viewport}
            while True:
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise TimeoutError("Inspection ended")
                listener.settimeout(remaining)
                client, _ = listener.accept()
                with client:
                    client.settimeout(2)
                    try:
                        command = client.makefile("rb").readline(32).decode("ascii").strip()
                        if command == "status":
                            client.sendall(json.dumps(receipt).encode())
                        elif command == f"{revision}:finish":
                            client.sendall(b'{"resuming":true}')
                            return viewport
                        elif revision < 60 and (
                                (command == f"{revision}:down" and top < maximum)
                                or (command == f"{revision}:up" and top > 0)):
                            # Only two fixed offsets can reach Chromium. Never evaluate a client string.
                            page.evaluate("(step) => window.scrollBy({top:step,behavior:'instant'})",
                                          720 if command.endswith(":down") else -720)
                            revision += 1
                            try:
                                client.sendall(b'{"moved":true}')
                            except OSError:
                                pass
                            break
                        else:
                            client.sendall(b'{"rejected":true}')
                    except (OSError, UnicodeError):
                        continue


def send(command):
    with socket.socket(socket.AF_UNIX) as client:
        client.settimeout(12)
        try:
            client.connect(PATH)
        except (FileNotFoundError, ConnectionRefusedError):
            return "{}"
        client.sendall((command + "\n").encode("ascii"))
        return client.makefile("rb").read(200000).decode("ascii")


if __name__ == "__main__":
    print(send(sys.argv[1]))
