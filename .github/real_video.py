"""One-off check with the real YouTube: saves the ten-second clip the youtube-dl project made for its own tests."""

import http.client
import json
import re
import subprocess
import sys
import tempfile
import time

PORT = 8799
companion = subprocess.Popen([sys.executable, "companion/revision_companion.py", "--port", str(PORT)], stdout=subprocess.PIPE, text=True)
said = ""
while "Press Control-C" not in said:
    said += companion.stdout.readline()
token = None


def ask(method, path, body=None):
    connection = http.client.HTTPConnection("127.0.0.1", PORT, timeout=60)
    headers = {"Content-Type": "application/json", **({"X-ReVision-Token": token} if token else {})}
    connection.request(method, path, json.dumps(body) if body else None, headers)
    reply = connection.getresponse()
    return reply, reply.read()


token = json.loads(ask("POST", "/v1/pair", {"code": re.search(r"Pairing code +(\d{3} \d{3})", said).group(1)})[1])["token"]
wanted = {"video_id": "BaW_jenozKc", "max_height": 1080, "captions": "en", "wants_segments": True, "plays_av1": True}
job = json.loads(ask("POST", "/v1/jobs", wanted)[1])
states = []
deadline = time.time() + 150
while job["state"] not in ("ready", "failed") and time.time() < deadline:
    if not states or states[-1] != job["state"]:
        states.append(job["state"])
    time.sleep(0.5)
    job = json.loads(ask("GET", f"/v1/jobs/{job['id']}")[1])
print("went through", states)
print(json.dumps(job, indent=2, ensure_ascii=False))
if job["state"] == "ready":
    reply, media = ask("GET", f"/v1/jobs/{job['id']}/media")
    with tempfile.NamedTemporaryFile(suffix=".mp4") as file:
        file.write(media)
        file.flush()
        show = "stream=codec_type,codec_name,codec_tag_string,width,height:stream_tags=language"
        subprocess.run(["ffprobe", "-v", "error", "-show_entries", show, "-of", "compact", file.name])
    print("arrived whole:", len(media) == job["media"]["bytes"], "| thumbnail:", ask("GET", f"/v1/jobs/{job['id']}/thumbnail")[0].status)
companion.terminate()
print("the companion ended with", companion.wait(20))
