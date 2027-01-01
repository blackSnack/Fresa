#!/usr/bin/env python3
"""Generate the reproducible dual-track sine-tone marker MKV for #356 E2E.

Tracks:
  - Track 1 (index 1, AAC 48kHz mono):
      [1s, 3s) = 440 Hz, [4s, 6s) = 880 Hz, [7s, 9s) = 1320 Hz
  - Track 2 (index 2, AAC 48kHz mono):
      [1s, 3s) = 660 Hz, [4s, 6s) = 440 Hz, [7s, 9s) = 880 Hz

Usage:
  python tool/fixtures/generate_issue356_marker_mkv.py --output <path/to/marker_dual_356.mkv>
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import subprocess
import sys


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def generate_marker_mkv(output_path: str) -> dict[str, object]:
    out_dir = os.path.dirname(os.path.abspath(output_path))
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)

    t1 = (
        "aevalsrc='if(between(t,1,3),0.8*sin(2*PI*440*t),"
        "if(between(t,4,6),0.8*sin(2*PI*880*t),"
        "if(between(t,7,9),0.8*sin(2*PI*1320*t),0)))':s=16000:d=10"
    )
    t2 = (
        "aevalsrc='if(between(t,1,3),0.8*sin(2*PI*660*t),"
        "if(between(t,4,6),0.8*sin(2*PI*440*t),"
        "if(between(t,7,9),0.8*sin(2*PI*880*t),0)))':s=16000:d=10"
    )
    cmd = [
        "ffmpeg",
        "-nostdin",
        "-y",
        "-v",
        "error",
        "-f",
        "lavfi",
        "-i",
        "color=c=black:s=160x120:r=10:d=10",
        "-f",
        "lavfi",
        "-i",
        t1,
        "-f",
        "lavfi",
        "-i",
        t2,
        "-map",
        "0:v",
        "-map",
        "1:a",
        "-map",
        "2:a",
        "-c:v",
        "mpeg4",
        "-q:v",
        "10",
        "-c:a",
        "aac",
        "-ar",
        "48000",
        "-b:a",
        "64k",
        output_path,
    ]
    subprocess.run(cmd, check=True)

    size_bytes = os.path.getsize(output_path)
    digest = sha256_file(output_path)

    probe_cmd = [
        "ffprobe",
        "-v",
        "error",
        "-show_entries",
        "stream=index,codec_type,codec_name,sample_rate,channels",
        "-show_entries",
        "format=duration,size",
        "-of",
        "json",
        output_path,
    ]
    probe_raw = subprocess.check_output(probe_cmd, text=True)
    probe = json.loads(probe_raw)
    audio_streams = [
        s for s in probe.get("streams", []) if s.get("codec_type") == "audio"
    ]
    if len(audio_streams) != 2:
        raise RuntimeError(f"Expected 2 audio streams, got {len(audio_streams)}")

    return {
        "path": os.path.abspath(output_path),
        "bytes": size_bytes,
        "sha256": digest,
        "duration": probe.get("format", {}).get("duration"),
        "audio_streams": len(audio_streams),
        "ffmpeg_cmd": " ".join(cmd),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--output",
        required=True,
        help="Destination path for generated marker_dual_356.mkv",
    )
    args = parser.parse_args()
    meta = generate_marker_mkv(args.output)
    print(json.dumps(meta, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
