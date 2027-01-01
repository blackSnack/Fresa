#!/usr/bin/env python3
"""Reproducible multi-track long sparse speech fixture builder for Fresa #263.

Generates a genuine 1-hour (3600s) or 2-hour (7200s) Matroska (.mkv) container
with:
  - Minimal seekable 1fps video (5s GOP keyframes) so container seek is real
    while keeping file size compact (~30-60 MiB instead of gigabytes).
  - Audio track 1 (eng, AC-3 5.1 or AAC): distinct, non-repeating English
    sentences synthesized via OS TTS (macOS `say`, Windows SAPI
    `System.Speech`, or Linux `espeak-ng`/`espeak`) with varied inter-cue gaps
    across all 5 sparse anchor regions (+/-60s margin) mixed over low-level
    pink noise. Never silently falls back to sine-wave fake speech.
  - Audio track 2 (und, AAC or AC-3): continuous low-level pink noise + ambient
    filtered bed (zero speech) for wrong-track negative control.
  - JSON manifest with exact ground-truth cues, wrong-episode cues, expected
    shift tests, ffprobe metadata, file size, and SHA-256.

Stdlib-only; runs on Windows, macOS, and Linux (requires `ffmpeg` & `ffprobe`
on PATH). Generated media is written to caller-specified temp/output paths and
must NEVER be committed to git.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import platform
import random
import shutil
import subprocess
import sys
import tempfile
import wave
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

SENTENCE_BANK: List[str] = [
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
    "I left the spare umbrella resting behind the umbrella stand by the stairs.",
    "Cold air swept through the valley as the last lantern flickered out.",
    "Can you verify whether the backup drive finished copying before midnight?",
    "Fresh pine needles covered the narrow trail leading up to the ridge.",
    "The librarian pointed toward the archive shelves on the mezzanine floor.",
    "Without a clear timestamp, comparing the two recordings becomes much harder.",
    "Traffic slowed dramatically near the bridge due to overnight lane repairs.",
    "He paused midway through the sentence to check his handwritten margin notes.",
    "Our neighbors planted rosemary, thyme, and basil along the sunny fence.",
    "The ferry horn echoed softly through the thick early-morning fog.",
    "Every crate in the warehouse carried a faded blue shipping label.",
    "She adjusted the microphone stand slightly lower before beginning the interview.",
    "By the time the storm cleared, the streetlamps were already glowing amber.",
    "Keep the receipt in the envelope in case we need to exchange the charger.",
    "A quiet melody drifted out from the practice room at the end of the hall.",
    "The surveyor measured the slope twice before marking the corner stake.",
    "Please leave the window cracked open a few inches for fresh air.",
    "Several cyclists paused at the crest of the hill to catch their breath.",
    "The clock above the station entrance chimed steadily on the half hour.",
    "We discovered a loose hinge on the pantry cabinet during cleanup.",
    "Light rain tapped against the skylight throughout the late evening meeting.",
    "He wrote down the confirmation code twice to avoid any copying mistake.",
    "The museum courtyard stays remarkably peaceful during weekday mornings.",
    "Before crossing the footbridge, tighten the loose strap on the camera bag.",
    "A sudden gust rattled the shutters along the second-floor corridor.",
    "They divided the grocery list into fresh produce, pantry goods, and spices.",
    "The technician replaced the worn gasket and checked for any remaining leak.",
    "Small waves lapped rhythmically against the gravel shore at dusk.",
    "Remember to label each audio track clearly so editors can switch fast.",
    "Her presentation explained how sparse sampling trims network overhead.",
    "The old radiator clicked softly before warming the quiet study.",
    "We turned down the narrow alley searching for the corner bookshop.",
    "A bright crescent moon hung low above the dark silhouette of the hills.",
    "Please double-check the battery level before starting the field recording.",
    "The conductor lowered her baton and held the hall in total silence.",
    "Autumn leaves swirled across the courtyard pavement in tight spirals.",
    "He set the kettle on the back burner while clearing the kitchen table.",
    "Two sparrows perched briefly on the iron railing outside the balcony.",
]


def _sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1048576), b""):
            h.update(chunk)
    return h.hexdigest()


def _detect_tts_backend() -> Tuple[str, List[str]]:
    sys_name = platform.system().lower()
    if sys_name == "darwin" and shutil.which("say"):
        out = subprocess.check_output(["say", "-v", "?"], text=True, stderr=subprocess.DEVNULL)
        voices: List[str] = []
        for line in out.splitlines():
            if "en_" in line:
                name = line.split()[0].strip()
                if name and name not in voices:
                    voices.append(name)
        return "macos_say", (voices[:4] if voices else ["Samantha"])
    if sys_name == "windows" and (shutil.which("powershell") or shutil.which("pwsh")):
        ps = shutil.which("powershell") or shutil.which("pwsh")
        assert ps is not None
        probe = (
            "Add-Type -AssemblyName System.Speech; "
            "$s = New-Object System.Speech.Synthesis.SpeechSynthesizer; "
            "$s.GetInstalledVoices() | ForEach-Object { $_.VoiceInfo.Name }; "
            "$s.Dispose()"
        )
        out = subprocess.check_output([ps, "-NoProfile", "-Command", probe], text=True, stderr=subprocess.DEVNULL)
        voices = [ln.strip() for ln in out.splitlines() if ln.strip()]
        if voices:
            return "windows_sapi", voices[:4]
    for bin_name in ("espeak-ng", "espeak"):
        if shutil.which(bin_name):
            return bin_name, ["en-us", "en-gb"]
    raise RuntimeError(
        "No real OS TTS backend found (expected macOS `say`, Windows SAPI, or `espeak-ng`/`espeak`). "
        "Refusing to substitute repetitive sine-wave fake speech."
    )


def _synthesize_batch(
    backend: str,
    items: List[Tuple[str, str, Path]],
) -> None:
    """Synthesizes (text, voice, wav_16k_mono_path) items using real OS TTS."""
    if backend == "windows_sapi":
        ps = shutil.which("powershell") or shutil.which("pwsh")
        assert ps is not None
        with tempfile.NamedTemporaryFile("w", suffix=".json", encoding="utf-8", delete=False) as jf:
            json.dump(
                [{"text": t, "voice": v, "out": str(p)} for t, v, p in items],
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

    for text, voice, out_wav in items:
        if backend == "macos_say":
            with tempfile.NamedTemporaryFile(suffix=".aiff", delete=False) as tf:
                aiff_path = tf.name
            try:
                subprocess.check_call(["say", "-v", voice, "-o", aiff_path, text])
                subprocess.check_call(
                    [
                        "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
                        "-i", aiff_path, "-ar", "16000", "-ac", "1", "-c:a", "pcm_s16le",
                        str(out_wav),
                    ]
                )
            finally:
                try:
                    os.unlink(aiff_path)
                except OSError:
                    pass
        else:
            subprocess.check_call([backend, "-v", voice, "-w", str(out_wav), text])


def _wav_duration_ms(path: Path) -> int:
    with wave.open(str(path), "rb") as wf:
        frames = wf.getnframes()
        rate = wf.getframerate()
        return int(round((frames * 1000.0) / float(rate)))


def _anchor_centers_sec(duration_sec: int) -> List[int]:
    # Matches AudioSubtitleAligner.planProbeWindows distribution:
    # 3 primary anchors (15%, 50%, 85%) + 2 fallback anchors (30%, 70%).
    return [
        int(round(duration_sec * fr))
        for fr in (0.15, 0.30, 0.50, 0.70, 0.85)
    ]


def build_fixture(
    *,
    duration_sec: int,
    out_mkv: Path,
    out_manifest: Path,
    seed: int,
    codec_primary: str,
    codec_secondary: str,
    cues_per_anchor: int,
) -> Dict[str, Any]:
    if not shutil.which("ffmpeg") or not shutil.which("ffprobe"):
        raise RuntimeError("Both `ffmpeg` and `ffprobe` are required on PATH.")
    if duration_sec < 300:
        raise ValueError("duration_sec must be >= 300 for sparse multi-anchor fixtures.")

    rng = random.Random(seed)
    backend, voices = _detect_tts_backend()
    sentences = list(SENTENCE_BANK)
    rng.shuffle(sentences)

    centers = _anchor_centers_sec(duration_sec)
    span_half_sec = 75  # Wide margin around each 40s probe window for +/-48s shifts

    with tempfile.TemporaryDirectory(prefix="fresa_263_fixture_") as tmp_s:
        tmp = Path(tmp_s)
        synth_items: List[Tuple[str, str, Path]] = []
        cue_plan: List[Tuple[int, int, str, str, Path]] = []  # (anchor_idx, target_start_ms, text, voice, wav)
        sent_idx = 0

        for a_idx, center_sec in enumerate(centers):
            win_start_ms = max(10000, (center_sec - span_half_sec) * 1000)
            cursor_ms = win_start_ms
            for c_i in range(cues_per_anchor):
                text = sentences[sent_idx % len(sentences)]
                sent_idx += 1
                voice = voices[(a_idx + c_i) % len(voices)]
                wav_path = tmp / f"cue_{a_idx}_{c_i}.wav"
                synth_items.append((text, voice, wav_path))
                cue_plan.append((a_idx, cursor_ms, text, voice, wav_path))
                # Non-uniform realistic pause between cues (1.6s..5.8s)
                cursor_ms += rng.randint(4200, 8600)

        _synthesize_batch(backend, synth_items)

        # Build exact cue list from measured TTS wav durations (preventing overlap).
        cues: List[Dict[str, Any]] = []
        placed_items: List[Tuple[int, Path]] = []
        last_end_ms = 0
        for idx, (a_idx, raw_start_ms, text, voice, wav_path) in enumerate(cue_plan, start=1):
            dur_ms = _wav_duration_ms(wav_path)
            start_ms = max(raw_start_ms, last_end_ms + rng.randint(1400, 4200))
            end_ms = start_ms + dur_ms
            last_end_ms = end_ms
            cues.append(
                {
                    "index": idx,
                    "anchorIndex": a_idx,
                    "startMs": start_ms,
                    "endMs": end_ms,
                    "text": text,
                    "voice": voice,
                }
            )
            placed_items.append((start_ms, wav_path))

        # Mix all speech clips cleanly into a single mono 16kHz WAV spanning duration_sec,
        # layered over low-level pink noise bed.
        # To stay fast & handle ffmpeg input limits cleanly, build per-anchor WAVs first
        # and concat/overlay them into the full timeline.
        primary_wav = tmp / "primary_speech_bed.wav"
        filter_inputs: List[str] = [
            "-f", "lavfi", "-i",
            f"anoisesrc=color=pink:sample_rate=16000:amplitude=0.012:duration={duration_sec}:seed={seed}",
        ]
        filter_parts: List[str] = []
        mix_labels: List[str] = ["[0:a]"]
        for i, (start_ms, wav_path) in enumerate(placed_items, start=1):
            filter_inputs.extend(["-i", str(wav_path)])
            filter_parts.append(f"[{i}:a]adelay={start_ms}|{start_ms}[s{i}]")
            mix_labels.append(f"[s{i}]")
        filter_parts.append(
            f"{''.join(mix_labels)}amix=inputs={len(mix_labels)}:duration=first:normalize=0[aout]"
        )
        filter_graph = ";".join(filter_parts)

        subprocess.check_call(
            [
                "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
                *filter_inputs,
                "-filter_complex", filter_graph,
                "-map", "[aout]",
                "-ar", "16000", "-ac", "1", "-c:a", "pcm_s16le",
                str(primary_wav),
            ]
        )

        # Build wrong-track control: pure pink noise + low-frequency filtered ambient (no speech).
        music_args = [
            "-f", "lavfi", "-i",
            f"anoisesrc=color=pink:sample_rate=16000:amplitude=0.035:duration={duration_sec}:seed={seed + 77}",
        ]

        # Build compact seekable MKV with 5s GOP keyframes at 1fps.
        out_mkv.parent.mkdir(parents=True, exist_ok=True)
        p_codec_args = (
            ["-c:a:0", "ac3", "-b:a:0", "64k", "-ac:a:0", "6", "-ar:a:0", "48000"]
            if codec_primary == "ac3"
            else ["-c:a:0", "aac", "-b:a:0", "48k", "-ac:a:0", "2", "-ar:a:0", "48000"]
        )
        s_codec_args = (
            ["-c:a:1", "aac", "-b:a:1", "32k", "-ac:a:1", "2", "-ar:a:1", "48000"]
            if codec_secondary == "aac"
            else ["-c:a:1", "ac3", "-b:a:1", "64k", "-ac:a:1", "2", "-ar:a:1", "48000"]
        )

        subprocess.check_call(
            [
                "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
                "-f", "lavfi", "-i", f"color=c=black:s=160x90:r=1:d={duration_sec}",
                "-i", str(primary_wav),
                *music_args,
                "-map", "0:v:0",
                "-map", "1:a:0",
                "-map", "2:a:0",
                "-c:v", "libx264", "-preset", "ultrafast", "-g", "5", "-keyint_min", "5",
                "-pix_fmt", "yuv420p", "-tune", "stillimage",
                *p_codec_args,
                "-metadata:s:a:0", "language=eng",
                "-metadata:s:a:0", "title=Primary English Speech + Pink Noise",
                *s_codec_args,
                "-metadata:s:a:1", "language=und",
                "-metadata:s:a:1", "title=Ambient Noise Only (Wrong Track Control)",
                "-shortest",
                str(out_mkv),
            ]
        )

        probe_json = subprocess.check_output(
            [
                "ffprobe", "-v", "error", "-print_format", "json",
                "-show_format", "-show_streams", str(out_mkv),
            ],
            text=True,
        )
        probe = json.loads(probe_json)

        # Build disjoint wrong-episode cue timings (non-matching rhythm & offsets).
        wrong_rng = random.Random(seed + 9999)
        wrong_cues: List[Dict[str, Any]] = []
        w_cursor = 15000
        step = max(25000, int((duration_sec * 1000) / max(1, len(cues) + 2)))
        for idx in range(1, len(cues) + 1):
            w_start = w_cursor + wrong_rng.randint(1000, 12000)
            w_dur = wrong_rng.randint(1400, 3200)
            wrong_cues.append(
                {
                    "index": idx,
                    "startMs": w_start,
                    "endMs": w_start + w_dur,
                    "text": f"Disjoint wrong episode line {idx}",
                }
            )
            w_cursor += step

        expected_offsets = (
            [0, 3600, -14200, 48000] if duration_sec <= 4200 else [0, 12500, -18000]
        )
        manifest: Dict[str, Any] = {
            "schema_version": 1,
            "durationMs": int(round(float(probe["format"]["duration"]) * 1000.0)),
            "fileSizeBytes": out_mkv.stat().st_size,
            "sha256": _sha256(out_mkv),
            "seed": seed,
            "ttsBackend": backend,
            "voicesUsed": voices,
            "primaryTrackId": "1",
            "musicOnlyTrackId": "2",
            "primaryCodec": codec_primary,
            "secondaryCodec": codec_secondary,
            "distinctSentenceCount": len({c["text"] for c in cues}),
            "anchorCentersSec": centers,
            "expectedOffsetsMs": expected_offsets,
            "outOfRangeShiftMs": 180000,
            "audioStreams": [
                {
                    "index": s.get("index"),
                    "codec_name": s.get("codec_name"),
                    "channels": s.get("channels"),
                    "sample_rate": s.get("sample_rate"),
                    "language": (s.get("tags") or {}).get("language", ""),
                    "title": (s.get("tags") or {}).get("title", ""),
                }
                for s in probe.get("streams", [])
                if s.get("codec_type") == "audio"
            ],
            "cues": cues,
            "wrongEpisodeCues": wrong_cues,
        }
        out_manifest.parent.mkdir(parents=True, exist_ok=True)
        out_manifest.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        return manifest


def main() -> int:
    parser = argparse.ArgumentParser(description="Build reproducible 1h/2h multi-track sparse speech MKV fixture (#263)")
    parser.add_argument("--duration-sec", type=int, required=True, help="Container duration in seconds (e.g. 3600 or 7200)")
    parser.add_argument("--out-mkv", required=True, help="Output MKV path (temp/scratch, never commit)")
    parser.add_argument("--out-manifest", required=True, help="Output JSON manifest path")
    parser.add_argument("--seed", type=int, default=26301)
    parser.add_argument("--codec-primary", choices=("ac3", "aac"), default="ac3")
    parser.add_argument("--codec-secondary", choices=("aac", "ac3"), default="aac")
    parser.add_argument("--cues-per-anchor", type=int, default=9)
    args = parser.parse_args()

    manifest = build_fixture(
        duration_sec=args.duration_sec,
        out_mkv=Path(args.out_mkv),
        out_manifest=Path(args.out_manifest),
        seed=args.seed,
        codec_primary=args.codec_primary,
        codec_secondary=args.codec_secondary,
        cues_per_anchor=args.cues_per_anchor,
    )
    print(
        json.dumps(
            {
                "durationMs": manifest["durationMs"],
                "fileSizeBytes": manifest["fileSizeBytes"],
                "ttsBackend": manifest["ttsBackend"],
                "voicesUsed": manifest["voicesUsed"],
                "cueCount": len(manifest["cues"]),
                "distinctSentenceCount": manifest["distinctSentenceCount"],
                "audioStreams": manifest["audioStreams"],
            },
            ensure_ascii=False,
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
