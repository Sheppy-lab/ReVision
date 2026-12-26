#!/usr/bin/env python3
"""Stands in for yt-dlp in tests: same flags and output, no network. The video ID picks what happens.

If FAKE_CATALOG names the catalog.json that demo_videos.py writes, the videos in it can be "downloaded" too.
"""

import json
import os
import subprocess
import sys
import time
from pathlib import Path

if "--version" in sys.argv:
    print("2026.12.12")
    sys.exit(0)

folder = Path(sys.argv[sys.argv.index("--paths") + 1])
video_id = sys.argv[-1][-11:]
catalog_file = Path(os.environ.get("FAKE_CATALOG", ""))
catalog = json.loads(catalog_file.read_text()) if catalog_file.is_file() else {}
known = catalog.get(video_id, {})


def progress(filename, done, total, status="downloading"):
    values = {"status": status, "filename": filename, "downloaded_bytes": done, "total_bytes": total, "speed": 5e6}
    print("REVISION-PROGRESS " + json.dumps(values), flush=True)


if video_id == "unavailable":
    print("ERROR: [youtube] unavailable: Video unavailable. This video is private", flush=True)
    sys.exit(1)
if video_id == "livestream_":
    print("[download] A live stream does not pass filter (live_status!=?is_live), skipping ..", flush=True)
    sys.exit(0)

duration = known.get("duration", 2)
(folder / "source.info.json").write_text(
    json.dumps(
        {
            "title": known.get("title", "A test video"),
            "channel": known.get("channel", "Test Channel"),
            "format_note": known.get("format_note"),
            "duration": duration,
            "upload_date": "20260214",
            "chapters": [
                {"start_time": 0, "end_time": duration / 2, "title": "One"},
                {"start_time": duration / 2, "end_time": duration, "title": "Two"},
            ],
        }
    )
)

if "--embed-subs" in sys.argv:
    progress("source.en.vtt", 1, 1, "finished")  # captions come first
for step in range(4 if video_id != "neverending" else 100_000):
    progress("picture", min(step, 3) * 100, 400)
    time.sleep(0.05)
progress("picture", 400, 400, "finished")
progress("sound", 50, 50, "finished")

language = "jpn" if video_id == "foreignfilm" else "eng"
spoken = ["-metadata:s:a:0", f"language={language}"] if "--embed-metadata" in sys.argv else []
if known:
    path = folder / "source.mp4"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", known["media"], "-map", "0", "-c", "copy", *spoken, str(path)], check=True)
else:
    needs_conversion = video_id == "needsconvrt"
    path = folder / ("source.webm" if needs_conversion else "source.mp4")
    codecs = ["-c:v", "libvpx-vp9", "-deadline", "realtime", "-c:a", "libopus"] if needs_conversion else ["-c:v", "libx264", "-c:a", "aac"]
    picture = ["-f", "lavfi", "-i", "testsrc2=size=320x180:rate=30:duration=2"]
    sound = ["-f", "lavfi", "-i", "sine=duration=2"]
    subprocess.run(["ffmpeg", "-v", "error", "-y", *picture, *sound, *codecs, *spoken, "-pix_fmt", "yuv420p", str(path)], check=True)
subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(path), "-frames:v", "1", str(folder / "source.jpg")], check=True)
if "--embed-subs" in sys.argv and path.suffix == ".mp4":
    captions, plain = folder / "source.en.srt", path.rename(folder / "source.plain.mp4")
    # A line every four seconds, about as often as people speak. It's always the same one, so that tests don't have to be quick.
    clock = "{:02}:{:02}:{:02},{}".format
    times = [(clock(0, *divmod(start, 60), "000"), clock(0, *divmod(min(start + 4, duration) - 1, 60), "900")) for start in range(0, duration, 4)]
    captions.write_text("\n".join(f"{number}\n{start} --> {end}\nHello from the captions\n" for number, (start, end) in enumerate(times, 1)))
    combine = ["-i", str(plain), "-i", str(captions), "-map", "0", "-map", "1", "-c", "copy", "-c:s", "mov_text"]
    subprocess.run(["ffmpeg", "-v", "error", "-y", *combine, "-metadata:s:s:0", "language=eng", str(path)], check=True)
print(f"REVISION-FILE {path}", flush=True)
