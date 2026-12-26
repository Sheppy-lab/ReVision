#!/usr/bin/env python3
"""Runs the real companion with the stand-in yt-dlp, for the app's own tests.

    python3 serve_for_tests.py [port] [name]

The pairing code is always 123456. Prints "listening on <port>" once it's ready. On a Mac it announces
itself as "Test Mac", the way the real one does. Without a name nobody else can reach it. With the one that
this Mac has on the network, such as my-mac.local, a headset could, and the simulator goes the same way.
"""

import signal
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent.parent))
import revision_companion as companion  # noqa: E402

folder = Path(tempfile.mkdtemp())
downloader = companion.Downloader(
    ytdlp=str(Path(__file__).parent / "fake_ytdlp.py"),
    ffmpeg=companion.find_tool("ffmpeg") or "ffmpeg",
    ffprobe=companion.find_tool("ffprobe") or "ffprobe",
    sponsorblock="http://127.0.0.1:9",  # nothing listens here, so lookups fail fast
)
pairing = companion.Pairing(folder / "devices.json", code="123456", delay=0)
port = int(sys.argv[1]) if len(sys.argv) > 1 else 0
name = sys.argv[2] if len(sys.argv) > 2 else "127.0.0.1"
server = companion.CompanionServer(("127.0.0.1" if name == "127.0.0.1" else "0.0.0.0", port), "Test Mac", pairing)
server.jobs = companion.JobQueue(folder / "jobs", downloader)
port = server.server_address[1]
announcement = companion.advertise("Test Mac", name, port)
print(f"listening on {port}", flush=True)
signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
try:
    server.serve_forever()
finally:
    if announcement:
        announcement.communicate()
