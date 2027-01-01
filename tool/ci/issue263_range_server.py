#!/usr/bin/env python3
"""Whitelist-only HTTP Range fixture server & verifier for Issue #263 iOS E2E.

Serves ONLY the 4 generated artifacts from a fixture directory:
  - /synth_1h_sparse.mkv
  - /synth_1h_manifest.json
  - /synth_2h_sparse.mkv
  - /synth_2h_manifest.json

Control endpoints (loopback test telemetry):
  - GET  /__health        -> 200 {"ok": true}
  - POST /__reset         -> allocates a new unique generation_id bucket
  - GET  /__stats?gen=ID  -> returns stats ONLY for that generation_id bucket
                             (late/slow requests from older generations never
                             pollute newer generation buckets)

Per-generation counters (strictly bound to request's ?gen=<id> query param):
  - generation_id
  - range_requests      (real GET 206 Range requests only; NEVER HEAD/manifest)
  - get_requests        (real GET MKV requests, 200 or 206)
  - head_requests       (HEAD MKV requests only)
  - manifest_requests   (GET/HEAD manifest JSON requests only)
  - attempted_bytes     (MKV GET bytes attempted before flush)
  - flushed_bytes       (MKV GET bytes successfully flushed)
  - aborted_writes      (MKV GET socket write aborts)
  - first_range_header  (first real GET Range header for this generation)

Security & protocol invariants:
  - Rejects path traversal (.., %2e, backslashes) and any non-whitelisted path.
  - Rejects malformed or out-of-range Range headers with HTTP 416.
  - Supports proper HEAD (headers only, 0 body bytes) and GET (200/206).
  - Verifies real file SHA-256, byte size, durationMs, and audio track IDs.

Stdlib-only; portable across macOS, Linux, and Windows.
"""

from __future__ import annotations

import argparse
import hashlib
import http.server
import json
import re
import threading
import time
import urllib.parse
from pathlib import Path
from typing import Any, Dict, Optional, Tuple

ALLOWED_ARTIFACTS = frozenset(
    {
        "synth_1h_sparse.mkv",
        "synth_1h_manifest.json",
        "synth_2h_sparse.mkv",
        "synth_2h_manifest.json",
    }
)
MAX_MANIFEST_BYTES = 2 * 1024 * 1024
_HEX64_RE = re.compile(r"^[0-9a-f]{64}$")
_RANGE_RE = re.compile(r"^bytes=(\d*)-(\d*)$")


def _new_bucket(gen_id: int) -> Dict[str, Any]:
    return {
        "generation_id": gen_id,
        "range_requests": 0,
        "get_requests": 0,
        "head_requests": 0,
        "manifest_requests": 0,
        "attempted_bytes": 0,
        "flushed_bytes": 0,
        "aborted_writes": 0,
        "first_range_header": "",
    }


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1048576), b""):
            h.update(chunk)
    return h.hexdigest()


def verify_fixture_pair(mkv_path: Path, manifest_path: Path) -> Dict[str, Any]:
    """Fail-closed verification of actual generated MKV against its manifest."""
    if not mkv_path.is_file():
        raise ValueError(f"Missing MKV file: {mkv_path}")
    if not manifest_path.is_file():
        raise ValueError(f"Missing manifest file: {manifest_path}")
    m_size = manifest_path.stat().st_size
    if m_size <= 0 or m_size > MAX_MANIFEST_BYTES:
        raise ValueError(f"Manifest size out of bounds ({m_size}B): {manifest_path}")

    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    if not isinstance(manifest, dict):
        raise ValueError("Manifest root must be a JSON object")

    expected_sha = str(manifest.get("sha256") or "").strip().lower()
    if not _HEX64_RE.match(expected_sha):
        raise ValueError(f"Invalid manifest sha256: {expected_sha!r}")
    actual_sha = sha256_file(mkv_path)
    if actual_sha != expected_sha:
        raise ValueError(
            f"SHA-256 mismatch for {mkv_path.name}: actual={actual_sha} != manifest={expected_sha}"
        )

    expected_size = manifest.get("fileSizeBytes")
    actual_size = mkv_path.stat().st_size
    if not isinstance(expected_size, int) or expected_size <= 0 or expected_size != actual_size:
        raise ValueError(
            f"Size mismatch for {mkv_path.name}: actual={actual_size} != manifest={expected_size!r}"
        )

    dur_ms = manifest.get("durationMs")
    if not isinstance(dur_ms, int) or dur_ms <= 0:
        raise ValueError(f"Invalid manifest durationMs: {dur_ms!r}")

    primary_id = str(manifest.get("primaryTrackId") or "").strip()
    music_id = str(manifest.get("musicOnlyTrackId") or "").strip()
    streams = manifest.get("audioStreams")
    if not isinstance(streams, list) or not streams:
        raise ValueError("Manifest missing non-empty audioStreams")
    stream_indices = {str(s.get("index")) for s in streams if isinstance(s, dict)}
    if not primary_id or primary_id not in stream_indices:
        raise ValueError(f"primaryTrackId {primary_id!r} not in audioStreams {sorted(stream_indices)}")
    if not music_id or music_id not in stream_indices:
        raise ValueError(f"musicOnlyTrackId {music_id!r} not in audioStreams {sorted(stream_indices)}")

    cues = manifest.get("cues")
    if not isinstance(cues, list) or not cues:
        raise ValueError("Manifest missing non-empty cues list")

    return {
        "mkv": mkv_path.name,
        "actual_size": actual_size,
        "actual_sha256": actual_sha,
        "duration_ms": dur_ms,
        "primary_track_id": primary_id,
        "music_track_id": music_id,
        "audio_stream_count": len(streams),
        "cue_count": len(cues),
    }


def parse_single_range_header(header: str, total: int) -> Optional[Tuple[int, int]]:
    """Parses a single HTTP byte range header.

    Returns `(start, end)` inclusive, or `None` if malformed or unsatisfiable.
    """
    if total <= 0:
        return None
    raw = header.strip()
    if "," in raw:
        return None
    m = _RANGE_RE.match(raw)
    if not m:
        return None
    start_s, end_s = m.group(1), m.group(2)
    if not start_s and not end_s:
        return None
    if not start_s:
        suffix_len = int(end_s)
        if suffix_len <= 0:
            return None
        return max(0, total - suffix_len), total - 1
    start = int(start_s)
    end = int(end_s) if end_s else (total - 1)
    if start >= total or start > end:
        return None
    return start, min(end, total - 1)


def _resolve_whitelisted_artifact(raw_path: str, fix_dir: Path) -> Optional[Tuple[Path, str]]:
    decoded = urllib.parse.unquote(raw_path)
    if ".." in decoded or "\\" in decoded or "\x00" in decoded:
        return None
    if not decoded.startswith("/"):
        return None
    rel = decoded[1:]
    if "/" in rel or rel not in ALLOWED_ARTIFACTS:
        return None
    root = fix_dir.resolve()
    candidate = (root / rel).resolve()
    if candidate.parent != root or not candidate.is_file():
        return None
    return candidate, rel


def _parse_gen_param(query: str) -> Optional[int]:
    params = urllib.parse.parse_qs(query)
    vals = params.get("gen")
    if not vals:
        return None
    try:
        return int(vals[0])
    except ValueError:
        return None


def create_server(
    fix_dir: Path,
    host: str,
    port: int,
    *,
    rtt_ms: int = 15,
    log_path: Optional[Path] = None,
) -> http.server.ThreadingHTTPServer:
    lock = threading.Lock()
    state: Dict[str, Any] = {
        "latest_gen": 0,
        "buckets": {0: _new_bucket(0)},
    }
    root = fix_dir.resolve()

    def _get_bucket(gen_id: Optional[int]) -> Optional[Dict[str, Any]]:
        if gen_id is None:
            return None
        return state["buckets"].get(gen_id)

    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, fmt: str, *args: Any) -> None:
            if log_path is not None:
                with log_path.open("a", encoding="utf-8") as lf:
                    lf.write((fmt % args) + "\n")

        def _send_json(self, code: int, payload: Dict[str, Any]) -> None:
            body = json.dumps(payload).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(body)

        def do_POST(self) -> None:
            split = urllib.parse.urlsplit(self.path)
            if split.path == "/__reset":
                with lock:
                    next_gen = int(state["latest_gen"]) + 1
                    state["latest_gen"] = next_gen
                    bucket = _new_bucket(next_gen)
                    state["buckets"][next_gen] = bucket
                    snap = dict(bucket)
                self._send_json(200, {"ok": True, **snap})
                return
            self._send_json(404, {"error": "not_found"})

        def _serve_artifact(self) -> None:
            split = urllib.parse.urlsplit(self.path)
            clean = split.path
            req_gen = _parse_gen_param(split.query)

            if clean == "/__health":
                self._send_json(200, {"ok": True})
                return
            if clean == "/__stats":
                with lock:
                    target_gen = req_gen if req_gen is not None else int(state["latest_gen"])
                    bucket = _get_bucket(target_gen)
                    if bucket is None:
                        self._send_json(404, {"error": f"unknown generation_id: {target_gen}"})
                        return
                    snap = dict(bucket)
                self._send_json(200, snap)
                return

            resolved = _resolve_whitelisted_artifact(clean, root)
            if resolved is None:
                self._send_json(404, {"error": "not_allowed_or_not_found"})
                return
            fp, name = resolved
            is_manifest = name.endswith(".json")
            is_head = self.command == "HEAD"

            # Bind this request strictly to the generation declared on its URL
            # BEFORE any RTT sleep so slow/late requests never pollute newer gens.
            with lock:
                bound_bucket = _get_bucket(req_gen)

            if is_manifest:
                if bound_bucket is not None:
                    with lock:
                        bound_bucket["manifest_requests"] += 1
            elif is_head:
                if bound_bucket is not None:
                    with lock:
                        bound_bucket["head_requests"] += 1

            if rtt_ms > 0:
                time.sleep(rtt_ms / 1000.0)

            total = fp.stat().st_size
            rng = self.headers.get("Range")
            start, end = 0, total - 1
            status = 200
            if rng is not None:
                parsed = parse_single_range_header(rng, total)
                if parsed is None:
                    self.send_response(416)
                    self.send_header("Content-Range", f"bytes */{total}")
                    self.send_header("Content-Length", "0")
                    self.end_headers()
                    return
                start, end = parsed
                status = 206

            if not is_manifest and not is_head and bound_bucket is not None:
                with lock:
                    bound_bucket["get_requests"] += 1
                    if status == 206:
                        bound_bucket["range_requests"] += 1
                        if not bound_bucket["first_range_header"]:
                            bound_bucket["first_range_header"] = rng

            length = max(0, end - start + 1)
            ctype = "application/json" if is_manifest else "video/x-matroska"
            self.send_response(status)
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("Content-Type", ctype)
            if status == 206:
                self.send_header("Content-Range", f"bytes {start}-{end}/{total}")
            self.send_header("Content-Length", str(length))
            self.end_headers()
            if is_head:
                return

            with fp.open("rb") as fh:
                fh.seek(start)
                rem = length
                while rem > 0:
                    chunk = fh.read(min(65536, rem))
                    if not chunk:
                        break
                    if not is_manifest and bound_bucket is not None:
                        with lock:
                            bound_bucket["attempted_bytes"] += len(chunk)
                    try:
                        self.wfile.write(chunk)
                        self.wfile.flush()
                        if not is_manifest and bound_bucket is not None:
                            with lock:
                                bound_bucket["flushed_bytes"] += len(chunk)
                    except (BrokenPipeError, ConnectionResetError, OSError):
                        if not is_manifest and bound_bucket is not None:
                            with lock:
                                bound_bucket["aborted_writes"] += 1
                        break
                    rem -= len(chunk)

        def do_HEAD(self) -> None:
            self._serve_artifact()

        def do_GET(self) -> None:
            self._serve_artifact()

    return http.server.ThreadingHTTPServer((host, port), Handler)


def main() -> int:
    parser = argparse.ArgumentParser(description="Issue #263 Range server & verifier")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_ver = sub.add_parser("verify", help="Verify generated MKV against manifest")
    p_ver.add_argument("--mkv", required=True)
    p_ver.add_argument("--manifest", required=True)

    p_srv = sub.add_parser("serve", help="Run whitelist-only HTTP Range server")
    p_srv.add_argument("--fix-dir", required=True)
    p_srv.add_argument("--host", default="127.0.0.1")
    p_srv.add_argument("--port", type=int, default=18963)
    p_srv.add_argument("--rtt-ms", type=int, default=15)
    p_srv.add_argument("--log", default="")

    args = parser.parse_args()
    if args.cmd == "verify":
        res = verify_fixture_pair(Path(args.mkv), Path(args.manifest))
        print(json.dumps(res))
        return 0
    if args.cmd == "serve":
        srv = create_server(
            Path(args.fix_dir),
            args.host,
            args.port,
            rtt_ms=args.rtt_ms,
            log_path=Path(args.log) if args.log else None,
        )
        srv.serve_forever()
        return 0
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
