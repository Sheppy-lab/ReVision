#!/usr/bin/env python3
"""Stands in for yt-dlp in tests: same flags and output, no network. The video ID picks what happens."""

import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

if "--version" in sys.argv:
    print("2026.12.12")
    sys.exit(0)

folder = Path(sys.argv[sys.argv.index("--paths") + 1])
video_id = sys.argv[-1][-11:]


def progress(filename, done, total, status="downloading"):
    values = {"status": status, "filename": filename, "downloaded_bytes": done, "total_bytes": total, "speed": 5e6}
    print("REVISION-PROGRESS " + json.dumps(values), flush=True)


if video_id == "unavailable":
    print("ERROR: [youtube] unavailable: Video unavailable. This video is private", flush=True)
    sys.exit(1)
if video_id == "livestream_":
    print("[download] A live stream does not pass filter (live_status!=?is_live), skipping ..", flush=True)
    sys.exit(0)

(folder / "source.info.json").write_text(
    json.dumps(
        {
            "title": os.environ.get("FAKE_TITLE", "A test video"),
            "channel": os.environ.get("FAKE_CHANNEL", "Test Channel"),
            "duration": float(os.environ.get("FAKE_DURATION", 2)),
            "upload_date": "20260214",
            "chapters": [{"start_time": 0, "end_time": 1, "title": "One"}, {"start_time": 1, "end_time": 2, "title": "Two"}],
        }
    )
)

for step in range(4 if video_id != "neverending" else 100_000):
    progress("picture", min(step, 3) * 100, 400)
    time.sleep(0.05)
progress("picture", 400, 400, "finished")
progress("sound", 50, 50, "finished")

prepared = os.environ.get("FAKE_MEDIA")
if prepared:
    path = folder / "source.mp4"
    shutil.copy(prepared, path)
else:
    needs_conversion = video_id == "needsconvrt"
    path = folder / ("source.webm" if needs_conversion else "source.mp4")
    codecs = ["-c:v", "libvpx-vp9", "-deadline", "realtime", "-c:a", "libopus"] if needs_conversion else ["-c:v", "libx264", "-c:a", "aac"]
    picture = ["-f", "lavfi", "-i", "testsrc2=size=320x180:rate=30:duration=2"]
    sound = ["-f", "lavfi", "-i", "sine=duration=2"]
    subprocess.run(["ffmpeg", "-v", "error", "-y", *picture, *sound, *codecs, "-pix_fmt", "yuv420p", str(path)], check=True)
if os.environ.get("FAKE_THUMBNAIL"):
    shutil.copy(os.environ["FAKE_THUMBNAIL"], folder / "source.jpg")
else:
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(path), "-frames:v", "1", str(folder / "source.jpg")], check=True)
print(f"REVISION-FILE {path}", flush=True)
