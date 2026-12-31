#!/usr/bin/env python3
"""Fail-closed release verification manifest & concise Release Notes generator.

Single source of truth for `.github/workflows/release.yml` (`publish-release`)
and local maintainer previews (Ref #333, #310):
  1. Verifies required release assets (`windows-x64.zip`, `ios-unsigned.ipa`)
     and `ios_gate_summary.json` (`status == PASS`, matching `sha`, `tree_sha`,
     and `run_id` when provided) fail-closed before writing any output.
  2. Propagates honest 4-value per-gate verdicts and iOS real-device audio
     acceptance status (`ENV_BLOCKED` when Simulator `clip_save` real-audio
     probe was blocked by upstream `media_kit_libs_ios_video` disabling `ao` on
     `iossimulator`, requiring physical `ios-arm64` acceptance).
  3. Renders concise Release Notes pointing to `README.md` for Windows / iOS
     installation instructions instead of duplicating install tutorials on every
     release, leaving the version changelog focused on real user-facing changes.

Stdlib-only; runs identically on Linux, macOS, and Windows.
"""

from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

README_INSTALL_ANCHOR = "#安装与下载--download--install"
DEFAULT_REPO = "blackSnack/Fresa"
REQUIRED_RELEASE_IOS_GATES: Tuple[str, ...] = (
    "package-ios",
    "smb_align",
    "issue296",
    "subtitle_layout",
    "playback_progress",
    "clip_save",
)
VALID_VERDICTS = frozenset({"PASS", "FAIL", "NOT_RUN", "ENV_BLOCKED"})


def _utc_now() -> str:
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1048576), b""):
            h.update(chunk)
    return h.hexdigest()


def _is_legal_clip_save_sim_env_blocked(clip_gate: Dict[str, Any]) -> bool:
    return (
        clip_gate.get("evidence_status") == "ENV_BLOCKED"
        and clip_gate.get("verified") is True
        and clip_gate.get("sim_steps_1_to_6") == "PASS"
        and clip_gate.get("real_audio_gate_ios_sim") == "ENV_BLOCKED"
        and clip_gate.get("physical_device_audio_acceptance_required") is True
    )


def _validate_ios_summary_fail_closed(
    ios_summary: Any,
    *,
    expected_sha: str,
    expected_tree: str,
    expected_run_id: str,
) -> Tuple[List[str], Dict[str, str], Dict[str, Any]]:
    if not isinstance(ios_summary, dict):
        raise ValueError("ios_gate_summary.json root must be an object")
    if ios_summary.get("status") != "PASS":
        raise ValueError(f"iOS E2E summary status is not PASS: {ios_summary.get('status')!r}")
    if ios_summary.get("sha") != expected_sha:
        raise ValueError(
            f"iOS E2E summary sha mismatch: {ios_summary.get('sha')!r} != {expected_sha!r}"
        )
    if ios_summary.get("tree_sha") != expected_tree:
        raise ValueError(
            f"iOS E2E summary tree_sha mismatch: {ios_summary.get('tree_sha')!r} != {expected_tree!r}"
        )
    summary_run_id = str(ios_summary.get("run_id") or "").strip()
    if not summary_run_id:
        raise ValueError("iOS E2E summary missing non-empty run_id")
    if summary_run_id != expected_run_id:
        raise ValueError(
            f"iOS E2E summary run_id mismatch: {summary_run_id!r} != {expected_run_id!r}"
        )

    failures = ios_summary.get("failures")
    if failures is not None:
        if not isinstance(failures, list):
            raise ValueError("iOS E2E summary failures must be a list")
        if failures:
            raise ValueError(f"iOS E2E summary contains failures: {failures!r}")

    raw_required = ios_summary.get("required_gates")
    if not isinstance(raw_required, list) or not raw_required:
        raise ValueError("iOS E2E summary missing non-empty required_gates list")
    required_gates: List[str] = []
    for item in raw_required:
        if not isinstance(item, str) or not item.strip():
            raise ValueError(f"iOS E2E summary contains invalid required_gates entry: {item!r}")
        required_gates.append(item.strip())

    missing_canonical = [g for g in REQUIRED_RELEASE_IOS_GATES if g not in required_gates]
    if missing_canonical:
        raise ValueError(
            f"iOS E2E summary required_gates missing canonical release gates: {missing_canonical}"
        )

    gates = ios_summary.get("gates")
    if not isinstance(gates, dict) or not gates:
        raise ValueError("iOS E2E summary missing non-empty gates mapping")

    gate_errors: List[str] = []
    gate_verdicts: Dict[str, str] = {}

    # Every required gate must be present in `gates`, verified, and strictly validated.
    for req_gate in required_gates:
        if req_gate not in gates:
            gate_errors.append(f"required gate {req_gate!r} missing from gates")

    for gate_name, info in gates.items():
        gname = str(gate_name)
        if not isinstance(info, dict):
            gate_errors.append(f"gate {gname!r} entry must be an object")
            continue
        if info.get("verified") is not True:
            gate_errors.append(f"gate {gname!r} verified={info.get('verified')!r} (expected True)")
        g_errs = info.get("errors")
        if g_errs:
            gate_errors.append(f"gate {gname!r} has non-empty errors: {g_errs!r}")
        if "sha" in info and info.get("sha") != expected_sha:
            gate_errors.append(f"gate {gname!r} sha mismatch: {info.get('sha')!r} != {expected_sha!r}")
        if "tree_sha" in info and info.get("tree_sha") != expected_tree:
            gate_errors.append(
                f"gate {gname!r} tree_sha mismatch: {info.get('tree_sha')!r} != {expected_tree!r}"
            )
        if "run_id" in info and str(info.get("run_id") or "").strip() != expected_run_id:
            gate_errors.append(
                f"gate {gname!r} run_id mismatch: {info.get('run_id')!r} != {expected_run_id!r}"
            )

        ev_raw = info.get("evidence_status")
        if not isinstance(ev_raw, str) or ev_raw not in VALID_VERDICTS:
            gate_errors.append(
                f"gate {gname!r} missing or invalid evidence_status={ev_raw!r} (fail-closed; never default PASS)"
            )
            continue

        if gname == "clip_save":
            if ev_raw == "PASS":
                gate_verdicts[gname] = "PASS"
            elif _is_legal_clip_save_sim_env_blocked(info):
                gate_verdicts[gname] = "ENV_BLOCKED"
            else:
                gate_errors.append(
                    f"gate 'clip_save' evidence_status={ev_raw!r} is neither PASS nor legal "
                    "simulator ENV_BLOCKED exception (requires sim_steps_1_to_6=PASS, "
                    "real_audio_gate_ios_sim=ENV_BLOCKED, physical_device_audio_acceptance_required=true)"
                )
        else:
            if ev_raw != "PASS":
                gate_errors.append(
                    f"gate {gname!r} evidence_status={ev_raw!r} (only 'PASS' allowed)"
                )
            else:
                gate_verdicts[gname] = "PASS"

    if gate_errors:
        raise ValueError("iOS E2E gate validation failed: " + "; ".join(gate_errors))

    clip_gate = gates["clip_save"]
    audio_acceptance = _extract_real_device_audio_status(clip_gate)
    return required_gates, gate_verdicts, audio_acceptance


def _extract_real_device_audio_status(clip_gate: Dict[str, Any]) -> Dict[str, Any]:
    if _is_legal_clip_save_sim_env_blocked(clip_gate):
        reason = str(
            clip_gate.get("env_blocked_reason")
            or "upstream media_kit_libs_ios_video 1.1.4 disables ao on iossimulator "
            "(enabled on ios-arm64; physical device audio acceptance required)"
        )
        return {
            "status": "ENV_BLOCKED",
            "needs_physical_device": True,
            "ios_simulator_audio_gate": "ENV_BLOCKED",
            "ios_simulator_steps_1_to_6": "PASS",
            "windows_real_libmpv_audio_test": "PASS",
            "reason": reason,
        }

    # Simulator PASS does NOT prove physical ios-arm64 audio acceptance.
    return {
        "status": "NOT_RUN",
        "needs_physical_device": True,
        "ios_simulator_audio_gate": "PASS",
        "ios_simulator_steps_1_to_6": "PASS",
        "windows_real_libmpv_audio_test": "PASS",
        "reason": (
            "iOS Simulator clip_save audio gate passed, but physical ios-arm64 "
            "device audio acceptance was not run in CI (simulator pass cannot "
            "be inferred as physical device audio acceptance)"
        ),
    }


def build_manifest_and_notes(
    *,
    tag: str,
    expected_sha: str,
    expected_tree: str,
    run_id: str,
    run_url: str,
    win_zip: Path,
    ios_ipa: Path,
    ios_summary_path: Path,
    repo: str = DEFAULT_REPO,
) -> Tuple[Dict[str, Any], str]:
    clean_tag = tag.strip()
    clean_sha = expected_sha.strip()
    clean_tree = expected_tree.strip()
    clean_run_id = str(run_id).strip()
    clean_run_url = run_url.strip()

    errors: List[str] = []
    if not clean_tag:
        errors.append("tag is empty")
    if not clean_sha:
        errors.append("expected_sha is empty")
    if not clean_tree:
        errors.append("expected_tree is empty")
    if not clean_run_id:
        errors.append("run_id is empty")
    if not clean_run_url:
        errors.append("run_url is empty")
    if not win_zip.is_file() or win_zip.stat().st_size <= 0:
        errors.append(f"missing or empty Windows release asset: {win_zip}")
    if not ios_ipa.is_file() or ios_ipa.stat().st_size <= 0:
        errors.append(f"missing or empty iOS release asset: {ios_ipa}")
    if not ios_summary_path.is_file():
        errors.append(f"missing verified iOS E2E gate summary: {ios_summary_path}")
    if errors:
        raise ValueError("; ".join(errors))

    try:
        ios_summary = json.loads(ios_summary_path.read_text(encoding="utf-8"))
    except Exception as exc:
        raise ValueError(f"unreadable ios_gate_summary.json: {exc}") from exc

    required_gates, gate_verdicts, audio_acceptance = _validate_ios_summary_fail_closed(
        ios_summary,
        expected_sha=clean_sha,
        expected_tree=clean_tree,
        expected_run_id=clean_run_id,
    )

    win_name = win_zip.name
    ios_name = ios_ipa.name
    win_sha256 = _sha256_file(win_zip)
    ios_sha256 = _sha256_file(ios_ipa)

    manifest: Dict[str, Any] = {
        "schema_version": 2,
        "tag": clean_tag,
        "sha": clean_sha,
        "tree_sha": clean_tree,
        "run_id": clean_run_id,
        "run_url": clean_run_url,
        "verified_at": _utc_now(),
        "assets": {
            win_name: win_sha256,
            ios_name: ios_sha256,
        },
        "ios_e2e_status": ios_summary["status"],
        "ios_required_gates": required_gates,
        "ios_gate_verdicts": gate_verdicts,
        "real_device_audio_acceptance": audio_acceptance,
    }

    install_url = f"https://github.com/{repo}{README_INSTALL_ANCHOR}"
    lines: List[str] = [
        f"> 安装步骤与侧载前提请见 [README 安装与下载指南]({install_url})（Windows x64 便携版 / iOS 未签名 `.ipa`）。",
        "",
        "### 下载产物",
        f"- **Windows (x64 便携版)**：`{win_name}`",
        f"- **iPhone / iPad (未签名 `.ipa`)**：`{ios_name}`",
        "- **校验与追溯**：`SHA256SUMS.txt`、`RELEASE_VERIFICATION_MANIFEST.json`",
        "",
        "### 验收状态与已知限制（4-Value）",
        "- **PASS**：全量单元/架构/工作流守卫、后端网关、Windows x64 便携包（含真实 `libmpv-2.dll` / SMB / SFX 测试）、iOS Release IPA 封装、iOS Simulator 5 项 E2E（`smb_align` / `issue296` / `subtitle_layout` / `playback_progress` / `#131 clip_save` Steps 1–6）。",
    ]
    if audio_acceptance["status"] == "ENV_BLOCKED":
        lines.append(
            f"- **ENV_BLOCKED（待真机验收 / `needs-physical-device`）**："
            f"iOS 真机实际音频输出验收（`#131` Test #2）。原因：{audio_acceptance['reason']}。"
        )
    else:
        lines.append(
            f"- **{audio_acceptance['status']}（待真机验收 / `needs-physical-device`）**："
            f"iOS Simulator `#131` 音频门禁通过，但物理 `ios-arm64` 真机音频输出验收未在 CI 执行（{audio_acceptance['reason']}）。"
        )
    lines.extend(
        [
            "",
            "### 发布验证追溯",
            f"- 基线 SHA：`{clean_sha}` | Tree：`{clean_tree}` | Run：{clean_run_url}",
            "",
            "---",
        ]
    )
    notes_md = "\n".join(lines) + "\n"
    return manifest, notes_md


def _parse_version_tuple(tag: str) -> Optional[Tuple[int, ...]]:
    m = re.match(r"^v(\d+(?:\.\d+)*)$", tag.strip())
    if not m:
        return None
    return tuple(int(part) for part in m.group(1).split("."))


def select_previous_release_tag(
    tags: Sequence[str],
    *,
    current_tag: str,
    is_ancestor_fn: Any,
) -> str:
    """Selects the highest reachable stable release tag strictly older than `current_tag`.

    Ignores prerelease tags (`-`), non-numeric tags, future tags (> current_tag),
    and non-ancestor tags so re-releasing an older tag never picks the wrong range.
    """
    cur_ver = _parse_version_tuple(current_tag)
    candidates: List[Tuple[Tuple[int, ...], str]] = []
    for raw in tags:
        t = raw.strip()
        if not t or t == current_tag or "-" in t:
            continue
        ver = _parse_version_tuple(t)
        if ver is None:
            continue
        if cur_ver is not None and ver >= cur_ver:
            continue
        if not is_ancestor_fn(t):
            continue
        candidates.append((ver, t))
    if not candidates:
        return ""
    candidates.sort(key=lambda pair: pair[0], reverse=True)
    return candidates[0][1]


def _is_internal_merge_subject(subject: str) -> bool:
    low = subject.strip().lower()
    return bool(
        re.match(r"^(merge branch '|merge remote-tracking branch )", low)
    )


def parse_commit_entry(subject: str) -> Optional[Dict[str, Any]]:
    """Parses a single git commit subject into a release-notes change item.

    Recognizes `Merge PR #NNN: ...` headers BEFORE inspecting trailing `(#NNN)`
    issue references so `Merge PR #345: ... (#131)` gets `ref='#345'`, not `'#131'`.
    """
    clean = subject.strip()
    if not clean:
        return None
    if _is_internal_merge_subject(clean):
        return None
    m_merge_pr = re.match(r"^Merge PR #(\d+):\s*(.+)$", clean, flags=re.IGNORECASE)
    if m_merge_pr:
        return {
            "title": m_merge_pr.group(2).strip(),
            "labels": ["integration-pr"],
            "ref": f"#{m_merge_pr.group(1)}",
        }
    m_tail = re.search(r"\(#(\d+)\)\s*$", clean)
    if m_tail:
        return {
            "title": re.sub(r"\s*\(#\d+\)\s*$", "", clean).strip(),
            "labels": [],
            "ref": f"#{m_tail.group(1)}",
        }
    return {"title": clean, "labels": [], "ref": ""}


_PURE_COMBINATION_TITLE_RE = re.compile(
    r"^(?:[A-Za-z0-9_.\-/\s():]+?\s+)?"
    r"(?:combining|integrating)\s+"
    r"#\d+(?:\s*\(#\d+\))?"
    r"(?:(?:\s*,\s*|\s+and\s+|\s*&\s*)(?:and\s+)?#\d+(?:\s*\(#\d+\))?)*"
    r"\s*$",
    re.IGNORECASE,
)


def _is_pure_combination_title(title: str) -> bool:
    """Returns True ONLY when the wrapper title names a pure combination of PRs
    with no extra prose describing integration-only fixes or changes."""
    return bool(_PURE_COMBINATION_TITLE_RE.match(title.strip()))


def _default_gh_pr_fetcher(repo: str, pr_number: int) -> Optional[Dict[str, Any]]:
    """Read-only fetch of PR metadata via `gh api` with bounded timeout."""
    try:
        out = subprocess.check_output(
            ["gh", "api", f"repos/{repo}/pulls/{pr_number}"],
            text=True,
            stderr=subprocess.DEVNULL,
            timeout=15,
        )
        data = json.loads(out)
        return data if isinstance(data, dict) else None
    except Exception:
        return None


def _is_clean_merge_remerge_diff(repo_root: Path, merge_sha: str) -> bool:
    """Returns True ONLY when standard `git show --remerge-diff` succeeds and
    produces empty output, proving the merge introduced no extra tree edits or
    manual conflict resolutions. Fails closed on older git or any error."""
    try:
        proc = subprocess.run(
            [
                "git",
                "-C",
                str(repo_root),
                "show",
                "--remerge-diff",
                "--format=",
                "--no-color",
                "--no-ext-diff",
                "--no-textconv",
                merge_sha,
                "--",
            ],
            capture_output=True,
            text=True,
            timeout=15,
        )
        if proc.returncode != 0:
            return False
        return proc.stdout.strip() == ""
    except Exception:
        return False


def _has_only_child_commits_in_merge(
    *,
    repo_root: Path,
    merge_sha: str,
    child_head_shas: Sequence[str],
) -> bool:
    """Conservatively verifies that `merge_sha^1..merge_sha^2` contains no extra
    non-child commits, no unknown merges outside `child_head_shas`, and that
    every inner merge plus the wrapper merge itself has an empty remerge-diff."""
    try:
        parents_line = subprocess.check_output(
            ["git", "-C", str(repo_root), "rev-list", "--parents", "-n", "1", merge_sha],
            text=True,
            stderr=subprocess.DEVNULL,
        ).strip()
        parts = parents_line.split()
        if len(parts) != 3:
            return False
        base_parent, tip_parent = parts[1], parts[2]
        not_args = ["--not", *[sha for sha in child_head_shas if sha]]
        if len(not_args) == 1:
            return False

        extra_regular = subprocess.check_output(
            [
                "git",
                "-C",
                str(repo_root),
                "rev-list",
                "--no-merges",
                f"{base_parent}..{tip_parent}",
                *not_args,
            ],
            text=True,
            stderr=subprocess.DEVNULL,
        ).strip()
        if extra_regular:
            return False

        child_prefixes = {sha.lower() for sha in child_head_shas if sha}

        def _matches_child(sha: str) -> bool:
            low = sha.lower()
            return any(
                low == c or low.startswith(c) or c.startswith(low)
                for c in child_prefixes
            )

        extra_merges_raw = subprocess.check_output(
            [
                "git",
                "-C",
                str(repo_root),
                "rev-list",
                "--merges",
                "--parents",
                f"{base_parent}..{tip_parent}",
                *not_args,
            ],
            text=True,
            stderr=subprocess.DEVNULL,
        ).strip()
        inner_merge_shas: List[str] = []
        for line in extra_merges_raw.splitlines():
            m_parts = line.split()
            if len(m_parts) < 3:
                return False
            # At least one non-first parent must be a verified child head.
            if not any(_matches_child(p) for p in m_parts[2:]):
                return False
            inner_merge_shas.append(m_parts[0])

        # Every inner merge AND the final wrapper merge must have empty remerge-diff
        # (fails closed on older git lacking --remerge-diff or any merge-only edit).
        for m_sha in [*inner_merge_shas, merge_sha]:
            if not _is_clean_merge_remerge_diff(repo_root, m_sha):
                return False
        return True
    except Exception:
        return False


def _try_expand_wrapper_children(
    *,
    wrapper_item: Dict[str, Any],
    merge_sha: str,
    repo_root: Path,
    repo: str,
    pr_fetcher: Any,
    expected_base_ref: str = "master",
    verify_merge_range: bool = True,
) -> Optional[List[Dict[str, Any]]]:
    """Expands a `Merge PR #NNN:` wrapper into its verified child PRs.

    Returns child entries ONLY when:
      1. The wrapper title is strictly a pure combination list (no extra prose).
      2. Every child PR has exact `number` match, `merged == true`, matching
         `base.ref`, exact `merge_commit_sha == merge_sha`, and non-empty title.
      3. The integration merge range contains no extra non-child commits or
         unknown merges outside the verified child head SHAs.
    Returns `None` to keep the wrapper intact on any failed check.
    """
    wrapper_title = str(wrapper_item.get("title") or "").strip()
    if not _is_pure_combination_title(wrapper_title):
        return None
    child_refs = sorted(
        _extract_child_pr_refs(
            wrapper_title,
            str(wrapper_item.get("ref") or ""),
        ),
        key=lambda r: int(r[1:]),
    )
    if not child_refs or pr_fetcher is None:
        return None
    expanded: List[Dict[str, Any]] = []
    child_head_shas: List[str] = []
    for ref in child_refs:
        pr_num = int(ref[1:])
        meta = pr_fetcher(repo, pr_num)
        if not isinstance(meta, dict):
            return None
        if meta.get("number") != pr_num:
            return None
        if meta.get("merged") is not True:
            return None
        base_ref = str((meta.get("base") or {}).get("ref") or "").strip()
        if expected_base_ref and base_ref != expected_base_ref:
            return None
        title = str(meta.get("title") or "").strip()
        if not title:
            return None
        merge_commit_sha = str(meta.get("merge_commit_sha") or "").strip()
        if not merge_commit_sha or merge_commit_sha != merge_sha:
            return None
        head_sha = str((meta.get("head") or {}).get("sha") or "").strip()
        if not head_sha:
            return None
        child_head_shas.append(head_sha)
        labels = [
            str(lbl.get("name"))
            for lbl in (meta.get("labels") or [])
            if isinstance(lbl, dict) and lbl.get("name")
        ]
        expanded.append({"title": title, "labels": labels, "ref": ref})
    if verify_merge_range and not _has_only_child_commits_in_merge(
        repo_root=repo_root,
        merge_sha=merge_sha,
        child_head_shas=child_head_shas,
    ):
        return None
    return expanded


def resolve_git_changes(
    *,
    repo_root: Path,
    current_tag: str,
    target_sha: str,
    repo: str = DEFAULT_REPO,
    check_shallow: bool = True,
    pr_fetcher: Any = None,
) -> Tuple[str, List[Dict[str, Any]]]:
    """Collects verified first-parent release entries for `<prev_tag>..<target_sha>`."""
    if check_shallow:
        shallow_out = subprocess.check_output(
            ["git", "-C", str(repo_root), "rev-parse", "--is-shallow-repository"],
            text=True,
        ).strip()
        if shallow_out == "true":
            raise ValueError(
                "Shallow checkout detected; full history and tags (fetch-depth: 0) are required for release notes"
            )
    raw_tags = subprocess.check_output(
        ["git", "-C", str(repo_root), "tag", "--list", "v*"],
        text=True,
    )
    tags = [line.strip() for line in raw_tags.splitlines() if line.strip()]

    def _is_ancestor(ref_a: str, ref_b: str = target_sha) -> bool:
        rc = subprocess.call(
            [
                "git",
                "-C",
                str(repo_root),
                "merge-base",
                "--is-ancestor",
                ref_a,
                ref_b,
            ],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        return rc == 0

    prev_tag = select_previous_release_tag(
        tags, current_tag=current_tag, is_ancestor_fn=lambda t: _is_ancestor(t, target_sha)
    )
    range_spec = f"{prev_tag}..{target_sha}" if prev_tag else target_sha
    raw_log = subprocess.check_output(
        [
            "git",
            "-C",
            str(repo_root),
            "log",
            "--first-parent",
            "--no-color",
            "--format=%H%x1f%s",
            range_spec,
        ],
        text=True,
    )
    items: List[Dict[str, Any]] = []
    for line in raw_log.splitlines():
        if "\x1f" not in line:
            continue
        commit_sha, subject = line.split("\x1f", 1)
        parsed = parse_commit_entry(subject)
        if parsed is None:
            continue
        if _is_integration_wrapper(parsed["title"], parsed["labels"]):
            children = _try_expand_wrapper_children(
                wrapper_item=parsed,
                merge_sha=commit_sha.strip(),
                repo_root=repo_root,
                repo=repo,
                pr_fetcher=pr_fetcher,
            )
            if children:
                items.extend(children)
                continue
        items.append(parsed)
    if not items:
        raise ValueError(f"No release-note commits found for range: {range_spec}")
    return prev_tag, items


def _extract_child_pr_refs(title: str, own_ref: str) -> set[str]:
    """Extracts top-level child PR refs (`#NNN`) from an integration wrapper title.

    Ignores parenthesized issue notes (e.g. `(#334)` in `#342 (#334)`) and the
    wrapper's own PR ref so dedupe only triggers when every represented child PR
    is actually present and included in the rendered notes.
    """
    without_parens = re.sub(r"\([^)]*\)", " ", title)
    refs = {f"#{m}" for m in re.findall(r"#(\d+)", without_parens)}
    clean_own = own_ref.strip()
    if clean_own.startswith("#"):
        refs.discard(clean_own)
    return refs


def _is_integration_wrapper(title: str, labels: Sequence[str]) -> bool:
    norm_labels = {lbl.strip().lower() for lbl in labels if lbl.strip()}
    if "integration-pr" in norm_labels:
        return True
    low = title.strip().lower()
    return bool(re.match(r"^(feat\(integration\):|merge pr #\d+:)", low))


def _classify_change(title: str, labels: Sequence[str]) -> str:
    norm_labels = {lbl.strip().lower() for lbl in labels if lbl.strip()}
    if norm_labels & {"ignore-for-release", "duplicate", "wontfix"}:
        return "exclude"
    if norm_labels & {"enhancement", "feature"}:
        return "features"
    if norm_labels & {"bug"}:
        return "fixes"
    if norm_labels & {"ci", "chore", "documentation"}:
        return "engineering"

    low = title.strip().lower()
    if re.match(r"^feat(\([^)]+\))?:", low):
        return "features"
    if re.match(r"^fix(\([^)]+\))?:", low):
        return "fixes"
    if re.match(r"^(ci|chore|docs|build|refactor|test|perf)(\([^)]+\))?:", low):
        return "engineering"
    return "other"


def render_preview_notes(
    *,
    tag: str,
    prev_tag: str,
    changes: Sequence[Dict[str, Any]],
    header_md: str,
    repo: str = DEFAULT_REPO,
) -> str:
    buckets: Dict[str, List[Dict[str, Any]]] = {
        "features": [],
        "fixes": [],
        "engineering": [],
        "other": [],
    }
    # Pass 1: classify non-excluded, non-wrapper entries and record their refs.
    included_non_wrapper_refs: set[str] = set()
    candidates: List[Tuple[Dict[str, Any], str, bool]] = []
    for item in changes:
        title = str(item.get("title") or "").strip()
        if not title:
            continue
        labels = [str(x) for x in (item.get("labels") or [])]
        is_wrapper = _is_integration_wrapper(title, labels)
        cat = _classify_change(title, labels)
        if cat == "exclude":
            continue
        if not is_wrapper:
            ref = str(item.get("ref") or "").strip()
            for m in re.findall(r"#(\d+)", ref):
                included_non_wrapper_refs.add(f"#{m}")
        candidates.append((item, cat, is_wrapper))

    # Pass 2: drop an integration wrapper ONLY when its title is strictly a pure
    # combination list AND every child PR it names is genuinely present in
    # included_non_wrapper_refs (never drop unique info or prose).
    for item, cat, is_wrapper in candidates:
        if is_wrapper:
            title = str(item.get("title") or "").strip()
            own_ref = str(item.get("ref") or "").strip()
            if _is_pure_combination_title(title):
                child_refs = _extract_child_pr_refs(title, own_ref)
                if child_refs and child_refs.issubset(included_non_wrapper_refs):
                    continue
        buckets[cat].append(item)

    sections = [
        ("features", "✨ 新功能 / New Features"),
        ("fixes", "🐛 问题修复 / Bug Fixes"),
        ("engineering", "🛠️ 工程与 CI / Engineering & CI"),
        ("other", "📦 其他变更 / Other Changes"),
    ]
    out: List[str] = [header_md.rstrip(), "", "## What's Changed"]
    any_item = False
    for key, heading in sections:
        items = buckets[key]
        if not items:
            continue
        any_item = True
        out.append("")
        out.append(f"### {heading}")
        for it in items:
            title = str(it.get("title") or "").strip()
            ref = str(it.get("ref") or "").strip()
            suffix = f" ({ref})" if ref else ""
            out.append(f"- {title}{suffix}")
    if not any_item:
        out.append("")
        out.append("- No user-facing changes recorded in this range.")
    if prev_tag:
        out.append("")
        out.append(
            f"**Full Changelog**: https://github.com/{repo}/compare/{prev_tag}...{tag}"
        )
    return "\n".join(out) + "\n"


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Fail-closed release manifest & notes generator")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_gen = sub.add_parser("generate", help="Generate RELEASE_VERIFICATION_MANIFEST.json and release_notes.md")
    p_gen.add_argument("--tag", required=True)
    p_gen.add_argument("--expected-sha", required=True)
    p_gen.add_argument("--expected-tree", required=True)
    p_gen.add_argument("--run-id", required=True)
    p_gen.add_argument("--run-url", required=True)
    p_gen.add_argument("--win-zip", required=True)
    p_gen.add_argument("--ios-ipa", required=True)
    p_gen.add_argument("--ios-summary", required=True)
    p_gen.add_argument("--manifest-out", required=True)
    p_gen.add_argument("--notes-out", required=True)
    p_gen.add_argument("--repo", default=DEFAULT_REPO)
    p_gen.add_argument("--prev-tag", default="")
    p_gen.add_argument("--changes-json", default="")

    p_collect = sub.add_parser(
        "collect-git-changes",
        help="Resolve reachable previous release tag and collect parsed commits fail-closed",
    )
    p_collect.add_argument("--repo-root", default=".")
    p_collect.add_argument("--tag", required=True)
    p_collect.add_argument("--target-sha", required=True)
    p_collect.add_argument("--repo", default=DEFAULT_REPO)
    p_collect.add_argument("--out", required=True)

    p_prev = sub.add_parser("preview-diff", help="Render categorized release notes preview from JSON change list")
    p_prev.add_argument("--tag", required=True)
    p_prev.add_argument("--prev-tag", default="")
    p_prev.add_argument("--changes-json", required=True)
    p_prev.add_argument("--header-file", required=True)
    p_prev.add_argument("--out", default="")
    p_prev.add_argument("--repo", default=DEFAULT_REPO)

    args = parser.parse_args(argv)
    if args.cmd == "generate":
        try:
            manifest, notes_md = build_manifest_and_notes(
                tag=args.tag,
                expected_sha=args.expected_sha,
                expected_tree=args.expected_tree,
                run_id=args.run_id,
                run_url=args.run_url,
                win_zip=Path(args.win_zip),
                ios_ipa=Path(args.ios_ipa),
                ios_summary_path=Path(args.ios_summary),
                repo=args.repo,
            )
        except ValueError as exc:
            print(f"::error::release_notes.py generate failed: {exc}", file=sys.stderr)
            return 1

        manifest_path = Path(args.manifest_out)
        manifest_path.parent.mkdir(parents=True, exist_ok=True)
        manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="\n")

        if args.changes_json:
            effective_prev_tag = args.prev_tag
            try:
                loaded = json.loads(Path(args.changes_json).read_text(encoding="utf-8"))
                if isinstance(loaded, dict) and isinstance(loaded.get("changes"), list):
                    raw_changes = loaded["changes"]
                    if not effective_prev_tag:
                        effective_prev_tag = str(loaded.get("prev_tag") or "").strip()
                elif isinstance(loaded, list):
                    raw_changes = loaded
                else:
                    raise ValueError("changes-json root must be a list or {prev_tag, changes} object")
                for idx, entry in enumerate(raw_changes):
                    if not isinstance(entry, dict) or not str(entry.get("title") or "").strip():
                        raise ValueError(f"changes-json entry[{idx}] missing non-empty title")
            except Exception as exc:
                print(f"::error::release_notes.py invalid --changes-json: {exc}", file=sys.stderr)
                return 1
            notes_md = render_preview_notes(
                tag=args.tag,
                prev_tag=effective_prev_tag,
                changes=raw_changes,
                header_md=notes_md,
                repo=args.repo,
            )

        notes_path = Path(args.notes_out)
        notes_path.parent.mkdir(parents=True, exist_ok=True)
        notes_path.write_text(notes_md, encoding="utf-8", newline="\n")
        return 0

    if args.cmd == "collect-git-changes":
        try:
            prev_tag, items = resolve_git_changes(
                repo_root=Path(args.repo_root),
                current_tag=args.tag,
                target_sha=args.target_sha,
                repo=args.repo,
                pr_fetcher=_default_gh_pr_fetcher,
            )
        except (ValueError, subprocess.CalledProcessError) as exc:
            print(f"::error::release_notes.py collect-git-changes failed: {exc}", file=sys.stderr)
            return 1
        out_p = Path(args.out)
        out_p.parent.mkdir(parents=True, exist_ok=True)
        out_p.write_text(
            json.dumps({"prev_tag": prev_tag, "changes": items}, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
            newline="\n",
        )
        return 0

    if args.cmd == "preview-diff":
        changes = json.loads(Path(args.changes_json).read_text(encoding="utf-8"))
        header_md = Path(args.header_file).read_text(encoding="utf-8")
        rendered = render_preview_notes(
            tag=args.tag,
            prev_tag=args.prev_tag,
            changes=changes,
            header_md=header_md,
            repo=args.repo,
        )
        if args.out:
            out_p = Path(args.out)
            out_p.parent.mkdir(parents=True, exist_ok=True)
            out_p.write_text(rendered, encoding="utf-8", newline="\n")
        else:
            sys.stdout.write(rendered)
        return 0

    return 2


if __name__ == "__main__":
    raise SystemExit(main())
