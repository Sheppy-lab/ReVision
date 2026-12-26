"""Run with: python3 -m unittest discover companion/tests   (needs ffmpeg)"""

import hashlib
import http.client
import json
import os
import re
import secrets
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from unittest import mock

HERE = Path(__file__).parent
sys.path.insert(0, str(HERE.parent))
import revision_companion as companion  # noqa: E402

companion.log = lambda message: None


class CompanionTestCase(unittest.TestCase):
    """Starts a real server, backed by the stand-in yt-dlp, on a free port."""

    def setUp(self):
        self.folder = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.folder, ignore_errors=True)
        self.start()
        self.token = None

    def start(self):
        downloader = companion.Downloader(ytdlp=str(HERE / "fake_ytdlp.py"), sponsorblock="http://127.0.0.1:9")
        self.jobs = companion.JobQueue(self.folder / "jobs", downloader)
        self.pairing = companion.Pairing(self.folder / "devices.json", code="123456", delay=0)
        self.server = companion.CompanionServer(("127.0.0.1", 0), "Test Mac", self.pairing)
        self.server.jobs = self.jobs
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.stop, self.server, self.jobs)

    @staticmethod
    def stop(server, jobs):
        jobs.stop_all()
        server.shutdown()
        server.server_close()

    def request(self, method, path, body=None, headers=None):
        connection = http.client.HTTPConnection("127.0.0.1", self.server.server_address[1], timeout=20)
        headers = dict(headers or {})
        if self.token:
            headers.setdefault("X-ReVision-Token", self.token)
        if body is not None:
            headers.setdefault("Content-Type", "application/json")
        connection.request(method, path, json.dumps(body) if body is not None else None, headers)
        reply = connection.getresponse()
        data = reply.read()
        connection.close()
        return reply, data

    def json(self, *arguments, **options):
        reply, data = self.request(*arguments, **options)
        return reply.status, json.loads(data)

    def pair(self):
        self.token = self.json("POST", "/v1/pair", {"code": "123 456", "device": "Test headset"})[1]["token"]

    def finish(self, job_id, wanted="ready"):
        deadline = time.time() + 30
        while time.time() < deadline:
            _, job = self.json("GET", f"/v1/jobs/{job_id}")
            if job["state"] in ("ready", "failed"):
                self.assertEqual(job["state"], wanted, job["error"])
                return job
            time.sleep(0.05)
        self.fail("the job never finished")

    def create(self, video_id="ordinaryvid", **options):
        status, job = self.json("POST", "/v1/jobs", {"video_id": video_id, **options})
        self.assertEqual(status, 201)
        return job


class PairingTests(CompanionTestCase):
    def test_everything_but_hello_needs_pairing(self):
        self.assertEqual(self.json("GET", "/v1/hello"), (200, {"version": 1, "name": "Test Mac"}))
        self.assertEqual(self.json("GET", "/v1/jobs/abc")[0], 401)
        self.assertEqual(self.json("POST", "/v1/jobs", {"video_id": "ordinaryvid"})[0], 401)
        self.token = "made-up"
        self.assertEqual(self.json("GET", "/v1/jobs/abc")[0], 401)

    def test_pairing_survives_a_restart(self):
        self.pair()
        self.start()
        self.assertEqual(self.json("GET", "/v1/jobs/abc")[0], 404)
        devices = self.folder / "devices.json"
        self.assertNotIn(self.token, devices.read_text())
        self.assertEqual(devices.stat().st_mode & 0o777, 0o600)

    def test_guessing_gets_a_new_code(self):
        for _ in range(5):
            self.assertEqual(self.json("POST", "/v1/pair", {"code": "000000"})[0], 403)
        self.assertNotEqual(self.pairing.code, "123456")
        self.assertEqual(self.json("POST", "/v1/pair", {"code": "123456"})[0], 403)

    def test_guessing_only_goes_so_far(self):
        for _ in range(20):
            self.assertEqual(self.json("POST", "/v1/pair", {"code": "000000"})[1]["error"], "wrong_code")
        self.assertEqual(self.json("POST", "/v1/pair", {"code": self.pairing.code})[1]["error"], "pairing_closed")
        self.assertTrue(self.pairing.pair(self.pairing.code, "Another headset", "192.168.1.20"))
        self.start()
        self.pair()

    def test_the_code_can_be_typed_in_any_digits(self):
        self.assertIn("token", self.json("POST", "/v1/pair", {"code": "١٢٣ ٤٥٦"})[1])
        self.assertEqual(self.json("POST", "/v1/pair", {"code": "一二三"})[0], 403)

    def test_web_pages_cannot_post(self):
        headers = {"Content-Type": "text/plain"}
        self.assertEqual(self.json("POST", "/v1/pair", {"code": "123456"}, headers)[0], 400)

    def test_web_pages_cannot_pose_as_this_mac(self):
        for host in ("my-mac.local:8733", "My-Mac.local.", "my-mac", "192.168.1.20:8733", "[fe80::1]:8733", "localhost:8733"):
            with self.subTest(host):
                self.assertEqual(self.json("GET", "/v1/hello", headers={"Host": host})[0], 200)
        for host in ("example.com", "my-mac.local.example.com:8733", "", "[", "192.168.1.20.example.com"):
            with self.subTest(host):
                self.assertEqual(self.json("GET", "/v1/hello", headers={"Host": host})[0], 403)


class StartingTests(unittest.TestCase):
    """The program as a whole, started the way people start it."""

    def setUp(self):
        self.folder = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.folder, ignore_errors=True)
        for tool in companion.TOOLS:
            (self.folder / tool).symlink_to(HERE / "fake_ytdlp.py")  # nothing here asks for more than a version
        places = {"HOME": str(self.folder), "XDG_DATA_HOME": str(self.folder)}
        environment = mock.patch.dict(os.environ, {**places, "PATH": f"{self.folder}{os.pathsep}{os.environ['PATH']}"})
        environment.start()
        self.addCleanup(environment.stop)
        with socket.create_server(("127.0.0.1", 0)) as probe:
            self.port = probe.getsockname()[1]

    def start(self, *before):
        """Starts it and waits until it's ready. Returns the process and what it said."""
        command = [*before, sys.executable, companion.__file__, "--port", str(self.port)]
        process = subprocess.Popen(command, stdout=subprocess.PIPE, text=True)
        limit = threading.Timer(30, process.kill)
        limit.start()
        for cleanup in (process.stdout.close, process.wait, process.kill, limit.cancel):
            self.addCleanup(cleanup)
        said = ""
        while "Press Control-C" not in said:
            line = process.stdout.readline()
            if not line:
                break
            said += line
        return process, said

    def ask(self, method, path, body=None):
        connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=20)
        connection.request(method, path, json.dumps(body) if body else None, {"Content-Type": "application/json"})
        answer = json.loads(connection.getresponse().read())
        connection.close()
        return answer

    def test_it_starts_pairs_and_stops(self):
        process, said = self.start()
        code = re.search(r"Pairing code +(\d{3} \d{3})", said).group(1)
        self.assertIn("token", self.ask("POST", "/v1/pair", {"code": code}))
        process.terminate()
        self.assertEqual(process.wait(20), 0)

    def test_closing_the_window_ends_it_properly(self):
        process, _ = self.start()
        self.assertIn("name", self.ask("GET", "/v1/hello"))
        process.send_signal(signal.SIGHUP)
        self.assertEqual(process.wait(20), 0)

    def test_nohup_outlives_the_window(self):
        process, _ = self.start("nohup")
        process.send_signal(signal.SIGHUP)
        self.assertIn("name", self.ask("GET", "/v1/hello"))
        process.terminate()
        self.assertEqual(process.wait(20), 0)

    def test_a_second_copy_leaves_the_first_ones_work_alone(self):
        self.start()
        half_finished = companion.data_folder() / "jobs/abc/source.mp4.part"
        half_finished.parent.mkdir()
        half_finished.write_text("half a video")
        second, said = self.start()
        self.assertEqual(second.wait(20), 1)
        self.assertIn("already running", said)
        self.assertTrue(half_finished.exists())

    def test_its_announcement_starts_over_if_it_stops(self):
        with tempfile.TemporaryDirectory() as folder:
            log = Path(folder, "log")
            announcement = companion.run_alongside(["sh", "-c", f"echo hello >> '{log}'"])
            self.addCleanup(announcement.communicate)
            limit = time.monotonic() + 20
            while not log.exists() or log.read_text().count("hello") < 2:
                self.assertLess(time.monotonic(), limit)
                time.sleep(0.1)

    def test_its_announcement_ends_with_it_even_if_its_forced_to_quit(self):
        def answers():
            with socket.socket() as caller:
                caller.settimeout(2)
                return caller.connect_ex(("127.0.0.1", self.port)) == 0

        def wait_until(happened):
            limit = time.monotonic() + 10
            while not happened():
                self.assertLess(time.monotonic(), limit)
                time.sleep(0.05)

        # Something that's easy to find stands in for the announcement. By itself it would go on for a minute.
        listen = f"import socket\nlistener = socket.create_server(('127.0.0.1', {self.port}))\nlistener.settimeout(60)\nwhile True: listener.accept()[0].close()"
        run = f"import sys, time, revision_companion as c; c.run_alongside([sys.executable, '-c', {listen!r}]).wait()"
        process = subprocess.Popen([sys.executable, "-c", run], cwd=Path(companion.__file__).parent)
        self.addCleanup(process.wait)
        self.addCleanup(process.kill)
        wait_until(answers)
        process.kill()
        wait_until(lambda: not answers())

    @unittest.skipUnless(companion.ON_MAC, "only Macs come with Bonjour's dns-sd")
    def test_the_headset_can_find_it(self):
        name = f"ReVision test {secrets.token_hex(3)}"
        announcement = companion.advertise(name, "my-mac.local", 8733)
        self.addCleanup(announcement.communicate)
        with subprocess.Popen(["dns-sd", "-L", name, companion.SERVICE_TYPE, "local"], stdout=subprocess.PIPE, text=True) as lookup:
            limit = threading.Timer(20, lookup.terminate)
            limit.start()
            self.addCleanup(limit.cancel)
            heard = ""
            while "port=8733" not in heard:
                line = lookup.stdout.readline()
                self.assertTrue(line, f"nothing answered: {heard}")
                heard += line
            lookup.terminate()
        self.assertIn("host=my-mac.local", heard)


class DownloadTests(CompanionTestCase):
    def setUp(self):
        super().setUp()
        self.pair()

    def test_a_video_arrives_whole(self):
        job = self.finish(self.create(captions="en")["id"])
        self.assertEqual(job["video"]["title"], "A test video")
        self.assertEqual([chapter["title"] for chapter in job["video"]["chapters"]], ["One", "Two"])
        self.assertEqual((job["media"]["width"], job["media"]["height"], job["media"]["codec"]), (320, 180, "h264"))

        reply, media = self.request("GET", f"/v1/jobs/{job['id']}/media")
        self.assertEqual((reply.status, len(media)), (200, job["media"]["bytes"]))
        streams = self.jobs.downloader._probe(self.jobs.get(job["id"]).media_path)["streams"]
        self.assertEqual([stream["codec_name"] for stream in streams], ["h264", "aac", "mov_text"])
        self.assertEqual([stream["tags"]["language"] for stream in streams], ["und", "eng", "eng"])
        self.assertEqual(self.request("GET", f"/v1/jobs/{job['id']}/thumbnail")[1][:2], b"\xff\xd8")

        self.assertEqual(self.json("DELETE", f"/v1/jobs/{job['id']}")[0], 200)
        self.assertEqual(self.json("GET", f"/v1/jobs/{job['id']}")[0], 404)
        self.assertEqual(list((self.folder / "jobs").iterdir()), [])

    def test_it_tells_when_the_headset_fetches_a_video(self):
        job = self.finish(self.create()["id"])
        said = []
        with mock.patch.object(companion, "log", said.append):
            self.request("HEAD", f"/v1/jobs/{job['id']}/media")
            self.request("GET", f"/v1/jobs/{job['id']}/media")
            self.request("DELETE", f"/v1/jobs/{job['id']}")
        self.assertEqual([line for line in said if "Ready" not in line], ["Sending    A test video", "Removed    A test video"])

    def test_an_interrupted_copy_resumes(self):
        job = self.finish(self.create()["id"])
        path = f"/v1/jobs/{job['id']}/media"
        whole, media = self.request("GET", path)
        tag, size = whole.headers["ETag"], len(media)

        reply, rest = self.request("GET", path, headers={"Range": "bytes=1000-", "If-Range": tag})
        self.assertEqual((reply.status, reply.headers["Content-Range"]), (206, f"bytes 1000-{size - 1}/{size}"))
        self.assertEqual(rest, media[1000:])
        self.assertEqual(self.request("GET", path, headers={"Range": "bytes=5-9"})[1], media[5:10])
        self.assertEqual(self.request("GET", path, headers={"Range": "bytes=-7"})[1], media[-7:])
        self.assertEqual(self.request("GET", path, headers={"Range": f"bytes={size}-"})[0].status, 416)
        # A changed file has to be sent again from the start.
        reply, again = self.request("GET", path, headers={"Range": "bytes=1000-", "If-Range": '"old"'})
        self.assertEqual((reply.status, again), (200, media))

    def test_what_the_headset_cannot_play_is_converted(self):
        job = self.finish(self.create("needsconvrt")["id"])
        self.assertEqual(job["media"]["codec"], "hevc")
        probe = self.jobs.downloader._probe(self.jobs.get(job["id"]).media_path)
        self.assertEqual(companion.first_stream(probe, "video")["codec_tag_string"], "hvc1")
        sound = companion.first_stream(probe, "audio")
        self.assertEqual((sound["codec_name"], sound["tags"]["language"]), ("aac", "eng"))

    def test_asking_twice_downloads_once(self):
        first = self.create()
        self.assertEqual(self.create()["id"], first["id"])
        self.assertNotEqual(self.create(max_height=720)["id"], first["id"])

    def test_failures_say_why(self):
        job = self.finish(self.create("unavailable")["id"], "failed")
        self.assertEqual(job["error"], "Video unavailable. This video is private")
        job = self.finish(self.create("livestream_")["id"], "failed")
        self.assertIn("Live streams", job["error"])
        # A failed job leaves nothing on the Mac, and doesn't block trying again.
        self.assertFalse(self.jobs.get(job["id"]).folder.exists())
        self.assertNotEqual(self.create("livestream_")["id"], job["id"])

    def test_cancelling_stops_the_download(self):
        job_id = self.create("neverending")["id"]
        job = self.jobs.get(job_id)
        while job.state != "downloading":
            time.sleep(0.02)
        process = job.process
        self.json("DELETE", f"/v1/jobs/{job_id}")
        process.wait(timeout=5)
        self.assertFalse(job.folder.exists())
        self.finish(self.create()["id"])  # and the queue moves on

    def test_uncollected_videos_are_deleted_even_if_nothing_else_happens(self):
        for name, value in (("TIDY_EVERY", 0.05), ("_restore", lambda queue: None)):
            self.addCleanup(setattr, companion.JobQueue, name, getattr(companion.JobQueue, name))
            setattr(companion.JobQueue, name, value)
        self.start()
        old, new = (self.jobs.get(self.finish(self.create(max_height=height)["id"])["id"]) for height in (720, 1080))
        old.changed -= companion.KEEP_READY_SECONDS + 1
        deadline = time.time() + 5
        while old.folder.exists() and time.time() < deadline:
            time.sleep(0.02)
        self.assertFalse(old.folder.exists())
        self.assertTrue(new.media_path.exists())

    def test_only_finished_videos_survive_a_restart(self):
        ready = self.finish(self.create()["id"])
        running = self.create("neverending")
        while self.jobs.get(running["id"]).state != "downloading":
            time.sleep(0.02)
        self.jobs.stop_all()
        self.start()
        self.assertEqual(self.json("GET", f"/v1/jobs/{ready['id']}")[1], ready)
        self.assertEqual(self.json("GET", f"/v1/jobs/{running['id']}")[0], 404)

    def test_bad_requests_are_refused(self):
        for body in (
            {"video_id": "../../etc/x"},
            {"video_id": "--exec=evil"},
            {"video_id": 5},
            {"video_id": "ordinaryvid", "max_height": 1},
            {"video_id": "ordinaryvid", "captions": "en,--exec"},
        ):
            with self.subTest(body=body):
                status, reply = self.json("POST", "/v1/jobs", body)
                self.assertEqual((status, reply["error"]), (400, "bad_request"))


class SponsorBlockTests(unittest.TestCase):
    def lookup(self, status, reply):
        class Service(BaseHTTPRequestHandler):
            def do_GET(self):
                Service.path = self.path
                self.send_response(status)
                self.end_headers()
                self.wfile.write(json.dumps(reply).encode())

            def log_message(self, *_):
                pass

        server = HTTPServer(("127.0.0.1", 0), Service)
        threading.Thread(target=server.handle_request, daemon=True).start()
        self.addCleanup(server.server_close)
        downloader = companion.Downloader(sponsorblock=f"http://127.0.0.1:{server.server_address[1]}")
        return downloader._sponsor_segments("ordinaryvid"), Service.path

    def test_only_this_video_and_only_a_hash_prefix(self):
        segment = {"segment": [10.5, 42.0], "category": "sponsor"}
        reply = [
            {"videoID": "someoneelse", "segments": [{"segment": [0, 1], "category": "intro"}]},
            {"videoID": "ordinaryvid", "segments": [segment]},
        ]
        segments, path = self.lookup(200, reply)
        self.assertEqual(segments, [{"start": 10.5, "end": 42.0, "category": "sponsor"}])
        prefix = hashlib.sha256(b"ordinaryvid").hexdigest()[:4]
        self.assertTrue(path.startswith(f"/api/skipSegments/{prefix}?"))
        self.assertNotIn("ordinaryvid", path)

    def test_no_answer_means_no_segments(self):
        self.assertEqual(self.lookup(404, [])[0], [])
        self.assertEqual(self.lookup(200, {"unexpected": 1})[0], [])


class DecisionTests(unittest.TestCase):
    @staticmethod
    def probe(codec, audio="aac", container="mov,mp4,m4a", **video):
        streams = [{"codec_type": "video", "codec_name": codec, "pix_fmt": "yuv420p", **video}]
        if audio:
            streams.append({"codec_type": "audio", "codec_name": audio})
        return {"streams": streams, "format": {"format_name": container, "bit_rate": "8000000"}}

    def test_playable_files_are_left_alone(self):
        for probe, av1 in (
            (self.probe("h264"), False),
            (self.probe("h264", audio=None), False),
            (self.probe("hevc", codec_tag_string="hvc1"), False),
            (self.probe("av1"), True),
        ):
            self.assertIsNone(companion.conversion(probe, plays_av1=av1))

    def test_the_smallest_fix_is_used(self):
        remux = companion.conversion(self.probe("h264", container="matroska,webm"), plays_av1=False)
        self.assertIn("copy", remux)
        self.assertNotIn("-b:v", remux)
        retag = companion.conversion(self.probe("hevc", codec_tag_string="hev1"), plays_av1=False)
        self.assertEqual(retag[retag.index("-tag:v") + 1], "hvc1")
        sound_only = companion.conversion(self.probe("h264", audio="opus"), plays_av1=False)
        self.assertEqual(sound_only[sound_only.index("-c:a") + 1], "aac")
        self.assertEqual(sound_only[sound_only.index("-c:v") + 1], "copy")

    def test_new_codecs_become_hevc(self):
        arguments = companion.conversion(self.probe("av1", avg_frame_rate="60000/1001"), plays_av1=False)
        self.assertEqual(arguments[arguments.index("-b:v") + 1], "10000000")
        self.assertEqual(arguments[arguments.index("-g") + 1], "120")

    def test_hdr_stays_hdr(self):
        hdr = {"pix_fmt": "yuv420p10le", "color_transfer": "smpte2084", "color_primaries": "bt2020", "color_space": "bt2020nc"}
        arguments = companion.conversion(self.probe("vp9", **hdr), plays_av1=False)
        self.assertEqual(arguments[arguments.index("-profile:v") + 1], "main10")
        self.assertEqual(arguments[arguments.index("-color_trc") + 1], "smpte2084")

    def test_errors_are_readable(self):
        for raw, wanted in (
            ("ERROR: [youtube] dQw4w9WgXcQ: Private video. Sign in if you've been granted access", "Private video. Sign in if you've been granted access"),
            ("ERROR: [youtube] dQw4w9WgXcQ: Sign in to confirm you’re not a bot. Use --cookies", "YouTube wants proof"),
            ("ERROR: [youtube] dQw4w9WgXcQ: This video is DRM protected", "copy-protected"),
            ("ERROR: unable to download video data: HTTP Error 403: Forbidden", "brew upgrade yt-dlp"),
        ):
            self.assertIn(wanted, companion.explain([raw]))

    def test_progress_never_goes_backwards(self):
        job = companion.Job(id="1", folder=Path("."), video_id="ordinaryvid")
        for value, wanted in ((0.4, 0.4), (0.3, 0.4), (1.7, 1.0)):
            job.advance(value)
            self.assertEqual(job.progress, wanted)

    def test_captions_arent_the_picture(self):
        job, streams = companion.Job(id="1", folder=Path("."), video_id="ordinaryvid"), []
        for name, done, wanted in (("source.en.vtt", 1, None), ("source.f137.mp4", 0.5, 0.45), ("source.f140.m4a", 1, 1.0)):
            companion.Downloader._read_progress(job, {"filename": name, "downloaded_bytes": done * 100, "total_bytes": 100}, streams)
            self.assertEqual(job.progress, wanted)

    def test_captions_go_by_youtubes_names(self):
        for language, wanted in (("en", "en,en-.*"), ("he", "he,he-.*,iw,iw-.*"), ("nb", "nb,nb-.*,no,no-.*")):
            job = companion.Job(id="1", folder=Path("."), video_id="ordinaryvid", captions=language)
            command = companion.Downloader().ytdlp_command(job)
            self.assertEqual(command[command.index("--sub-langs") + 1], wanted)

    def test_titles_cannot_steer_the_terminal(self):
        self.assertEqual(companion.printable("\x1b]0;boo\x07Café 日本 🎬\nmore"), " ]0;boo Café 日本 🎬 more")

    def test_version_dates(self):
        self.assertIsNone(companion.age_in_days("nightly"))
        self.assertGreaterEqual(companion.age_in_days("2020.01.01"), 365)


if __name__ == "__main__":
    unittest.main()
