"""Exercise the Swift Grok adapter against a fictional local HTTP server."""
import runpy
import subprocess
import threading

fixture = runpy.run_path("scripts/grok-test-server.py")
with fixture["listener"]() as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        subprocess.run(
            [".build/check", "--grok-fixture", f"http://127.0.0.1:{server.server_port}"],
            check=True, timeout=45,
        )
    finally:
        server.shutdown()
