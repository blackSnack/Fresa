#!/usr/bin/env python3
"""Unit tests for tool/ci/issue263_range_server.py (Ref #263)."""

from __future__ import annotations

import hashlib
import http.client
import json
import shutil
import subprocess
import sys
import tempfile
import threading
import time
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
        (self.fix_dir / "secret.txt").write_text("nope", encoding="utf-8")

        self.server = srv_mod.create_server(self.fix_dir, "127.0.0.1", 0, rtt_ms=0)
        self.port = self.server.server_address[1]
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def tearDown(self) -> None:
        self.server.shutdown()
        self.server.server_close()
        self._tmp.cleanup()

    def _req(self, method: str, path: str, headers: dict | None = None, port: int | None = None):
        conn = http.client.HTTPConnection("127.0.0.1", port or self.port, timeout=5)
        try:
            conn.request(method, path, headers=headers or {})
            res = conn.getresponse()
            body = res.read()
            return res.status, dict(res.getheaders()), body
        finally:
            conn.close()

    def test_verify_fixture_pair_positive_and_negative(self) -> None:
        # Arbitrary ASCII bytes MUST fail closed when probed with ffprobe.
        if shutil.which("ffprobe"):
            with self.assertRaisesRegex(ValueError, "ffprobe failed|Unexpected container"):
                srv_mod.verify_fixture_pair(self.mkv_path, self.manifest_path, probe_ffprobe=True)

        # Bound verify report positive case (macOS path without ffprobe).
        report = {
            "ffprobe_verified": True,
            "mkv": self.mkv_path.name,
            "actual_sha256": self.sha,
            "actual_size": len(self.mkv_bytes),
            "duration_ms": self.manifest["durationMs"],
            "primary_track_id": "1",
            "music_track_id": "2",
            "audio_stream_count": 2,
            "probed_format_name": "matroska,webm",
            "probed_duration_ms": self.manifest["durationMs"],
        }
        report_path = self.fix_dir / "verify_1h.json"
        report_path.write_text(json.dumps(report), encoding="utf-8")
        ok = srv_mod.verify_fixture_pair(
            self.mkv_path, self.manifest_path, verify_report_path=report_path
        )
        self.assertTrue(ok["ffprobe_verified"])
        self.assertEqual(ok["verification_source"], "bound_verify_report")
        self.assertEqual(ok["actual_sha256"], self.sha)

        # Forged report lacking ffprobe_verified=true MUST fail closed.
        forged = dict(report, ffprobe_verified=False)
        report_path.write_text(json.dumps(forged), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "ffprobe_verified=true"):
            srv_mod.verify_fixture_pair(
                self.mkv_path, self.manifest_path, verify_report_path=report_path
            )

        # Mismatched duration/track in report MUST fail closed.
        bad_rep_dur = dict(report, duration_ms=1234)
        report_path.write_text(json.dumps(bad_rep_dur), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "duration mismatch"):
            srv_mod.verify_fixture_pair(
                self.mkv_path, self.manifest_path, verify_report_path=report_path
            )
        report_path.write_text(json.dumps(report), encoding="utf-8")

        bad_sha = dict(self.manifest, sha256="0" * 64)
        self.manifest_path.write_text(json.dumps(bad_sha), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "SHA-256 mismatch"):
            srv_mod.verify_fixture_pair(
                self.mkv_path, self.manifest_path, verify_report_path=report_path
            )

        bad_size = dict(self.manifest, fileSizeBytes=99999)
        self.manifest_path.write_text(json.dumps(bad_size), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "Size mismatch"):
            srv_mod.verify_fixture_pair(
                self.mkv_path, self.manifest_path, verify_report_path=report_path
            )

        bad_trk = dict(self.manifest, primaryTrackId="9")
        self.manifest_path.write_text(json.dumps(bad_trk), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "primaryTrackId"):
            srv_mod.verify_fixture_pair(
                self.mkv_path, self.manifest_path, verify_report_path=report_path
            )

    def test_verify_fixture_pair_real_mkv_ffprobe_contract(self) -> None:
        if not shutil.which("ffmpeg") or not shutil.which("ffprobe"):
            self.skipTest("ffmpeg/ffprobe unavailable")
        real_mkv = self.fix_dir / "real_tiny.mkv"
        subprocess.run(
            [
                "ffmpeg", "-y", "-v", "error",
                "-f", "lavfi", "-i", "color=c=black:s=64x64:r=10:d=3",
                "-f", "lavfi", "-i", "anullsrc=r=16000:cl=mono:d=3",
                "-f", "lavfi", "-i", "anullsrc=r=16000:cl=mono:d=3",
                "-map", "0:v:0", "-map", "1:a:0", "-map", "2:a:0",
                "-c:v", "libx264", "-preset", "ultrafast",
                "-c:a", "aac", "-shortest", str(real_mkv),
            ],
            check=True,
        )
        real_sha = srv_mod.sha256_file(real_mkv)
        real_manifest = {
            "sha256": real_sha,
            "fileSizeBytes": real_mkv.stat().st_size,
            "durationMs": 3000,
            "primaryTrackId": "1",
            "musicOnlyTrackId": "2",
            "audioStreams": [{"index": 1}, {"index": 2}],
            "cues": [{"index": 1, "startMs": 100, "endMs": 500, "text": "Hi"}],
        }
        mp = self.fix_dir / "real_tiny.json"
        mp.write_text(json.dumps(real_manifest), encoding="utf-8")

        ok = srv_mod.verify_fixture_pair(real_mkv, mp, probe_ffprobe=True)
        self.assertTrue(ok["ffprobe_verified"])
        self.assertEqual(ok["verification_source"], "ffprobe")
        self.assertIn("matroska", ok["probed_format_name"])

        # Wrong duration MUST fail closed.
        mp.write_text(json.dumps(dict(real_manifest, durationMs=3600000)), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "Probed duration mismatch"):
            srv_mod.verify_fixture_pair(real_mkv, mp, probe_ffprobe=True)

        # Wrong audio stream count MUST fail closed.
        mp.write_text(
            json.dumps(dict(real_manifest, musicOnlyTrackId="1", audioStreams=[{"index": 1}])),
            encoding="utf-8",
        )
        with self.assertRaisesRegex(ValueError, "Probed audio stream count mismatch"):
            srv_mod.verify_fixture_pair(real_mkv, mp, probe_ffprobe=True)

    def test_whitelist_rejects_traversal_and_unknown_files(self) -> None:
        for path in ("/secret.txt", "/../secret.txt", "/%2e%2e/secret.txt", "/sub/synth_1h_sparse.mkv", "/foo.mkv"):
            code, _, _ = self._req("GET", path)
            self.assertEqual(code, 404, f"Expected 404 for {path}, got {code}")

    def test_head_and_manifest_never_increment_range_requests(self) -> None:
        _, _, body_rst = self._req("POST", "/__reset")
        g1 = json.loads(body_rst)["generation_id"]

        code_h, hdrs_h, body_h = self._req("HEAD", f"/synth_1h_sparse.mkv?gen={g1}", {"Range": "bytes=0-3"})
        self.assertEqual(code_h, 206)
        self.assertEqual(body_h, b"")
        self.assertEqual(hdrs_h.get("Accept-Ranges"), "bytes")

        code_m, _, _ = self._req("GET", f"/synth_1h_manifest.json?gen={g1}")
        self.assertEqual(code_m, 200)

        st = json.loads(self._req("GET", f"/__stats?gen={g1}")[2])
        self.assertEqual(st["range_requests"], 0)
        self.assertEqual(st["get_requests"], 0)
        self.assertEqual(st["head_requests"], 1)
        self.assertEqual(st["manifest_requests"], 1)
        self.assertEqual(st["flushed_bytes"], 0)

        code_r, hdrs_r, body_r = self._req("GET", f"/synth_1h_sparse.mkv?gen={g1}", {"Range": "bytes=2-5"})
        self.assertEqual(code_r, 206)
        self.assertEqual(body_r, b"2345")
        self.assertEqual(hdrs_r.get("Content-Range"), f"bytes 2-5/{len(self.mkv_bytes)}")

        st_after = json.loads(self._req("GET", f"/__stats?gen={g1}")[2])
        self.assertEqual(st_after["range_requests"], 1)
        self.assertEqual(st_after["get_requests"], 1)
        self.assertEqual(st_after["flushed_bytes"], 4)
        self.assertEqual(st_after["first_range_header"], "bytes=2-5")

        for bad_rng in ("bytes=abc-", "bytes=9999-", "bytes=10-5", "bytes=0-1,2-3", "items=0-5"):
            code_b, hdrs_b, _ = self._req("GET", f"/synth_1h_sparse.mkv?gen={g1}", {"Range": bad_rng})
            self.assertEqual(code_b, 416, f"Expected 416 for {bad_rng}, got {code_b}")
            self.assertEqual(hdrs_b.get("Content-Range"), f"bytes */{len(self.mkv_bytes)}")

    def test_slow_stale_generation_request_cannot_pollute_new_generation(self) -> None:
        slow_srv = srv_mod.create_server(self.fix_dir, "127.0.0.1", 0, rtt_ms=250)
        slow_port = slow_srv.server_address[1]
        t = threading.Thread(target=slow_srv.serve_forever, daemon=True)
        t.start()
        try:
            g1 = json.loads(self._req("POST", "/__reset", port=slow_port)[2])["generation_id"]
            # Fire a slow request bound to g1.
            done = threading.Event()
            def _slow_get() -> None:
                self._req("GET", f"/synth_1h_sparse.mkv?gen={g1}", {"Range": "bytes=0-9"}, port=slow_port)
                done.set()

            worker = threading.Thread(target=_slow_get, daemon=True)
            worker.start()
            time.sleep(0.05)

            # Reset to g2 while g1's slow request is still sleeping in RTT.
            g2 = json.loads(self._req("POST", "/__reset", port=slow_port)[2])["generation_id"]
            self.assertGreater(g2, g1)

            # Wait for g1's slow request to complete.
            self.assertTrue(done.wait(timeout=5))

            st1 = json.loads(self._req("GET", f"/__stats?gen={g1}", port=slow_port)[2])
            st2 = json.loads(self._req("GET", f"/__stats?gen={g2}", port=slow_port)[2])
            self.assertEqual(st1["range_requests"], 1)
            self.assertEqual(st1["flushed_bytes"], 10)
            self.assertEqual(st2["range_requests"], 0)
            self.assertEqual(st2["get_requests"], 0)
            self.assertEqual(st2["attempted_bytes"], 0)
            self.assertEqual(st2["flushed_bytes"], 0)
            self.assertEqual(st2["aborted_writes"], 0)
        finally:
            slow_srv.shutdown()
            slow_srv.server_close()

    def test_unknown_generation_returns_404(self) -> None:
        code, _, _ = self._req("GET", "/__stats?gen=99999")
        self.assertEqual(code, 404)

    def test_isolated_workflow_guards_artifact_id_and_merge_multiple(self) -> None:
        wf_path = CI_DIR.parents[1] / ".github" / "workflows" / "issue263-long-sparse-ios.yml"
        text = wf_path.read_text(encoding="utf-8")
        # Upload must fail closed if files missing.
        self.assertIn("if-no-files-found: error", text)
        # Pre-download positive-integer guard MUST appear BEFORE download-artifact.
        guard_idx = text.find("^[1-9][0-9]*$")
        dl_idx = text.find("actions/download-artifact@v4")
        self.assertGreater(guard_idx, 0)
        self.assertGreater(dl_idx, guard_idx)
        # download-artifact with artifact-ids MUST set merge-multiple: true.
        self.assertIn("merge-multiple: true", text)
        # All 6 expected files verified directly in $FIX_DIR.
        for req in (
            "synth_1h_sparse.mkv",
            "synth_1h_manifest.json",
            "synth_2h_sparse.mkv",
            "synth_2h_manifest.json",
            "verify_1h.json",
            "verify_2h.json",
        ):
            self.assertIn(req, text)


if __name__ == "__main__":
    unittest.main()
