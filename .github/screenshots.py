"""Takes a picture of the running simulator whenever the UI tests ask for one, and tells them what's on it.

    python3 .github/screenshots.py [folder]

Whatever text comes with the request is kept next to the picture. The answer is a tiny copy of the picture:
36 rows of 64 pixels from the top left, each a byte of red, green and blue.
"""

import subprocess
import sys
import tempfile
import urllib.parse
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

folder = Path(sys.argv[1] if len(sys.argv) > 1 else "screenshots")
folder.mkdir(exist_ok=True)


def tiny_copy(picture):
    with tempfile.TemporaryDirectory() as scratch:
        small = Path(scratch, "small.bmp")
        subprocess.run(["sips", "-z", "36", "64", "-s", "format", "bmp", str(picture), "--out", str(small)], stdout=subprocess.DEVNULL)
        return pixels(small.read_bytes())


def pixels(bmp):
    def number(place, size):
        return int.from_bytes(bmp[place : place + size], "little", signed=True)

    start, width, height, step = number(10, 4), number(18, 4), number(22, 4), number(28, 2) // 8
    row_length = (width * step + 3) // 4 * 4
    rows = [start + row * row_length for row in range(abs(height))]
    if height > 0:
        rows.reverse()  # most BMPs start at the bottom
    # Each pixel starts with blue, green and red.
    return b"".join(bmp[place : place + 3][::-1] for row in rows for place in range(row, row + width * step, step))


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        name = Path(urllib.parse.unquote(self.path)).name
        text = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if text:
            (folder / f"{name}.txt").write_bytes(text)
        picture = folder / f"{name}.png"
        for _ in range(3):  # a busy simulator doesn't always manage
            if subprocess.run(["xcrun", "simctl", "io", "booted", "screenshot", str(picture)]).returncode == 0:
                break
        answer = tiny_copy(picture)
        self.send_response(200)
        self.send_header("Content-Length", str(len(answer)))
        self.end_headers()
        self.wfile.write(answer)


if __name__ == "__main__":
    HTTPServer(("127.0.0.1", 8734), Handler).serve_forever()
