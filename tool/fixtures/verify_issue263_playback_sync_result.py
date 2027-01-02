#!/usr/bin/env python3
"""Parse and strictly validate the single `[E263_WIN_SYNC_RESULT]` JSON line
and corroborating real process markers from #263 Windows native E2E logs."""

from __future__ import annotations

import argparse
import json
import pathlib
import re
import sys
from typing import Any


REQUIRED_PROCESS_PREFIXES = {
    "[SYNC263_FLIP]": 7,
    "[SYNC263_CONT]": 10,
    "[SYNC263_CONT_MATRIX]": 8,
    "[SYNC263_SEEK]": 2,
    "[SYNC263_CLIP]": 3,
    "[SYNC263_AC3_51]": 1,
    "[SYNC263_AC3_51_PARITY]": 1,
    "[SYNC263_SPARSE]": 5,
}

REQUIRED_CONTAINER_NAMES = (
    "F2a_pts2500",
    "F2b_elst1800",
    "F2b_elst1800_delay1200",
    "F2c_mkv_aud1800",
    "F2d_ts_pts10s",
    "F2f_neg1500",
    "Edge_audio_only_m4a",
    "F3_bgm_soft",
)

REQUIRED_SPARSE_NAMES = (
    "F4a_clean_5400",
    "F4a_delay_1200",
    "F4b_pts2500",
    "F2e_sparse_elst1800",
    "F4c_bgm_soft_hold700",
)

REQUIRED_CLIP_LABELS = (
    "F1_clean_clip",
    "F1_leading_silence_gain_clip",
    "F5_ac3_51_clip",
)

VALID_TTS_BACKENDS = {"windows_sapi", "macos_say", "espeak-ng", "espeak"}


def _require_int(obj: dict[str, Any], key: str, ctx: str) -> int:
    val = obj.get(key)
    if not isinstance(val, int) or isinstance(val, bool):
        raise ValueError(f"{ctx}.{key} must be int, got {val!r}")
    return val


def _require_bool(obj: dict[str, Any], key: str, expected: bool, ctx: str) -> None:
    val = obj.get(key)
    if val is not expected:
        raise ValueError(f"{ctx}.{key} expected {expected!r}, got {val!r}")


def _require_dict(obj: dict[str, Any], key: str, ctx: str) -> dict[str, Any]:
    val = obj.get(key)
    if not isinstance(val, dict):
        raise ValueError(f"{ctx}.{key} must be object, got {val!r}")
    return val


def validate_provenance(prov: dict[str, Any]) -> None:
    head_sha = prov.get("head_sha")
    if not isinstance(head_sha, str) or not re.fullmatch(r"[0-9a-fA-F]{40}", head_sha):
        raise ValueError(f"provenance.head_sha must be 40-char hex SHA, got {head_sha!r}")
    run_id = prov.get("run_id")
    if not isinstance(run_id, int) or isinstance(run_id, bool) or run_id <= 0:
        raise ValueError(f"provenance.run_id must be positive int, got {run_id!r}")
    run_attempt = prov.get("run_attempt")
    if not isinstance(run_attempt, int) or isinstance(run_attempt, bool) or run_attempt < 1:
        raise ValueError(f"provenance.run_attempt must be >= 1, got {run_attempt!r}")
    for key in ("runner_os", "runner_arch"):
        v = prov.get(key)
        if not isinstance(v, str) or not v.strip():
            raise ValueError(f"provenance.{key} must be non-empty string, got {v!r}")


def parse_and_validate_log(
    log_text: str,
    manifest: dict[str, Any] | None = None,
) -> dict[str, Any]:
    matches: list[str] = []
    prefix_counts = {k: 0 for k in REQUIRED_PROCESS_PREFIXES}

    for raw_line in log_text.splitlines():
        line = raw_line.strip()
        if line.startswith("[E263_WIN_SYNC_RESULT] "):
            matches.append(line[len("[E263_WIN_SYNC_RESULT] ") :].strip())
        for prefix in prefix_counts:
            if line.startswith(prefix + " "):
                prefix_counts[prefix] += 1

    if len(matches) != 1:
        raise ValueError(
            f"Expected exactly 1 [E263_WIN_SYNC_RESULT] JSON line, found {len(matches)}"
        )

    for prefix, min_count in REQUIRED_PROCESS_PREFIXES.items():
        if prefix_counts[prefix] < min_count:
            raise ValueError(
                f"Expected >= {min_count} {prefix} real process lines, found {prefix_counts[prefix]}"
            )

    payload = json.loads(matches[0])
    if not isinstance(payload, dict):
        raise ValueError("Structured result payload must be a JSON object")

    if payload.get("schemaVersion") != 1:
        raise ValueError(f"Unexpected schemaVersion: {payload.get('schemaVersion')!r}")

    # 1. Fixture & legal TTS / dual-track verification
    fix = _require_dict(payload, "fixture", "root")
    backend = fix.get("ttsBackend")
    if backend not in VALID_TTS_BACKENDS:
        raise ValueError(f"fixture.ttsBackend must be real OS TTS in {VALID_TTS_BACKENDS}, got {backend!r}")
    voices = fix.get("voices")
    if not isinstance(voices, list) or not voices or not all(isinstance(v, str) and v.strip() for v in voices):
        raise ValueError(f"fixture.voices must be non-empty list of voice names, got {voices!r}")
    if _require_int(fix, "f1NativeTracksProbed", "fixture") < 2:
        raise ValueError("fixture.f1NativeTracksProbed must be >= 2")
    if _require_int(fix, "f1AudioStreams", "fixture") != 2:
        raise ValueError("fixture.f1AudioStreams must be 2")
    if _require_int(fix, "f4aAudioStreams", "fixture") != 2:
        raise ValueError("fixture.f4aAudioStreams must be 2")

    if manifest is not None:
        if manifest.get("ttsBackend") != backend:
            raise ValueError(
                f"Manifest ttsBackend {manifest.get('ttsBackend')!r} != result {backend!r}"
            )
        for m_key, r_key in (("f1", "f1Sha256"), ("f2b", "f2bSha256"), ("f5_ac3_51", "f5Ac3Sha256")):
            m_entry = manifest.get(m_key)
            if not isinstance(m_entry, dict):
                raise ValueError(f"Manifest missing {m_key}")
            if m_entry.get("sha256") != fix.get(r_key):
                raise ValueError(
                    f"Manifest {m_key}.sha256 {m_entry.get('sha256')!r} != result {r_key} {fix.get(r_key)!r}"
                )
        for dual_k in ("f1", "f4a"):
            streams = [
                s for s in manifest[dual_k].get("ffprobe", {}).get("streams", [])
                if isinstance(s, dict) and s.get("codec_type") == "audio"
            ]
            if len(streams) != 2:
                raise ValueError(f"Manifest {dual_k} expected 2 audio streams, found {len(streams)}")

    # 2. Continuous playback start/mid/end
    cont = _require_dict(payload, "continuous", "root")
    for cue_key, require_flip in (("cue1", False), ("cue4", True), ("cue7", True)):
        c = _require_dict(cont, cue_key, "continuous")
        _require_bool(c, "onsetReached", True, f"continuous.{cue_key}")
        _require_bool(c, "onsetTextMatched", True, f"continuous.{cue_key}")
        if abs(_require_int(c, "cueStartVsLiveMs", f"continuous.{cue_key}")) > 260:
            raise ValueError(f"continuous.{cue_key}.cueStartVsLiveMs out of bounds")
        if _require_int(c, "aPtsMs", f"continuous.{cue_key}") <= 0:
            raise ValueError(f"continuous.{cue_key}.aPtsMs must be > 0")
        if require_flip:
            _require_bool(c, "preMatchedBeforeFlip", False, f"continuous.{cue_key}")
            _require_bool(c, "uiFlipped", True, f"continuous.{cue_key}")
            if abs(_require_int(c, "flipDeltaMs", f"continuous.{cue_key}")) > 350:
                raise ValueError(f"continuous.{cue_key}.flipDeltaMs out of bounds")

    # 3. Negative controls (+900ms late, -900ms early, wrong track 2, cancel, HTTP Range retry)
    neg = _require_dict(payload, "negativeControls", "root")
    late = _require_dict(neg, "mismatchLate900", "negativeControls")
    _require_bool(late, "preMatchedBeforeFlip", False, "negativeControls.mismatchLate900")
    _require_bool(late, "uiFlipped", True, "negativeControls.mismatchLate900")
    if _require_int(late, "flipDeltaMs", "negativeControls.mismatchLate900") < 650:
        raise ValueError("mismatchLate900 flipDeltaMs must be >= 650")
    if _require_int(late, "cueStartVsLiveMs", "negativeControls.mismatchLate900") < 650:
        raise ValueError("mismatchLate900 cueStartVsLiveMs must be >= 650")

    early = _require_dict(neg, "mismatchEarly900", "negativeControls")
    _require_bool(early, "preMatchedBeforeFlip", False, "negativeControls.mismatchEarly900")
    _require_bool(early, "uiFlipped", True, "negativeControls.mismatchEarly900")
    if _require_int(early, "flipDeltaMs", "negativeControls.mismatchEarly900") > -600:
        raise ValueError("mismatchEarly900 flipDeltaMs must be <= -600")
    if _require_int(early, "cueStartVsLiveMs", "negativeControls.mismatchEarly900") > -650:
        raise ValueError("mismatchEarly900 cueStartVsLiveMs must be <= -650")

    for flag in (
        "wrongTrack2Rejected",
        "wrongTrack2SparseRejected",
        "preCancelRejected",
        "inFlightCancelRejected",
        "httpRangeRebindRecovered",
        "httpRangeLoopbackNotSmb",
    ):
        _require_bool(neg, flag, True, "negativeControls")

    # 4. Reopen + Align #2 idempotency
    reopen = _require_dict(payload, "reopen", "root")
    _require_bool(reopen, "align2Idempotent", True, "reopen")
    _require_bool(reopen, "preMatchedBeforeFlip", False, "reopen")
    _require_bool(reopen, "uiFlipped", True, "reopen")
    if abs(_require_int(reopen, "flipDeltaMs", "reopen")) > 350:
        raise ValueError("reopen.flipDeltaMs out of bounds")
    if abs(_require_int(reopen, "cueStartVsLiveMs", "reopen")) > 260:
        raise ValueError("reopen.cueStartVsLiveMs out of bounds")

    # 5. Audio delay (+1200 / -800) with independent aPts verification
    delays = _require_dict(payload, "audioDelay", "root")
    for d_key, expected_delay in (("plus1200", 1200), ("minus800", -800)):
        d = _require_dict(delays, d_key, "audioDelay")
        _require_bool(d, "preMatchedBeforeFlip", False, f"audioDelay.{d_key}")
        _require_bool(d, "uiFlipped", True, f"audioDelay.{d_key}")
        if abs(_require_int(d, "flipDeltaMs", f"audioDelay.{d_key}")) > 350:
            raise ValueError(f"audioDelay.{d_key}.flipDeltaMs out of bounds")
        if abs(_require_int(d, "cueStartVsLiveMs", f"audioDelay.{d_key}")) > 260:
            raise ValueError(f"audioDelay.{d_key}.cueStartVsLiveMs out of bounds")
        live_tp = _require_int(d, "liveTimePosMs", f"audioDelay.{d_key}")
        live_apts = _require_int(d, "aPtsMs", f"audioDelay.{d_key}")
        if abs((live_tp - live_apts) - expected_delay) > 350:
            raise ValueError(
                f"audioDelay.{d_key} (liveTimePos - aPts)={live_tp - live_apts} "
                f"diverged from expected delay {expected_delay}"
            )

    # 6. Edit-list F2b continuous playback
    elst = _require_dict(payload, "editListContinuous", "root")
    elst_c1 = _require_dict(elst, "cue1", "editListContinuous")
    if abs(_require_int(elst_c1, "cueStartVsLiveMs", "editListContinuous.cue1")) > 260:
        raise ValueError("editListContinuous.cue1.cueStartVsLiveMs out of bounds")
    elst_c4 = _require_dict(elst, "cue4", "editListContinuous")
    _require_bool(elst_c4, "preMatchedBeforeFlip", False, "editListContinuous.cue4")
    _require_bool(elst_c4, "uiFlipped", True, "editListContinuous.cue4")
    if abs(_require_int(elst_c4, "flipDeltaMs", "editListContinuous.cue4")) > 350:
        raise ValueError("editListContinuous.cue4.flipDeltaMs out of bounds")
    if abs(_require_int(elst_c4, "cueStartVsLiveMs", "editListContinuous.cue4")) > 260:
        raise ValueError("editListContinuous.cue4.cueStartVsLiveMs out of bounds")

    # 7. Container matrix
    cmatrix = _require_dict(payload, "containerMatrix", "root")
    for cname in REQUIRED_CONTAINER_NAMES:
        ce = _require_dict(cmatrix, cname, "containerMatrix")
        _require_bool(ce, "reliable", True, f"containerMatrix.{cname}")
        if abs(_require_int(ce, "err0Ms", f"containerMatrix.{cname}")) > 150:
            raise ValueError(f"containerMatrix.{cname}.err0Ms out of bounds")

    # 8. Seek modes
    seek = _require_dict(payload, "seekModes", "root")
    if abs(_require_int(seek, "coarseFalseActualStartMs", "seekModes") - 10000) > 100:
        raise ValueError("seekModes.coarseFalseActualStartMs out of bounds")
    if abs(_require_int(seek, "coarseTrueActualStartMs", "seekModes") - 10000) > 2000:
        raise ValueError("seekModes.coarseTrueActualStartMs out of bounds")
    if _require_int(seek, "coarseFalseBytes", "seekModes") <= 16000 * 2 * 14:
        raise ValueError("seekModes.coarseFalseBytes too small")
    if _require_int(seek, "coarseTrueBytes", "seekModes") <= 16000 * 2 * 14:
        raise ValueError("seekModes.coarseTrueBytes too small")

    # 9. Clip duration/bytes parity (explicitly NOT audio content oracle)
    clips = _require_dict(payload, "clipDurationParity", "root")
    if clips.get("scope") != "duration_bytes_only_not_audio_content_oracle":
        raise ValueError(f"clipDurationParity.scope must explicitly declare boundary, got {clips.get('scope')!r}")
    for clabel in REQUIRED_CLIP_LABELS:
        cl = _require_dict(clips, clabel, "clipDurationParity")
        if _require_int(cl, "bytes", f"clipDurationParity.{clabel}") <= 4096:
            raise ValueError(f"clipDurationParity.{clabel}.bytes too small")
        dur = _require_int(cl, "durMs", f"clipDurationParity.{clabel}")
        exp = _require_int(cl, "expectedDurMs", f"clipDurationParity.{clabel}")
        if abs(dur - exp) > 250:
            raise ValueError(f"clipDurationParity.{clabel} dur={dur} vs expected={exp}")

    # 10. AC-3 5.1 parity
    ac3 = _require_dict(payload, "ac3_51", "root")
    if _require_int(ac3, "errMs", "ac3_51") > 150:
        raise ValueError("ac3_51.errMs > 150")
    if _require_int(ac3, "lavcSpans", "ac3_51") < 6:
        raise ValueError("ac3_51.lavcSpans < 6")
    if _require_int(ac3, "swrSpans", "ac3_51") < 6:
        raise ValueError("ac3_51.swrSpans < 6")
    if _require_int(ac3, "offsetDiffMs", "ac3_51") > 100:
        raise ValueError("ac3_51.offsetDiffMs > 100")

    # 11. Sparse 210s matrix
    sparse = _require_dict(payload, "sparse210s", "root")
    for sname in REQUIRED_SPARSE_NAMES:
        se = _require_dict(sparse, sname, "sparse210s")
        if abs(_require_int(se, "midErrMs", f"sparse210s.{sname}")) > 150:
            raise ValueError(f"sparse210s.{sname}.midErrMs out of bounds")

    # 12. Honest evidence boundaries & explicit NOT_RUN
    not_run = payload.get("notRun")
    if not isinstance(not_run, list) or "real_third_party_smb_nas" not in not_run or "physical_ios_device" not in not_run:
        raise ValueError(f"notRun must explicitly list SMB/NAS and physical device, got {not_run!r}")

    return {
        "processLineCounts": prefix_counts,
        "result": payload,
    }


def _read_text_auto(path: pathlib.Path) -> str:
    raw = path.read_bytes()
    if raw.startswith((b"\xff\xfe", b"\xfe\xff")):
        return raw.decode("utf-16", errors="replace")
    return raw.decode("utf-8-sig", errors="replace")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--log", required=True, help="Path to flutter test output log")
    parser.add_argument("--manifest", required=True, help="Path to fixture manifest.json")
    parser.add_argument("--out-json", required=True, help="Path to write validated result JSON")
    parser.add_argument("--provenance", default="", help="JSON string with head_sha/run_id/run_attempt")
    parser.add_argument("--provenance-file", default="", help="Path to provenance JSON file (preferred on Windows)")
    args = parser.parse_args()

    log_path = pathlib.Path(args.log)
    if not log_path.is_file():
        print(f"FAIL: missing log file {log_path}", file=sys.stderr)
        return 1
    manifest_path = pathlib.Path(args.manifest)
    if not manifest_path.is_file():
        print(f"FAIL: missing manifest file {manifest_path}", file=sys.stderr)
        return 1

    if args.provenance_file:
        prov_path = pathlib.Path(args.provenance_file)
        if not prov_path.is_file():
            print(f"FAIL: missing provenance file {prov_path}", file=sys.stderr)
            return 1
        prov = json.loads(_read_text_auto(prov_path))
    elif args.provenance:
        prov = json.loads(args.provenance)
    else:
        print("FAIL: either --provenance-file or --provenance is required", file=sys.stderr)
        return 1
    validate_provenance(prov)
    manifest = json.loads(_read_text_auto(manifest_path))
    log_text = _read_text_auto(log_path)
    validated = parse_and_validate_log(log_text, manifest=manifest)

    out = {
        "status": "PASS",
        "provenance": prov,
        "processLineCounts": validated["processLineCounts"],
        "result": validated["result"],
    }
    out_path = pathlib.Path(args.out_json)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
    print(f"PASS: verified [E263_WIN_SYNC_RESULT] for head={prov['head_sha']} run={prov['run_id']} attempt={prov['run_attempt']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
