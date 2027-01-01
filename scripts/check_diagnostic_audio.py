"""Verify the bundled PCM tone and the embedded stereo AAC test video."""
from array import array
import json
from pathlib import Path
import subprocess as sp
import sys

resources = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("app/Resources")
for suffix, codec in (("wav", "pcm_s16le"), ("mov", "aac")):
    path = resources / f"audio-check.{suffix}"
    info = json.loads(sp.check_output([
        "ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", path
    ]))
    audio = [stream for stream in info["streams"] if stream["codec_type"] == "audio"]
    video = [stream for stream in info["streams"] if stream["codec_type"] == "video"]
    if (len(audio) != 1 or audio[0]["codec_name"] != codec or audio[0]["channels"] != 2
            or len(video) != (suffix == "mov") or not 5.9 <= float(info["format"]["duration"]) <= 6.1):
        raise SystemExit(f"Unexpected audio diagnostics tracks in {path}")
    samples = array("h", sp.check_output([
        "ffmpeg", "-v", "error", "-i", path, "-map", "0:a:0", "-f", "s16le", "-"
    ]))
    if sys.byteorder == "big":
        samples.byteswap()
    if not 200 <= max(map(abs, samples), default=0) <= 2300:
        raise SystemExit(f"Expected a quiet, audible test tone in {path}")
    print(f"Verified stereo {codec} in {path}")
