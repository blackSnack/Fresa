#!/usr/bin/env python3
"""Aggregate real same-SHA Windows CI evidence for `windows_existing_behavior`.

Reads GitHub REST API check-runs + workflow artifacts for the exact HEAD SHA:
  1. Check-run `verify` (windows-latest) == completed/success
  2. Check-run `build-windows` (windows-latest) == completed/success
  3. Non-expired, non-empty artifact `echo-speak-dev-windows-x64-<sha7>`
     on the matching CI workflow run (head_sha == sha)
  4. Non-expired, non-empty artifact `echo-windows-verify-evidence-<sha7>`
     containing `windows_verify_evidence.json`, where:
       - `sha == target_sha` (mismatch => fail-closed FAIL)
       - `status == "PASS"` AND all 3 `steps` (`architecture_guard`,
         `static_analysis`, `unit_and_widget_tests`) == `"success"`

Strict 4-state verdict (NEVER hardcodes PASS):
  - PASS    : all 4 requirements above satisfied
  - FAIL    : any check failed, verify evidence SHA mismatch / status=FAIL /
              step != success, OR required artifact missing/expired/empty/corrupt
  - NOT_RUN : verify evidence status == NOT_RUN, bounded wait timed out before
              Windows jobs completed, OR token/API unavailable

Supports `--fixture-json` for deterministic offline static verification of
bounded waiting and all verdict states (including verify evidence checks)
without triggering CI.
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
)
VERIFY_EVIDENCE_FILENAME = "windows_verify_evidence.json"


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


def _download_verify_evidence_json(download_url: str, token: str) -> dict[str, Any]:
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
        matches = [n for n in zf.namelist() if os.path.basename(n) == VERIFY_EVIDENCE_FILENAME]
        if not matches:
            raise ValueError(f"{VERIFY_EVIDENCE_FILENAME} not found in artifact zip: {zf.namelist()}")
        raw = zf.read(matches[0])
        return json.loads(raw.decode("utf-8-sig"))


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


def _evaluate_verify_payload(
    sha: str,
    expected_verify_artifact: str,
    verify_artifact: dict[str, Any],
    payload: dict[str, Any] | None,
    load_error: str = "",
) -> tuple[str, bool, str, str]:
    """Return (status, prereq_ready, reason, evidence_basis_suffix)."""
    if load_error or payload is None:
        return (
            "FAIL",
            False,
            "verify_evidence_unreadable",
            f"artifact `{expected_verify_artifact}` (id={verify_artifact['id']}) could not be parsed: {load_error or 'empty payload'}",
        )
    actual_sha = payload.get("sha")
    if actual_sha != sha:
        return (
            "FAIL",
            False,
            "verify_evidence_sha_mismatch",
            f"artifact `{expected_verify_artifact}` {VERIFY_EVIDENCE_FILENAME} sha mismatch: got {actual_sha!r}, expected {sha!r}",
        )
    ev_status = payload.get("status")
    steps = payload.get("steps") if isinstance(payload.get("steps"), dict) else {}
    step_states = {s: steps.get(s) for s in REQUIRED_VERIFY_STEPS}
    bad_steps = [f"{s}={step_states[s]!r}" for s in REQUIRED_VERIFY_STEPS if step_states[s] != "success"]

    if ev_status == "NOT_RUN":
        return (
            "NOT_RUN",
            False,
            "verify_evidence_not_run",
            f"artifact `{expected_verify_artifact}` {VERIFY_EVIDENCE_FILENAME} sha={actual_sha} reported status=NOT_RUN steps={step_states}",
        )
    if ev_status == "FAIL":
        return (
            "FAIL",
            True,
            "verify_evidence_failed",
            f"artifact `{expected_verify_artifact}` {VERIFY_EVIDENCE_FILENAME} sha={actual_sha} reported status=FAIL steps={step_states}",
        )
    if ev_status != "PASS":
        return (
            "FAIL",
            False,
            "verify_evidence_invalid_status",
            f"artifact `{expected_verify_artifact}` {VERIFY_EVIDENCE_FILENAME} sha={actual_sha} invalid status={ev_status!r} steps={step_states}",
        )
    if bad_steps:
        return (
            "FAIL",
            True,
            "verify_evidence_step_not_success",
            f"artifact `{expected_verify_artifact}` {VERIFY_EVIDENCE_FILENAME} sha={actual_sha} status=PASS but non-success steps: {', '.join(bad_steps)}",
        )
    return (
        "PASS",
        True,
        "windows_checks_and_both_artifacts_verified",
        f"artifact `{expected_verify_artifact}` (id={verify_artifact['id']}, {verify_artifact['size_in_bytes']} B) {VERIFY_EVIDENCE_FILENAME} sha={actual_sha} status=PASS steps={step_states}",
    )


def evaluate_snapshot(
    sha: str,
    check_runs: list[dict[str, Any]],
    ci_runs: list[dict[str, Any]],
    artifacts_by_run: dict[str, list[dict[str, Any]]],
    elapsed_sec: float,
    timed_out: bool,
    verify_evidence_by_run: dict[str, dict[str, Any]] | None = None,
    verify_evidence_loader: Callable[[dict[str, Any]], dict[str, Any]] | None = None,
) -> dict[str, Any]:
    short_sha = sha[:7]
    expected_build_artifact = f"echo-speak-dev-windows-x64-{short_sha}"
    expected_verify_artifact = f"echo-windows-verify-evidence-{short_sha}"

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
            "evidence_basis": f"Windows check-run failure on {sha}: {', '.join(failed_checks)}",
            "checks": check_summary,
            "expected_build_artifact": expected_build_artifact,
            "expected_verify_artifact": expected_verify_artifact,
            "artifact": None,
            "verify_artifact": None,
            "verify_evidence": None,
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
                "evidence_basis": (
                    f"Timed out after {round(elapsed_sec, 1)}s waiting for same-SHA Windows checks "
                    f"({', '.join(missing_or_pending)}) on {sha}"
                ),
                "checks": check_summary,
                "expected_build_artifact": expected_build_artifact,
                "expected_verify_artifact": expected_verify_artifact,
                "artifact": None,
                "verify_artifact": None,
                "verify_evidence": None,
                "elapsed_sec": round(elapsed_sec, 1),
            }
        return {
            "status": "PENDING",
            "prereq_ready": False,
            "reason": "waiting_for_windows_ci",
            "pending_checks": missing_or_pending,
            "checks": check_summary,
            "expected_build_artifact": expected_build_artifact,
            "expected_verify_artifact": expected_verify_artifact,
            "elapsed_sec": round(elapsed_sec, 1),
        }

    matching_runs = [
        r for r in ci_runs
        if r.get("head_sha") == sha and r.get("path", "").endswith("/ci.yml")
    ]
    if not matching_runs:
        matching_runs = [r for r in ci_runs if r.get("head_sha") == sha and r.get("name") == "CI"]
    matching_runs.sort(key=lambda r: r.get("id") or 0, reverse=True)

    matched_build_art = None
    matched_verify_art = None
    matched_run = None
    matched_run_id = None
    for run in matching_runs:
        rid = str(run.get("id"))
        arts = artifacts_by_run.get(rid, [])
        b_art = _find_valid_artifact(arts, expected_build_artifact)
        v_art = _find_valid_artifact(arts, expected_verify_artifact)
        if b_art and v_art:
            matched_build_art = b_art
            matched_verify_art = v_art
            matched_run = {
                "id": run.get("id"),
                "html_url": run.get("html_url"),
                "conclusion": run.get("conclusion"),
            }
            matched_run_id = rid
            break
        if matched_run is None:
            matched_build_art = b_art
            matched_verify_art = v_art
            matched_run = {
                "id": run.get("id"),
                "html_url": run.get("html_url"),
                "conclusion": run.get("conclusion"),
            }
            matched_run_id = rid

    missing_arts = []
    if matched_build_art is None:
        missing_arts.append(expected_build_artifact)
    if matched_verify_art is None:
        missing_arts.append(expected_verify_artifact)
    if missing_arts:
        return {
            "status": "FAIL",
            "prereq_ready": False,
            "reason": "missing_windows_evidence_artifact",
            "evidence_basis": (
                f"Windows checks verify & build-windows succeeded on {sha}, "
                f"but required non-expired non-empty artifact(s) missing: {', '.join(missing_arts)}"
            ),
            "checks": check_summary,
            "expected_build_artifact": expected_build_artifact,
            "expected_verify_artifact": expected_verify_artifact,
            "artifact": matched_build_art,
            "verify_artifact": matched_verify_art,
            "verify_evidence": None,
            "ci_run": matched_run,
            "elapsed_sec": round(elapsed_sec, 1),
        }

    # Load and validate windows_verify_evidence.json (strict fail-closed).
    payload: dict[str, Any] | None = None
    load_err = ""
    if verify_evidence_by_run is not None and matched_run_id in verify_evidence_by_run:
        payload = verify_evidence_by_run[matched_run_id]
    elif verify_evidence_loader is not None:
        try:
            payload = verify_evidence_loader(matched_verify_art)
        except Exception as exc:  # noqa: BLE001
            load_err = f"{type(exc).__name__}: {exc}"
    else:
        load_err = "no verify evidence loader configured"

    v_status, v_prereq, v_reason, v_basis = _evaluate_verify_payload(
        sha=sha,
        expected_verify_artifact=expected_verify_artifact,
        verify_artifact=matched_verify_art,
        payload=payload,
        load_error=load_err,
    )
    return {
        "status": v_status,
        "prereq_ready": v_prereq,
        "reason": v_reason,
        "evidence_basis": (
            f"CI run {matched_run['id']} on {sha}: verify & build-windows completed/success; "
            f"build artifact `{expected_build_artifact}` (id={matched_build_art['id']}, {matched_build_art['size_in_bytes']} B); "
            f"{v_basis}"
        ),
        "checks": check_summary,
        "expected_build_artifact": expected_build_artifact,
        "expected_verify_artifact": expected_verify_artifact,
        "artifact": matched_build_art,
        "verify_artifact": matched_verify_art,
        "verify_evidence": payload,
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
        ],
    ],
    verify_evidence_loader: Callable[[dict[str, Any]], dict[str, Any]] | None = None,
    sleep_fn: Callable[[float], None] = time.sleep,
    clock_fn: Callable[[], float] = time.monotonic,
) -> dict[str, Any]:
    start = clock_fn()
    attempt = 0
    while True:
        elapsed = clock_fn() - start
        timed_out = elapsed >= timeout_sec
        try:
            check_runs, ci_runs, artifacts_by_run, verify_ev_by_run = fetch_snapshot(attempt)
        except (urllib.error.URLError, TimeoutError, OSError, ValueError) as exc:
            if timed_out:
                return {
                    "status": "NOT_RUN",
                    "prereq_ready": False,
                    "reason": "github_api_error_timeout",
                    "evidence_basis": f"GitHub API error while waiting for Windows evidence on {sha}: {exc}",
                    "checks": {},
                    "expected_build_artifact": f"echo-speak-dev-windows-x64-{sha[:7]}",
                    "expected_verify_artifact": f"echo-windows-verify-evidence-{sha[:7]}",
                    "artifact": None,
                    "verify_artifact": None,
                    "verify_evidence": None,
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
            verify_evidence_by_run=verify_ev_by_run,
            verify_evidence_loader=verify_evidence_loader,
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
                verify_evidence_by_run=verify_ev_by_run,
                verify_evidence_loader=verify_evidence_loader,
            )
        sleep_fn(min(poll_sec, remaining))
        attempt += 1


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY", ""))
    parser.add_argument("--sha", required=True)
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
        )
    else:
        token = os.environ.get("GITHUB_TOKEN", "")
        if not token or not args.repo:
            res = {
                "status": "NOT_RUN",
                "prereq_ready": False,
                "reason": "missing_github_token_or_repo",
                "evidence_basis": (
                    f"Cannot query same-SHA Windows evidence for {args.sha}: "
                    f"GITHUB_TOKEN_present={bool(token)} GITHUB_REPOSITORY={args.repo!r}"
                ),
                "checks": {},
                "expected_build_artifact": f"echo-speak-dev-windows-x64-{args.sha[:7]}",
                "expected_verify_artifact": f"echo-windows-verify-evidence-{args.sha[:7]}",
                "artifact": None,
                "verify_artifact": None,
                "verify_evidence": None,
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
                return check_runs, ci_runs, artifacts_by_run, None

            def _live_loader(verify_art: dict[str, Any]) -> dict[str, Any]:
                dl_url = verify_art.get("archive_download_url")
                if not dl_url:
                    raise ValueError("verify artifact missing archive_download_url")
                return _download_verify_evidence_json(dl_url, token)

            res = aggregate_windows(
                repo=args.repo,
                sha=args.sha,
                token=token,
                timeout_sec=args.timeout_sec,
                poll_sec=args.poll_sec,
                fetch_snapshot=_live_fetch,
                verify_evidence_loader=_live_loader,
            )

    with open(args.out, "w", encoding="utf-8") as fh:
        json.dump(res, fh, ensure_ascii=False, indent=2)
    print(json.dumps(res, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
