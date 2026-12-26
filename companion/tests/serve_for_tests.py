#!/usr/bin/env python3
"""Runs the real companion with the stand-in yt-dlp, for the app's own tests.

    python3 serve_for_tests.py [port]

The pairing code is always 123456. Prints "listening on <port>" once it's ready.
"""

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
jobs = companion.JobQueue(folder / "jobs", downloader)
pairing = companion.Pairing(folder / "devices.json", code="123456", delay=0)
port = int(sys.argv[1]) if len(sys.argv) > 1 else 0
server = companion.CompanionServer(("127.0.0.1", port), "Test Mac", jobs, pairing)
print(f"listening on {server.server_address[1]}", flush=True)
server.serve_forever()
