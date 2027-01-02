#!/usr/bin/env python3
"""Deterministic unit tests for verify_issue263_playback_sync_result.py (#263)."""

from __future__ import annotations

import copy
import json
import sys
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO_ROOT / "tool" / "fixtures"))

import verify_issue263_playback_sync_result as verifier  # noqa: E402


def _make_valid_manifest() -> dict:
    two_audio = {
        "streams": [
            {"codec_type": "video", "codec_name": "h264"},
            {"codec_type": "audio", "codec_name": "aac", "channels": 1},
            {"codec_type": "audio", "codec_name": "aac", "channels": 1},
        ]
    }
    return {
        "schema_version": 1,
        "ttsBackend": "windows_sapi",
        "voices": ["Microsoft David Desktop", "Microsoft Zira Desktop"],
        "f1": {"sha256": "a" * 64, "audioStreamCount": 2, "ffprobe": two_audio},
        "f2b": {"sha256": "b" * 64, "audioStreamCount": 2, "ffprobe": two_audio},
        "f5_ac3_51": {"sha256": "c" * 64, "audioStreamCount": 1, "ffprobe": {"streams": [{"codec_type": "audio", "codec_name": "ac3", "channels": 6}]}},
        "f4a": {"sha256": "d" * 64, "audioStreamCount": 2, "ffprobe": two_audio},
    }


def _make_valid_payload() -> dict:
    return {
        "schemaVersion": 1,
        "fixture": {
            "ttsBackend": "windows_sapi",
            "voices": ["Microsoft David Desktop", "Microsoft Zira Desktop"],
            "f1NativeTracksProbed": 2,
            "f1AudioStreams": 2,
            "f4aAudioStreams": 2,
            "f1Sha256": "a" * 64,
            "f2bSha256": "b" * 64,
            "f5Ac3Sha256": "c" * 64,
        },
        "continuous": {
            "cue1": {"onsetReached": True, "onsetTextMatched": True, "liveTimePosMs": 2200, "pbTimeMs": 2200, "aPtsMs": 2232, "cueStartVsLiveMs": 50},
            "cue4": {"preMatchedBeforeFlip": False, "uiFlipped": True, "flipDeltaMs": 235, "onsetReached": True, "onsetTextMatched": True, "liveTimePosMs": 18600, "pbTimeMs": 18600, "aPtsMs": 18623, "cueStartVsLiveMs": 50},
            "cue7": {"preMatchedBeforeFlip": False, "uiFlipped": True, "flipDeltaMs": 225, "onsetReached": True, "onsetTextMatched": True, "liveTimePosMs": 35000, "pbTimeMs": 35000, "aPtsMs": 35124, "cueStartVsLiveMs": 150},
        },
        "negativeControls": {
            "mismatchLate900": {"preMatchedBeforeFlip": False, "uiFlipped": True, "flipDeltaMs": 1035, "cueStartVsLiveMs": 950},
            "mismatchEarly900": {"preMatchedBeforeFlip": False, "uiFlipped": True, "flipDeltaMs": -765, "cueStartVsLiveMs": -850},
            "wrongTrack2Rejected": True,
            "wrongTrack2SparseRejected": True,
            "preCancelRejected": True,
            "inFlightCancelRejected": True,
            "httpRangeRebindRecovered": True,
            "httpRangeLoopbackNotSmb": True,
        },
        "reopen": {
            "align2Idempotent": True,
            "preMatchedBeforeFlip": False,
            "uiFlipped": True,
            "flipDeltaMs": 235,
            "cueStartVsLiveMs": 50,
        },
        "audioDelay": {
            "plus1200": {"preMatchedBeforeFlip": False, "uiFlipped": True, "flipDeltaMs": 235, "liveTimePosMs": 19800, "aPtsMs": 18642, "cueStartVsLiveMs": 50},
            "minus800": {"preMatchedBeforeFlip": False, "uiFlipped": True, "flipDeltaMs": 35, "liveTimePosMs": 17800, "aPtsMs": 18636, "cueStartVsLiveMs": 0},
        },
        "editListContinuous": {
            "cue1": {"liveTimePosMs": 3800, "aPtsMs": 3984, "cueStartVsLiveMs": 200},
            "cue4": {"preMatchedBeforeFlip": False, "uiFlipped": True, "flipDeltaMs": 56, "liveTimePosMs": 20400, "aPtsMs": 20419, "cueStartVsLiveMs": 0},
        },
        "containerMatrix": {
            name: {"err0Ms": 21, "reliable": True}
            for name in verifier.REQUIRED_CONTAINER_NAMES
        },
        "seekModes": {
            "coarseFalseActualStartMs": 10000,
            "coarseTrueActualStartMs": 9992,
            "coarseFalseBytes": 479998,
            "coarseTrueBytes": 480254,
        },
        "clipDurationParity": {
            "scope": "duration_bytes_only_not_audio_content_oracle",
            "F1_clean_clip": {"bytes": 32115, "durMs": 3795, "expectedDurMs": 3800},
            "F1_leading_silence_gain_clip": {"bytes": 33755, "durMs": 4000, "expectedDurMs": 4000},
            "F5_ac3_51_clip": {"bytes": 32066, "durMs": 3789, "expectedDurMs": 3800},
        },
        "ac3_51": {
            "elapsedMs": 343,
            "lavcSpans": 9,
            "lavcOffsetMs": -2400,
            "swrSpans": 8,
            "swrOffsetMs": -2400,
            "offsetDiffMs": 0,
            "errMs": 0,
        },
        "sparse210s": {
            name: {"midErrMs": 21, "offsetMs": -5400}
            for name in verifier.REQUIRED_SPARSE_NAMES
        },
        "evidenceBoundaries": {
            "gapCuePreviewIsExistingSemantics": True,
            "syntheticVideo5fpsQuantizesPos200ms": True,
            "clipChecksDurationBytesOnlyNot356AudioOracle": True,
        },
        "notRun": [
            "real_third_party_smb_nas",
            "physical_ios_device",
            "clip_audio_content_oracle_see_356",
        ],
    }


def _make_valid_log(payload: dict) -> str:
    lines: list[str] = []
    for prefix, count in verifier.REQUIRED_PROCESS_PREFIXES.items():
        for i in range(count):
            lines.append(f"{prefix} sample_{i}=ok")
    lines.append(f"[E263_WIN_SYNC_RESULT] {json.dumps(payload, separators=(',', ':'))}")
    return "\n".join(lines) + "\n"


class VerifyIssue263PlaybackSyncResultTests(unittest.TestCase):
    def test_valid_log_manifest_and_provenance_pass(self) -> None:
        manifest = _make_valid_manifest()
        payload = _make_valid_payload()
        log_text = _make_valid_log(payload)
        res = verifier.parse_and_validate_log(log_text, manifest=manifest)
        self.assertEqual(res["result"]["fixture"]["ttsBackend"], "windows_sapi")
        verifier.validate_provenance({
            "head_sha": "4409f1b087023e90ef4f847857979e07e219b61c",
            "run_id": 123456789,
            "run_attempt": 1,
            "runner_os": "Windows",
            "runner_arch": "X64",
        })

    def test_rejects_missing_or_duplicate_structured_json(self) -> None:
        payload = _make_valid_payload()
        log_text = _make_valid_log(payload)
        no_json = "\n".join(ln for ln in log_text.splitlines() if not ln.startswith("[E263_WIN_SYNC_RESULT]"))
        with self.assertRaisesRegex(ValueError, "Expected exactly 1"):
            verifier.parse_and_validate_log(no_json)
        dup_json = log_text + f"[E263_WIN_SYNC_RESULT] {json.dumps(payload)}\n"
        with self.assertRaisesRegex(ValueError, "Expected exactly 1"):
            verifier.parse_and_validate_log(dup_json)

    def test_rejects_spoofed_json_without_real_process_lines(self) -> None:
        payload = _make_valid_payload()
        spoofed = f"[E263_WIN_SYNC_RESULT] {json.dumps(payload)}\n"
        with self.assertRaisesRegex(ValueError, "real process lines"):
            verifier.parse_and_validate_log(spoofed)

    def test_rejects_failed_mismatch_negative_control(self) -> None:
        payload = _make_valid_payload()
        payload["negativeControls"]["mismatchLate900"]["flipDeltaMs"] = 120
        with self.assertRaisesRegex(ValueError, "mismatchLate900"):
            verifier.parse_and_validate_log(_make_valid_log(payload))

        payload2 = _make_valid_payload()
        payload2["negativeControls"]["mismatchEarly900"]["cueStartVsLiveMs"] = -100
        with self.assertRaisesRegex(ValueError, "mismatchEarly900"):
            verifier.parse_and_validate_log(_make_valid_log(payload2))

    def test_rejects_manifest_sha_mismatch_and_fake_tts_and_single_track(self) -> None:
        manifest = _make_valid_manifest()
        payload = _make_valid_payload()
        bad_manifest = copy.deepcopy(manifest)
        bad_manifest["f1"]["sha256"] = "0" * 64
        with self.assertRaisesRegex(ValueError, "sha256"):
            verifier.parse_and_validate_log(_make_valid_log(payload), manifest=bad_manifest)

        bad_tts = _make_valid_payload()
        bad_tts["fixture"]["ttsBackend"] = "sine_wave_fake"
        with self.assertRaisesRegex(ValueError, "ttsBackend"):
            verifier.parse_and_validate_log(_make_valid_log(bad_tts))

        bad_tracks = copy.deepcopy(manifest)
        bad_tracks["f1"]["ffprobe"]["streams"] = [{"codec_type": "audio", "codec_name": "aac"}]
        with self.assertRaisesRegex(ValueError, "expected 2 audio streams"):
            verifier.parse_and_validate_log(_make_valid_log(payload), manifest=bad_tracks)

    def test_rejects_bad_provenance(self) -> None:
        with self.assertRaisesRegex(ValueError, "head_sha"):
            verifier.validate_provenance({"head_sha": "short", "run_id": 1, "run_attempt": 1, "runner_os": "Windows", "runner_arch": "X64"})
        with self.assertRaisesRegex(ValueError, "run_id"):
            verifier.validate_provenance({"head_sha": "a" * 40, "run_id": 0, "run_attempt": 1, "runner_os": "Windows", "runner_arch": "X64"})

    def test_cli_reads_utf16_tee_log_and_utf8_bom_provenance_file(self) -> None:
        import subprocess
        import tempfile

        with tempfile.TemporaryDirectory() as tmp:
            tdir = Path(tmp)
            log_p = tdir / "win.log"
            man_p = tdir / "manifest.json"
            prov_p = tdir / "provenance.json"
            out_p = tdir / "out.json"
            log_p.write_bytes(_make_valid_log(_make_valid_payload()).encode("utf-16"))
            man_p.write_text(json.dumps(_make_valid_manifest()), encoding="utf-8")
            prov_p.write_bytes(
                b"\xef\xbb\xbf"
                + json.dumps({
                    "head_sha": "4409f1b087023e90ef4f847857979e07e219b61c",
                    "run_id": 999,
                    "run_attempt": 2,
                    "runner_os": "Windows",
                    "runner_arch": "X64",
                }).encode("utf-8")
            )
            proc = subprocess.run(
                [
                    sys.executable,
                    "-B",
                    str(REPO_ROOT / "tool" / "fixtures" / "verify_issue263_playback_sync_result.py"),
                    "--log", str(log_p),
                    "--manifest", str(man_p),
                    "--out-json", str(out_p),
                    "--provenance-file", str(prov_p),
                ],
                capture_output=True,
                text=True,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr)
            out_obj = json.loads(out_p.read_text(encoding="utf-8"))
            self.assertEqual(out_obj["status"], "PASS")
            self.assertEqual(out_obj["provenance"]["run_attempt"], 2)


if __name__ == "__main__":
    unittest.main()
