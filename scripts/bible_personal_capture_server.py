"""Screenshot server for integration_test/bible_personal_screens_test.dart.

The test requests GET /shot/<name> while it holds a frame; the server
captures the real device screen (nothing retouched) and answers only after
the PNG is written, so every frame is taken at exactly the intended state.
GET /log/<text> records harness events (blocked states, end of pass).

    python3 scripts/bible_personal_capture_server.py ios <udid> <out-dir>
    python3 scripts/bible_personal_capture_server.py android <serial> <out-dir>

Only shot names and harness events reach the server, never personal text.
"""
import os
import subprocess
import sys
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

PLATFORM, DEVICE, OUT = sys.argv[1], sys.argv[2], Path(sys.argv[3]).resolve()
PORT = int(os.environ.get("BP_PORT", "8765"))
ADB = os.environ.get("ADB", "adb")
OUT.mkdir(parents=True, exist_ok=True)


def capture(name: str) -> None:
    target = OUT / f"{name}.png"
    if PLATFORM == "ios":
        subprocess.run(["xcrun", "simctl", "io", DEVICE, "screenshot", str(target)],
                       check=True, capture_output=True)
    else:
        data = subprocess.run([ADB, "-s", DEVICE, "exec-out", "screencap", "-p"],
                              check=True, capture_output=True).stdout
        target.write_bytes(data)


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):  # noqa: N802
        path = urllib.parse.unquote(self.path)
        status = 200
        if path.startswith("/shot/"):
            name = path[len("/shot/"):]
            if not name.replace("-", "").isalnum():
                status = 400
            else:
                try:
                    capture(name)
                    print(f"[capture] {name}", flush=True)
                except subprocess.CalledProcessError as error:
                    status = 500
                    print(f"[capture] FAILED {name}: {error}", flush=True)
        elif path.startswith("/log/"):
            print(f"[capture] {path[len('/log/'):]}", flush=True)
        else:
            status = 404
        self.send_response(status)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def log_message(self, *args):
        pass


ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
