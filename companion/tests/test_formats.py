"""Gives the real yt-dlp made-up lists of what YouTube has, and checks which picture it goes for."""

import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).parent
sys.path.insert(0, str(HERE.parent))
import revision_companion as companion  # noqa: E402

YTDLP = companion.find_tool("yt-dlp")

# YouTube's own numbers for its formats, with what they are.
H264, VP9, AV1 = "avc1.640028", "vp9", "av01.0.12M.08"
SOUND = {"format_id": "140", "url": "http://127.0.0.1:9/", "ext": "m4a", "vcodec": "none", "acodec": "mp4a.40.2", "abr": 128}


def picture(number, width, height, codec, note=""):
    return {
        "format_id": number, "url": "http://127.0.0.1:9/", "ext": "mp4", "vcodec": codec, "acodec": "none",
        "width": width, "height": height, "fps": 30, "format_note": note,
    }  # fmt: skip


ORDINARY = [
    picture("136", 1280, 720, H264), picture("137", 1920, 1080, H264), picture("248", 1920, 1080, VP9),
    picture("271", 2560, 1440, VP9), picture("313", 3840, 2160, VP9), picture("401", 3840, 2160, AV1),
]  # fmt: skip
WIDESCREEN = [
    picture("136", 1280, 536, H264), picture("137", 1920, 804, H264), picture("271", 2560, 1072, VP9), picture("313", 3840, 1608, VP9),
]  # fmt: skip
CINEMA_4K = [picture("137", 2048, 1080, H264), picture("271", 2730, 1440, VP9), picture("313", 4096, 2160, VP9)]
UPRIGHT = [picture("136", 720, 1280, H264), picture("137", 1080, 1920, H264), picture("313", 2160, 3840, VP9)]
ALL_AROUND = [
    picture("137", 2160, 1080, H264, "1080s, equi"), picture("313", 4320, 2160, VP9, "2160s, equi"),
    picture("401", 4320, 2160, AV1, "2160s, equi"), picture("571", 8192, 4320, AV1, "4320s, equi"),
]  # fmt: skip
CUBE = [picture("266", 3840, 2160, H264, "2160s, mesh")]


@unittest.skipUnless(YTDLP, "yt-dlp isn't installed")
class FormatTests(unittest.TestCase):
    def choice(self, formats, quality, plays_av1=False):
        folder = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, folder, ignore_errors=True)
        details = {"id": "ordinaryvid", "title": "x", "extractor": "youtube", "webpage_url": "https://example.com", "_type": "video"}
        (folder / "details.json").write_text(json.dumps({**details, "formats": [*formats, SOUND]}))
        job = companion.Job(id="1", folder=folder, video_id="ordinaryvid", max_height=quality, plays_av1=plays_av1)
        command = companion.Downloader(ytdlp=YTDLP).ytdlp_command(job)[:-2]  # everything but the address
        command += ["--load-info-json", str(folder / "details.json"), "--simulate", "--print", "format_id"]
        result = subprocess.run(command, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout.strip().splitlines()[-1].split("+")[0]

    def test_choices(self):
        for wanted, name, formats, quality, plays_av1 in (
            ("137", "1080p comes in H.264", ORDINARY, 1080, False),
            ("136", "720p", ORDINARY, 720, False),
            ("271", "1440p", ORDINARY, 1440, False),
            ("401", "4K comes in AV1, which newer headsets play as it is", ORDINARY, 2160, True),
            ("401", "older ones need the Mac to convert it, whichever it is", ORDINARY, 2160, False),
            ("137", "a widescreen film's 1080p has fewer lines", WIDESCREEN, 1080, False),
            ("313", "a widescreen film in 4K", WIDESCREEN, 2160, False),
            ("137", "a little wider than 16:9", CINEMA_4K, 1080, False),
            ("313", "a little wider than 16:9 in 4K", CINEMA_4K, 2160, False),
            ("137", "an upright video", UPRIGHT, 1080, False),
            ("313", "360 is worth 4K whatever was asked for", ALL_AROUND, 1080, False),
            ("401", "360 on a headset with AV1", ALL_AROUND, 1080, True),
            ("571", "360 in 8K", ALL_AROUND, 4320, True),
            ("266", "360 around a cube", CUBE, 1080, False),
        ):
            with self.subTest(name):
                self.assertEqual(self.choice(formats, quality, plays_av1), wanted)


if __name__ == "__main__":
    unittest.main()
