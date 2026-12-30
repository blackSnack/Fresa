#!/usr/bin/env python3
"""Zero-lag timestamp recorder and frame extractor for A.3 subtitle layout E2E (Ref #313).

Why this replaces synchronous `xcrun simctl io screenshot` inside the stdout read loop:
- In Run 52715042312 (A.3), `xcrun simctl io screenshot` lagged tens of seconds behind
  Dart's `ECHO_SIM_SHOT:` markers under `macos-15-intel` load, causing `sim_05` to land
  mid-rotation and `sim_06..sim_10` to capture SpringBoard after `All tests passed!`.
- Recording wall-clock timestamps on stdout arrival has zero IPC lag (<1ms) and never
  blocks the test pipe or perturbs the 3s fullscreen `_hideTimer`.
- After `simctl io recordVideo` finishes flushing `ios_layout_session.mp4`, extracting
  each frame anchored to `video_duration - (rec_stop_epoch - shot_epoch)` maps every
  `ECHO_SIM_SHOT:` marker cleanly onto its real foreground Simulator frame.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import time
from typing import Any, Callable, Dict, List, Optional, Tuple

SHOT_PREFIX = "ECHO_SIM_SHOT: "
REC_START_MARKER = "ECHO_SIM_REC_START"
REC_STOP_MARKER = "ECHO_SIM_REC_STOP"
DURATION_RE = re.compile(r"Duration:\s*(\d+):(\d+):(\d+(?:\.\d+)?)")
SAFE_SHOT_RE = re.compile(r"^[A-Za-z0-9._-]+\.png$")


def parse_shot_name(line: str) -> Optional[str]:
    idx = line.find(SHOT_PREFIX)
    if idx < 0:
        return None
    name = line[idx + len(SHOT_PREFIX):].strip().split()[0] if line[idx + len(SHOT_PREFIX):].strip() else ""
    if not name or not SAFE_SHOT_RE.match(name):
        return None
    return name


def parse_ffmpeg_duration_sec(stderr_text: str) -> Optional[float]:
    m = DURATION_RE.search(stderr_text or "")
    if not m:
        return None
    hours = int(m.group(1))
    minutes = int(m.group(2))
    seconds = float(m.group(3))
    total = hours * 3600.0 + minutes * 60.0 + seconds
    return total if total > 0.0 else None


def compute_video_offset_sec(
    *,
    shot_epoch: float,
    rec_start_epoch: float,
    rec_stop_epoch: float,
    video_duration_sec: float,
) -> float:
    """Anchor frame offset from the flushed video end to absorb recorder startup lag."""
    if video_duration_sec <= 0.0:
        return 0.0
    max_off = max(0.0, video_duration_sec - 0.1)
    if rec_stop_epoch >= shot_epoch and rec_stop_epoch > rec_start_epoch:
        offset = video_duration_sec - (rec_stop_epoch - shot_epoch)
    else:
        offset = shot_epoch - rec_start_epoch
    return round(max(0.0, min(max_off, offset)), 3)


def probe_video_duration_sec(ffmpeg_bin: str, video_path: str) -> float:
    res = subprocess.run(
        [ffmpeg_bin, "-hide_banner", "-i", video_path],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        timeout=30,
    )
    dur = parse_ffmpeg_duration_sec((res.stderr or "") + "\n" + (res.stdout or ""))
    if dur is None:
        raise RuntimeError(f"Could not parse video duration from {ffmpeg_bin} -i {video_path}")
    return dur


def watch_stream(
    *,
    meta_json_path: str,
    start_cmd: Optional[str] = None,
    stop_cmd: Optional[str] = None,
    in_stream: Any = None,
    out_stream: Any = None,
    clock: Callable[[], float] = time.time,
    shell_runner: Callable[[str], int] = lambda c: subprocess.call(["bash", "-c", c]),
) -> Dict[str, Any]:
    src = sys.stdin if in_stream is None else in_stream
    dst = sys.stdout if out_stream is None else out_stream
    meta: Dict[str, Any] = {
        "rec_start_epoch": None,
        "rec_stop_epoch": None,
        "shots": [],
    }
    started = False
    stopped = False
    for raw in src:
        dst.write(raw)
        dst.flush()
        if not started and REC_START_MARKER in raw:
            started = True
            if start_cmd:
                shell_runner(start_cmd)
            meta["rec_start_epoch"] = round(clock(), 3)
        shot_name = parse_shot_name(raw)
        if shot_name is not None:
            meta["shots"].append({"name": shot_name, "epoch": round(clock(), 3)})
        if not stopped and REC_STOP_MARKER in raw:
            stopped = True
            meta["rec_stop_epoch"] = round(clock(), 3)
            if stop_cmd:
                shell_runner(stop_cmd)

    parent = os.path.dirname(os.path.abspath(meta_json_path))
    if parent:
        os.makedirs(parent, exist_ok=True)
    with open(meta_json_path, "w", encoding="utf-8") as fh:
        json.dump(meta, fh, indent=2)
    return meta


def extract_frames(
    *,
    ffmpeg_bin: str,
    video_path: str,
    meta_json_path: str,
    out_dir: str,
    duration_override: Optional[float] = None,
) -> Dict[str, Any]:
    with open(meta_json_path, encoding="utf-8") as fh:
        meta = json.load(fh)
    shots = meta.get("shots") or []
    rec_start = float(meta.get("rec_start_epoch") or 0.0)
    rec_stop = float(meta.get("rec_stop_epoch") or 0.0)
    duration = duration_override if duration_override is not None else probe_video_duration_sec(ffmpeg_bin, video_path)
    os.makedirs(out_dir, exist_ok=True)

    extracted: List[Dict[str, Any]] = []
    errors: List[str] = []
    for item in shots:
        name = item["name"]
        epoch = float(item["epoch"])
        offset = compute_video_offset_sec(
            shot_epoch=epoch,
            rec_start_epoch=rec_start,
            rec_stop_epoch=rec_stop,
            video_duration_sec=duration,
        )
        out_path = os.path.join(out_dir, f"sim_{name}")
        res = subprocess.run(
            [
                ffmpeg_bin,
                "-y",
                "-v",
                "error",
                "-ss",
                f"{offset:.3f}",
                "-i",
                video_path,
                "-frames:v",
                "1",
                out_path,
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=30,
        )
        size = os.path.getsize(out_path) if os.path.isfile(out_path) else 0
        if res.returncode != 0 or size < 256:
            errors.append(f"failed extracting sim_{name} at {offset:.3f}s (rc={res.returncode}, bytes={size})")
        extracted.append({"name": f"sim_{name}", "epoch": epoch, "offset_sec": offset, "bytes": size})

    report = {
        "video_path": video_path,
        "video_duration_sec": round(duration, 3),
        "rec_start_epoch": rec_start,
        "rec_stop_epoch": rec_stop,
        "extracted": extracted,
        "errors": errors,
    }
    report_path = os.path.join(out_dir, "sim_shots_extracted.json")
    with open(report_path, "w", encoding="utf-8") as fh:
        json.dump(report, fh, indent=2)
    return report


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(prog="extract_layout_shots.py")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_watch = sub.add_parser("watch")
    p_watch.add_argument("--meta-json", required=True)
    p_watch.add_argument("--start-cmd", default="")
    p_watch.add_argument("--stop-cmd", default="")

    p_ext = sub.add_parser("extract")
    p_ext.add_argument("--ffmpeg", required=True)
    p_ext.add_argument("--video", required=True)
    p_ext.add_argument("--meta-json", required=True)
    p_ext.add_argument("--out-dir", required=True)

    args = parser.parse_args(argv)
    if args.cmd == "watch":
        watch_stream(
            meta_json_path=args.meta_json,
            start_cmd=args.start_cmd or None,
            stop_cmd=args.stop_cmd or None,
        )
        return 0
    if args.cmd == "extract":
        report = extract_frames(
            ffmpeg_bin=args.ffmpeg,
            video_path=args.video,
            meta_json_path=args.meta_json,
            out_dir=args.out_dir,
        )
        if report["errors"] or len(report["extracted"]) == 0:
            for err in report["errors"]:
                print(f"[LAYOUT_SHOTS] ERROR: {err}", file=sys.stderr)
            return 1
        print(f"[LAYOUT_SHOTS] extracted {len(report['extracted'])} frames (video={report['video_duration_sec']}s)")
        return 0
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
