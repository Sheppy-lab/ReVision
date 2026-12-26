"""Makes 180° and 360° videos the ways YouTube packs them, and checks that each one is recognised and straightened out."""

import random
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).parent
sys.path.insert(0, str(HERE.parent))
import revision_companion as companion  # noqa: E402

WIDTH, HEIGHT = 768, 384


def world(eye: int, seed: int = 4) -> bytes:
    """The view all around someone outdoors, in RGB: sky, ground, and things at different distances."""
    pixels = bytearray()
    for y in range(HEIGHT):
        shade = y / HEIGHT
        color = (int(90 + 120 * shade), int(140 + 90 * shade), 235) if shade < 0.5 else (int(130 - 60 * shade), int(120 - 50 * shade), 60)
        pixels += bytes(color) * WIDTH
    scatter = random.Random(seed)
    for _ in range(90):
        width, height = scatter.randint(12, 80), scatter.randint(12, 70)
        left, top = scatter.randrange(WIDTH), scatter.randrange(HEIGHT - height)
        color = bytes(scatter.randrange(256) for _ in range(3))
        left += eye * scatter.randint(1, 5)  # nearer things shift more between the eyes
        for y in range(top, top + height):
            for x in range(left, left + width):
                start = (y * WIDTH + x % WIDTH) * 3
                pixels[start : start + 3] = color
    return bytes(pixels)


class ImmersiveTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder = Path(tempfile.mkdtemp())
        cls.addClassCleanup(shutil.rmtree, cls.folder, ignore_errors=True)
        cls.eyes = []
        for eye in (0, 1):
            path = cls.folder / f"eye{eye}.png"
            size = f"{WIDTH}x{HEIGHT}"
            command = ["ffmpeg", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", size, "-i", "-", str(path)]
            subprocess.run(command, input=world(eye), check=True)
            cls.eyes.append(path)

    def make(self, name: str, filters: str) -> Path:
        """A two-second video from both eyes' views, [0] and [1]."""
        path = self.folder / f"{name}.mp4"
        inputs = [part for eye in self.eyes for part in ("-loop", "1", "-t", "2", "-i", str(eye))]
        encoding = ["-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "18", str(path)]
        subprocess.run(["ffmpeg", "-v", "error", "-y", *inputs, "-filter_complex", filters, *encoding], check=True)
        return path

    def examine(self, source: Path, projection: str) -> tuple:
        job = companion.Job(id="x", folder=self.folder, video_id="x" * 11, projection=projection)
        return companion.Downloader()._immersive_layout(job, source)

    def pixels(self, source: Path, filters: str) -> bytes:
        command = ["ffmpeg", "-v", "error", "-i", str(source), "-frames:v", "1", "-vf", filters]
        return subprocess.run([*command, "-f", "rawvideo", "-pix_fmt", "gray", "-"], capture_output=True, check=True).stdout

    def assert_same_view(self, source: Path, straightened: str, expected: Path, shape: str):
        ours, theirs = self.pixels(source, f"{straightened},scale={shape}"), self.pixels(expected, f"scale={shape}")
        difference = sum(abs(a - b) for a, b in zip(ours, theirs)) / len(theirs)
        self.assertLess(difference, 6)

    def test_ordinary_360(self):
        source = self.make("mono", "[0]scale=1536:768,null")
        self.assertEqual(self.examine(source, "equi"), ({"eyes": "mono", "shape": "sphere360"}, None))

    def test_ordinary_360_in_3d(self):
        source = self.make("stereo", "[0][1]vstack")
        self.assertEqual(self.examine(source, "equi"), ({"eyes": "topBottom", "shape": "sphere360"}, None))

    def test_180_in_3d(self):
        half = f"crop={WIDTH // 2}:{HEIGHT}:{WIDTH // 4}:0"
        source = self.make("vr180", f"[0]{half}[a];[1]{half}[b];[a][b]hstack")
        for projection in ("equi", "mesh"):
            self.assertEqual(self.examine(source, projection), ({"eyes": "sideBySide", "shape": "dome180"}, None))

    def test_360_around_a_cube(self):
        source = self.make("cube", "[0]v360=e:eac:w=1152:h=768")
        layout, straighten = self.examine(source, "mesh")
        self.assertEqual(layout, {"eyes": "mono", "shape": "sphere360"})
        self.assertIn("w=1536:h=768", straighten)
        self.assert_same_view(source, straighten, self.eyes[0], "192:96")

    def test_360_around_a_cube_in_3d(self):
        # Each eye's sheet of faces is turned a quarter anticlockwise, and the left eye's is on the left.
        sheet = "v360=e:eac:w=1152:h=768,transpose=cclock"
        source = self.make("cube3d", f"[0]{sheet}[a];[1]{sheet}[b];[a][b]hstack")
        layout, straighten = self.examine(source, "mesh")
        self.assertEqual(layout, {"eyes": "topBottom", "shape": "sphere360"})
        self.assertIn("w=1536:h=768", straighten)  # for each eye
        self.assert_same_view(source, straighten, self.make("both", "[0][1]vstack"), "192:192")

    def test_videos_youtube_calls_flat_are_left_alone(self):
        self.assertEqual(self.examine(self.folder / "missing.mp4", None), (None, None))


if __name__ == "__main__":
    unittest.main()
