#!/usr/bin/env python3
"""Reproducible ground-truth multi-container playback-sync fixture builder (#263).

Synthesizes legal English speech via real OS TTS (Windows SAPI `System.Speech`,
macOS `say`, or Linux `espeak-ng`/`espeak`; never fake sine-wave speech), trims
each utterance to its exact acoustic speech onset (+/-10 ms at -38.4 dBFS RMS),
and muxes a compact test suite covering:
  - f1_dual_speech_short.mkv    (~42s, dual distinct-rhythm real-speech tracks)
  - f2a_nonzero_pts_short.mkv   (~42s, container output_ts_offset=+2.5s)
  - f2b_editlist_short.mp4      (~43.8s, MP4 elst audio +1.78s vs video 0.0s)
  - f2c_mkv_audio_offset1800.mkv (~43.8s, MKV audio +1.80s vs video 0.0s)
  - f2d_mpegts_pts10s.ts        (~42s, MPEG-TS PCR/PTS ~10.0s)
  - f2f_mkv_audio_neg1500.mkv   (~43.5s, MKV video +1.50s, audio 0.0s)
  - f3_hold_bgm_soft_short.mkv  (~42s, -12dB BGM + 280ms soft onset)
  - f5_ac3_51_center_bgm.mkv    (~42s, true 6-ch AC-3 5.1: FC=speech, FL/FR/BL/BR=BGM, LFE=80Hz)
  - edge_audio_only.m4a         (~42s, audio-only M4A container, no video track)
  - f4a_sparse_dual_210s.mkv    (210s >=3m sparse dual real-speech tracks)
  - f4b_sparse_nonzero_pts_210s.mkv (210s sparse +2.5s container PTS)
  - f4c_sparse_bgm_soft_210s.mkv    (210s sparse -12dB BGM + soft onsets)
  - f2e_sparse_elst1800_210s.mp4    (210s sparse MP4 elst +1.78s)
  - manifest.json               (exact ground-truth onset cues, SHA-256, ffprobe metadata)

Generated media is written strictly to `--out-dir` (temp/scratch) and MUST NEVER
be committed to git. Stdlib-only; requires `ffmpeg` and `ffprobe` on PATH.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import platform
import shutil
import struct
import subprocess
import tempfile
import wave
from pathlib import Path
from typing import Any, Dict, List, Tuple

SAMPLE_RATE = 16000

TRACK1_SENTENCES = [
    "The morning train arrived four minutes ahead of schedule at platform six.",
    "Please remember to turn off the porch light before locking the side door.",
    "She carefully folded the map and slipped it inside her canvas backpack.",
    "Heavy clouds drifted across the harbor while distant gulls circled the pier.",
    "If the projector refuses to connect, try switching the adapter cable first.",
    "We counted seventeen wooden benches along the shaded path beside the river.",
    "His notebook was filled with rough diagrams of gears, springs, and levers.",
    "The baker pulled two trays of warm sourdough loaves from the brick oven.",
    "After lunch, everyone gathered near the window to watch the sudden downpour.",
    "Make sure the thermostat drops to sixty-eight degrees once the room clears.",
    "A small brass compass rested on the corner of the weathered oak desk.",
    "They agreed to postpone the outdoor rehearsal until Friday afternoon.",
]

TRACK2_SENTENCES = [
    "Wait a moment, did anybody bring the extra batteries for the lantern?",
    "Tomorrow morning we need to inspect every window along the north hallway.",
    "Actually, the library closes thirty minutes earlier on winter Sundays.",
    "Hold on, let me double check the shipping number written on this folder.",
    "Nobody expected the mountain pass to reopen before late Tuesday evening.",
    "Could you pass the blue notebook resting beside the coffee grinder?",
    "Listen carefully to the rhythm because this second track has different timing.",
    "Several hikers stopped near the wooden bridge to refill their water bottles.",
]


def _sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1048576), b""):
            h.update(chunk)
    return h.hexdigest()


def detect_tts_backend() -> Tuple[str, List[str]]:
    sys_name = platform.system().lower()
    if sys_name == "windows":
        # Prefer Windows PowerShell 5.1 (`powershell.exe`) because
        # System.Speech is a .NET Framework assembly unavailable in pwsh 7+.
        ps = shutil.which("powershell") or shutil.which("pwsh")
        if ps is not None:
            probe = (
                "Add-Type -AssemblyName System.Speech; "
                "$s = New-Object System.Speech.Synthesis.SpeechSynthesizer; "
                "$s.GetInstalledVoices() | Where-Object { $_.Enabled } | "
                "ForEach-Object { $_.VoiceInfo.Name }; "
                "$s.Dispose()"
            )
            out = subprocess.check_output([ps, "-NoProfile", "-Command", probe], text=True)
            voices = [ln.strip() for ln in out.splitlines() if ln.strip()]
            en = [v for v in voices if any(k in v for k in ("Zira", "David", "Mark", "Hazel", "George", "English"))]
            if en or voices:
                return "windows_sapi", (en if en else voices)
            raise RuntimeError(
                "Windows SAPI (System.Speech) reported 0 enabled voices; "
                "refusing to substitute fake tones for real speech."
            )
    if sys_name == "darwin" and shutil.which("say"):
        out = subprocess.check_output(["say", "-v", "?"], text=True, stderr=subprocess.DEVNULL)
        voices = []
        for line in out.splitlines():
            if "en_" in line:
                name = line.split()[0].strip()
                if name and name not in voices:
                    voices.append(name)
        return "macos_say", (voices[:4] if voices else ["Samantha"])
    for bin_name in ("espeak-ng", "espeak"):
        if shutil.which(bin_name):
            return bin_name, ["en-us", "en-gb"]
    raise RuntimeError(
        "No real OS TTS backend found (expected Windows SAPI, macOS `say`, or `espeak-ng`/`espeak`)."
    )


def synthesize_batch(backend: str, items: List[Tuple[str, str, Path, int]]) -> None:
    if backend == "windows_sapi":
        ps = shutil.which("powershell") or shutil.which("pwsh")
        assert ps is not None
        with tempfile.NamedTemporaryFile("w", suffix=".json", encoding="utf-8", delete=False) as jf:
            json.dump(
                [{"text": t, "voice": v, "out": str(p), "rate": r} for t, v, p, r in items],
                jf,
                ensure_ascii=False,
            )
            spec_path = jf.name
        try:
            script = (
                "Add-Type -AssemblyName System.Speech; "
                f"$items = Get-Content -Raw -Encoding UTF8 '{spec_path}' | ConvertFrom-Json; "
                "$s = New-Object System.Speech.Synthesis.SpeechSynthesizer; "
                "$fmt = New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo("
                "16000, [System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen, "
                "[System.Speech.AudioFormat.AudioChannel]::Mono); "
                "foreach ($it in $items) { "
                "  try { $s.SelectVoice($it.voice) } catch {}; "
                "  $s.Rate = [int]$it.rate; "
                "  $s.SetOutputToWaveFile($it.out, $fmt); "
                "  $s.Speak($it.text); "
                "  $s.SetOutputToNull(); "
                "} "
                "$s.Dispose()"
            )
            subprocess.check_call([ps, "-NoProfile", "-Command", script])
        finally:
            try:
                os.unlink(spec_path)
            except OSError:
                pass
        return

    for text, voice, out_wav, _rate in items:
        if backend == "macos_say":
            with tempfile.NamedTemporaryFile(suffix=".aiff", delete=False) as tf:
                aiff_path = tf.name
            try:
                subprocess.check_call(["say", "-v", voice, "-o", aiff_path, text])
                subprocess.check_call([
                    "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
                    "-i", aiff_path, "-ar", "16000", "-ac", "1", "-c:a", "pcm_s16le",
                    str(out_wav),
                ])
            finally:
                try:
                    os.unlink(aiff_path)
                except OSError:
                    pass
        else:
            subprocess.check_call([backend, "-v", voice, "-w", str(out_wav), text])


def load_and_trim_wav(path: Path, peak_target: float = 0.78) -> List[float]:
    """Trims leading/trailing silence (< -38.4 dBFS) with 10 ms pre-onset guard."""
    with wave.open(str(path), "rb") as wf:
        assert wf.getframerate() == SAMPLE_RATE and wf.getnchannels() == 1
        raw = wf.readframes(wf.getnframes())
    n = len(raw) // 2
    samples = [v / 32768.0 for v in struct.unpack(f"<{n}h", raw)]
    win = SAMPLE_RATE // 100
    thresh = 0.012
    first_frame = 0
    for f in range(0, n, win):
        chunk = samples[f : f + win]
        if not chunk:
            break
        if math.sqrt(sum(x * x for x in chunk) / len(chunk)) >= thresh:
            first_frame = max(0, f - win)
            break
    last_frame = n
    for f in range(n - win, -1, -win):
        chunk = samples[f : f + win]
        if not chunk:
            continue
        if math.sqrt(sum(x * x for x in chunk) / len(chunk)) >= thresh:
            last_frame = min(n, f + 2 * win)
            break
    trimmed = samples[first_frame:last_frame]
    peak = max((abs(x) for x in trimmed), default=0.0)
    if peak < 0.015 or len(trimmed) < (SAMPLE_RATE // 2):
        raise RuntimeError(
            f"TTS utterance {path.name} failed acoustic sanity check "
            f"(peak={peak:.5f}, samples={len(trimmed)})"
        )
    gain = peak_target / peak
    trimmed = [x * gain for x in trimmed]
    return trimmed


def make_bgm_loop(seconds: int = 10) -> List[float]:
    total = SAMPLE_RATE * seconds
    chords = [
        (130.81, 196.00, 261.63, 329.63),
        (146.83, 220.00, 293.66, 349.23),
        (110.00, 164.81, 220.00, 261.63),
        (174.61, 220.00, 261.63, 349.23),
    ]
    out = [0.0] * total
    for i in range(total):
        t = i / SAMPLE_RATE
        chord = chords[int(t / 2.5) % len(chords)]
        beat = 0.72 + 0.28 * math.sin(2.0 * math.pi * 1.8 * t)
        out[i] = sum(math.sin(2.0 * math.pi * f * t) for f in chord) * 0.12 * beat
    rms = math.sqrt(sum(x * x for x in out) / len(out))
    scale = 0.20 / max(rms, 1e-6)
    return [x * scale for x in out]


def write_wav_float(path: Path, buf: List[float]) -> None:
    ints = [max(-32768, min(32767, int(round(x * 32767.0)))) for x in buf]
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(struct.pack(f"<{len(ints)}h", *ints))


def mix_track(
    duration_ms: int,
    placements: List[Tuple[int, List[float], float, int]],
    bgm_loop: List[float],
    bgm_gain: float,
) -> List[float]:
    total = (duration_ms * SAMPLE_RATE) // 1000
    buf = [0.0] * total
    if bgm_gain > 0.0:
        blen = len(bgm_loop)
        for i in range(total):
            buf[i] = bgm_loop[i % blen] * bgm_gain
    for start_ms, clip, gain, fade_in_ms in placements:
        off = (start_ms * SAMPLE_RATE) // 1000
        fade_samples = (fade_in_ms * SAMPLE_RATE) // 1000
        end = min(total, off + len(clip))
        for i in range(off, end):
            k = i - off
            env = 1.0
            if fade_samples > 0 and k < fade_samples:
                env = 0.125 + 0.875 * (k / float(fade_samples))
            buf[i] += clip[k] * gain * env
    return [max(-0.98, min(0.98, x)) for x in buf]


def ffprobe_info(path: Path) -> Dict[str, Any]:
    out = subprocess.check_output(
        ["ffprobe", "-v", "error", "-show_format", "-show_streams", "-of", "json", str(path)],
        text=True,
    )
    data = json.loads(out)
    fmt = data.get("format", {})
    streams = [
        {
            "index": s.get("index"),
            "codec_type": s.get("codec_type"),
            "codec_name": s.get("codec_name"),
            "channels": s.get("channels"),
            "start_time": s.get("start_time"),
            "duration": s.get("duration"),
            "tags": s.get("tags", {}),
        }
        for s in data.get("streams", [])
    ]
    return {
        "format_start_time": fmt.get("start_time"),
        "format_duration": fmt.get("duration"),
        "streams": streams,
    }


def mux_mkv(
    duration_sec: float,
    track1_wav: Path,
    track2_wav: Path,
    out_mkv: Path,
    output_ts_offset: float = 0.0,
) -> None:
    cmd = [
        "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
        "-f", "lavfi", "-i", f"color=c=0x161b22:s=320x180:r=5:d={duration_sec:.3f}",
        "-i", str(track1_wav),
        "-i", str(track2_wav),
        "-map", "0:v:0", "-map", "1:a:0", "-map", "2:a:0",
        "-c:v", "libx264", "-preset", "ultrafast", "-g", "10", "-pix_fmt", "yuv420p",
        "-c:a:0", "aac", "-b:a:0", "96k", "-ar:a:0", "48000",
        "-c:a:1", "aac", "-b:a:1", "96k", "-ar:a:1", "48000",
        "-metadata:s:a:0", "language=eng", "-metadata:s:a:0", "title=English Dialogue",
        "-disposition:a:0", "default",
        "-metadata:s:a:1", "language=fra", "-metadata:s:a:1", "title=Alternate Speech",
        "-disposition:a:1", "0",
    ]
    if output_ts_offset != 0.0:
        cmd.extend(["-output_ts_offset", f"{output_ts_offset:.3f}"])
    cmd.extend(["-shortest", str(out_mkv)])
    subprocess.check_call(cmd)


def main() -> int:
    ap = argparse.ArgumentParser(description="Build reproducible #263 playback-sync fixtures.")
    ap.add_argument("--out-dir", required=True, help="Output directory (temp/scratch, never commit)")
    args = ap.parse_args()
    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    if not shutil.which("ffmpeg") or not shutil.which("ffprobe"):
        raise RuntimeError("Both `ffmpeg` and `ffprobe` are required on PATH.")

    backend, voices = detect_tts_backend()
    v1 = voices[0]
    v2 = voices[1] if len(voices) > 1 else voices[0]
    bgm_loop = make_bgm_loop(10)

    with tempfile.TemporaryDirectory(prefix="fresa_263_sync_") as tmp_s:
        tmp = Path(tmp_s)
        synth_items: List[Tuple[str, str, Path, int]] = []
        t1_paths: List[Path] = []
        t2_paths: List[Path] = []
        for i, text in enumerate(TRACK1_SENTENCES):
            p = tmp / f"t1_{i}.wav"
            t1_paths.append(p)
            synth_items.append((text, v1, p, 1))
        for i, text in enumerate(TRACK2_SENTENCES):
            p = tmp / f"t2_{i}.wav"
            t2_paths.append(p)
            synth_items.append((text, v2, p, 0))
        synthesize_batch(backend, synth_items)

        t1_clips = [load_and_trim_wav(p, peak_target=0.78) for p in t1_paths]
        t2_clips = [load_and_trim_wav(p, peak_target=0.78) for p in t2_paths]

        # F1: Short dual-speech clean MKV (~42s)
        short_dur_ms = 42000
        f1_starts = [2200, 7400, 12100, 18600, 23200, 29800, 35100]
        f1_t1_placements = []
        f1_cues = []
        for idx, start_ms in enumerate(f1_starts):
            clip = t1_clips[idx]
            dur_ms = int(round(len(clip) * 1000.0 / SAMPLE_RATE))
            f1_t1_placements.append((start_ms, clip, 1.0, 0))
            f1_cues.append({
                "index": idx + 1,
                "startMs": start_ms,
                "endMs": start_ms + dur_ms,
                "text": TRACK1_SENTENCES[idx],
            })
        # Track 2: genuinely distinct clustered speech cadence (burst 0.4-11s,
        # silence 11-24s, burst 24-39s) so wrong-track control is authentic.
        f1_t2_starts = [400, 4100, 7700, 24400, 28100, 31900, 35700]
        f1_t2_placements = [(s, t2_clips[i % len(t2_clips)], 1.0, 0) for i, s in enumerate(f1_t2_starts)]

        f1_t1_wav = tmp / "f1_t1.wav"
        f1_t2_wav = tmp / "f1_t2.wav"
        write_wav_float(f1_t1_wav, mix_track(short_dur_ms, f1_t1_placements, bgm_loop, 0.03))
        write_wav_float(f1_t2_wav, mix_track(short_dur_ms, f1_t2_placements, bgm_loop, 0.03))

        f1_mkv = out_dir / "f1_dual_speech_short.mkv"
        mux_mkv(short_dur_ms / 1000.0, f1_t1_wav, f1_t2_wav, f1_mkv, output_ts_offset=0.0)

        # F2a: Non-zero container PTS (+2.5s on both video & audio)
        f2a_mkv = out_dir / "f2a_nonzero_pts_short.mkv"
        mux_mkv(short_dur_ms / 1000.0, f1_t1_wav, f1_t2_wav, f2a_mkv, output_ts_offset=2.5)

        # F2b: MP4 with real elst edit list (video 0.0s, audio +1.8s)
        f2b_mp4 = out_dir / "f2b_editlist_short.mp4"
        subprocess.check_call([
            "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", f"color=c=0x161b22:s=320x180:r=5:d={short_dur_ms / 1000.0 + 1.8:.3f}",
            "-itsoffset", "1.8", "-i", str(f1_t1_wav),
            "-itsoffset", "1.8", "-i", str(f1_t2_wav),
            "-map", "0:v:0", "-map", "1:a:0", "-map", "2:a:0",
            "-c:v", "libx264", "-preset", "ultrafast", "-g", "10", "-pix_fmt", "yuv420p",
            "-c:a:0", "aac", "-b:a:0", "96k", "-ar:a:0", "48000",
            "-c:a:1", "aac", "-b:a:1", "96k", "-ar:a:1", "48000",
            "-metadata:s:a:0", "language=eng", "-metadata:s:a:0", "title=English Dialogue",
            "-disposition:a:0", "default",
            "-metadata:s:a:1", "language=fra", "-metadata:s:a:1", "title=Alternate Speech",
            "-disposition:a:1", "0",
            "-movflags", "+faststart", str(f2b_mp4),
        ])

        # F2c: MKV with audio +1.8s relative to video
        f2c_mkv = out_dir / "f2c_mkv_audio_offset1800.mkv"
        subprocess.check_call([
            "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
            "-i", str(f1_mkv), "-itsoffset", "1.8", "-i", str(f1_mkv),
            "-map", "0:v:0", "-map", "1:a:0", "-map", "1:a:1", "-c", "copy", str(f2c_mkv),
        ])

        # F2d: MPEG-TS with PCR/PTS ~10.0s
        f2d_ts = out_dir / "f2d_mpegts_pts10s.ts"
        subprocess.check_call([
            "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
            "-i", str(f1_mkv), "-map", "0:v:0", "-map", "0:a:0",
            "-c", "copy", "-muxdelay", "0", "-output_ts_offset", "10.0", str(f2d_ts),
        ])

        # F2f: MKV with negative audio offset (audio 0.0s, video +1.5s)
        f2f_mkv = out_dir / "f2f_mkv_audio_neg1500.mkv"
        subprocess.check_call([
            "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
            "-i", str(f1_mkv), "-itsoffset", "-1.5", "-i", str(f1_mkv),
            "-map", "0:v:0", "-map", "1:a:0", "-map", "1:a:1", "-c", "copy", str(f2f_mkv),
        ])

        # F3: -12dB continuous BGM + 280ms soft gradual speech onsets
        f3_t1_placements = [(s, t1_clips[i], 0.72, 280) for i, s in enumerate(f1_starts)]
        f3_t1_wav = tmp / "f3_t1.wav"
        write_wav_float(f3_t1_wav, mix_track(short_dur_ms, f3_t1_placements, bgm_loop, 0.25))
        f3_mkv = out_dir / "f3_hold_bgm_soft_short.mkv"
        mux_mkv(short_dur_ms / 1000.0, f3_t1_wav, f1_t2_wav, f3_mkv, output_ts_offset=0.0)

        # F5: True 6-channel AC-3 5.1 (FC=real speech, FL/FR/BL/BR=BGM, LFE=80Hz)
        f5_ac3_mkv = out_dir / "f5_ac3_51_center_bgm.mkv"
        subprocess.check_call([
            "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
            "-i", str(f1_mkv),
            "-f", "lavfi", "-i", "sine=frequency=220:sample_rate=48000:duration=42",
            "-f", "lavfi", "-i", "sine=frequency=330:sample_rate=48000:duration=42",
            "-f", "lavfi", "-i", "sine=frequency=80:sample_rate=48000:duration=42",
            "-filter_complex",
            "[0:a:0]aresample=48000,pan=mono|c0=c0[fc];"
            "[1:a]volume=0.18[fl];[2:a]volume=0.18[fr];"
            "[3:a]volume=0.12[lfe];"
            "[1:a]volume=0.14[bl];[2:a]volume=0.14[br];"
            "[fl][fr][fc][lfe][bl][br]join=inputs=6:channel_layout=5.1[a51]",
            "-map", "0:v:0", "-map", "[a51]",
            "-c:v", "copy",
            "-c:a:0", "ac3", "-b:a:0", "448k", "-ac:a:0", "6", "-ar:a:0", "48000",
            "-metadata:s:a:0", "language=eng", "-metadata:s:a:0", "title=English 5.1 AC-3",
            str(f5_ac3_mkv),
        ])

        # Edge: audio-only M4A container (no video stream)
        edge_m4a = out_dir / "edge_audio_only.m4a"
        subprocess.check_call([
            "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
            "-i", str(f1_mkv), "-vn", "-map", "0:a:0", "-c", "copy", str(edge_m4a),
        ])

        # Sparse 210s (>= 3 min) fixtures
        sparse_dur_ms = 210000
        gap_pattern = [1100, 2900, 1400, 4200, 1800, 3500, 900, 5100, 2100, 1500, 3800]
        f4_t1_placements = []
        f4_cues = []
        cursor = 4000
        idx = 0
        while cursor < sparse_dur_ms - 6000:
            clip = t1_clips[idx % len(t1_clips)]
            dur_ms = int(round(len(clip) * 1000.0 / SAMPLE_RATE))
            f4_t1_placements.append((cursor, clip, 1.0, 0))
            f4_cues.append({
                "index": idx + 1,
                "startMs": cursor,
                "endMs": cursor + dur_ms,
                "text": TRACK1_SENTENCES[idx % len(TRACK1_SENTENCES)],
            })
            cursor += dur_ms + gap_pattern[idx % len(gap_pattern)]
            idx += 1

        t2_gaps = [2300, 900, 4700, 1600, 3100, 1200, 5400]
        f4_t2_placements = []
        c2 = 1500
        j = 0
        while c2 < sparse_dur_ms - 6000:
            clip = t2_clips[j % len(t2_clips)]
            dur_ms = int(round(len(clip) * 1000.0 / SAMPLE_RATE))
            f4_t2_placements.append((c2, clip, 1.0, 0))
            c2 += dur_ms + t2_gaps[j % len(t2_gaps)]
            j += 1

        f4_t1_wav = tmp / "f4_t1.wav"
        f4_t2_wav = tmp / "f4_t2.wav"
        write_wav_float(f4_t1_wav, mix_track(sparse_dur_ms, f4_t1_placements, bgm_loop, 0.04))
        write_wav_float(f4_t2_wav, mix_track(sparse_dur_ms, f4_t2_placements, bgm_loop, 0.04))

        f4a_mkv = out_dir / "f4a_sparse_dual_210s.mkv"
        mux_mkv(sparse_dur_ms / 1000.0, f4_t1_wav, f4_t2_wav, f4a_mkv, output_ts_offset=0.0)

        f4b_mkv = out_dir / "f4b_sparse_nonzero_pts_210s.mkv"
        mux_mkv(sparse_dur_ms / 1000.0, f4_t1_wav, f4_t2_wav, f4b_mkv, output_ts_offset=2.5)

        f4c_t1_wav = tmp / "f4c_t1.wav"
        write_wav_float(
            f4c_t1_wav,
            mix_track(sparse_dur_ms, [(s, c, 0.72, 280) for (s, c, _, _) in f4_t1_placements], bgm_loop, 0.25),
        )
        f4c_mkv = out_dir / "f4c_sparse_bgm_soft_210s.mkv"
        mux_mkv(sparse_dur_ms / 1000.0, f4c_t1_wav, f4_t2_wav, f4c_mkv, output_ts_offset=0.0)

        f2e_mp4 = out_dir / "f2e_sparse_elst1800_210s.mp4"
        subprocess.check_call([
            "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
            "-i", str(f4a_mkv), "-itsoffset", "1.8", "-i", str(f4a_mkv),
            "-map", "0:v:0", "-map", "1:a:0", "-map", "1:a:1",
            "-c", "copy", "-movflags", "+faststart", str(f2e_mp4),
        ])

    def entry(p: Path, dur_ms: int, cues: List[Dict[str, Any]], extra: Dict[str, Any] | None = None) -> Dict[str, Any]:
        info = ffprobe_info(p)
        audio_streams = [s for s in info["streams"] if s.get("codec_type") == "audio"]
        d: Dict[str, Any] = {
            "path": str(p),
            "fileSizeBytes": p.stat().st_size,
            "sha256": _sha256(p),
            "durationMs": dur_ms,
            "audioStreamCount": len(audio_streams),
            "cues": cues,
            "ffprobe": info,
        }
        if extra:
            d.update(extra)
        return d

    manifest: Dict[str, Any] = {
        "schema_version": 1,
        "ttsBackend": backend,
        "installedVoices": voices,
        "voices": [v1, v2],
        "f1": entry(f1_mkv, short_dur_ms, f1_cues),
        "f2a": entry(f2a_mkv, short_dur_ms, f1_cues, {"ptsOffsetMs": 2500}),
        "f2b": entry(f2b_mp4, short_dur_ms + 1800, f1_cues, {"elstOffsetMs": 1779}),
        "f2c": entry(f2c_mkv, short_dur_ms + 1800, f1_cues, {"audioOffsetMs": 1779}),
        "f2d": entry(f2d_ts, short_dur_ms, f1_cues, {"tsStartMs": 10000}),
        "f2f": entry(f2f_mkv, short_dur_ms + 1500, f1_cues, {"videoOffsetMs": 1500}),
        "f3": entry(f3_mkv, short_dur_ms, f1_cues),
        "f5_ac3_51": entry(f5_ac3_mkv, short_dur_ms, f1_cues),
        "edge_audio_only": entry(edge_m4a, short_dur_ms, f1_cues),
        "f4a": entry(f4a_mkv, sparse_dur_ms, f4_cues),
        "f4b": entry(f4b_mkv, sparse_dur_ms, f4_cues, {"ptsOffsetMs": 2500}),
        "f4c": entry(f4c_mkv, sparse_dur_ms, f4_cues),
        "f2e": entry(f2e_mp4, sparse_dur_ms + 1800, f4_cues, {"elstOffsetMs": 1779}),
    }
    for dual_key in ("f1", "f2a", "f2b", "f2c", "f2f", "f3", "f4a", "f4b", "f4c", "f2e"):
        if manifest[dual_key]["audioStreamCount"] != 2:
            raise RuntimeError(
                f"Expected 2 audio streams in {dual_key}, found {manifest[dual_key]['audioStreamCount']}"
            )
    f5_audio = [s for s in manifest["f5_ac3_51"]["ffprobe"]["streams"] if s.get("codec_type") == "audio"]
    if not f5_audio or f5_audio[0].get("codec_name") != "ac3" or f5_audio[0].get("channels") != 6:
        raise RuntimeError(f"Expected 6-ch AC-3 stream in f5_ac3_51, got {f5_audio}")
    manifest_path = out_dir / "manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Built #263 playback-sync fixtures -> {manifest_path} (tts={backend}, voices={voices})")
    for k in ("f1", "f2a", "f2b", "f2c", "f2d", "f2f", "f3", "f5_ac3_51", "edge_audio_only", "f4a", "f4b", "f4c", "f2e"):
        it = manifest[k]
        st = ",".join(f"{s['codec_type']}:{s['start_time']}" for s in it["ffprobe"]["streams"])
        print(f"  {k:16s} size={it['fileSizeBytes']}B cues={len(it['cues'])} fmt_start={it['ffprobe']['format_start_time']} streams=[{st}]")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
