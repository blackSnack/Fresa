"""Reproducible downloader and SHA-256 verifier for F3 locked upstream sources."""

from __future__ import annotations

import argparse
import json
import urllib.request
from pathlib import Path
from typing import Any

from f3_eval.common import CONFIG_DIR, DEFAULT_UPSTREAM_DIR, load_json, sha256_file


def _download_and_verify(url: str, dest: Path, expected_sha256: str, expected_size: int) -> dict[str, Any]:
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.exists():
        actual_sha = sha256_file(dest)
        actual_size = dest.stat().st_size
        if actual_sha == expected_sha256 and actual_size == expected_size:
            return {"path": str(dest), "status": "cached_verified", "sha256": actual_sha, "size_bytes": actual_size}
    req = urllib.request.Request(url, headers={"User-Agent": "Fresa-F3-Audit/1.0"})
    with urllib.request.urlopen(req, timeout=120) as resp:
        data = resp.read()
    dest.write_bytes(data)
    actual_sha = sha256_file(dest)
    actual_size = dest.stat().st_size
    if actual_sha != expected_sha256 or actual_size != expected_size:
        raise ValueError(
            f"SHA-256/size verification failed for {dest.name}: "
            f"got {actual_sha} ({actual_size}B), expected {expected_sha256} ({expected_size}B)"
        )
    return {"path": str(dest), "status": "downloaded_verified", "sha256": actual_sha, "size_bytes": actual_size}


def fetch_all(manifest_path: Path, upstream_dir: Path) -> list[dict[str, Any]]:
    manifest = load_json(manifest_path)
    results: list[dict[str, Any]] = []
    for src in manifest["sources"]:
        dest = upstream_dir / src["local_rel_path"]
        results.append(_download_and_verify(src["download_url"], dest, src["sha256"], src["size_bytes"]))
        for aux in src.get("auxiliary_files", []):
            aux_dest = upstream_dir / aux["local_rel_path"]
            results.append(_download_and_verify(aux["download_url"], aux_dest, aux["sha256"], aux["size_bytes"]))
    return results


def main() -> int:
    parser = argparse.ArgumentParser(description="Fetch and SHA-256-verify locked F3 upstream sources.")
    parser.add_argument("--manifest", type=Path, default=CONFIG_DIR / "upstream_sources.json")
    parser.add_argument("--upstream-dir", type=Path, default=DEFAULT_UPSTREAM_DIR)
    args = parser.parse_args()
    results = fetch_all(args.manifest, args.upstream_dir)
    print(json.dumps({"fetched_count": len(results), "results": results}, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
