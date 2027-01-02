#!/usr/bin/env python3
"""Fail-closed E2E evidence verifier, writer, and build-ios aggregator (Ref #313).

Stdlib-only; runs identically on macOS and Linux CI runners.
Eliminates hardcoded step outcomes (e.g. `removed_no_duplicate_build`) and
enforces real Dart marker, recording, screenshot, and VM Service driver capture
checks so missing output can never turn a gate into a false PASS.
"""

from __future__ import annotations

import argparse
import datetime
import glob
import json
import os
import re
import subprocess
import sys
from typing import Any, Dict, List, Optional, Sequence, Tuple

INVALID_OUTCOMES = frozenset({"", "removed_no_duplicate_build", "unknown"})
VALID_REAL_OUTCOMES = frozenset({"success", "failure", "cancelled", "skipped"})
ARTIFACT_ID_RE = re.compile(r"^[1-9][0-9]*$")
MIN_VIDEO_BYTES = 1024
MIN_IMAGE_BYTES = 256

SUITE_SPECS: Dict[str, Dict[str, Any]] = {
    "smb_align": {
        "job": "ios-e2e-group-a",
        "slot": "group1_smb_align",
        "required_markers": [
            "media_kit: NativeReferenceHolder",
            "[IOS-E2E-ALIGN]",
        ],
        "env_blocked_marker": None,
        "required_videos": [],
        "required_globs": [],
        "count_e131diag": False,
    },
    "smb_modal_keyboard": {
        "job": "ios-e2e-group-a",
        "slot": "group1_smb_modal_keyboard",
        "required_markers": [
            "[IOS-E2E-296-STAGE] body-start",
            "[IOS-E2E-296-KB]",
            "[IOS-E2E-263-PLAY]",
            "[IOS-E2E-263-PRIMARY]",
            "[IOS-E2E-263-SECONDARY]",
            "[IOS-E2E-263-LOCAL]",
        ],
        "env_blocked_marker": None,
        "required_videos": [("evidence", "smb_modal_keyboard_ios_sim_recording.mp4")],
        "required_globs": [("evidence", "*.png", 1)],
        "count_e131diag": False,
    },
    "subtitle_layout": {
        "job": "ios-e2e-group-a",
        "slot": "group2_subtitle_layout",
        "required_markers": [
            "ECHO_SIM_REC_START",
            "ECHO_SIM_SEEDED",
            "ECHO_SIM_SHOT: ",
            "ECHO_SIM_BASE_YS",
            "ECHO_SIM_REC_STOP",
            "ECHO_SIM_LAYOUT_E2E_COMPLETE",
        ],
        "env_blocked_marker": None,
        "required_videos": [("out", "ios_layout_session.mp4")],
        "required_globs": [
            ("out", "sim_*.png", 1),
            ("out", "widget_*.png", 10),
        ],
        "count_e131diag": False,
    },
    "playback_progress": {
        "job": "ios-e2e-group-b",
        "slot": "playback_progress",
        "required_markers": [
            "[E2E_297_STAGE]",
            "[E2E_297] PRE_RESTART_DB",
            "[E2E_297] POST_RESTART_DB",
        ],
        "env_blocked_marker": None,
        "required_videos": [],
        "required_globs": [],
        "count_e131diag": False,
    },
    "clip_save": {
        "job": "ios-e2e-group-b",
        "slot": "group3_clip_save",
        "required_markers": [
            "[E131] Step 1:",
            "[E131] Step 6:",
            "[E131_REAL_AUDIO_GATE] status=PASS",
        ],
        "env_blocked_marker": "[E131_REAL_AUDIO_GATE] status=ENV_BLOCKED",
        "required_videos": [],
        "required_globs": [],
        "count_e131diag": True,
    },
}

GROUP_SUITES: Dict[str, List[str]] = {
    "ios-e2e-group-a": ["smb_align", "smb_modal_keyboard", "subtitle_layout"],
    "ios-e2e-group-b": ["playback_progress", "clip_save"],
}


def _utc_now() -> str:
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _git_rev(arg: str) -> str:
    try:
        return subprocess.check_output(
            ["git", "rev-parse", arg], text=True, stderr=subprocess.DEVNULL
        ).strip()
    except Exception:
        return ""


def _read_text(path: str) -> str:
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        return fh.read()


def _load_json(path: str) -> Any:
    with open(path, "r", encoding="utf-8") as fh:
        return json.load(fh)


def _write_json(path: str, payload: Dict[str, Any]) -> None:
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(payload, fh, indent=2)
        fh.write("\n")


def _opt_int(val: Optional[str]) -> Optional[int]:
    if val is None:
        return None
    s = val.strip()
    return int(s) if s.isdigit() else None


def is_valid_artifact_id(val: Any) -> bool:
    """Return True iff `val` is a strict positive base-10 artifact ID string."""
    if not isinstance(val, str):
        return False
    return bool(ARTIFACT_ID_RE.fullmatch(val.strip()))


def resolve_producer_artifact_ids(
    needs: Dict[str, Any],
    producer_output_specs: Sequence[Tuple[str, str]],
) -> Tuple[Dict[str, str], List[str]]:
    """Validate and resolve exact numeric `needs.<job>.outputs.<key>` artifact IDs.

    Fails closed when any required producer job has a missing, empty, non-numeric,
    zero/negative, or duplicate (reused across distinct producers) artifact ID.
    """
    resolved: Dict[str, str] = {}
    errors: List[str] = []
    seen_ids: Dict[str, str] = {}

    for job_name, output_key in producer_output_specs:
        info = needs.get(job_name)
        outputs = info.get("outputs") if isinstance(info, dict) else None
        raw_val = outputs.get(output_key) if isinstance(outputs, dict) else None
        cleaned = raw_val.strip() if isinstance(raw_val, str) else ""
        if not is_valid_artifact_id(cleaned):
            errors.append(
                f"{job_name}: invalid or missing needs.{job_name}.outputs.{output_key}={raw_val!r} "
                "(expected positive integer artifact ID)"
            )
            continue
        prev_job = seen_ids.get(cleaned)
        if prev_job is not None and prev_job != job_name:
            errors.append(
                f"{job_name}: reused duplicate artifact_id={cleaned!r} already claimed by {prev_job!r}"
            )
            continue
        seen_ids[cleaned] = job_name
        resolved[job_name] = cleaned

    return resolved, errors


def _is_clip_sim_audio_env_blocked(log_text: str) -> bool:
    if "[E131_REAL_AUDIO_GATE] status=PASS" in log_text:
        return False
    if "[E131_REAL_AUDIO_GATE] status=ENV_BLOCKED" in log_text:
        return True
    return (
        "[E131_REAL_AUDIO_GATE] probe platform=ios" in log_text
        and "Could not open/initialize audio device" in log_text
    )


def _check_timeout_summary(path: str, errors: List[str], label: str) -> Optional[Dict[str, Any]]:
    if not path or not os.path.exists(path):
        errors.append(f"missing {label} timeout summary: {path}")
        return None
    try:
        data = _load_json(path)
    except Exception as exc:
        errors.append(f"unreadable {label} timeout summary {path}: {exc}")
        return None
    status = data.get("status")
    rc = data.get("exit_code")
    if status != "ok" or rc != 0:
        errors.append(f"{label} timeout summary not ok (status={status!r}, exit_code={rc!r})")
    return data


def _resolve_root(kind: str, out_dir: str, evidence_dir: str) -> str:
    if kind == "evidence":
        return evidence_dir or out_dir
    return out_dir


def verify_suite(
    *,
    suite: str,
    out_dir: str,
    evidence_dir: str,
    build_outcome: str,
    bootstatus_outcome: str,
    drive_outcome: str,
    require_driver_stats: bool = True,
    check_timeout_summaries: bool = True,
) -> Dict[str, Any]:
    if suite not in SUITE_SPECS:
        raise ValueError(f"Unknown suite: {suite}")
    spec = SUITE_SPECS[suite]
    errors: List[str] = []
    phases = {
        "build": build_outcome.strip(),
        "bootstatus": bootstatus_outcome.strip(),
        "drive": drive_outcome.strip(),
    }
    for pname, pval in phases.items():
        if pval in INVALID_OUTCOMES:
            errors.append(f"invalid phase outcome for {pname}: {pval!r}")
        elif pval != "success":
            errors.append(f"phase {pname} outcome={pval!r} (expected 'success')")

    combined_logs: List[str] = []
    test_log = os.path.join(out_dir, "test.log")
    device_log = os.path.join(out_dir, "device.log")
    if os.path.exists(test_log):
        combined_logs.append(_read_text(test_log))
    else:
        errors.append(f"missing test.log: {test_log}")
    if os.path.exists(device_log):
        combined_logs.append(_read_text(device_log))
    log_text = "\n".join(combined_logs)

    driver_stats_path = os.path.join(out_dir, "driver_log_stats.json")
    driver_stats: Optional[Dict[str, Any]] = None
    if os.path.exists(driver_stats_path):
        try:
            driver_stats = _load_json(driver_stats_path)
        except Exception as exc:
            errors.append(f"unreadable driver_log_stats.json: {exc}")
        if isinstance(driver_stats, dict):
            if driver_stats.get("ws_subscribed") is not True:
                errors.append(
                    f"driver VM Service stdout subscription failed: ws_subscribed={driver_stats.get('ws_subscribed')!r} error={driver_stats.get('error')!r}"
                )
            stdout_lines = driver_stats.get("stdout_lines", 0)
            if not isinstance(stdout_lines, int) or stdout_lines <= 0:
                errors.append(
                    f"driver captured zero device stdout lines (stdout_lines={stdout_lines!r})"
                )
    elif require_driver_stats:
        errors.append(f"missing driver_log_stats.json: {driver_stats_path}")

    if check_timeout_summaries:
        _check_timeout_summary(
            os.path.join(out_dir, "build_timeout_summary.json"), errors, "build"
        )
        _check_timeout_summary(
            os.path.join(out_dir, "timeout_summary.json"), errors, "drive"
        )

    marker_checks: Dict[str, bool] = {}
    env_blocked = False
    eb_marker = spec.get("env_blocked_marker")
    if suite == "clip_save" and _is_clip_sim_audio_env_blocked(log_text):
        env_blocked = True
        errors.append(f"real-audio gate reported ENV_BLOCKED marker: {eb_marker}")
    elif eb_marker and eb_marker in log_text and "[E131_REAL_AUDIO_GATE] status=PASS" not in log_text:
        env_blocked = True
        errors.append(f"real-audio gate reported ENV_BLOCKED marker: {eb_marker}")

    for marker in spec["required_markers"]:
        found = marker in log_text
        marker_checks[marker] = found
        if not found:
            errors.append(f"missing required marker in logs: {marker!r}")

    artifact_checks: Dict[str, Any] = {"videos": {}, "globs": {}}
    for kind, filename in spec["required_videos"]:
        root = _resolve_root(kind, out_dir, evidence_dir)
        vpath = os.path.join(root, filename)
        size = os.path.getsize(vpath) if os.path.isfile(vpath) else 0
        ok = size >= MIN_VIDEO_BYTES
        artifact_checks["videos"][filename] = {"path": vpath, "size": size, "ok": ok}
        if not ok:
            errors.append(
                f"missing or empty required recording {filename} at {vpath} (size={size}B, min={MIN_VIDEO_BYTES}B)"
            )

    for kind, pattern, min_count in spec["required_globs"]:
        root = _resolve_root(kind, out_dir, evidence_dir)
        matches = sorted(
            p
            for p in glob.glob(os.path.join(root, pattern))
            if os.path.isfile(p) and os.path.getsize(p) >= MIN_IMAGE_BYTES
        )
        ok = len(matches) >= min_count
        artifact_checks["globs"][pattern] = {
            "root": root,
            "count": len(matches),
            "min_count": min_count,
            "ok": ok,
        }
        if not ok:
            errors.append(
                f"insufficient non-empty files matching {pattern} in {root} (found={len(matches)}, min={min_count})"
            )

    e131diag_count = 0
    if spec.get("count_e131diag"):
        diag_path = os.path.join(out_dir, "e131diag.log")
        if os.path.exists(diag_path):
            e131diag_count = sum(1 for ln in _read_text(diag_path).splitlines() if ln.strip())
        else:
            e131diag_count = sum(1 for ln in log_text.splitlines() if "[E131DIAG]" in ln)

    if env_blocked:
        status = "ENV_BLOCKED"
    elif not errors:
        status = "PASS"
    else:
        status = "FAIL"

    report: Dict[str, Any] = {
        "schema_version": 1,
        "suite": suite,
        "job": spec["job"],
        "slot": spec["slot"],
        "recorded_at": _utc_now(),
        "status": status,
        "phases": phases,
        "driver_log_stats": driver_stats,
        "marker_checks": marker_checks,
        "artifact_checks": artifact_checks,
        "e131diag_line_count": e131diag_count,
        "errors": errors,
    }
    return report


def write_suite_evidence(
    *,
    suite: str,
    out_dir: str,
    sha: str,
    tree_sha: str,
    run_id: str,
    run_url: str,
    event: str,
    ref: str,
    pr_head_sha: str,
    job_status: str,
    build_outcome: str,
    bootstatus_outcome: str,
    drive_outcome: str,
    verify_outcome: str,
    build_sec: Optional[int],
    bootstatus_sec: Optional[int],
    drive_sec: Optional[int],
    fixture_prep_sec: Optional[int] = None,
    fixture_cache_hit: str = "",
    job_name: Optional[str] = None,
) -> Dict[str, Any]:
    spec = SUITE_SPECS[suite]
    effective_job = (job_name or "").strip() or spec["job"]
    os.makedirs(out_dir, exist_ok=True)
    not_run_marker = os.path.join(out_dir, "GROUP2_NOT_RUN.txt")
    verify_path = os.path.join(out_dir, "evidence_verify.json")
    verify_report: Optional[Dict[str, Any]] = None
    if os.path.exists(verify_path):
        try:
            verify_report = _load_json(verify_path)
        except Exception:
            verify_report = None

    steps_map = {
        "build": build_outcome.strip(),
        "bootstatus": bootstatus_outcome.strip(),
        "drive": drive_outcome.strip(),
        "evidence_verify": verify_outcome.strip(),
    }
    vals = list(steps_map.values())
    guard_status = None

    if suite == "subtitle_layout" and os.path.exists(not_run_marker) and job_status != "failure":
        verdict = "NOT_RUN_BASELINE_ABSENT"
        guard_status = "NOT_RUN"
    elif any(v in INVALID_OUTCOMES for v in vals):
        verdict = "FAIL"
        if suite == "subtitle_layout":
            guard_status = "FAIL"
    elif isinstance(verify_report, dict) and verify_report.get("status") == "ENV_BLOCKED":
        verdict = "ENV_BLOCKED"
        if suite == "subtitle_layout":
            guard_status = "ENV_BLOCKED"
    elif "failure" in vals or "cancelled" in vals or job_status in ("failure", "cancelled"):
        verdict = "FAIL"
        if suite == "subtitle_layout":
            guard_status = "FAIL"
    elif (
        all(v == "success" for v in vals)
        and isinstance(verify_report, dict)
        and verify_report.get("status") == "PASS"
        and job_status in ("success", "")
    ):
        verdict = "PASS"
        if suite == "subtitle_layout":
            guard_status = "EXECUTED"
    elif any(v == "skipped" for v in vals):
        verdict = "NOT_RUN"
        if suite == "subtitle_layout":
            guard_status = "NOT_RUN"
    else:
        verdict = "FAIL"
        if suite == "subtitle_layout":
            guard_status = "FAIL"

    payload: Dict[str, Any] = {
        "schema_version": 1,
        "job": effective_job,
        "suite": suite,
        "slot": spec["slot"],
        "runner_os": "macos-15-intel",
        "sha": sha,
        "short_sha": sha[:7] if len(sha) >= 7 else "",
        "tree_sha": tree_sha,
        "pr_head_sha": pr_head_sha,
        "event": event,
        "ref": ref,
        "run_id": str(run_id),
        "run_url": run_url,
        "recorded_at": _utc_now(),
        "job_status": job_status,
        "status": verdict,
        "steps": steps_map,
        "phases": steps_map,
        "phase_timings_sec": {
            "fixture_prep_sec": fixture_prep_sec,
            "build_sec": build_sec,
            "bootstatus_sec": bootstatus_sec,
            "drive_sec": drive_sec,
        },
        "marker_checks": verify_report.get("marker_checks") if isinstance(verify_report, dict) else {},
        "artifact_checks": verify_report.get("artifact_checks") if isinstance(verify_report, dict) else {},
        "driver_log_stats": verify_report.get("driver_log_stats") if isinstance(verify_report, dict) else None,
        "verify_errors": verify_report.get("errors", []) if isinstance(verify_report, dict) else ["missing evidence_verify.json"],
    }
    if suite == "subtitle_layout":
        payload["group2_guard_status"] = guard_status
    if suite == "clip_save":
        payload["fixture_cache_hit"] = fixture_cache_hit
        payload["e131diag_line_count"] = (
            verify_report.get("e131diag_line_count", 0) if isinstance(verify_report, dict) else 0
        )

    _write_json(os.path.join(out_dir, "gate_evidence.json"), payload)
    return payload


def _validate_evidence_common(
    ev: Dict[str, Any],
    *,
    expected_job: str,
    expected_sha: str,
    expected_tree: str,
    expected_run_id: str,
    errors: List[str],
) -> None:
    if ev.get("job") != expected_job:
        errors.append(f"job mismatch: {ev.get('job')!r} != {expected_job!r}")
    if ev.get("sha") != expected_sha:
        errors.append(f"sha mismatch: {ev.get('sha')!r} != {expected_sha!r}")
    if not expected_tree or ev.get("tree_sha") != expected_tree:
        errors.append(f"tree_sha mismatch: {ev.get('tree_sha')!r} != {expected_tree!r}")
    if str(ev.get("run_id")) != str(expected_run_id):
        errors.append(f"run_id mismatch: {ev.get('run_id')!r} != {expected_run_id!r}")
    steps_map = ev.get("steps")
    if isinstance(steps_map, dict):
        for sk, sv in steps_map.items():
            if sv in INVALID_OUTCOMES:
                errors.append(f"invalid step outcome {sk}={sv!r}")


def aggregate_ios(
    *,
    needs_json: str,
    expected_sha: str,
    expected_tree: str,
    expected_run_id: str,
    run_url: str,
    pr_head_sha: str,
    base_dir: str,
    group2_file_present: bool,
    summary_out: str,
    allow_clip_save_sim_audio_env_blocked: bool = False,
    require_ios_release: bool = True,
    release_job_name: str = "ios-build-release",
    required_suites: Optional[List[str]] = None,
    require_sim_build_job: bool = False,
    require_producer_artifact_ids: bool = False,
    per_module_ios_job: str = "",
) -> Dict[str, Any]:
    needs = json.loads(needs_json) if needs_json.strip() else {}
    failures: List[str] = []
    gates_out: Dict[str, Any] = {}

    active_suites = list(SUITE_SPECS.keys()) if required_suites is None else [
        s for s in SUITE_SPECS.keys() if s in set(required_suites)
    ]
    if required_suites is not None:
        unknown = [s for s in required_suites if s not in SUITE_SPECS]
        if unknown:
            failures.append(f"unknown required suite(s): {unknown}")

    matrix_job = per_module_ios_job.strip()

    # 1. Verify upstream job needs results for every required macOS job.
    required_jobs: List[str] = []
    if require_ios_release:
        required_jobs.append(release_job_name)
    if require_sim_build_job and active_suites:
        required_jobs.append("ios-sim-build")
    if matrix_job:
        if active_suites:
            required_jobs.append(matrix_job)
    else:
        for group_job, g_suites in GROUP_SUITES.items():
            if any(s in active_suites for s in g_suites):
                required_jobs.append(group_job)

    if not required_jobs and not failures:
        failures.append("aggregate-ios invoked with zero required iOS gates (fail-closed)")

    job_results: Dict[str, str] = {}
    for job_name in required_jobs:
        info = needs.get(job_name)
        res = str(info.get("result", "missing")) if isinstance(info, dict) else "missing"
        job_results[job_name] = res
        if res != "success":
            failures.append(f"{job_name}: needs.{job_name}.result={res!r} (expected 'success')")

    producer_artifact_ids: Dict[str, str] = {}
    if require_producer_artifact_ids:
        producer_specs: List[Tuple[str, str]] = [
            (
                job_name,
                "bundle_artifact_id" if job_name == "ios-sim-build" else "evidence_artifact_id",
            )
            for job_name in required_jobs
            if not (matrix_job and job_name == matrix_job)
        ]
        producer_artifact_ids, art_id_errors = resolve_producer_artifact_ids(
            needs, producer_specs
        )
        failures.extend(art_id_errors)

    # 2. Verify ios-build-release (or release.yml package-ios) gate evidence when required.
    if require_ios_release:
        br_path = os.path.join(base_dir, "build_release", "gate_evidence.json")
        br_entry: Dict[str, Any] = {
            "job": release_job_name,
            "needs_result": job_results[release_job_name],
            "evidence_path": br_path,
            "evidence_present": os.path.exists(br_path),
            "verified": False,
            "errors": [],
        }
        if job_results[release_job_name] != "success":
            br_entry["errors"].append(f"needs result={job_results[release_job_name]!r}")
        if not os.path.exists(br_path):
            br_entry["errors"].append("missing gate_evidence.json")
        else:
            try:
                ev = _load_json(br_path)
            except Exception as exc:
                br_entry["errors"].append(f"unreadable json: {exc}")
                ev = None
            if isinstance(ev, dict):
                br_entry["evidence_status"] = ev.get("status")
                br_entry["sha"] = ev.get("sha")
                br_entry["tree_sha"] = ev.get("tree_sha")
                br_entry["run_id"] = ev.get("run_id")
                _validate_evidence_common(
                    ev,
                    expected_job=release_job_name,
                    expected_sha=expected_sha,
                    expected_tree=expected_tree,
                    expected_run_id=expected_run_id,
                    errors=br_entry["errors"],
                )
                if ev.get("status") != "PASS":
                    br_entry["errors"].append(f"evidence status={ev.get('status')!r} (expected 'PASS')")
        br_entry["verified"] = len(br_entry["errors"]) == 0
        if not br_entry["verified"]:
            failures.append(f"{release_job_name}: {'; '.join(br_entry['errors'])}")
        gates_out[release_job_name] = br_entry

    # 3. Verify every required E2E suite (per-module matrix job or legacy Group A/B).
    for suite in active_suites:
        spec = SUITE_SPECS[suite]
        job_name = matrix_job if matrix_job else spec["job"]
        slot = spec["slot"]
        ev_path = os.path.join(base_dir, slot, "gate_evidence.json")
        entry: Dict[str, Any] = {
            "job": job_name,
            "suite": suite,
            "needs_result": job_results[job_name],
            "evidence_path": ev_path,
            "evidence_present": os.path.exists(ev_path),
            "verified": False,
            "errors": [],
        }
        if job_results[job_name] != "success":
            entry["errors"].append(f"needs.{job_name}.result={job_results[job_name]!r}")
        if not os.path.exists(ev_path):
            entry["errors"].append("missing gate_evidence.json")
        else:
            try:
                ev = _load_json(ev_path)
            except Exception as exc:
                entry["errors"].append(f"unreadable json: {exc}")
                ev = None
            if isinstance(ev, dict):
                entry["evidence_status"] = ev.get("status")
                entry["sha"] = ev.get("sha")
                entry["tree_sha"] = ev.get("tree_sha")
                entry["run_id"] = ev.get("run_id")
                _validate_evidence_common(
                    ev,
                    expected_job=job_name,
                    expected_sha=expected_sha,
                    expected_tree=expected_tree,
                    expected_run_id=expected_run_id,
                    errors=entry["errors"],
                )
                ev_status = ev.get("status")
                phases = ev.get("phases")
                if suite == "subtitle_layout":
                    not_run_marker = os.path.join(base_dir, slot, "GROUP2_NOT_RUN.txt")
                    if group2_file_present:
                        if ev_status != "PASS" or ev.get("group2_guard_status") != "EXECUTED":
                            entry["errors"].append(
                                f"subtitle_layout test exists but status={ev_status!r} guard={ev.get('group2_guard_status')!r}"
                            )
                        elif not isinstance(phases, dict) or not all(
                            phases.get(k) == "success"
                            for k in ("build", "bootstatus", "drive", "evidence_verify")
                        ):
                            entry["errors"].append(f"incomplete/failed phases={phases!r}")
                    else:
                        not_run_ok = (
                            ev_status == "NOT_RUN_BASELINE_ABSENT"
                            and os.path.exists(not_run_marker)
                            and job_results[job_name] == "success"
                        )
                        if ev_status != "PASS" and not not_run_ok:
                            entry["errors"].append(f"unexpected subtitle_layout status={ev_status!r}")
                else:
                    clip_sim_env_blocked_ok = False
                    if (
                        suite == "clip_save"
                        and allow_clip_save_sim_audio_env_blocked
                        and ev_status == "ENV_BLOCKED"
                        and isinstance(phases, dict)
                        and phases.get("build") == "success"
                        and phases.get("bootstatus") == "success"
                    ):
                        mchecks = ev.get("marker_checks") or {}
                        clip_log = ""
                        for lf in ("test.log", "device.log"):
                            lp = os.path.join(base_dir, slot, lf)
                            if os.path.isfile(lp):
                                with open(lp, encoding="utf-8", errors="replace") as lfh:
                                    clip_log += "\n" + lfh.read()
                        if (
                            mchecks.get("[E131] Step 1:") is True
                            and mchecks.get("[E131] Step 6:") is True
                            and "E131_E2E_EVIDENCE platform=ios" in clip_log
                            and _is_clip_sim_audio_env_blocked(clip_log)
                        ):
                            clip_sim_env_blocked_ok = True
                            entry["sim_steps_1_to_6"] = "PASS"
                            entry["real_audio_gate_ios_sim"] = "ENV_BLOCKED"
                            entry["physical_device_audio_acceptance_required"] = True
                            entry["env_blocked_reason"] = (
                                "upstream media_kit_libs_ios_video 1.1.4 disables ao on iossimulator "
                                "(enabled on ios-arm64; real device audio acceptance required)"
                            )
                    if clip_sim_env_blocked_ok:
                        pass
                    elif ev_status != "PASS":
                        entry["errors"].append(f"evidence status={ev_status!r} (expected 'PASS')")
                    elif not isinstance(phases, dict) or not all(
                        phases.get(k) == "success"
                        for k in ("build", "bootstatus", "drive", "evidence_verify")
                    ):
                        entry["errors"].append(f"incomplete/failed phases={phases!r}")
                    if not clip_sim_env_blocked_ok and ev.get("verify_errors"):
                        entry["errors"].append(f"verify_errors={ev.get('verify_errors')!r}")
                if suite == "clip_save":
                    entry["e131diag_line_count"] = ev.get("e131diag_line_count", 0)
        entry["verified"] = len(entry["errors"]) == 0
        if not entry["verified"]:
            failures.append(f"{suite} ({job_name}): {'; '.join(entry['errors'])}")
        gates_out[suite] = entry

    required_gates_list = ([release_job_name] if require_ios_release else []) + active_suites
    overall_status = "PASS" if not failures else "FAIL"
    summary: Dict[str, Any] = {
        "schema_version": 1,
        "job": "build-ios",
        "sha": expected_sha,
        "short_sha": expected_sha[:7] if len(expected_sha) >= 7 else "",
        "tree_sha": expected_tree,
        "pr_head_sha": pr_head_sha,
        "run_id": str(expected_run_id),
        "run_url": run_url,
        "recorded_at": _utc_now(),
        "status": overall_status,
        "job_results": job_results,
        "required_jobs": required_jobs,
        "required_gates": required_gates_list,
        "producer_artifact_ids": producer_artifact_ids,
        "gates": gates_out,
        "failures": failures,
    }
    _write_json(summary_out, summary)
    return summary


def select_latest_module_evidence(
    *,
    staging_dir: str,
    dest_dir: str,
    required_suites: Sequence[str],
    expected_run_id: str,
    max_attempt: int,
) -> Dict[str, Any]:
    """Select the highest numeric attempt <= max_attempt for each suite from
    isolated `echo-ios-module-<suite>-<run_id>-attempt<N>` directories.

    Guarantees partial reruns ("Re-run failed jobs") pick up passing suites
    from attempt 1 alongside freshly re-run suites from attempt 2 without ever
    mixing files across attempts or accepting mismatched run IDs.
    """
    import shutil

    run_id_str = str(expected_run_id).strip()
    selected: Dict[str, Any] = {}
    errors: List[str] = []

    os.makedirs(dest_dir, exist_ok=True)
    for suite in required_suites:
        if suite not in SUITE_SPECS:
            errors.append(f"unknown suite: {suite}")
            continue
        slot = SUITE_SPECS[suite]["slot"]
        pat = re.compile(rf"^echo-ios-module-{re.escape(suite)}-{re.escape(run_id_str)}-attempt([1-9][0-9]*)$")
        candidates: List[Tuple[int, str]] = []
        if os.path.isdir(staging_dir):
            for entry in os.listdir(staging_dir):
                m = pat.fullmatch(entry)
                if not m:
                    continue
                attempt_num = int(m.group(1))
                if attempt_num > max_attempt:
                    continue
                candidates.append((attempt_num, os.path.join(staging_dir, entry)))
        if not candidates:
            errors.append(
                f"no matching module evidence dir for suite={suite!r} run_id={run_id_str!r} attempt<={max_attempt}"
            )
            continue
        candidates.sort(key=lambda x: x[0])
        win_attempt, win_art_dir = candidates[-1]
        win_src = os.path.join(win_art_dir, slot)
        if not os.path.isdir(win_src):
            errors.append(
                f"latest attempt dir for suite={suite!r} (attempt={win_attempt}) is missing suite slot dir {slot!r} "
                "(fail-closed: refusing fallback to older attempt)"
            )
            continue
        win_gate_ev = os.path.join(win_src, "gate_evidence.json")
        if not os.path.isfile(win_gate_ev):
            errors.append(
                f"latest attempt dir for suite={suite!r} (attempt={win_attempt}) is missing gate_evidence.json "
                "(fail-closed: refusing fallback to older attempt)"
            )
            continue
        slot_dst = os.path.join(dest_dir, slot)
        if os.path.exists(slot_dst):
            shutil.rmtree(slot_dst)
        shutil.copytree(win_src, slot_dst)
        selected[suite] = {
            "attempt": win_attempt,
            "slot": slot,
            "source_dir": win_src,
            "dest_dir": slot_dst,
        }

    return {
        "run_id": run_id_str,
        "max_attempt": max_attempt,
        "selected": selected,
        "errors": errors,
        "status": "PASS" if not errors else "FAIL",
    }


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Fail-closed iOS E2E evidence helper")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_verify = sub.add_parser("verify-suite")
    p_verify.add_argument("--suite", required=True, choices=sorted(SUITE_SPECS.keys()))
    p_verify.add_argument("--out-dir", required=True)
    p_verify.add_argument("--evidence-dir", default="")
    p_verify.add_argument("--build-outcome", required=True)
    p_verify.add_argument("--bootstatus-outcome", required=True)
    p_verify.add_argument("--drive-outcome", required=True)
    p_verify.add_argument("--no-require-driver-stats", action="store_true")
    p_verify.add_argument("--no-check-timeout-summaries", action="store_true")
    p_verify.add_argument("--report-out", default="")

    p_write = sub.add_parser("write-suite-evidence")
    p_write.add_argument("--suite", required=True, choices=sorted(SUITE_SPECS.keys()))
    p_write.add_argument("--out-dir", required=True)
    p_write.add_argument("--sha", default="")
    p_write.add_argument("--tree-sha", default="")
    p_write.add_argument("--run-id", default="")
    p_write.add_argument("--run-url", default="")
    p_write.add_argument("--event", default="")
    p_write.add_argument("--ref", default="")
    p_write.add_argument("--pr-head-sha", default="")
    p_write.add_argument("--job-status", default="")
    p_write.add_argument("--build-outcome", required=True)
    p_write.add_argument("--bootstatus-outcome", required=True)
    p_write.add_argument("--drive-outcome", required=True)
    p_write.add_argument("--verify-outcome", required=True)
    p_write.add_argument("--build-sec", default="")
    p_write.add_argument("--bootstatus-sec", default="")
    p_write.add_argument("--drive-sec", default="")
    p_write.add_argument("--fixture-prep-sec", default="")
    p_write.add_argument("--fixture-cache-hit", default="")
    p_write.add_argument("--job-name", default="")

    p_sel = sub.add_parser("select-latest-module-evidence")
    p_sel.add_argument("--staging-dir", required=True)
    p_sel.add_argument("--dest-dir", required=True)
    p_sel.add_argument("--required-suites", required=True)
    p_sel.add_argument("--expected-run-id", required=True)
    p_sel.add_argument("--max-attempt", type=int, required=True)

    p_agg = sub.add_parser("aggregate-ios")
    p_agg.add_argument("--needs-json", required=True)
    p_agg.add_argument("--expected-sha", required=True)
    p_agg.add_argument("--expected-tree", required=True)
    p_agg.add_argument("--expected-run-id", required=True)
    p_agg.add_argument("--run-url", default="")
    p_agg.add_argument("--pr-head-sha", default="")
    p_agg.add_argument("--base-dir", default="dist/e2e")
    p_agg.add_argument("--group2-file", default="apps/echo_app/integration_test/mobile_subtitle_layout_e2e_test.dart")
    p_agg.add_argument("--allow-clip-save-sim-audio-env-blocked", action="store_true")
    p_agg.add_argument("--required-ios-release", default="true")
    p_agg.add_argument("--release-job-name", default="ios-build-release")
    p_agg.add_argument("--required-suites", default="")
    p_agg.add_argument("--require-sim-build-job", action="store_true")
    p_agg.add_argument("--require-producer-artifact-ids", action="store_true")
    p_agg.add_argument("--per-module-ios-job", default="")
    p_agg.add_argument("--summary-out", default="dist/e2e/ios_gate_summary.json")

    args = parser.parse_args(argv)
    if args.cmd == "verify-suite":
        report = verify_suite(
            suite=args.suite,
            out_dir=args.out_dir,
            evidence_dir=args.evidence_dir,
            build_outcome=args.build_outcome,
            bootstatus_outcome=args.bootstatus_outcome,
            drive_outcome=args.drive_outcome,
            require_driver_stats=not args.no_require_driver_stats,
            check_timeout_summaries=not args.no_check_timeout_summaries,
        )
        report_path = args.report_out or os.path.join(args.out_dir, "evidence_verify.json")
        _write_json(report_path, report)
        print(json.dumps(report, indent=2))
        if report["status"] != "PASS":
            for err in report["errors"]:
                print(f"::error::{args.suite} evidence verify failed: {err}", file=sys.stderr)
            return 1
        return 0

    if args.cmd == "write-suite-evidence":
        sha = args.sha or _git_rev("HEAD")
        tree_sha = args.tree_sha or _git_rev("HEAD^{tree}")
        payload = write_suite_evidence(
            suite=args.suite,
            out_dir=args.out_dir,
            sha=sha,
            tree_sha=tree_sha,
            run_id=args.run_id,
            run_url=args.run_url,
            event=args.event,
            ref=args.ref,
            pr_head_sha=args.pr_head_sha,
            job_status=args.job_status,
            build_outcome=args.build_outcome,
            bootstatus_outcome=args.bootstatus_outcome,
            drive_outcome=args.drive_outcome,
            verify_outcome=args.verify_outcome,
            build_sec=_opt_int(args.build_sec),
            bootstatus_sec=_opt_int(args.bootstatus_sec),
            drive_sec=_opt_int(args.drive_sec),
            fixture_prep_sec=_opt_int(args.fixture_prep_sec),
            fixture_cache_hit=args.fixture_cache_hit,
            job_name=args.job_name or None,
        )
        print(json.dumps(payload, indent=2))
        return 0

    if args.cmd == "select-latest-module-evidence":
        req_suites = [s.strip() for s in args.required_suites.split(",") if s.strip()]
        res = select_latest_module_evidence(
            staging_dir=args.staging_dir,
            dest_dir=args.dest_dir,
            required_suites=req_suites,
            expected_run_id=args.expected_run_id,
            max_attempt=args.max_attempt,
        )
        print(json.dumps(res, indent=2))
        if res["status"] != "PASS":
            for msg in res["errors"]:
                print(f"::error::module evidence selection failed: {msg}", file=sys.stderr)
            return 1
        return 0

    if args.cmd == "aggregate-ios":
        req_release = args.required_ios_release.strip().lower() not in ("false", "0", "no")
        req_suites: Optional[List[str]]
        if args.required_suites.strip() == "":
            req_suites = None
        elif args.required_suites.strip().lower() == "none":
            req_suites = []
        else:
            req_suites = [s.strip() for s in args.required_suites.split(",") if s.strip()]
        summary = aggregate_ios(
            needs_json=args.needs_json,
            expected_sha=args.expected_sha,
            expected_tree=args.expected_tree,
            expected_run_id=args.expected_run_id,
            run_url=args.run_url,
            pr_head_sha=args.pr_head_sha,
            base_dir=args.base_dir,
            group2_file_present=os.path.exists(args.group2_file),
            summary_out=args.summary_out,
            allow_clip_save_sim_audio_env_blocked=args.allow_clip_save_sim_audio_env_blocked,
            require_ios_release=req_release,
            release_job_name=args.release_job_name,
            required_suites=req_suites,
            require_sim_build_job=args.require_sim_build_job,
            require_producer_artifact_ids=args.require_producer_artifact_ids,
            per_module_ios_job=args.per_module_ios_job,
        )
        print(json.dumps(summary, indent=2))
        step_summary = os.environ.get("GITHUB_STEP_SUMMARY")
        if step_summary:
            with open(step_summary, "a", encoding="utf-8") as sf:
                sf.write(
                    f"## Split iOS Gate Summary (`{summary['short_sha']}`, run `{summary['run_id']}`): **{summary['status']}**\n\n"
                )
                sf.write("| Gate | Job | `needs` Result | Evidence Status | Verified |\n|---|---|---|---|---|\n")
                for gname, g in summary["gates"].items():
                    sf.write(
                        f"| `{gname}` | `{g['job']}` | `{g['needs_result']}` | `{g.get('evidence_status', 'MISSING')}` | `{g['verified']}` |\n"
                    )
                sf.write("\n")
        if summary["status"] != "PASS":
            for msg in summary["failures"]:
                print(f"::error::iOS gate failed: {msg}", file=sys.stderr)
            return 1
        return 0

    return 2


if __name__ == "__main__":
    raise SystemExit(main())
