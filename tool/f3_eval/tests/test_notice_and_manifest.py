import json
import unittest
from pathlib import Path

from f3_eval.notice_gen import render_notice, verify_notice


EVAL_ROOT = Path(__file__).resolve().parents[1]
UPSTREAM_MANIFEST = EVAL_ROOT / "config" / "upstream_sources.json"


class TestNoticeAndManifest(unittest.TestCase):
    def test_upstream_manifest_locks_exactly_four_permitted_sources(self) -> None:
        manifest = json.loads(UPSTREAM_MANIFEST.read_text(encoding="utf-8"))
        ids = {s["id"] for s in manifest["sources"]}
        self.assertEqual(
            ids,
            {
                "pwn-3.0",
                "cow-1.1",
                "cefrj-vocabulary-profile-1.5",
                "octanove-vocabulary-profile-c1c2-1.0",
            },
        )
        for src in manifest["sources"]:
            self.assertEqual(len(src["sha256"]), 64, src["id"])
            self.assertGreater(src["size_bytes"], 0, src["id"])
            self.assertTrue(src["download_url"].startswith("https://"), src["id"])
            self.assertFalse(src["allowed_in_app_base_bundle"], src["id"])

    def test_render_notice_includes_required_attributions_disclaimers_and_isolation(self) -> None:
        manifest = json.loads(UPSTREAM_MANIFEST.read_text(encoding="utf-8"))
        notice = render_notice(manifest)

        # Verbatim requirements from #160 and upstream licenses
        self.assertIn("WordNet 3.0 Copyright 2006 by Princeton University.", notice)
        self.assertIn("THIS SOFTWARE AND DATABASE IS PROVIDED \"AS IS\" AND PRINCETON", notice)
        self.assertIn("MERCHANTABILITY OR FITNESS FOR ANY PARTICULAR PURPOSE", notice)
        self.assertIn("may not be used in advertising or publicity", notice)
        self.assertIn("Francis Bond and Shan Wang", notice)
        self.assertIn("THIS SOFTWARE AND DATABASE IS PROVIDED \"AS IS\" AND WE MAKE NO", notice)
        self.assertIn("Title to copyright in this software, database and any associated", notice)
        self.assertIn("© Tono Laboratory, TUFS", notice)
        self.assertIn("Octanove Vocabulary Profile C1/C2", notice)
        self.assertIn("CC BY-SA 4.0", notice)
        self.assertIn("isolated_cc_by_sa/octanove", notice)
        self.assertIn("75d76e52c80895052e181ee22859c405474015ff", notice)
        self.assertIn("d4e45b75b38f27b30dfc5c44d8c571aec7e7092f", notice)
        self.assertIn("658b1ba191f5f98c2e9bae3e25c186013158f30ef779f191d2a44e5d25046dc8", notice)
        self.assertIn("93e9357dda50a38ce626904c2229479afa177df74d9c504aebfeba06ff2f241e", notice)
        self.assertIn("CC-CEDICT", notice)
        self.assertIn("Pronunciation", notice)
        self.assertIn("1,078", notice)

    def test_verify_notice_detects_tampering(self) -> None:
        manifest = json.loads(UPSTREAM_MANIFEST.read_text(encoding="utf-8"))
        expected = render_notice(manifest)
        self.assertEqual(verify_notice(manifest, expected), [])
        tampered = expected.replace("© Tono Laboratory, TUFS", "REDACTED")
        errors = verify_notice(manifest, tampered)
        self.assertTrue(errors)


if __name__ == "__main__":
    unittest.main()
