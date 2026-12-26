"""Draws a few short videos to try the app with, so nothing has to come from YouTube.

    python3 demo_videos.py <folder>

Writes the videos and a catalog.json, which fake_ytdlp.py serves from when FAKE_CATALOG points at it.
"""

import json
import math
import subprocess
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

WIDTH, HEIGHT = 960, 540
# Long enough to look around in, and light enough for a simulator on a borrowed Mac. The pictures stand still anyway.
SECONDS, FRAMES_PER_SECOND = 300, 5


def mix(a, b, amount):
    amount = max(0.0, min(1.0, amount))
    return [x + (y - x) * amount for x, y in zip(a, b)]


def hills(x, seed, turns=1):
    """The height of a skyline at x (0 to 1), from 0 to 1. It joins up with itself at the edges."""
    waves = ((2, 0.5), (3, 0.3), (7, 0.13), (17, 0.05), (41, 0.02))
    return 0.5 + 0.5 * sum(size * math.sin(2 * math.pi * turns * count * x + seed * count) for count, size in waves)


def stars(x, y, across, down):
    """A sparse, repeatable sprinkle of light."""
    column, row = int(x * across), int(y * down)
    chance = math.sin(column * 127.1 + row * 311.7) * 43758.5453 % 1
    return 200 * (chance - 0.985) / 0.015 if chance > 0.985 else 0


def sunset(x, y):
    horizon, sun = 0.62, (0.5, 0.56)
    away = math.hypot((x - sun[0]) * 16 / 9, y - sun[1])
    if y < horizon:
        color = mix([38, 28, 92], [255, 138, 84], (y / horizon) ** 1.7)
        color = mix(color, [255, 214, 140], math.exp(-away * 7) * 0.9)
        return [255, 244, 214] if away < 0.055 else color
    depth = (y - horizon) / (1 - horizon)
    color = mix([196, 98, 92], [22, 22, 62], depth**0.6)
    path = math.exp(-abs(x - sun[0]) * (16 - 9 * depth))
    ripple = 0.5 + 0.5 * math.sin(420 * depth**0.55 + 9 * math.sin(x * 40 + depth * 30))
    return mix(color, [255, 206, 142], path * ripple)


def aurora(x, y):
    color = mix([6, 10, 34], [18, 46, 70], y)
    color = [channel + stars(x, y, 480, 270) for channel in color]
    for seed, tint in ((0.4, [70, 255, 170]), (2.1, [150, 110, 255]), (3.3, [60, 220, 230])):
        lower = 0.52 + 0.14 * math.sin(5 * x + seed * 3) + 0.05 * math.sin(17 * x + seed)
        rays = 0.6 + 0.4 * math.sin(90 * x + 6 * math.sin(11 * x + seed))
        light = math.exp((y - lower) * 6) * rays if y < lower else math.exp((lower - y) * 38) * rays
        color = [channel + tone * light * 0.6 for channel, tone in zip(color, tint)]
    if y > 0.8 - 0.16 * hills(x, 1.3):
        color = mix([7, 12, 26], [14, 22, 40], (y - 0.7) * 3)
    return color


def reef(x, y, eye=0):
    """One eye's half of the view ahead. Nearer things are shifted further between the eyes."""
    color = mix([64, 190, 226], [4, 34, 84], y**0.8)
    beams = max(0.0, math.sin(24 * (x - 0.5) / (0.5 + y) + 1)) * (1 - y) ** 1.5
    color = mix(color, [190, 244, 255], beams * 0.45)
    for near, seed, tint in ((0.3, 0.7, [20, 74, 118]), (0.6, 2.4, [24, 52, 88]), (1, 4.2, [226, 92, 104])):
        shifted = x + eye * 0.02 * near
        top = 0.94 - 0.22 * hills(shifted, seed, 2) * (1.2 - 0.3 * near)
        if y > top + 0.1 * near:
            color = mix(tint, [6, 22, 48], (y - top) * 3)
    for near, left, height in ((0.5, 0.3, 0.34), (0.7, 0.44, 0.42), (0.9, 0.64, 0.37), (0.6, 0.72, 0.5)):
        across, up = x + eye * 0.02 * near - left, y - height
        body = (across / (0.05 * near)) ** 2 + (up / (0.028 * near)) ** 2 < 1
        tail = 0 < across - 0.04 * near < 0.03 * near and abs(up) < (across - 0.035 * near) * 0.9
        if body or tail:
            color = [255, 176, 58] if math.sin(across * 160 / near) > -0.4 else [252, 246, 236]
    return color


def desert(x, y):
    """A whole panorama: x goes once around, y from straight up to straight down."""
    if y < 0.5:
        color = mix([24, 60, 150], [250, 190, 140], (y * 2) ** 3)
        away = math.hypot((x - 0.5) * 2, y - 0.4)
        color = [255, 250, 230] if away < 0.02 else mix(color, [255, 236, 190], math.exp(-away * 16))
    else:
        color = mix([222, 142, 84], [120, 66, 44], (y - 0.5) * 2.4)
        color = mix(color, [250, 184, 118], 0.25 * max(0.0, math.sin(300 / (y - 0.46) ** 0.5 + 14 * math.sin(2 * math.pi * x * 3))))
    for seed, reach, tint in ((0.9, 0.16, [176, 92, 74]), (2.7, 0.1, [122, 58, 52])):
        if 0.515 > y > 0.5 - reach * max(0.0, hills(x, seed, 2) - 0.35):
            color = mix(tint, [234, 150, 110], 0.4 * (0.5 + 0.5 * math.sin(y * 420)))
    return color


def picture(draw, width, height):
    pixels = bytearray()
    for row in range(height):
        for column in range(width):
            pixels += bytes(min(255, max(0, int(channel))) for channel in draw((column + 0.5) / width, (row + 0.5) / height))
    return bytes(pixels)


def left_eye(x, y):
    return reef(x, y, 0)


def right_eye(x, y):
    return reef(x, y, 1)


SCENES = {
    "sunsetdemo1": ("Sunset from the pier", "Slow Seas", [sunset], WIDTH, HEIGHT, "1920x1080", None),
    "auroraedemo": ("Seven hours of aurora in five minutes", "North by Night", [aurora], WIDTH, HEIGHT, "3840x2160", None),
    "reefdemo180": ("Swimming through a reef", "Two Eyes Travel", [left_eye, right_eye], 640, 640, "3840x1920", "equi"),
    "desertde360": ("Alone in the desert", "Look Around", [desert], 1440, 720, "3840x1920", "equi"),
}


def make(folder, video_id):
    title, channel, views, width, height, size, projection = SCENES[video_id]
    path = folder / f"{video_id}.mp4"
    frames = b"".join(picture(view, width, height) for view in views)
    # Two views come out one above the other, and 180° videos want them side by side.
    arrange = f"crop=iw:{height}:0:0[l];[m]crop=iw:{height}:0:{height}[r];[l][r]hstack," if len(views) > 1 else ""
    filters = f"[0]{'split[k][m];[k]' if arrange else ''}{arrange}scale={size.replace('x', ':')}:flags=lanczos"
    source = ["-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{width}x{height * len(views)}", "-framerate", "1", "-i", "-"]
    sound = ["-f", "lavfi", "-i", "anoisesrc=color=brown:amplitude=0.05"]
    encoding = ["-c:v", "libx264", "-preset", "ultrafast", "-crf", "26", "-pix_fmt", "yuv420p", "-r", str(FRAMES_PER_SECOND), "-g", "50", "-c:a", "aac"]
    filters += f",tpad=stop_mode=clone:stop_duration={SECONDS - 1}"
    command = ["ffmpeg", "-v", "error", "-y", *source, *sound, "-filter_complex", filters, "-t", str(SECONDS)]
    subprocess.run([*command, *encoding, str(path)], input=frames, check=True)
    return video_id, {"title": title, "channel": channel, "media": str(path), "duration": SECONDS, "format_note": projection}


if __name__ == "__main__":
    folder = Path(sys.argv[1]).resolve()
    folder.mkdir(parents=True, exist_ok=True)
    with ProcessPoolExecutor() as pool:
        catalog = dict(pool.map(make, [folder] * len(SCENES), SCENES))
    (folder / "catalog.json").write_text(json.dumps(catalog, indent=2))
