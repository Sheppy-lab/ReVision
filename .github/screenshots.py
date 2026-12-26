"""Takes a picture of the running simulator whenever the UI tests ask for one.

    python3 .github/screenshots.py [folder]

Whatever text comes with the request is kept next to the picture.
"""

import subprocess
import sys
import urllib.parse
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

folder = Path(sys.argv[1] if len(sys.argv) > 1 else "screenshots")
folder.mkdir(exist_ok=True)


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        name = Path(urllib.parse.unquote(self.path)).name
        text = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if text:
            (folder / f"{name}.txt").write_bytes(text)
        subprocess.run(["xcrun", "simctl", "io", "booted", "screenshot", str(folder / f"{name}.png")])
        self.send_response(204)
        self.end_headers()


HTTPServer(("127.0.0.1", 8734), Handler).serve_forever()
