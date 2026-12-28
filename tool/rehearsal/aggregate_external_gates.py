#!/usr/bin/env python3
"""Aggregate real same-SHA Windows CI evidence for `windows_existing_behavior`.

MANDATORY checks on the exact HEAD SHA (zero optional fallbacks, zero hardcoded PASS):
  1. Check-run `verify` (windows-latest) == completed/success
  2. Check-run `build-windows` (windows-latest) == completed/success
  3. Non-expired, non-empty preview artifact `echo-speak-dev-windows-x64-<sha7>`
  4. Non-expired, non-empty artifact `echo-windows-verify-evidence-<sha7>` containing
     `windows_verify_evidence.json`:
       - `sha == target_sha`
       - `tree_sha == expected_tree_sha`
       - `run_id == matched_ci_run_id`
       - `status == "PASS"`
       - steps all `"success"`: `architecture_guard`, `static_analysis`,
         `unit_and_widget_tests`, `smb_connect_strict_signature_tests`
  5. Non-expired, non-empty artifact `echo-windows-build-evidence-<sha7>` containing
     `windows_build_evidence.json`:
       - `sha == target_sha`
       - `tree_sha == expected_tree_sha`
       - `run_id == matched_ci_run_id`
       - `status == "PASS"`
       - steps all `"success"`: `build_windows_release`, `write_build_provenance`,
         `package_windows_artifact`, `upload_windows_artifact`

Strict 4-state verdict:
  - PASS    : all 5 requirements above satisfied
  - FAIL    : any check failed, either evidence artifact missing/expired/empty/
              unreadable, any identity field missing or mismatched, status=FAIL/invalid,
              or any required step != "success"
  - NOT_RUN : either evidence reports status=NOT_RUN (when no FAIL exists),
              bounded wait timed out before Windows jobs completed, OR token/API unavailable

Supports `--fixture-json` for deterministic offline static verification of
bounded waiting, identity binding, and both evidence payloads without triggering CI.
"""

from __future__ import annotations

import argparse
import io
import json
import os
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile
from typing import Any, Callable


REQUIRED_CHECKS = ("verify", "build-windows")
REQUIRED_VERIFY_STEPS = (
    "architecture_guard",
    "static_analysis",
    "unit_and_widget_tests",
    "smb_connect_strict_signature_tests",
)
REQUIRED_BUILD_STEPS = (
    "build_windows_release",
    "write_build_provenance",
    "package_windows_artifact",
    "upload_windows_artifact",
)
VERIFY_EVIDENCE_FILENAME = "windows_verify_evidence.json"
BUILD_EVIDENCE_FILENAME = "windows_build_evidence.json"
SCOPE_DECLARATION = (
    "本项只覆盖同 SHA 的 Windows 静态/单元/构建回归（verify + build-windows 两 job 的结论与产物），"
    "不含原生 GPU/audio 实跑，也不是物理验收。"
)


class _StripAuthOnCrossOriginRedirect(urllib.request.HTTPRedirectHandler):
    """Strip Authorization header when GitHub redirects artifact zips to Azure blob."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        new_req = super().redirect_request(req, fp, code, msg, headers, newurl)
        if new_req is None:
            return None
        old_host = urllib.parse.urlparse(req.full_url).netloc.lower()
        new_host = urllib.parse.urlparse(newurl).netloc.lower()
        if old_host != new_host:
            new_req.headers.pop("Authorization", None)
            new_req.unredirected_hdrs.pop("Authorization", None)
        return new_req


def _http_get_json(url: str, token: str) -> dict[str, Any]:
    req = urllib.request.Request(
        url,
        headers={
            "Accept": "application/vnd.github+json",
            "Authorization": f"Bearer {token}",
            "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "fresa-rehearsal-aggregator",
        },
    )
    with urllib.request.urlopen(req, timeout=20) as resp:
        return json.loads(resp.read().decode("utf-8"))


def _download_json_from_artifact_zip(download_url: str, token: str, filename: str) -> dict[str, Any]:
    opener = urllib.request.build_opener(_StripAuthOnCrossOriginRedirect())
    req = urllib.request.Request(
        download_url,
        headers={
            "Accept": "application/vnd.github+json",
            "Authorization": f"Bearer {token}",
            "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "fresa-rehearsal-aggregator",
        },
    )
    with opener.open(req, timeout=30) as resp:
        zip_bytes = resp.read()
    with zipfile.ZipFile(io.BytesIO(zip_bytes)) as zf:
        matches = [n for n in zf.namelist() if os.path.basename(n) == filename]
        if not matches:
            raise ValueError(f"{filename} not found in artifact zip: {zf.namelist()}")
        return json.loads(zf.read(matches[0]).decode("utf-8-sig"))


def _find_valid_artifact(artifacts: list[dict[str, Any]], expected_name: str) -> dict[str, Any] | None:
    for art in artifacts:
        if (
            art.get("name") == expected_name
            and not art.get("expired", False)
            and (art.get("size_in_bytes") or 0) > 0
        ):
            return {
                "id": art.get("id"),
                "name": art.get("name"),
                "size_in_bytes": art.get("size_in_bytes"),
                "expired": bool(art.get("expired", False)),
                "archive_download_url": art.get("archive_download_url"),
            }
    return None


def _validate_identity_binding(
    label: str,
    payload: dict[str, Any],
    expected_sha: str,
    expected_tree_sha: str,
    expected_run_id: str,
) -> tuple[str | None, str | None]:
    """Return (reason_code, error_message) or (None, None) when sha/run_id/tree_sha match."""
    mismatches: list[str] = []
    reason: str | None = None

    actual_sha = payload.get("sha")
    if actual_sha != expected_sha:
        mismatches.append(f"{label}.sha expected={expected_sha!r} actual={actual_sha!r}")
        reason = reason or "sha_mismatch"

    actual_run_id = payload.get("run_id")
    if actual_run_id is None or str(actual_run_id).strip() == "":
        mismatches.append(f"{label}.run_id expected={expected_run_id!r} actual={actual_run_id!r} (missing)")
        reason = reason or "run_id_mismatch"
    elif str(actual_run_id) != str(expected_run_id):
        mismatches.append(f"{label}.run_id expected={expected_run_id!r} actual={actual_run_id!r}")
        reason = reason or "run_id_mismatch"

    actual_tree_sha = payload.get("tree_sha")
    if not expected_tree_sha:
        mismatches.append(f"{label}.tree_sha expected_tree_sha_missing actual={actual_tree_sha!r}")
        reason = reason or "tree_sha_mismatch"
    elif actual_tree_sha is None or str(actual_tree_sha).strip() == "":
        mismatches.append(f"{label}.tree_sha expected={expected_tree_sha!r} actual={actual_tree_sha!r} (missing)")
        reason = reason or "tree_sha_mismatch"
    elif str(actual_tree_sha) != str(expected_tree_sha):
        mismatches.append(f"{label}.tree_sha expected={expected_tree_sha!r} actual={actual_tree_sha!r}")
        reason = reason or "tree_sha_mismatch"

    if mismatches:
        return reason, "; ".join(mismatches)
    return None, None


def _evaluate_evidence_payload(
    prefix: str,
    filename: str,
    required_steps: tuple[str, ...],
    artifact_name: str,
    artifact_meta: dict[str, Any],
    payload: dict[str, Any] | None,
    load_error: str,
    expected_sha: str,
    expected_tree_sha: str,
    expected_run_id: str,
) -> tuple[str, bool, str, str]:
    """Return (status, prereq_ready, reason, basis_text)."""
    if load_error or payload is None:
        return (
            "FAIL",
            False,
            f"{prefix}_evidence_unreadable",
            f"artifact `{artifact_name}` (id={artifact_meta['id']}) could not be parsed: {load_error or 'empty payload'}",
        )
    id_reason, id_err = _validate_identity_binding(
        label=filename,
        payload=payload,
        expected_sha=expected_sha,
        expected_tree_sha=expected_tree_sha,
        expected_run_id=expected_run_id,
    )
    if id_err:
        return (
            "FAIL",
            False,
            f"{prefix}_evidence_{id_reason}",
            f"artifact `{artifact_name}` identity binding failed: {id_err}",
        )
    ev_status = payload.get("status")
    steps = payload.get("steps") if isinstance(payload.get("steps"), dict) else {}
    step_states = {s: steps.get(s) for s in required_steps}
    bad_steps = [f"{s}={step_states[s]!r}" for s in required_steps if step_states[s] != "success"]

    if ev_status == "NOT_RUN":
        return (
            "NOT_RUN",
            False,
            f"{prefix}_evidence_not_run",
            f"artifact `{artifact_name}` {filename} sha={expected_sha} run_id={expected_run_id} tree_sha={expected_tree_sha} status=NOT_RUN steps={step_states}",
        )
    if ev_status == "FAIL":
        return (
            "FAIL",
            True,
            f"{prefix}_evidence_failed",
            f"artifact `{artifact_name}` {filename} sha={expected_sha} run_id={expected_run_id} tree_sha={expected_tree_sha} status=FAIL steps={step_states}",
        )
    if ev_status != "PASS":
        return (
            "FAIL",
            False,
            f"{prefix}_evidence_invalid_status",
            f"artifact `{artifact_name}` {filename} invalid status={ev_status!r} steps={step_states}",
        )
    if bad_steps:
        return (
            "FAIL",
            True,
            f"{prefix}_evidence_step_not_success",
            f"artifact `{artifact_name}` {filename} status=PASS but non-success steps: {', '.join(bad_steps)}",
        )
    return (
        "PASS",
        True,
        f"{prefix}_evidence_verified",
        f"artifact `{artifact_name}` (id={artifact_meta['id']}, {artifact_meta['size_in_bytes']} B) {filename} sha={expected_sha} run_id={expected_run_id} tree_sha={expected_tree_sha} status=PASS steps={step_states}",
    )


def evaluate_snapshot(
    sha: str,
    check_runs: list[dict[str, Any]],
    ci_runs: list[dict[str, Any]],
    artifacts_by_run: dict[str, list[dict[str, Any]]],
    elapsed_sec: float,
    timed_out: bool,
    verify_evidence_by_run: dict[str, dict[str, Any]] | None = None,
    build_evidence_by_run: dict[str, dict[str, Any]] | None = None,
    evidence_loader: Callable[[dict[str, Any], str], dict[str, Any]] | None = None,
    expected_tree_sha: str = "",
) -> dict[str, Any]:
    short_sha = sha[:7]
    expected_preview_artifact = f"echo-speak-dev-windows-x64-{short_sha}"
    expected_verify_artifact = f"echo-windows-verify-evidence-{short_sha}"
    expected_build_artifact = f"echo-windows-build-evidence-{short_sha}"

    latest_checks: dict[str, dict[str, Any]] = {}
    for cr in check_runs:
        name = cr.get("name")
        if name in REQUIRED_CHECKS:
            prev = latest_checks.get(name)
            if prev is None or (cr.get("id") or 0) > (prev.get("id") or 0):
                latest_checks[name] = cr

    check_summary = {
        name: {
            "id": latest_checks[name].get("id"),
            "status": latest_checks[name].get("status"),
            "conclusion": latest_checks[name].get("conclusion"),
            "html_url": latest_checks[name].get("html_url"),
        }
        if name in latest_checks
        else None
        for name in REQUIRED_CHECKS
    }

    failed_checks = [
        f"{name}={latest_checks[name].get('conclusion')}"
        for name in REQUIRED_CHECKS
        if name in latest_checks
        and latest_checks[name].get("status") == "completed"
        and latest_checks[name].get("conclusion") != "success"
    ]
    if failed_checks:
        return {
            "status": "FAIL",
            "prereq_ready": True,
            "reason": "windows_check_failed",
            "scope_declaration": SCOPE_DECLARATION,
            "evidence_basis": f"Windows check-run failure on {sha}: {', '.join(failed_checks)}",
            "checks": check_summary,
            "expected_preview_artifact": expected_preview_artifact,
            "expected_verify_artifact": expected_verify_artifact,
            "expected_build_artifact": expected_build_artifact,
            "artifact": None,
            "verify_artifact": None,
            "build_artifact": None,
            "verify_evidence": None,
            "build_evidence": None,
            "elapsed_sec": round(elapsed_sec, 1),
        }

    missing_or_pending = [
        name
        for name in REQUIRED_CHECKS
        if name not in latest_checks or latest_checks[name].get("status") != "completed"
    ]
    if missing_or_pending:
        if timed_out:
            return {
                "status": "NOT_RUN",
                "prereq_ready": False,
                "reason": "timeout_waiting_for_windows_ci",
                "scope_declaration": SCOPE_DECLARATION,
                "evidence_basis": (
                    f"Timed out after {round(elapsed_sec, 1)}s waiting for same-SHA Windows checks "
                    f"({', '.join(missing_or_pending)}) on {sha}"
                ),
                "checks": check_summary,
                "expected_preview_artifact": expected_preview_artifact,
                "expected_verify_artifact": expected_verify_artifact,
                "expected_build_artifact": expected_build_artifact,
                "artifact": None,
                "verify_artifact": None,
                "build_artifact": None,
                "verify_evidence": None,
                "build_evidence": None,
                "elapsed_sec": round(elapsed_sec, 1),
            }
        return {
            "status": "PENDING",
            "prereq_ready": False,
            "reason": "waiting_for_windows_ci",
            "pending_checks": missing_or_pending,
            "checks": check_summary,
            "elapsed_sec": round(elapsed_sec, 1),
        }

    matching_runs = [
        r for r in ci_runs
        if r.get("head_sha") == sha and r.get("path", "").endswith("/ci.yml")
    ]
    if not matching_runs:
        matching_runs = [r for r in ci_runs if r.get("head_sha") == sha and r.get("name") == "CI"]
    matching_runs.sort(key=lambda r: r.get("id") or 0, reverse=True)

    matched_preview_art = None
    matched_verify_art = None
    matched_build_art = None
    matched_run = None
    matched_run_id = ""
    for run in matching_runs:
        rid = str(run.get("id"))
        arts = artifacts_by_run.get(rid, [])
        p_art = _find_valid_artifact(arts, expected_preview_artifact)
        v_art = _find_valid_artifact(arts, expected_verify_artifact)
        b_art = _find_valid_artifact(arts, expected_build_artifact)
        if p_art and v_art and b_art:
            matched_preview_art, matched_verify_art, matched_build_art = p_art, v_art, b_art
            matched_run = {"id": run.get("id"), "html_url": run.get("html_url"), "conclusion": run.get("conclusion")}
            matched_run_id = rid
            break
        if matched_run is None:
            matched_preview_art, matched_verify_art, matched_build_art = p_art, v_art, b_art
            matched_run = {"id": run.get("id"), "html_url": run.get("html_url"), "conclusion": run.get("conclusion")}
            matched_run_id = rid

    missing_arts = []
    if matched_preview_art is None:
        missing_arts.append(expected_preview_artifact)
    if matched_verify_art is None:
        missing_arts.append(expected_verify_artifact)
    if matched_build_art is None:
        missing_arts.append(expected_build_artifact)
    if missing_arts:
        return {
            "status": "FAIL",
            "prereq_ready": False,
            "reason": "missing_windows_evidence_artifact",
            "scope_declaration": SCOPE_DECLARATION,
            "evidence_basis": (
                f"Windows checks verify & build-windows succeeded on {sha}, "
                f"but required non-expired non-empty artifact(s) missing: {', '.join(missing_arts)}"
            ),
            "checks": check_summary,
            "expected_preview_artifact": expected_preview_artifact,
            "expected_verify_artifact": expected_verify_artifact,
            "expected_build_artifact": expected_build_artifact,
            "artifact": matched_preview_art,
            "verify_artifact": matched_verify_art,
            "build_artifact": matched_build_art,
            "verify_evidence": None,
            "build_evidence": None,
            "ci_run": matched_run,
            "elapsed_sec": round(elapsed_sec, 1),
        }

    def _load(cache: dict[str, dict[str, Any]] | None, art_meta: dict[str, Any], fname: str):
        if cache is not None and matched_run_id in cache:
            return cache[matched_run_id], ""
        if evidence_loader is not None:
            try:
                return evidence_loader(art_meta, fname), ""
            except Exception as exc:  # noqa: BLE001
                return None, f"{type(exc).__name__}: {exc}"
        return None, "no evidence loader configured"

    v_payload, v_err = _load(verify_evidence_by_run, matched_verify_art, VERIFY_EVIDENCE_FILENAME)
    b_payload, b_err = _load(build_evidence_by_run, matched_build_art, BUILD_EVIDENCE_FILENAME)

    v_res = _evaluate_evidence_payload(
        prefix="verify",
        filename=VERIFY_EVIDENCE_FILENAME,
        required_steps=REQUIRED_VERIFY_STEPS,
        artifact_name=expected_verify_artifact,
        artifact_meta=matched_verify_art,
        payload=v_payload,
        load_error=v_err,
        expected_sha=sha,
        expected_tree_sha=expected_tree_sha,
        expected_run_id=matched_run_id,
    )
    b_res = _evaluate_evidence_payload(
        prefix="build",
        filename=BUILD_EVIDENCE_FILENAME,
        required_steps=REQUIRED_BUILD_STEPS,
        artifact_name=expected_build_artifact,
        artifact_meta=matched_build_art,
        payload=b_payload,
        load_error=b_err,
        expected_sha=sha,
        expected_tree_sha=expected_tree_sha,
        expected_run_id=matched_run_id,
    )

    # Combine strictly: any FAIL => FAIL; else any NOT_RUN => NOT_RUN; else PASS.
    if v_res[0] == "FAIL":
        final_status, final_prereq, final_reason = "FAIL", v_res[1], v_res[2]
    elif b_res[0] == "FAIL":
        final_status, final_prereq, final_reason = "FAIL", b_res[1], b_res[2]
    elif v_res[0] == "NOT_RUN":
        final_status, final_prereq, final_reason = "NOT_RUN", False, v_res[2]
    elif b_res[0] == "NOT_RUN":
        final_status, final_prereq, final_reason = "NOT_RUN", False, b_res[2]
    else:
        final_status, final_prereq, final_reason = "PASS", True, "windows_checks_and_both_evidences_verified"

    return {
        "status": final_status,
        "prereq_ready": final_prereq,
        "reason": final_reason,
        "scope_declaration": SCOPE_DECLARATION,
        "evidence_basis": (
            f"CI run {matched_run_id} on {sha}: verify & build-windows completed/success; "
            f"preview artifact `{expected_preview_artifact}` (id={matched_preview_art['id']}, {matched_preview_art['size_in_bytes']} B); "
            f"{v_res[3]}; {b_res[3]}"
        ),
        "checks": check_summary,
        "expected_preview_artifact": expected_preview_artifact,
        "expected_verify_artifact": expected_verify_artifact,
        "expected_build_artifact": expected_build_artifact,
        "artifact": matched_preview_art,
        "verify_artifact": matched_verify_art,
        "build_artifact": matched_build_art,
        "verify_evidence": v_payload,
        "build_evidence": b_payload,
        "ci_run": matched_run,
        "elapsed_sec": round(elapsed_sec, 1),
    }


def aggregate_windows(
    repo: str,
    sha: str,
    token: str,
    timeout_sec: int,
    poll_sec: int,
    fetch_snapshot: Callable[
        [int],
        tuple[
            list[dict[str, Any]],
            list[dict[str, Any]],
            dict[str, list[dict[str, Any]]],
            dict[str, dict[str, Any]] | None,
            dict[str, dict[str, Any]] | None,
        ],
    ],
    evidence_loader: Callable[[dict[str, Any], str], dict[str, Any]] | None = None,
    sleep_fn: Callable[[float], None] = time.sleep,
    clock_fn: Callable[[], float] = time.monotonic,
    expected_tree_sha: str = "",
) -> dict[str, Any]:
    start = clock_fn()
    attempt = 0
    while True:
        elapsed = clock_fn() - start
        timed_out = elapsed >= timeout_sec
        try:
            check_runs, ci_runs, artifacts_by_run, verify_ev, build_ev = fetch_snapshot(attempt)
        except (urllib.error.URLError, TimeoutError, OSError, ValueError) as exc:
            if timed_out:
                return {
                    "status": "NOT_RUN",
                    "prereq_ready": False,
                    "reason": "github_api_error_timeout",
                    "scope_declaration": SCOPE_DECLARATION,
                    "evidence_basis": f"GitHub API error while waiting for Windows evidence on {sha}: {exc}",
                    "checks": {},
                    "expected_preview_artifact": f"echo-speak-dev-windows-x64-{sha[:7]}",
                    "expected_verify_artifact": f"echo-windows-verify-evidence-{sha[:7]}",
                    "expected_build_artifact": f"echo-windows-build-evidence-{sha[:7]}",
                    "artifact": None,
                    "verify_artifact": None,
                    "build_artifact": None,
                    "verify_evidence": None,
                    "build_evidence": None,
                    "elapsed_sec": round(elapsed, 1),
                }
            sleep_fn(min(poll_sec, max(0.0, timeout_sec - elapsed)))
            attempt += 1
            continue

        verdict = evaluate_snapshot(
            sha=sha,
            check_runs=check_runs,
            ci_runs=ci_runs,
            artifacts_by_run=artifacts_by_run,
            elapsed_sec=elapsed,
            timed_out=timed_out,
            verify_evidence_by_run=verify_ev,
            build_evidence_by_run=build_ev,
            evidence_loader=evidence_loader,
            expected_tree_sha=expected_tree_sha,
        )
        if verdict["status"] != "PENDING":
            return verdict
        remaining = timeout_sec - (clock_fn() - start)
        if remaining <= 0:
            return evaluate_snapshot(
                sha=sha,
                check_runs=check_runs,
                ci_runs=ci_runs,
                artifacts_by_run=artifacts_by_run,
                elapsed_sec=clock_fn() - start,
                timed_out=True,
                verify_evidence_by_run=verify_ev,
                build_evidence_by_run=build_ev,
                evidence_loader=evidence_loader,
                expected_tree_sha=expected_tree_sha,
            )
        sleep_fn(min(poll_sec, remaining))
        attempt += 1


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY", ""))
    parser.add_argument("--sha", required=True)
    parser.add_argument("--expected-tree-sha", default="")
    parser.add_argument("--out", required=True)
    parser.add_argument("--timeout-sec", type=int, default=int(os.environ.get("WINDOWS_WAIT_TIMEOUT_SEC", "1500")))
    parser.add_argument("--poll-sec", type=int, default=int(os.environ.get("WINDOWS_WAIT_POLL_SEC", "30")))
    parser.add_argument("--fixture-json", default="")
    args = parser.parse_args()

    out_dir = os.path.dirname(os.path.abspath(args.out))
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)

    if args.fixture_json:
        with open(args.fixture_json, "r", encoding="utf-8") as fh:
            fixture = json.load(fh)
        snapshots = fixture.get("snapshots", [])
        fake_now = [0.0]

        def _fake_sleep(dt: float) -> None:
            fake_now[0] += dt

        def _fake_fetch(idx: int):
            snap = snapshots[min(idx, len(snapshots) - 1)]
            return (
                snap.get("check_runs", []),
                snap.get("ci_runs", []),
                snap.get("artifacts_by_run", {}),
                snap.get("verify_evidence_by_run"),
                snap.get("build_evidence_by_run"),
            )

        res = aggregate_windows(
            repo=args.repo or "blackSnack/Fresa",
            sha=args.sha,
            token="fixture",
            timeout_sec=args.timeout_sec,
            poll_sec=args.poll_sec,
            fetch_snapshot=_fake_fetch,
            sleep_fn=_fake_sleep,
            clock_fn=lambda: fake_now[0],
            expected_tree_sha=args.expected_tree_sha,
        )
    else:
        token = os.environ.get("GITHUB_TOKEN", "")
        if not token or not args.repo:
            res = {
                "status": "NOT_RUN",
                "prereq_ready": False,
                "reason": "missing_github_token_or_repo",
                "scope_declaration": SCOPE_DECLARATION,
                "evidence_basis": (
                    f"Cannot query same-SHA Windows evidence for {args.sha}: "
                    f"GITHUB_TOKEN_present={bool(token)} GITHUB_REPOSITORY={args.repo!r}"
                ),
                "checks": {},
                "expected_preview_artifact": f"echo-speak-dev-windows-x64-{args.sha[:7]}",
                "expected_verify_artifact": f"echo-windows-verify-evidence-{args.sha[:7]}",
                "expected_build_artifact": f"echo-windows-build-evidence-{args.sha[:7]}",
                "artifact": None,
                "verify_artifact": None,
                "build_artifact": None,
                "verify_evidence": None,
                "build_evidence": None,
                "elapsed_sec": 0.0,
            }
        else:
            api = os.environ.get("GITHUB_API_URL", "https://api.github.com").rstrip("/")

            def _live_fetch(_idx: int):
                cr_resp = _http_get_json(f"{api}/repos/{args.repo}/commits/{args.sha}/check-runs?per_page=100", token)
                runs_resp = _http_get_json(f"{api}/repos/{args.repo}/actions/runs?head_sha={args.sha}&per_page=50", token)
                check_runs = cr_resp.get("check_runs", [])
                ci_runs = runs_resp.get("workflow_runs", [])
                artifacts_by_run: dict[str, list[dict[str, Any]]] = {}
                for run in ci_runs:
                    if run.get("head_sha") == args.sha and (
                        run.get("path", "").endswith("/ci.yml") or run.get("name") == "CI"
                    ):
                        rid = str(run.get("id"))
                        art_resp = _http_get_json(f"{api}/repos/{args.repo}/actions/runs/{rid}/artifacts?per_page=100", token)
                        artifacts_by_run[rid] = art_resp.get("artifacts", [])
                return check_runs, ci_runs, artifacts_by_run, None, None

            def _live_loader(art_meta: dict[str, Any], filename: str) -> dict[str, Any]:
                dl_url = art_meta.get("archive_download_url")
                if not dl_url:
                    raise ValueError(f"artifact {art_meta.get('name')} missing archive_download_url")
                return _download_json_from_artifact_zip(dl_url, token, filename)

            res = aggregate_windows(
                repo=args.repo,
                sha=args.sha,
                token=token,
                timeout_sec=args.timeout_sec,
                poll_sec=args.poll_sec,
                fetch_snapshot=_live_fetch,
                evidence_loader=_live_loader,
                expected_tree_sha=args.expected_tree_sha,
            )

    with open(args.out, "w", encoding="utf-8") as fh:
        json.dump(res, fh, ensure_ascii=False, indent=2)
    print(json.dumps(res, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
