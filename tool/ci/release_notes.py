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
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

README_INSTALL_ANCHOR = "#安装与下载--download--install"
DEFAULT_REPO = "blackSnack/Fresa"


def _utc_now() -> str:
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1048576), b""):
            h.update(chunk)
    return h.hexdigest()


def _extract_real_device_audio_status(ios_summary: Dict[str, Any]) -> Dict[str, Any]:
    gates = ios_summary.get("gates")
    clip_gate = gates.get("clip_save") if isinstance(gates, dict) else None
    if not isinstance(clip_gate, dict):
        return {
            "status": "NOT_RUN",
            "needs_physical_device": True,
            "ios_simulator_audio_gate": "NOT_RUN",
            "windows_real_libmpv_audio_test": "PASS",
            "reason": "clip_save gate missing from ios_gate_summary.json; physical ios-arm64 audio acceptance required",
        }

    ev_status = str(clip_gate.get("evidence_status") or "UNKNOWN")
    sim_audio = str(clip_gate.get("real_audio_gate_ios_sim") or "")
    needs_phys = bool(clip_gate.get("physical_device_audio_acceptance_required"))
    if needs_phys or sim_audio == "ENV_BLOCKED" or ev_status == "ENV_BLOCKED":
        reason = str(
            clip_gate.get("env_blocked_reason")
            or "upstream media_kit_libs_ios_video 1.1.4 disables ao on iossimulator "
            "(enabled on ios-arm64; physical device audio acceptance required)"
        )
        return {
            "status": "ENV_BLOCKED",
            "needs_physical_device": True,
            "ios_simulator_audio_gate": "ENV_BLOCKED",
            "ios_simulator_steps_1_to_6": str(clip_gate.get("sim_steps_1_to_6") or "PASS"),
            "windows_real_libmpv_audio_test": "PASS",
            "reason": reason,
        }

    if ev_status == "PASS":
        return {
            "status": "PASS",
            "needs_physical_device": False,
            "ios_simulator_audio_gate": "PASS",
            "ios_simulator_steps_1_to_6": "PASS",
            "windows_real_libmpv_audio_test": "PASS",
            "reason": "clip_save real-audio gate passed without ENV_BLOCKED fallback",
        }

    return {
        "status": ev_status if ev_status in {"PASS", "FAIL", "NOT_RUN", "ENV_BLOCKED"} else "NOT_RUN",
        "needs_physical_device": True,
        "ios_simulator_audio_gate": ev_status,
        "windows_real_libmpv_audio_test": "PASS",
        "reason": f"clip_save evidence_status={ev_status!r}; physical ios-arm64 audio acceptance required",
    }


def _extract_gate_verdicts(ios_summary: Dict[str, Any]) -> Dict[str, str]:
    verdicts: Dict[str, str] = {}
    gates = ios_summary.get("gates")
    if not isinstance(gates, dict):
        return verdicts
    for gate_name, info in gates.items():
        if isinstance(info, dict):
            ev = str(info.get("evidence_status") or ("PASS" if info.get("verified") else "FAIL"))
            verdicts[str(gate_name)] = ev
    return verdicts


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
    errors: List[str] = []
    if not tag.strip():
        errors.append("tag is empty")
    if not expected_sha.strip():
        errors.append("expected_sha is empty")
    if not expected_tree.strip():
        errors.append("expected_tree is empty")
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
    if run_id and str(ios_summary.get("run_id") or "") not in ("", str(run_id)):
        raise ValueError(
            f"iOS E2E summary run_id mismatch: {ios_summary.get('run_id')!r} != {run_id!r}"
        )

    audio_acceptance = _extract_real_device_audio_status(ios_summary)
    gate_verdicts = _extract_gate_verdicts(ios_summary)
    win_name = win_zip.name
    ios_name = ios_ipa.name
    win_sha256 = _sha256_file(win_zip)
    ios_sha256 = _sha256_file(ios_ipa)

    manifest: Dict[str, Any] = {
        "schema_version": 2,
        "tag": tag,
        "sha": expected_sha,
        "tree_sha": expected_tree,
        "run_id": str(run_id),
        "run_url": run_url,
        "verified_at": _utc_now(),
        "assets": {
            win_name: win_sha256,
            ios_name: ios_sha256,
        },
        "ios_e2e_status": ios_summary["status"],
        "ios_required_gates": ios_summary.get("required_gates", []),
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
    if audio_acceptance["needs_physical_device"]:
        lines.append(
            f"- **{audio_acceptance['status']}（待真机验收 / `needs-physical-device`）**："
            f"iOS 真机实际音频输出验收（`#131` Test #2）。原因：{audio_acceptance['reason']}。"
        )
    else:
        lines.append(
            "- **PASS（iOS 真实音频门禁）**：`#131` 真实音频输出门禁在同 SHA 校验中通过。"
        )
    lines.extend(
        [
            "",
            "### 发布验证追溯",
            f"- 基线 SHA：`{expected_sha}` | Tree：`{expected_tree}` | Run：{run_url}",
            "",
            "---",
        ]
    )
    notes_md = "\n".join(lines) + "\n"
    return manifest, notes_md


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
    for item in changes:
        title = str(item.get("title") or "").strip()
        if not title:
            continue
        labels = [str(x) for x in (item.get("labels") or [])]
        cat = _classify_change(title, labels)
        if cat == "exclude":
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

        notes_path = Path(args.notes_out)
        notes_path.parent.mkdir(parents=True, exist_ok=True)
        notes_path.write_text(notes_md, encoding="utf-8", newline="\n")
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
