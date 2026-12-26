#!/usr/bin/env python3
"""ReVision Companion: downloads videos on your Mac and hands them to ReVision on Apple Vision Pro.

    brew install yt-dlp deno ffmpeg
    python3 revision_companion.py

yt-dlp does the downloading, with deno to run YouTube's own scripts, and ffmpeg converts anything the
headset can't play. Everything else is the Python standard library, so the python3 that comes with
Xcode (3.9) is enough.
"""

from __future__ import annotations

import argparse
import collections
import dataclasses
import hashlib
import hmac
import ipaddress
import json
import os
import queue
import re
import secrets
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from datetime import date
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Callable, Optional

API_VERSION = 1
DEFAULT_PORT = 8733
SERVICE_TYPE = "_revision._tcp"
TOKEN_HEADER = "X-ReVision-Token"

# Each program the companion runs, and the Homebrew package it comes in.
TOOLS = {"yt-dlp": "yt-dlp", "deno": "deno", "ffmpeg": "ffmpeg", "ffprobe": "ffmpeg"}

VIDEO_ID = re.compile(r"[A-Za-z0-9_-]{11}")
LANGUAGE = re.compile(r"[a-z]{2,3}")
# Languages YouTube files under another code than the headset does.
YOUTUBE_LANGUAGES = {"he": "iw", "nb": "no", "nn": "no"}
CAPTION_FILES = (".vtt", ".srt", ".ttml", ".ass", ".srv1", ".srv2", ".srv3", ".json3")
HEIGHTS = (720, 1080, 1440, 2160, 4320)

# A finished video waits this long for the headset to collect it.
KEEP_READY_SECONDS = 3 * 24 * 60 * 60

# Terminal sessions started from Finder don't always have Homebrew on their PATH.
HOMEBREW_FOLDERS = ("/opt/homebrew/bin", "/usr/local/bin")

ON_MAC = sys.platform == "darwin"


def log(message: str) -> None:
    print(f"{time.strftime('%H:%M:%S')}  {printable(message)}", flush=True)


def printable(text: str) -> str:
    """Titles are other people's words, and there are characters a Terminal obeys instead of showing."""
    return "".join(character if character.isprintable() else " " for character in text)


# MARK: Tools


def tool_environment() -> dict:
    environment = dict(os.environ)
    environment["PATH"] = os.pathsep.join([environment.get("PATH", ""), *HOMEBREW_FOLDERS])
    return environment


def find_tool(name: str) -> Optional[str]:
    return shutil.which(name, path=tool_environment()["PATH"])


class Cancelled(Exception):
    pass


class DownloadFailed(Exception):
    """Carries a message meant for the person wearing the headset."""


# MARK: Jobs


@dataclasses.dataclass
class Job:
    """One video on its way to the headset."""

    id: str
    folder: Path
    video_id: str
    max_height: int = 1080
    plays_av1: bool = False
    captions: Optional[str] = None
    wants_segments: bool = False

    state: str = "queued"  # queued, preparing, downloading, converting, ready, failed
    progress: Optional[float] = None
    speed: Optional[float] = None
    error: Optional[str] = None
    video: Optional[dict] = None
    media: Optional[dict] = None
    changed: float = dataclasses.field(default_factory=time.time)

    projection: Optional[str] = None  # yt-dlp's word for how YouTube wrapped a 180° or 360° picture
    process: Optional[subprocess.Popen] = None
    cancelled: threading.Event = dataclasses.field(default_factory=threading.Event)

    PUBLIC = ("id", "video_id", "max_height", "state", "progress", "speed", "error", "video", "media")
    SAVED = PUBLIC + ("plays_av1", "captions", "wants_segments", "changed")

    @property
    def media_path(self) -> Path:
        return self.folder / "media.mp4"

    @property
    def thumbnail_path(self) -> Path:
        return self.folder / "thumbnail.jpg"

    def move_to(self, state: str, error: Optional[str] = None) -> None:
        self.state, self.error = state, error
        self.progress = self.speed = None
        self.changed = time.time()

    def advance(self, progress: float) -> None:
        """Progress only ever moves forward; yt-dlp revises its size estimates as it goes."""
        self.progress = max(self.progress or 0.0, min(progress, 1.0))

    def same_request(self, other: "Job") -> bool:
        keys = ("video_id", "max_height", "plays_av1", "captions", "wants_segments")
        return all(getattr(self, key) == getattr(other, key) for key in keys)

    def as_dict(self, keys=PUBLIC) -> dict:
        return {key: getattr(self, key) for key in keys}

    def save(self) -> None:
        (self.folder / "job.json").write_text(json.dumps(self.as_dict(self.SAVED)))

    @classmethod
    def load(cls, folder: Path) -> "Job":
        return cls(folder=folder, **json.loads((folder / "job.json").read_text()))


class JobQueue:
    """Works through downloads one at a time, which keeps us polite to YouTube and the Mac usable."""

    TIDY_EVERY = 60 * 60

    def __init__(self, folder: Path, downloader: "Downloader"):
        self.folder = folder
        self.downloader = downloader
        self.jobs: dict = {}
        self.lock = threading.Lock()
        self.waiting: "queue.Queue[Job]" = queue.Queue()
        folder.mkdir(parents=True, exist_ok=True)
        self._restore()
        threading.Thread(target=self._work, daemon=True).start()

    def _restore(self) -> None:
        """Finished videos survive a restart. Half-finished ones are dropped; the headset asks again."""
        for folder in self.folder.iterdir():
            try:
                job = Job.load(folder)
                keep = job.state == "ready" and job.media_path.exists()
            except (OSError, ValueError, TypeError):
                keep = False
            if keep:
                self.jobs[job.id] = job
            else:
                shutil.rmtree(folder, ignore_errors=True)

    def submit(self, **request) -> Job:
        self.remove_expired()
        with self.lock:
            job_id = secrets.token_hex(8)
            job = Job(id=job_id, folder=self.folder / job_id, **request)
            # The headset repeats a request when it never saw the reply, so don't download twice.
            for existing in self.jobs.values():
                if existing.state != "failed" and existing.same_request(job):
                    return existing
            job.folder.mkdir()
            self.jobs[job.id] = job
        self.waiting.put(job)
        return job

    def get(self, job_id: str) -> Optional[Job]:
        with self.lock:
            return self.jobs.get(job_id)

    def remove(self, job_id: str) -> bool:
        with self.lock:
            job = self.jobs.pop(job_id, None)
        if job is None:
            return False
        if job.state == "ready":
            log(f"Removed    {job.video['title']}")
        job.cancelled.set()
        stop(job.process)
        shutil.rmtree(job.folder, ignore_errors=True)
        return True

    def remove_expired(self) -> None:
        with self.lock:
            cutoff = time.time() - KEEP_READY_SECONDS
            old = [job.id for job in self.jobs.values() if job.state in ("ready", "failed") and job.changed < cutoff]
        for job_id in old:
            self.remove(job_id)

    def stop_all(self) -> None:
        with self.lock:
            running = [job for job in self.jobs.values() if job.process]
        for job in running:
            job.cancelled.set()
            stop(job.process)

    def _work(self) -> None:
        while True:
            try:
                job = self.waiting.get(timeout=self.TIDY_EVERY)
            except queue.Empty:
                self.remove_expired()
                continue
            if job.cancelled.is_set():
                continue
            with awake():
                self._run(job)

    def _run(self, job: Job) -> None:
        log(f"Starting   {job.video_id}")
        try:
            self.downloader.run(job)
            job.move_to("ready")
            job.save()
            log(f"Ready      {job.video['title']} ({job.media['bytes'] / 1e6:,.0f} MB)")
        except Cancelled:
            shutil.rmtree(job.folder, ignore_errors=True)
            log(f"Cancelled  {job.video_id}")
        except DownloadFailed as failure:
            self._give_up(job, str(failure))
            log(f"Failed     {job.video_id}: {failure}")
        except Exception as error:  # keep the queue alive whatever one video does
            self._give_up(job, f"The companion hit a problem: {error}")
            log(f"Failed     {job.video_id}: {error!r}")

    @staticmethod
    def _give_up(job: Job, reason: str) -> None:
        """Keeps the reason for the headset to show, but not gigabytes of half a video."""
        shutil.rmtree(job.folder, ignore_errors=True)
        job.move_to("failed", reason)


def stop(process: Optional[subprocess.Popen]) -> None:
    """Ends a tool and anything it started (yt-dlp runs ffmpeg itself)."""
    if process and process.poll() is None:
        try:
            os.killpg(process.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass


class awake:
    """Keeps the Mac from idling to sleep while a video is being prepared or sent."""

    def __enter__(self) -> None:
        self.process = subprocess.Popen(["caffeinate", "-i", "-w", str(os.getpid())]) if ON_MAC else None

    def __exit__(self, *_) -> None:
        if self.process:
            self.process.terminate()


# MARK: Downloading


class Downloader:
    """Turns a video ID into a single MP4 that AVFoundation can play, plus a thumbnail and details."""

    PROGRESS = "REVISION-PROGRESS "
    SAVED_AS = "REVISION-FILE "

    def __init__(
        self,
        ytdlp: str = "yt-dlp",
        ffmpeg: str = "ffmpeg",
        ffprobe: str = "ffprobe",
        address: str = "https://www.youtube.com/watch?v={id}",
        sponsorblock: str = "https://sponsor.ajay.app",
    ):
        self.ytdlp, self.ffmpeg, self.ffprobe = ytdlp, ffmpeg, ffprobe
        self.address = address
        self.sponsorblock = sponsorblock

    def run(self, job: Job) -> None:
        job.move_to("preparing")
        source = self._download(job)
        layout, unwrap = self._immersive_layout(job, source)
        self._convert_if_needed(job, source, unwrap)
        job.media["layout"] = layout
        thumbnail = job.folder / "source.jpg"
        if thumbnail.exists():
            thumbnail.replace(job.thumbnail_path)
        if job.wants_segments:
            job.video["segments"] = self._sponsor_segments(job.video_id)
        for leftover in job.folder.glob("source*"):
            leftover.unlink()

    # Step 1: yt-dlp

    def ytdlp_command(self, job: Job) -> list:
        # Up to 1080p, H.264 plays everywhere without conversion. Above that YouTube only has AV1 and
        # VP9, and AV1 is the one newer headsets play directly.
        codec = "h264" if job.max_height <= 1080 else "av01"
        # 180° and 360° videos are spread all around the viewer, so they need 4K to be watchable whatever
        # was asked for. YouTube wraps some of them around a cube ("mesh"), which would need converting.
        choices = ["bv*[format_note*=equi][height>=2160]", "bv*[format_note*=mesh][height>=2160]", "bv*[format_note*=equi]"]
        # YouTube's "1080p" of a widescreen film is 1920 by 804, and its 1440p has 1072 lines. Going by lines alone
        # would get the bigger one, so the longer side counts too, with a little slack for pictures wider than 16:9.
        longest = job.max_height * 32 // 15
        choices += [f"bv*[width<=?{longest}][height<=?{longest}]", "bv*"]
        if job.plays_av1:
            choices.insert(0, "bv*[format_note*=equi][height>=2160][vcodec^=av01]")
        command = [
            self.ytdlp,
            "--ignore-config",  # someone's own yt-dlp settings (cookies, folders) must not leak in
            "--no-playlist",
            "--ignore-errors",  # a caption hiccup shouldn't cost the whole video
            "--no-colors",
            "--no-quiet",  # --print would otherwise hide the reason a video was skipped
            "--newline",
            "--progress-delta", "0.5",
            "--progress-template", f"download:{self.PROGRESS}%(progress)j",
            "--print", f"after_move:{self.SAVED_AS}%(filepath)s",
            # The "?" lets through videos that don't state a live status.
            "--match-filters", "live_status!=?is_live & live_status!=?is_upcoming",
            "--format", "/".join([f"{choice}+ba" for choice in choices] + ["b"]),
            # "res" is the shorter side, so this treats vertical videos fairly.
            "--format-sort", f"res:{job.max_height},fps,vcodec:{codec},acodec:aac",
            "--merge-output-format", "mp4/mkv",
            "--write-info-json",
            "--write-thumbnail",
            "--convert-thumbnails", "jpg",
            # This writes down which language is spoken. Without it, a headset set to show captions when they're needed
            # shows them for every video. The chapters travel separately.
            "--embed-metadata", "--no-embed-chapters", "--no-embed-info-json",
            "--paths", str(job.folder),
            "--output", "source.%(ext)s",
        ]  # fmt: skip
        if job.captions:
            names = dict.fromkeys([job.captions, YOUTUBE_LANGUAGES.get(job.captions, job.captions)])
            command += ["--write-subs", "--embed-subs", "--sub-langs", ",".join(f"{name},{name}-.*" for name in names)]
        return command + ["--", self.address.format(id=job.video_id)]

    def _download(self, job: Job) -> Path:
        saved: list = []
        errors: list = []
        streams: list = []  # yt-dlp fetches picture and sound one after the other

        def read(line: str) -> None:
            if line.startswith(self.PROGRESS):
                if job.video is None:
                    self._read_details(job)
                self._read_progress(job, json.loads(line[len(self.PROGRESS):]), streams)
            elif line.startswith(self.SAVED_AS):
                saved.append(Path(line[len(self.SAVED_AS):]))
            elif line.startswith("ERROR:"):
                errors.append(line)
            elif "does not pass filter" in line:
                errors.append("ERROR: Live streams can be saved once they've finished.")

        self._watch(job, self.ytdlp_command(job), read)
        if not saved or not saved[-1].exists():
            raise DownloadFailed(explain(errors))
        self._read_details(job)
        if job.video is None:
            raise DownloadFailed("yt-dlp didn't say what it downloaded. Try updating it: brew upgrade yt-dlp")
        return saved[-1]

    @staticmethod
    def _read_progress(job: Job, progress: dict, streams: list) -> None:
        if job.state != "downloading":
            job.move_to("downloading")
        name = progress.get("filename") or ""
        if name.endswith(CAPTION_FILES):
            return  # these come first and take no time
        if name not in streams:
            streams.append(name)
        total = progress.get("total_bytes") or progress.get("total_bytes_estimate")
        done = 1.0 if progress.get("status") == "finished" else (progress.get("downloaded_bytes") or 0) / total if total else 0.0
        # Picture is roughly nine tenths of the download, sound the rest.
        job.advance(0.9 * done if len(streams) == 1 else 0.9 + 0.1 * done)
        job.speed = progress.get("speed")

    @staticmethod
    def _read_details(job: Job) -> None:
        try:
            info = json.loads((job.folder / "source.info.json").read_text())
        except (OSError, ValueError):
            return
        job.video = {
            "title": info.get("title") or job.video_id,
            "channel": info.get("channel") or info.get("uploader"),
            "duration": info.get("duration"),
            "published": info.get("upload_date"),
            "chapters": [
                {"start": chapter["start_time"], "end": chapter["end_time"], "title": chapter.get("title") or ""}
                for chapter in info.get("chapters") or []
            ],
            "segments": [],
        }
        notes = re.split(r"[+,]\s*", info.get("format_note") or "")
        job.projection = next((kind for kind in ("equi", "mesh") if kind in notes), None)

    # Step 2: how a 180° or 360° picture is packed

    def _immersive_layout(self, job: Job, source: Path) -> tuple:
        """Returns the layout in the headset's own terms, and the ffmpeg filter that gets it there if one's needed.

        YouTube says when a video is immersive, but not whether it's 180° or 360°, or 3D. The picture gives it away.
        """
        if job.projection is None:
            return None, None  # an ordinary video, or one whose uploader never told YouTube
        probe = self._probe(source)
        video = first_stream(probe, "video") or {}
        width, height = video.get("width") or 3840, video.get("height") or 2160
        duration = float(probe["format"].get("duration") or 0)

        def stills(filters: str) -> list:
            return [
                self._still(source, duration * moment, filters) for moment in (0.15, 0.3, 0.45, 0.6, 0.75)
            ]  # fmt: skip

        small = [Still(pixels, 64) for pixels in stills("scale=64:64") if len(pixels) == 64 * 64]
        side_by_side = typical([still.halves_alike() for still in small]) > 0.6
        top_bottom = typical([still.turned().halves_alike() for still in small]) > 0.6

        if job.projection == "mesh":
            # A cube's six faces lie three across and two down. In 3D there's one such sheet per eye, side by
            # side, each turned a quarter anticlockwise, so an edge between faces runs down the middle of each half.
            if not side_by_side:
                size = min(width * 4 // 3 // 4 * 4, 7680)
                return {"eyes": "mono", "shape": "sphere360"}, f"v360=eac:e:w={size}:h={size // 2}"
            strips = [Still(pixels, 4) for pixels in stills(f"crop=4:ih:{width // 4 - 2}:0:exact=1") if pixels]
            if typical([strip.edge() for strip in strips]) > 2.5:
                size = min(height * 4 // 3 // 4 * 4, 4320)
                # Turning the whole frame back also moves the left eye's sheet to the top.
                unwrap = f"transpose=clock,v360=eac:e:in_stereo=tb:out_stereo=tb:w={size}:h={size // 2}"
                return {"eyes": "topBottom", "shape": "sphere360"}, unwrap
        if side_by_side:
            return {"eyes": "sideBySide", "shape": "dome180"}, None
        return {"eyes": "topBottom" if top_bottom else "mono", "shape": "sphere360"}, None

    def _still(self, source: Path, time: float, filters: str) -> bytes:
        """One frame's brightness, a byte per pixel."""
        command = [self.ffmpeg, "-v", "error", "-ss", f"{time:.2f}", "-i", str(source), "-frames:v", "1"]
        command += ["-vf", f"format=gray,{filters}", "-f", "rawvideo", "-pix_fmt", "gray", "-"]
        return subprocess.run(command, capture_output=True, env=tool_environment()).stdout

    # Step 3: ffmpeg, only when the headset couldn't play the file as it is

    def _convert_if_needed(self, job: Job, source: Path, unwrap: Optional[str]) -> None:
        probe = self._probe(source)
        arguments = conversion(probe, plays_av1=job.plays_av1, unwrap=unwrap)
        if arguments is None:
            source.replace(job.media_path)
        else:
            job.move_to("converting")
            duration = float(probe["format"].get("duration") or job.video.get("duration") or 0)
            problems: list = []

            def read(line: str) -> None:
                key, _, value = line.partition("=")
                if key == "out_time_us" and value.isdigit() and duration:
                    job.advance(int(value) / 1e6 / duration)
                elif not re.fullmatch(r"[a-z_0-9]+", key):  # not one of -progress's own key=value lines
                    problems.append(line)

            partial = job.folder / "converting.mp4"
            command = [self.ffmpeg, "-hide_banner", "-loglevel", "error", "-nostats", "-progress", "pipe:1", "-y"]
            status = self._watch(job, command + ["-i", str(source), *arguments, str(partial)], read)
            if status != 0:
                reason = problems[-1] if problems else f"ffmpeg stopped with status {status}"
                raise DownloadFailed(f"The video downloaded but couldn't be converted: {reason}")
            partial.replace(job.media_path)
            probe = self._probe(job.media_path)

        video = first_stream(probe, "video")
        if video is None:
            raise DownloadFailed("This one has no picture, only sound.")
        job.media = {
            "bytes": job.media_path.stat().st_size,
            "width": video.get("width"),
            "height": video.get("height"),
            "codec": video.get("codec_name"),
            "hdr": video.get("color_transfer") in ("smpte2084", "arib-std-b67"),
        }

    def _probe(self, path: Path) -> dict:
        command = [self.ffprobe, "-v", "error", "-print_format", "json", "-show_format", "-show_streams", str(path)]
        result = subprocess.run(command, capture_output=True, text=True, env=tool_environment())
        if result.returncode != 0:
            raise DownloadFailed("The downloaded file can't be read. Try again.")
        return json.loads(result.stdout)

    # Step 4: which parts are sponsor reads

    def _sponsor_segments(self, video_id: str) -> list:
        """Looks the video up on SponsorBlock, the crowd-sourced list Vanced used.

        Only the first four characters of a hash are sent, so the service never learns which video.
        """
        prefix = hashlib.sha256(video_id.encode()).hexdigest()[:4]
        categories = ["sponsor", "selfpromo", "interaction", "intro", "outro"]
        query = urllib.parse.urlencode({"categories": json.dumps(categories), "actionTypes": '["skip"]'})
        try:
            with urllib.request.urlopen(f"{self.sponsorblock}/api/skipSegments/{prefix}?{query}", timeout=10) as reply:
                matches = [entry for entry in json.load(reply) if entry["videoID"] == video_id]
            return [
                {"start": segment["segment"][0], "end": segment["segment"][1], "category": segment["category"]}
                for entry in matches
                for segment in entry["segments"]
            ]
        except urllib.error.HTTPError as error:
            if error.code != 404:  # 404 just means nobody has marked anything
                log(f"SponsorBlock answered {error.code}; saving without skip points")
        except (OSError, ValueError, KeyError, IndexError, TypeError) as error:
            log(f"SponsorBlock lookup failed ({error}); saving without skip points")
        return []

    @staticmethod
    def _watch(job: Job, command: list, read: Callable[[str], None]) -> int:
        """Runs a tool, passing each line it prints to `read`, until it finishes or the job is cancelled."""
        with subprocess.Popen(
            ["nice", "-n", "10", *command],  # a long conversion shouldn't slow down whoever's using the Mac
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            encoding="utf-8",
            errors="replace",
            env=tool_environment(),
            start_new_session=True,
        ) as process:
            job.process = process
            if job.cancelled.is_set():  # cancelled in the moment before `process` was visible
                stop(process)
            for line in process.stdout:
                read(line.rstrip("\n"))
        job.process = None
        if job.cancelled.is_set():
            raise Cancelled
        return process.returncode


def first_stream(probe: dict, kind: str) -> Optional[dict]:
    return next((stream for stream in probe["streams"] if stream.get("codec_type") == kind), None)


class Still:
    """A frame's brightness, for working out how it's packed."""

    def __init__(self, pixels: bytes, width: int):
        self.rows = [pixels[start : start + width] for start in range(0, len(pixels) - width + 1, width)]

    def turned(self) -> "Still":
        still = Still(b"", 1)
        still.rows = list(zip(*self.rows))
        return still

    def halves_alike(self) -> float:
        """How closely the right half repeats the left, up to 1. In 3D the halves are nearly the same picture."""
        middle = len(self.rows[0]) // 2
        product = left_square = right_square = 0.0
        for row in self.rows:
            left, right = row[:middle], row[middle : middle * 2]
            # Every landscape has sky above ground. Leaving out each row's average looks past that.
            left_mean, right_mean = sum(left) / middle, sum(right) / middle
            for a, b in zip(left, right):
                product += (a - left_mean) * (b - right_mean)
                left_square += (a - left_mean) ** 2
                right_square += (b - right_mean) ** 2
        # Nearly blank frames, such as a fade from black, say nothing either way.
        blank = len(self.rows) * middle * 4
        return product / (left_square * right_square) ** 0.5 if min(left_square, right_square) > blank else 0.0

    def edge(self) -> float:
        """How many times bigger the step across the middle of a four-pixel strip is than the steps beside it."""
        across = sum(abs(row[1] - row[2]) for row in self.rows)
        beside = sum(abs(row[0] - row[1]) + abs(row[2] - row[3]) for row in self.rows) / 2
        return across / (beside + len(self.rows))


def typical(values: list) -> float:
    return sorted(values)[len(values) // 2] if values else 0.0


def conversion(probe: dict, plays_av1: bool, unwrap: Optional[str] = None) -> Optional[list]:
    """The ffmpeg arguments that make a file playable on Vision Pro, or None if it already is.

    `unwrap` is a filter to run the picture through, which means encoding it again whatever it is.
    """
    video, audio = first_stream(probe, "video"), first_stream(probe, "audio")
    if video is None:
        return None

    codec = video.get("codec_name")
    ten_bit = "10" in (video.get("pix_fmt") or "")
    copy_picture = unwrap is None and (
        (codec == "h264" and not ten_bit)
        or codec == "hevc"
        or (codec == "av1" and plays_av1)
    )  # fmt: skip
    copy_sound = audio is None or audio.get("codec_name") in ("aac", "mp3", "ac3", "eac3", "alac")
    right_container = "mp4" in probe["format"].get("format_name", "")
    right_tag = codec != "hevc" or video.get("codec_tag_string") == "hvc1"  # Apple won't open "hev1"

    if copy_picture and copy_sound and right_container and right_tag:
        return None

    arguments = ["-map", "0:v:0", "-map", "0:a:0?", "-map", "0:s?", "-c:s", "mov_text"]
    if copy_picture:
        arguments += ["-c:v", "copy"]
        if codec == "hevc":
            arguments += ["-tag:v", "hvc1"]
    else:
        arguments += ["-vf", unwrap] if unwrap else []
        arguments += hevc_encoding(probe, video, ten_bit)
    arguments += ["-c:a", "copy"] if copy_sound else ["-c:a", "aac", "-b:a", "192k"]
    return arguments


def hevc_encoding(probe: dict, video: dict, ten_bit: bool) -> list:
    """HEVC at a little above the source's bit rate, so the second encode isn't visible."""
    bit_rate = int(video.get("bit_rate") or probe["format"].get("bit_rate") or 20_000_000)
    top, _, bottom = (video.get("avg_frame_rate") or "30/1").partition("/")
    frame_rate = float(top) / float(bottom or 1) if float(bottom or 1) else 30.0
    if ON_MAC:
        encoder = ["-c:v", "hevc_videotoolbox", "-allow_sw", "1"]
        ten_bit_format = "p010le"
    else:
        encoder = ["-c:v", "libx265", "-preset", "fast", "-x265-params", "log-level=error"]
        ten_bit_format = "yuv420p10le"
    arguments = encoder + ["-tag:v", "hvc1", "-b:v", str(int(bit_rate * 1.25))]
    # A keyframe every two seconds keeps scrubbing quick.
    arguments += ["-g", str(max(1, round(frame_rate * 2)))]
    if ten_bit:
        arguments += ["-profile:v", "main10", "-pix_fmt", ten_bit_format]
    else:
        arguments += ["-pix_fmt", "yuv420p"]
    for option, key in (("-color_primaries", "color_primaries"), ("-color_trc", "color_transfer"), ("-colorspace", "color_space")):
        if video.get(key) not in (None, "unknown", "reserved"):
            arguments += [option, video[key]]
    return arguments


def explain(errors: list) -> str:
    """Turns yt-dlp's last error into something worth reading in a headset."""
    if not errors:
        return "yt-dlp stopped without saying why. Try updating it: brew upgrade yt-dlp"
    # "ERROR: [youtube] dQw4w9WgXcQ: Video unavailable" -> "Video unavailable"
    message = re.sub(r"^ERROR:\s*(\[[^\]]+\]\s*)?([\w-]{11}:\s*)?", "", errors[-1]).strip()
    if "not a bot" in message:
        return "YouTube wants proof that your Mac isn't a bot. Leave it an hour, then try again."
    if "DRM" in message:
        return "This video is copy-protected (DRM), so it can't be saved."
    if re.search(r"HTTP Error 403|Requested format is not available|Unable to extract|nsig|player response", message):
        return f"YouTube changed something yt-dlp relies on. Update it with: brew upgrade yt-dlp ({message})"
    # The rest of yt-dlp's text is advice for people typing commands.
    return re.split(r"\s*(?:Use --|See  ?https|Confirm you are on the latest|please report)", message)[0]


# MARK: Pairing


class WrongCode(Exception):
    pass


class PairingClosed(Exception):
    pass


class Pairing:
    """Swaps the code shown on the Mac for a token the headset keeps. Only token hashes are stored."""

    ATTEMPTS = 5  # wrong codes before the Mac shows a new one
    LIMIT = 20  # and before it stops listening to whoever sent them, or they could guess until one fits

    def __init__(self, path: Path, code: Optional[str] = None, delay: float = 1.0):
        self.path = path
        self.delay = delay
        self.lock = threading.Lock()
        self.code = code or self._new_code()
        self.failures: "collections.Counter[str]" = collections.Counter()  # by network address
        try:
            self.devices = json.loads(path.read_text())
        except (OSError, ValueError):
            self.devices = {}

    @staticmethod
    def _new_code() -> str:
        return f"{secrets.randbelow(1_000_000):06}"

    def pair(self, code: str, device: str, address: str) -> str:
        with self.lock:  # one guess at a time, each wrong one slow
            if self.failures[address] >= self.LIMIT:
                raise PairingClosed
            digits = "".join(str(unicodedata.decimal(digit)) for digit in re.findall(r"\d", code))  # ١ is 1 too
            if not hmac.compare_digest(digits, self.code):
                time.sleep(self.delay)
                self.failures[address] += 1
                if self.failures[address] == self.LIMIT:
                    log(f"Too many wrong codes from {address}. To pair it, stop the companion and start it again.")
                if sum(self.failures.values()) % self.ATTEMPTS == 0:
                    self.code = self._new_code()
                    log(f"Too many wrong codes. The new pairing code is {pretty(self.code)}")
                raise WrongCode
            token = secrets.token_urlsafe(32)
            del self.failures[address]
            self.devices[self._hash(token)] = {"name": device[:80], "paired": date.today().isoformat()}
            write_privately(self.path, json.dumps(self.devices, indent=2))
            return token

    def accepts(self, token: Optional[str]) -> bool:
        return bool(token) and self._hash(token) in self.devices

    @staticmethod
    def _hash(token: str) -> str:
        return hashlib.sha256(token.encode()).hexdigest()


def write_privately(path: Path, text: str) -> None:
    """Writes a file only this user can read, all at once, so a crash can't leave half of it."""
    path.parent.mkdir(parents=True, exist_ok=True)
    draft = path.with_name(path.name + ".new")
    with open(os.open(draft, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as file:
        file.write(text)
    draft.replace(path)


def pretty(code: str) -> str:
    return f"{code[:3]} {code[3:]}"


# MARK: HTTP


class Handler(BaseHTTPRequestHandler):
    """The small API the headset talks to. `server` carries the queue, the pairing and the Mac's name."""

    protocol_version = "HTTP/1.1"
    timeout = 120
    server: "CompanionServer"

    def do_GET(self) -> None:
        self._route("GET")

    def do_HEAD(self) -> None:
        self._route("GET")

    def do_POST(self) -> None:
        self._route("POST")

    def do_DELETE(self) -> None:
        self._route("DELETE")

    def _route(self, method: str) -> None:
        body = self._read_body()
        if body is None:
            return
        if not is_local_address(self.headers.get("Host", "")):
            return self._fail(HTTPStatus.FORBIDDEN, "bad_request", "Use this Mac's own name or IP address.")
        parts = [part for part in urllib.parse.urlsplit(self.path).path.split("/") if part]
        if (method, parts) == ("GET", ["v1", "hello"]):
            return self._send_json({"version": API_VERSION, "name": self.server.name})
        if (method, parts) == ("POST", ["v1", "pair"]):
            return self._pair(body)
        if not self.server.pairing.accepts(self.headers.get(TOKEN_HEADER)):
            return self._fail(HTTPStatus.UNAUTHORIZED, "not_paired", "Pair this headset with your Mac again.")
        if (method, parts) == ("POST", ["v1", "jobs"]):
            return self._create_job(body)
        if parts[:2] == ["v1", "jobs"] and len(parts) in (3, 4):
            job = self.server.jobs.get(parts[2])
            if job is None:
                return self._fail(HTTPStatus.NOT_FOUND, "no_such_job", "The Mac no longer has this download.")
            action = (method, *parts[3:])
            if action == ("GET",):
                return self._send_json(job.as_dict())
            if action == ("DELETE",):
                self.server.jobs.remove(job.id)
                return self._send_json({})
            if action == ("GET", "media") and job.state == "ready":
                if self.command == "GET":
                    log(f"Sending    {job.video['title']}")
                with awake():
                    return self._send_file(job.media_path, "video/mp4")
            if action == ("GET", "thumbnail") and job.thumbnail_path.exists():
                return self._send_file(job.thumbnail_path, "image/jpeg")
        self._fail(HTTPStatus.NOT_FOUND, "not_found", "There's nothing here.")

    def _read_body(self) -> Optional[dict]:
        length = self.headers.get("Content-Length", "0")
        if not length.isdigit() or int(length) > 65536:
            self.close_connection = True
            self._fail(HTTPStatus.REQUEST_ENTITY_TOO_LARGE, "bad_request", "That request is too large.")
            return None
        raw = self.rfile.read(int(length))
        if self.command != "POST":
            return {}
        try:
            # Insisting on JSON also stops web pages from posting here behind the user's back.
            if self.headers.get_content_type() != "application/json":
                raise ValueError
            body = json.loads(raw)
            if not isinstance(body, dict):
                raise ValueError
            return body
        except ValueError:
            self._fail(HTTPStatus.BAD_REQUEST, "bad_request", "Expected a JSON object.")
            return None

    def _pair(self, body: dict) -> None:
        try:
            code, device = str(body.get("code", "")), str(body.get("device", "Vision Pro"))
            token = self.server.pairing.pair(code, device, self.client_address[0])
        except WrongCode:
            return self._fail(HTTPStatus.FORBIDDEN, "wrong_code", "That code doesn't match the one on your Mac.")
        except PairingClosed:
            message = "That's too many wrong codes. Stop the companion on your Mac and start it again for a new one."
            return self._fail(HTTPStatus.FORBIDDEN, "pairing_closed", message)
        log(f"Paired with {body.get('device', 'Vision Pro')}")
        self._send_json({"token": token, "name": self.server.name})

    def _create_job(self, body: dict) -> None:
        video_id, height, captions = body.get("video_id"), body.get("max_height", 1080), body.get("captions")
        if not isinstance(video_id, str) or not VIDEO_ID.fullmatch(video_id):
            return self._fail(HTTPStatus.BAD_REQUEST, "bad_request", "That isn't a YouTube video.")
        if height not in HEIGHTS:
            return self._fail(HTTPStatus.BAD_REQUEST, "bad_request", "That quality isn't available.")
        if captions is not None and not (isinstance(captions, str) and LANGUAGE.fullmatch(captions)):
            return self._fail(HTTPStatus.BAD_REQUEST, "bad_request", "That caption language isn't valid.")
        job = self.server.jobs.submit(
            video_id=video_id,
            max_height=height,
            captions=captions,
            plays_av1=body.get("plays_av1") is True,
            wants_segments=body.get("wants_segments") is True,
        )
        self._send_json(job.as_dict(), HTTPStatus.CREATED)

    # Replies

    def _send_json(self, value: dict, status: HTTPStatus = HTTPStatus.OK) -> None:
        data = json.dumps(value).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    def _fail(self, status: HTTPStatus, code: str, message: str) -> None:
        self._send_json({"error": code, "message": message}, status)

    def _send_file(self, path: Path, content_type: str) -> None:
        """Sends a file, or the rest of one, so an interrupted copy picks up where it stopped."""
        with path.open("rb") as file:
            details = os.fstat(file.fileno())
            size = details.st_size
            tag = f'"{size:x}-{details.st_mtime_ns:x}"'
            requested = self.headers.get("Range")
            if self.headers.get("If-Range", tag) != tag:
                requested = None  # it changed since they started, so they need all of it
            span = byte_range(requested, size)
            if span is None:
                self.send_response(HTTPStatus.REQUESTED_RANGE_NOT_SATISFIABLE)
                self.send_header("Content-Range", f"bytes */{size}")
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            start, end = span
            partial = requested is not None and (start, end) != (0, size)
            self.send_response(HTTPStatus.PARTIAL_CONTENT if partial else HTTPStatus.OK)
            if partial:
                self.send_header("Content-Range", f"bytes {start}-{end - 1}/{size}")
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(end - start))
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("ETag", tag)
            self.end_headers()
            if self.command == "HEAD":
                return
            file.seek(start)
            remaining = end - start
            while remaining:
                chunk = file.read(min(1 << 20, remaining))
                if not chunk:
                    self.close_connection = True
                    return
                self.wfile.write(chunk)
                remaining -= len(chunk)

    def log_message(self, *_) -> None:
        pass  # the job log says what matters

    def handle(self) -> None:
        try:
            super().handle()
        except (ConnectionError, TimeoutError):
            pass  # the headset came off, or walked out of range


def is_local_address(host: str) -> bool:
    """Whether a Host header names this Mac the way a headset does: "my-mac.local", "my-mac" or an IP address.

    A web page can point a domain of its own at this Mac to get around the browser's rules, but its
    requests still carry that domain's name.
    """
    try:
        name = (urllib.parse.urlsplit(f"//{host}").hostname or "").rstrip(".")
    except ValueError:
        return False
    try:
        ipaddress.ip_address(name.partition("%")[0])
    except ValueError:
        return bool(name) and ("." not in name or name.endswith(".local"))
    return True


def byte_range(header: Optional[str], size: int) -> Optional[tuple]:
    """Resolves a Range header to (start, end). None means it can't be satisfied."""
    match = re.fullmatch(r"bytes=(\d*)-(\d*)", header or "")
    if match is None or match.group() == "bytes=-":
        return 0, size  # absent, or a form we don't support: send everything, which HTTP allows
    first, last = match.groups()
    if not first:
        return (max(0, size - int(last)), size) if int(last) else None
    start = int(first)
    end = min(int(last) + 1, size) if last else size
    return (start, end) if start < size and start < end else None


class CompanionServer(ThreadingHTTPServer):
    daemon_threads = True
    jobs: JobQueue  # set before the first request is served

    def __init__(self, address: tuple, name: str, pairing: Pairing):
        super().__init__(address, Handler)
        self.name, self.pairing = name, pairing


# MARK: Starting up


def local_hostname() -> str:
    if ON_MAC:
        result = subprocess.run(["scutil", "--get", "LocalHostName"], capture_output=True, text=True)
        if result.returncode == 0:
            return f"{result.stdout.strip()}.local"
    name = socket.gethostname()
    return name if "." in name else f"{name}.local"


def advertise(name: str, hostname: str, port: int) -> Optional[subprocess.Popen]:
    """Announces the companion with Bonjour so the headset can find it without typing an address."""
    if not ON_MAC:
        return None
    return run_alongside(["dns-sd", "-R", name, SERVICE_TYPE, "local", str(port), f"host={hostname}", f"port={port}"])


def run_alongside(command: list) -> subprocess.Popen:
    """Keeps a program running for as long as this one lives, even if this one crashes or is forced to quit.

    The shell around it waits on a pipe from here, and that closes in every case. The program itself may stop sooner:
    dns-sd does when macOS restarts its Bonjour service.
    """
    script = 'while :; do "$@"; sleep 5; done & read -r _; kill 0'
    return subprocess.Popen(
        ["/bin/sh", "-c", script, "sh", *command], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL, start_new_session=True)


def data_folder() -> Path:
    if ON_MAC:
        return Path.home() / "Library/Application Support/ReVision Companion"
    return Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share")) / "revision-companion"


def age_in_days(version: str) -> Optional[int]:
    """yt-dlp versions are dates, such as 2026.12.12."""
    try:
        year, month, day = (int(part) for part in version.split(".")[:3])
        return (date.today() - date(year, month, day)).days
    except ValueError:
        return None


def main() -> int:
    parser = argparse.ArgumentParser(description="Downloads videos for ReVision on Apple Vision Pro.")
    parser.add_argument("--port", type=int, default=DEFAULT_PORT, help=f"port to listen on (default {DEFAULT_PORT})")
    options = parser.parse_args()
    sys.stdout.reconfigure(line_buffering=True)  # so a log file keeps up when there's no Terminal window

    tools = {name: find_tool(name) for name in TOOLS}
    missing = sorted({TOOLS[name] for name, path in tools.items() if path is None})
    if missing:
        print(f"ReVision Companion needs {' and '.join(missing)}. Install with:\n\n    brew install {' '.join(missing)}\n")
        return 1

    folder = data_folder()
    hostname = local_hostname()
    name = hostname[: -len(".local")] if hostname.endswith(".local") else hostname
    downloader = Downloader(ytdlp=tools["yt-dlp"], ffmpeg=tools["ffmpeg"], ffprobe=tools["ffprobe"])
    pairing = Pairing(folder / "devices.json")
    try:
        server = CompanionServer(("0.0.0.0", options.port), name, pairing)
    except OSError as error:
        print(f"Couldn't start on port {options.port}: {error}. Is the companion already running?")
        return 1
    # Opening the queue clears away half-finished downloads. Until the port is ours, they could be another copy's.
    server.jobs = JobQueue(folder / "jobs", downloader)

    print(
        f"""
  ReVision Companion

    Mac            {hostname}:{options.port}
    Pairing code   {pretty(pairing.code)}

  On your Vision Pro, open ReVision, go to Settings, and type the code.
  Leave this window open while videos download. Press Control-C to stop.
"""
    )
    version = subprocess.run([tools["yt-dlp"], "--version"], capture_output=True, text=True).stdout.strip()
    days = age_in_days(version)
    if days is not None and days > 45:
        print(f"  yt-dlp is {days} days old. If downloads fail, run: brew upgrade yt-dlp\n")

    announcement = advertise(name, hostname, options.port)
    for ending in (signal.SIGTERM, signal.SIGHUP):  # the second is what closing the Terminal window sends
        if signal.getsignal(ending) is not signal.SIG_IGN:  # nohup asks to outlive the window
            signal.signal(ending, lambda *_: sys.exit(0))
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print()
    finally:
        server.jobs.stop_all()
        if announcement:
            announcement.communicate()  # closes the pipe it waits on
    return 0


if __name__ == "__main__":
    sys.exit(main())
