"""Automated license compliance and CC BY-SA physical-isolation scanner for F3."""

from __future__ import annotations

import argparse
import json
import re
import sqlite3
from pathlib import Path
from typing import Any

from f3_eval.common import DEFAULT_UPSTREAM_DIR, REPO_ROOT, load_json, sha256_file
from f3_eval.notice_gen import verify_notice

_SKIP_DIR_NAMES = {".git", ".dart_tool", "node_modules", "__pycache__", ".venv", "ephemeral", "Pods"}
_SCANNABLE_GLOSS_SUFFIXES = {".jsonl", ".json", ".csv", ".tsv", ".xml", ".txt", ".sql"}
_SQLITE_SUFFIXES = {".sqlite", ".sqlite3", ".db"}


def _term_pattern(term: str) -> re.Pattern[str]:
    escaped = re.escape(term)
    if re.fullmatch(r"[a-z0-9]+", term) and len(term) <= 4:
        return re.compile(rf"(?<![a-z0-9]){escaped}(?![a-z0-9])", re.IGNORECASE)
    return re.compile(escaped, re.IGNORECASE)


def _finding(rule: str, path: str, detail: str) -> dict[str, str]:
    return {"rule": rule, "path": path, "detail": detail}


def _rel(root: Path, path: Path) -> str:
    try:
        return path.resolve().relative_to(root.resolve()).as_posix()
    except ValueError:
        return path.as_posix()


def _iter_files(root: Path) -> list[Path]:
    if not root.exists():
        return []
    out: list[Path] = []
    for p in root.rglob("*"):
        if any(part in _SKIP_DIR_NAMES for part in p.parts):
            continue
        if p.is_file():
            out.append(p)
    return sorted(out)


def _parse_pubspec_assets(text: str) -> list[str]:
    assets: list[str] = []
    in_flutter = False
    in_assets = False
    for raw in text.splitlines():
        line = raw.rstrip("\r")
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        if not line.startswith(" "):
            in_flutter = stripped == "flutter:"
            in_assets = False
            continue
        if in_flutter and re.match(r"^  assets:\s*$", line):
            in_assets = True
            continue
        if in_flutter and in_assets:
            m = re.match(r"^    -\s+([^#]+?)(?:\s+#.*)?$", line)
            if m:
                assets.append(m.group(1).strip().strip("'\""))
            elif re.match(r"^  [a-zA-Z_]+:", line):
                in_assets = False
    return assets


def _is_in_isolated_zone(path: Path, isolated_dir_name: str) -> bool:
    norm = path.as_posix().lower()
    return f"/{isolated_dir_name.lower()}/" in norm or norm.endswith(f"/{isolated_dir_name.lower()}")


def _scan_sqlite_gloss_db(db_path: Path) -> tuple[str, list[str]]:
    """Dump table schemas, column names, and text cells read-only for contamination scanning."""
    chunks: list[str] = []
    col_names: list[str] = []
    uri = f"file:{db_path.resolve().as_posix()}?mode=ro"
    con = sqlite3.connect(uri, uri=True)
    try:
        cur = con.cursor()
        tables = cur.execute("SELECT name, sql FROM sqlite_master WHERE type='table'").fetchall()
        for tname, tsql in tables:
            chunks.append(str(tname))
            if tsql:
                chunks.append(str(tsql))
            safe_name = str(tname).replace('"', '""')
            for col in cur.execute(f'PRAGMA table_info("{safe_name}")').fetchall():
                col_names.append(str(col[1]))
            for row in cur.execute(f'SELECT * FROM "{safe_name}"'):
                for cell in row:
                    if isinstance(cell, str):
                        chunks.append(cell)
    finally:
        con.close()
    return "\n".join(chunks), col_names


def audit_workspace(
    repo_root: Path = REPO_ROOT,
    *,
    upstream_dir: Path | None = None,
    gloss_db_dir: Path | None = None,
    verify_upstream_files: bool = True,
    require_upstream_files: bool = False,
) -> dict[str, Any]:
    eval_root = repo_root / "tool" / "f3_eval"
    policy_path = eval_root / "config" / "compliance_policy.json"
    upstream_manifest_path = eval_root / "config" / "upstream_sources.json"
    corpus_manifest_path = eval_root / "config" / "corpus_sources.json"
    notice_path = eval_root / "NOTICE"
    corpus_notice_path = eval_root / "corpus" / "CORPUS_NOTICE.md"
    eff_upstream_dir = upstream_dir if upstream_dir is not None else (repo_root / "build" / "f3_eval" / "upstream")

    policy = load_json(policy_path)
    upstream_manifest = load_json(upstream_manifest_path)
    corpus_manifest = load_json(corpus_manifest_path)

    findings: list[dict[str, str]] = []
    upstream_file_checks: list[dict[str, Any]] = []
    legacy_untouched: list[str] = []

    allowed_ids = set(policy["allowed_upstream_source_ids"])
    forbidden_term_res = [(t, _term_pattern(t)) for t in policy["forbidden_source_terms"]]
    forbidden_fn_res = [(t, _term_pattern(t)) for t in policy["forbidden_artifact_filename_patterns"]]
    copyleft_res = [(t, _term_pattern(t)) for t in policy["copyleft_markers"]]
    allowed_corpus_licenses = set(policy["allowed_corpus_licenses"])
    isolated_id = policy["isolated_cc_by_sa_source_id"]
    isolated_dir_name = policy["isolated_cc_by_sa_dir_name"]
    isolated_filename = policy["isolated_cc_by_sa_filename"]
    isolated_sha256 = policy["isolated_cc_by_sa_sha256"]
    isolated_token = isolated_filename.split("-")[0].lower()
    isolated_size = next(
        (int(s["size_bytes"]) for s in upstream_manifest.get("sources", []) if s.get("id") == isolated_id),
        -1,
    )
    cow_json_rx = re.compile(policy["cow_forbidden_json_key_regex"], re.IGNORECASE)
    cow_col_rx = re.compile(policy["cow_forbidden_sqlite_column_regex"], re.IGNORECASE)
    cow_xml_rx = re.compile(policy["cow_forbidden_xml_tag_regex"], re.IGNORECASE)
    pinned_legacy_assets: dict[str, str] = policy["preexisting_legacy_app_assets_pinned_sha256"]
    forbidden_app_res = [(t, _term_pattern(t)) for t in policy["forbidden_app_bundle_patterns"]]

    expected_upstream_rel_paths: set[str] = set()
    all_verified_count = 0
    all_expected_count = 0

    # 1. Upstream manifest allowlist, isolation, and forbidden-source check
    for src in upstream_manifest.get("sources", []):
        sid = src.get("id", "")
        if sid not in allowed_ids:
            findings.append(_finding("disallowed_upstream_id", _rel(repo_root, upstream_manifest_path), f"Unexpected upstream source id: {sid}"))
        check_blob = " ".join(
            str(src.get(k, "")) for k in ("id", "name", "upstream_repo_or_site", "download_url", "license_name", "license_spdx")
        )
        for term, rx in forbidden_term_res:
            if rx.search(check_blob):
                findings.append(_finding("forbidden_upstream_source", _rel(repo_root, upstream_manifest_path), f"Source '{sid}' matches forbidden term '{term}'"))
        if src.get("allowed_in_app_base_bundle"):
            findings.append(_finding("app_base_bundle_contamination", _rel(repo_root, upstream_manifest_path), f"Source '{sid}' must not be allowed in app base bundle"))
        if src.get("share_alike") or sid == isolated_id:
            if src.get("allowed_in_gloss_db"):
                findings.append(_finding("copyleft_in_gloss_db", _rel(repo_root, upstream_manifest_path), f"ShareAlike source '{sid}' must not be allowed in gloss DB"))
            if src.get("isolation_zone") != isolated_dir_name:
                findings.append(_finding("octanove_not_isolated", _rel(repo_root, upstream_manifest_path), f"Source '{sid}' isolation_zone must be '{isolated_dir_name}'"))
            if not str(src.get("local_rel_path", "")).replace("\\", "/").startswith(f"{isolated_dir_name}/"):
                findings.append(_finding("octanove_not_isolated", _rel(repo_root, upstream_manifest_path), f"Source '{sid}' local_rel_path must live under '{isolated_dir_name}/'"))

        file_items = [(src["local_rel_path"], src["sha256"], src["size_bytes"], sid)]
        for aux in src.get("auxiliary_files", []):
            file_items.append((aux["local_rel_path"], aux["sha256"], aux["size_bytes"], f"{sid}:{aux['name']}"))

        for rel_p, exp_sha, exp_size, label in file_items:
            expected_upstream_rel_paths.add(rel_p.replace("\\", "/"))
            all_expected_count += 1
            if not verify_upstream_files:
                continue
            fp = eff_upstream_dir / rel_p
            if not fp.exists():
                status = "missing_required" if require_upstream_files else "not_fetched_offline"
                upstream_file_checks.append({"label": label, "path": rel_p, "status": status})
                if require_upstream_files:
                    findings.append(_finding("upstream_file_missing", rel_p, f"Required upstream file missing: {label}"))
                continue
            actual_sha = sha256_file(fp)
            actual_size = fp.stat().st_size
            if actual_sha != exp_sha or actual_size != exp_size:
                upstream_file_checks.append(
                    {"label": label, "path": rel_p, "status": "mismatch", "actual_sha256": actual_sha, "expected_sha256": exp_sha}
                )
                findings.append(
                    _finding("upstream_sha256_mismatch", rel_p, f"Hash/size mismatch for {label}: got {actual_sha} ({actual_size}B), expected {exp_sha} ({exp_size}B)")
                )
            else:
                all_verified_count += 1
                upstream_file_checks.append({"label": label, "path": rel_p, "status": "verified", "sha256": actual_sha})

    # 1b. Enforce no unexpected files inside upstream_dir or isolated CC BY-SA zone
    if eff_upstream_dir.exists():
        for fp in _iter_files(eff_upstream_dir):
            rel_up = fp.resolve().relative_to(eff_upstream_dir.resolve()).as_posix()
            if _is_in_isolated_zone(fp, isolated_dir_name) and fp.name != isolated_filename:
                findings.append(
                    _finding("unexpected_file_in_isolated_zone", _rel(repo_root, fp), f"Only '{isolated_filename}' is allowed inside '{isolated_dir_name}/'.")
                )
            elif rel_up not in expected_upstream_rel_paths:
                findings.append(
                    _finding("unexpected_upstream_file", _rel(repo_root, fp), f"Unlisted file inside upstream cache: {rel_up}")
                )

    # 2. NOTICE drift check
    if not notice_path.exists():
        findings.append(_finding("notice_missing", _rel(repo_root, notice_path), "Generated NOTICE file is missing"))
    else:
        drift = verify_notice(upstream_manifest, notice_path.read_text(encoding="utf-8"))
        for err in drift:
            findings.append(_finding("notice_drift", _rel(repo_root, notice_path), err))

    # 3. Corpus manifest license & CORPUS_NOTICE.md attribution check
    for csrc in corpus_manifest.get("sources", []):
        lic = csrc.get("license", "")
        if lic not in allowed_corpus_licenses:
            findings.append(_finding("disallowed_corpus_license", _rel(repo_root, corpus_manifest_path), f"Corpus source '{csrc.get('id')}' has disallowed license '{lic}'"))
        if csrc.get("allowed_in_app_bundle") or csrc.get("allowed_in_gloss_db"):
            findings.append(_finding("corpus_misuse_flag", _rel(repo_root, corpus_manifest_path), f"Corpus source '{csrc.get('id')}' must not enter app bundle or gloss DB"))
        for term, rx in copyleft_res:
            if rx.search(f"{lic} {csrc.get('license_url', '')}"):
                findings.append(_finding("disallowed_corpus_license", _rel(repo_root, corpus_manifest_path), f"Corpus source '{csrc.get('id')}' contains copyleft marker '{term}'"))

    if corpus_notice_path.exists():
        cn_text = corpus_notice_path.read_text(encoding="utf-8")
        for csrc in corpus_manifest.get("sources", []):
            for field in ("id", "license", "source_url"):
                val = str(csrc.get(field, ""))
                if val and val not in cn_text:
                    findings.append(
                        _finding("corpus_notice_incomplete", _rel(repo_root, corpus_notice_path), f"CORPUS_NOTICE.md missing {field}='{val}' for '{csrc.get('id')}'")
                    )
    elif (eval_root / "corpus" / "phase_a_corpus.jsonl").exists():
        findings.append(_finding("corpus_notice_missing", _rel(repo_root, corpus_notice_path), "CORPUS_NOTICE.md missing alongside phase_a_corpus.jsonl"))

    # 4. All apps/*/pubspec.yaml and packages/*/pubspec.yaml asset checks (incl. directory entries & legacy SHA-256 pin)
    pubspec_paths = sorted(list((repo_root / "apps").glob("*/pubspec.yaml")) + list((repo_root / "packages").glob("*/pubspec.yaml")))
    for pubspec_path in pubspec_paths:
        for asset in _parse_pubspec_assets(pubspec_path.read_text(encoding="utf-8")):
            if asset in pinned_legacy_assets:
                asset_file = pubspec_path.parent / asset
                if asset_file.exists():
                    actual_sha = sha256_file(asset_file)
                    if actual_sha != pinned_legacy_assets[asset]:
                        findings.append(
                            _finding(
                                "legacy_asset_modified",
                                _rel(repo_root, asset_file),
                                f"Pre-existing legacy asset SHA-256 changed: got {actual_sha}, pinned {pinned_legacy_assets[asset]}",
                            )
                        )
                    else:
                        legacy_untouched.append(asset)
                else:
                    legacy_untouched.append(asset)
                continue
            for term, rx in forbidden_app_res:
                if rx.search(asset):
                    findings.append(_finding("app_base_bundle_contamination", _rel(repo_root, pubspec_path), f"Bundled asset '{asset}' matches forbidden F3/lexicon pattern '{term}'"))
            # Expand declared asset directories and verify every file inside
            if asset.endswith("/"):
                dir_path = pubspec_path.parent / asset
                for inner_fp in _iter_files(dir_path):
                    rel_inner = inner_fp.relative_to(pubspec_path.parent).as_posix()
                    for term, rx in forbidden_app_res:
                        if rx.search(rel_inner):
                            findings.append(_finding("app_base_bundle_contamination", _rel(repo_root, inner_fp), f"Asset directory entry '{rel_inner}' matches forbidden F3/lexicon pattern '{term}'"))

    # 5. Physical isolation scan (filename AND content SHA-256 for isolated CC BY-SA file)
    scan_roots = [
        repo_root / "apps",
        repo_root / "packages",
        repo_root / "tool" / "f3_eval" / "corpus",
        repo_root / "tool" / "f3_eval" / "config",
        repo_root / "tool" / "f3_eval" / "f3_eval",
        eff_upstream_dir,
    ]
    if gloss_db_dir is not None:
        scan_roots.append(gloss_db_dir)

    for sroot in scan_roots:
        for fp in _iter_files(sroot):
            name_lower = fp.name.lower()
            in_iso = _is_in_isolated_zone(fp, isolated_dir_name)
            if not in_iso:
                if isolated_token in name_lower:
                    findings.append(
                        _finding("octanove_not_isolated", _rel(repo_root, fp), f"Octanove file must reside exclusively inside '{isolated_dir_name}/'.")
                    )
                elif fp.stat().st_size == isolated_size or name_lower.endswith((".csv", ".tsv", ".jsonl", ".sqlite", ".db")):
                    if fp.stat().st_size > 0 and sha256_file(fp) == isolated_sha256:
                        findings.append(
                            _finding("octanove_not_isolated", _rel(repo_root, fp), "Renamed file matches Octanove C1/C2 CC BY-SA 4.0 SHA-256 outside isolated directory.")
                        )
            for term, rx in forbidden_fn_res:
                if rx.search(name_lower):
                    findings.append(
                        _finding("forbidden_artifact_filename", _rel(repo_root, fp), f"Artifact filename matches forbidden source pattern '{term}'.")
                    )

    # 6. Gloss DB deep contamination scan (text/JSONL/XML/SQLite schemas & columns)
    if gloss_db_dir is not None and gloss_db_dir.exists():
        for fp in _iter_files(gloss_db_dir):
            suffix = fp.suffix.lower()
            col_names: list[str] = []
            if suffix in _SQLITE_SUFFIXES:
                text, col_names = _scan_sqlite_gloss_db(fp)
            elif suffix in _SCANNABLE_GLOSS_SUFFIXES:
                text = fp.read_text(encoding="utf-8", errors="replace")
            else:
                continue
            for term, rx in forbidden_term_res:
                if rx.search(text):
                    findings.append(_finding("forbidden_term_in_gloss_db", _rel(repo_root, fp), f"Gloss DB file contains forbidden source reference '{term}'."))
            for term, rx in copyleft_res:
                if rx.search(text):
                    findings.append(_finding("copyleft_leak_in_gloss_db", _rel(repo_root, fp), f"Gloss DB file contains copyleft marker '{term}'."))
            if cow_json_rx.search(text):
                findings.append(_finding("cow_cc_cedict_pinyin_leak", _rel(repo_root, fp), "Gloss DB file contains JSON pronunciation/pinyin key sourced from CC-CEDICT."))
            if cow_xml_rx.search(text):
                findings.append(_finding("cow_cc_cedict_pinyin_leak", _rel(repo_root, fp), "Gloss DB file contains XML Pronunciation element sourced from CC-CEDICT."))
            for col in col_names:
                if cow_col_rx.search(col):
                    findings.append(_finding("cow_cc_cedict_pinyin_leak", _rel(repo_root, fp), f"SQLite gloss DB contains stripped COW CC-CEDICT column '{col}'."))

    upstream_bytes_verified = verify_upstream_files and all_expected_count > 0 and all_verified_count == all_expected_count
    return {
        "passed": len(findings) == 0,
        "finding_count": len(findings),
        "findings": findings,
        "upstream_bytes_verified": upstream_bytes_verified,
        "upstream_file_checks": upstream_file_checks,
        "preexisting_legacy_assets_untouched": sorted(set(legacy_untouched)),
        "checked_policy_ref": upstream_manifest.get("policy_ref"),
        "gloss_db_scanned": str(gloss_db_dir) if gloss_db_dir is not None and gloss_db_dir.exists() else None,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Run F3 license & CC BY-SA isolation audit.")
    parser.add_argument("--repo-root", type=Path, default=REPO_ROOT)
    parser.add_argument("--upstream-dir", type=Path, default=DEFAULT_UPSTREAM_DIR)
    parser.add_argument("--gloss-db-dir", type=Path, default=None)
    parser.add_argument("--require-upstream-files", action="store_true")
    parser.add_argument("--no-verify-upstream-files", action="store_true")
    parser.add_argument("--json-out", type=Path, default=None)
    args = parser.parse_args()

    report = audit_workspace(
        args.repo_root,
        upstream_dir=args.upstream_dir,
        gloss_db_dir=args.gloss_db_dir,
        verify_upstream_files=not args.no_verify_upstream_files,
        require_upstream_files=args.require_upstream_files,
    )
    rendered = json.dumps(report, indent=2, ensure_ascii=False)
    if args.json_out:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        args.json_out.write_text(rendered + "\n", encoding="utf-8", newline="\n")
    print(rendered)
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
