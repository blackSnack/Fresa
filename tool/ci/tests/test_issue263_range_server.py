#!/usr/bin/env python3
"""Unit tests for tool/ci/issue263_range_server.py (Ref #263)."""

from __future__ import annotations

import hashlib
import http.client
import json
import sys
import tempfile
import threading
import unittest
from pathlib import Path

CI_DIR = Path(__file__).resolve().parent.parent
if str(CI_DIR) not in sys.path:
    sys.path.insert(0, str(CI_DIR))

import issue263_range_server as srv_mod  # noqa: E402


class TestIssue263RangeServer(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="echo_263_srv_")
        self.fix_dir = Path(self._tmp.name)
        self.mkv_bytes = b"0123456789abcdefghijklmnopqrstuvwxyz"
        self.mkv_path = self.fix_dir / "synth_1h_sparse.mkv"
        self.mkv_path.write_bytes(self.mkv_bytes)
        self.sha = hashlib.sha256(self.mkv_bytes).hexdigest()
        self.manifest = {
            "sha256": self.sha,
            "fileSizeBytes": len(self.mkv_bytes),
            "durationMs": 3600000,
            "primaryTrackId": "1",
            "musicOnlyTrackId": "2",
            "audioStreams": [{"index": 1}, {"index": 2}],
            "cues": [{"index": 1, "startMs": 1000, "endMs": 2000, "text": "Hi"}],
        }
        self.manifest_path = self.fix_dir / "synth_1h_manifest.json"
        self.manifest_path.write_text(json.dumps(self.manifest), encoding="utf-8")
        # Non-whitelisted secret file inside the same directory
        (self.fix_dir / "secret.txt").write_text("nope", encoding="utf-8")

        self.server = srv_mod.create_server(self.fix_dir, "127.0.0.1", 0, rtt_ms=0)
        self.port = self.server.server_address[1]
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def tearDown(self) -> None:
        self.server.shutdown()
        self.server.server_close()
        self._tmp.cleanup()

    def _req(self, method: str, path: str, headers: dict | None = None):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        try:
            conn.request(method, path, headers=headers or {})
            res = conn.getresponse()
            body = res.read()
            return res.status, dict(res.getheaders()), body
        finally:
            conn.close()

    def test_verify_fixture_pair_positive_and_negative(self) -> None:
        ok = srv_mod.verify_fixture_pair(self.mkv_path, self.manifest_path)
        self.assertEqual(ok["actual_sha256"], self.sha)
        self.assertEqual(ok["actual_size"], len(self.mkv_bytes))

        # Tampered SHA
        bad_sha = dict(self.manifest, sha256="0" * 64)
        self.manifest_path.write_text(json.dumps(bad_sha), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "SHA-256 mismatch"):
            srv_mod.verify_fixture_pair(self.mkv_path, self.manifest_path)

        # Wrong size
        bad_size = dict(self.manifest, fileSizeBytes=99999)
        self.manifest_path.write_text(json.dumps(bad_size), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "Size mismatch"):
            srv_mod.verify_fixture_pair(self.mkv_path, self.manifest_path)

        # Missing track metadata
        bad_trk = dict(self.manifest, primaryTrackId="9")
        self.manifest_path.write_text(json.dumps(bad_trk), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "primaryTrackId"):
            srv_mod.verify_fixture_pair(self.mkv_path, self.manifest_path)

    def test_whitelist_rejects_traversal_and_unknown_files(self) -> None:
        for path in ("/secret.txt", "/../secret.txt", "/%2e%2e/secret.txt", "/sub/synth_1h_sparse.mkv", "/foo.mkv"):
            code, _, _ = self._req("GET", path)
            self.assertEqual(code, 404, f"Expected 404 for {path}, got {code}")

    def test_head_valid_range_and_malformed_416(self) -> None:
        code_h, hdrs_h, body_h = self._req("HEAD", "/synth_1h_sparse.mkv")
        self.assertEqual(code_h, 200)
        self.assertEqual(body_h, b"")
        self.assertEqual(hdrs_h.get("Accept-Ranges"), "bytes")
        self.assertEqual(int(hdrs_h.get("Content-Length", "0")), len(self.mkv_bytes))

        code_r, hdrs_r, body_r = self._req("GET", "/synth_1h_sparse.mkv", {"Range": "bytes=2-5"})
        self.assertEqual(code_r, 206)
        self.assertEqual(body_r, b"2345")
        self.assertEqual(hdrs_r.get("Content-Range"), f"bytes 2-5/{len(self.mkv_bytes)}")

        for bad_rng in ("bytes=abc-", "bytes=9999-", "bytes=10-5", "bytes=0-1,2-3", "items=0-5"):
            code_b, hdrs_b, _ = self._req("GET", "/synth_1h_sparse.mkv", {"Range": bad_rng})
            self.assertEqual(code_b, 416, f"Expected 416 for {bad_rng}, got {code_b}")
            self.assertEqual(hdrs_b.get("Content-Range"), f"bytes */{len(self.mkv_bytes)}")

    def test_health_reset_generation_and_stats(self) -> None:
        code_ok, _, body_ok = self._req("GET", "/__health")
        self.assertEqual(code_ok, 200)
        self.assertTrue(json.loads(body_ok)["ok"])

        code_rst, _, body_rst = self._req("POST", "/__reset")
        self.assertEqual(code_rst, 200)
        g1 = json.loads(body_rst)["generation_id"]

        self._req("GET", "/synth_1h_sparse.mkv", {"Range": "bytes=0-3"})
        code_st, _, body_st = self._req("GET", "/__stats")
        self.assertEqual(code_st, 200)
        st = json.loads(body_st)
        self.assertEqual(st["generation_id"], g1)
        self.assertEqual(st["range_requests"], 1)
        self.assertEqual(st["flushed_bytes"], 4)
        self.assertEqual(st["attempted_bytes"], 4)
        self.assertEqual(st["first_range_header"], "bytes=0-3")

        _, _, body_rst2 = self._req("POST", "/__reset")
        st2 = json.loads(body_rst2)
        self.assertGreater(st2["generation_id"], g1)
        self.assertEqual(st2["range_requests"], 0)


if __name__ == "__main__":
    unittest.main()
