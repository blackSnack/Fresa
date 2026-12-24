import json
import shutil
import tempfile
import unittest
from pathlib import Path

from f3_eval.license_audit import audit_workspace
from f3_eval.notice_gen import render_notice


EVAL_ROOT = Path(__file__).resolve().parents[1]
REPO_ROOT = EVAL_ROOT.parents[1]


def _make_clean_fixture(tmp: Path) -> tuple[Path, Path, Path]:
    repo = tmp / "repo"
    eval_root = repo / "tool" / "f3_eval"
    (eval_root / "config").mkdir(parents=True)
    (eval_root / "corpus").mkdir(parents=True)
    (repo / "apps" / "echo_app").mkdir(parents=True)
    (repo / "packages" / "engine_language").mkdir(parents=True)

    for fname in ("compliance_policy.json", "upstream_sources.json", "corpus_sources.json"):
        shutil.copy2(EVAL_ROOT / "config" / fname, eval_root / "config" / fname)

    manifest = json.loads((eval_root / "config" / "upstream_sources.json").read_text(encoding="utf-8"))
    (eval_root / "NOTICE").write_text(render_notice(manifest), encoding="utf-8")
    (repo / "apps" / "echo_app" / "pubspec.yaml").write_text(
        "name: echo_app\nflutter:\n  assets:\n    - assets/dict/en_core_dict.sqlite\n",
        encoding="utf-8",
    )

    upstream_dir = repo / "build" / "f3_eval" / "upstream"
    (upstream_dir / "isolated_cc_by_sa" / "octanove").mkdir(parents=True)
    gloss_dir = tmp / "gloss_db"
    gloss_dir.mkdir(parents=True)
    (gloss_dir / "entries.jsonl").write_text(
        json.dumps({"lemma": "dog", "pos": "n", "gloss_zh": "狗", "source": "cow-1.1"}) + "\n",
        encoding="utf-8",
    )
    return repo, upstream_dir, gloss_dir


class TestLicenseAudit(unittest.TestCase):
    def test_clean_fixture_passes(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            repo, upstream_dir, gloss_dir = _make_clean_fixture(Path(td))
            report = audit_workspace(repo, upstream_dir=upstream_dir, gloss_db_dir=gloss_dir, verify_upstream_files=False)
            self.assertTrue(report["passed"], report["findings"])
            self.assertEqual(report["findings"], [])
            self.assertIn("assets/dict/en_core_dict.sqlite", report["preexisting_legacy_assets_untouched"])

    def test_rejects_forbidden_paid_or_unclear_source_in_manifest(self) -> None:
        for bad_id in ("oxford-learner", "ecdict-legacy", "evp-wordlist", "kaikki-en"):
            with self.subTest(bad_id=bad_id):
                with tempfile.TemporaryDirectory() as td:
                    repo, upstream_dir, gloss_dir = _make_clean_fixture(Path(td))
                    mp = repo / "tool" / "f3_eval" / "config" / "upstream_sources.json"
                    manifest = json.loads(mp.read_text(encoding="utf-8"))
                    manifest["sources"].append(
                        {
                            "id": bad_id,
                            "name": bad_id,
                            "role": "test",
                            "upstream_repo_or_site": "https://example.invalid",
                            "release_tag": "1.0",
                            "commit_sha": None,
                            "download_url": "https://example.invalid/x.tar.gz",
                            "local_rel_path": f"{bad_id}.tar.gz",
                            "size_bytes": 1,
                            "sha256": "0" * 64,
                            "license_spdx": "Proprietary",
                            "license_name": bad_id,
                            "share_alike": False,
                            "commercial_use_allowed": False,
                            "copyright_notice": "test",
                            "attribution_text": "test",
                            "isolation_zone": "permissive_lexicon",
                            "allowed_in_gloss_db": True,
                            "allowed_in_app_base_bundle": False,
                        }
                    )
                    mp.write_text(json.dumps(manifest), encoding="utf-8")
                    report = audit_workspace(repo, upstream_dir=upstream_dir, gloss_db_dir=gloss_dir, verify_upstream_files=False)
                    self.assertFalse(report["passed"])
                    self.assertTrue(any(f["rule"] in ("forbidden_upstream_source", "disallowed_upstream_id") for f in report["findings"]))

    def test_rejects_kaikki_and_cc_by_sa_and_pinyin_leak_in_gloss_db(self) -> None:
        cases = [
            ('{"lemma":"run","gloss_zh":"跑","source":"kaikki"}\n', "forbidden_term_in_gloss_db"),
            ('{"lemma":"run","gloss_zh":"跑","license":"CC BY-SA 4.0"}\n', "copyleft_leak_in_gloss_db"),
            ('{"lemma":"run","gloss_zh":"跑","source":"cc-cedict"}\n', "forbidden_term_in_gloss_db"),
            ('{"lemma":"run","gloss_zh":"跑","pinyin":"pao3"}\n', "cow_cc_cedict_pinyin_leak"),
            ('{"lemma":"run","gloss_zh":"跑","pinyin" : "pao3"}\n', "cow_cc_cedict_pinyin_leak"),
            ('<Lemma writtenForm="跑"><Pronunciation>pao3</Pronunciation></Lemma>\n', "cow_cc_cedict_pinyin_leak"),
        ]
        for payload, expected_rule in cases:
            with self.subTest(expected_rule=expected_rule, payload=payload.strip()[:30]):
                with tempfile.TemporaryDirectory() as td:
                    repo, upstream_dir, gloss_dir = _make_clean_fixture(Path(td))
                    (gloss_dir / "bad.jsonl").write_text(payload, encoding="utf-8")
                    report = audit_workspace(repo, upstream_dir=upstream_dir, gloss_db_dir=gloss_dir, verify_upstream_files=False)
                    self.assertFalse(report["passed"])
                    self.assertTrue(any(f["rule"] == expected_rule for f in report["findings"]), report["findings"])

    def test_rejects_octanove_outside_isolated_directory(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            repo, upstream_dir, gloss_dir = _make_clean_fixture(Path(td))
            leaked = repo / "apps" / "echo_app" / "octanove-vocabulary-profile-c1c2-1.0.csv"
            leaked.write_text("headword,pos,CEFR,notes\n", encoding="utf-8")
            report = audit_workspace(repo, upstream_dir=upstream_dir, gloss_db_dir=gloss_dir, verify_upstream_files=False)
            self.assertFalse(report["passed"])
            self.assertTrue(any(f["rule"] == "octanove_not_isolated" for f in report["findings"]), report["findings"])

    def test_rejects_octanove_in_wrong_upstream_subdir_and_sha256_mismatch(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            repo, upstream_dir, gloss_dir = _make_clean_fixture(Path(td))
            # Put octanove inside permissive dir (wrong isolation zone)
            bad = upstream_dir / "cefrj15" / "octanove-vocabulary-profile-c1c2-1.0.csv"
            bad.parent.mkdir(parents=True, exist_ok=True)
            bad.write_text("headword,pos,CEFR,notes\n", encoding="utf-8")
            # Put tampered file in isolated dir
            iso = upstream_dir / "isolated_cc_by_sa" / "octanove" / "octanove-vocabulary-profile-c1c2-1.0.csv"
            iso.write_text("tampered\n", encoding="utf-8")
            report = audit_workspace(repo, upstream_dir=upstream_dir, gloss_db_dir=gloss_dir, verify_upstream_files=True)
            self.assertFalse(report["passed"])
            rules = {f["rule"] for f in report["findings"]}
            self.assertIn("octanove_not_isolated", rules)
            self.assertIn("upstream_sha256_mismatch", rules)

    def test_rejects_cc_by_sa_license_in_corpus_manifest(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            repo, upstream_dir, gloss_dir = _make_clean_fixture(Path(td))
            cp = repo / "tool" / "f3_eval" / "config" / "corpus_sources.json"
            corpus_cfg = json.loads(cp.read_text(encoding="utf-8"))
            corpus_cfg["sources"][0]["license"] = "CC BY-SA 3.0"
            cp.write_text(json.dumps(corpus_cfg), encoding="utf-8")
            report = audit_workspace(repo, upstream_dir=upstream_dir, gloss_db_dir=gloss_dir, verify_upstream_files=False)
            self.assertFalse(report["passed"])
            self.assertTrue(any(f["rule"] == "disallowed_corpus_license" for f in report["findings"]))

    def test_rejects_f3_asset_bundled_in_app_pubspec(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            repo, upstream_dir, gloss_dir = _make_clean_fixture(Path(td))
            (repo / "apps" / "echo_app" / "pubspec.yaml").write_text(
                "name: echo_app\nflutter:\n  assets:\n    - assets/dict/cow-1.1.sqlite\n",
                encoding="utf-8",
            )
            report = audit_workspace(repo, upstream_dir=upstream_dir, gloss_db_dir=gloss_dir, verify_upstream_files=False)
            self.assertFalse(report["passed"])
            self.assertTrue(any(f["rule"] == "app_base_bundle_contamination" for f in report["findings"]))

    def test_rejects_notice_drift(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            repo, upstream_dir, gloss_dir = _make_clean_fixture(Path(td))
            (repo / "tool" / "f3_eval" / "NOTICE").write_text("stale notice\n", encoding="utf-8")
            report = audit_workspace(repo, upstream_dir=upstream_dir, gloss_db_dir=gloss_dir, verify_upstream_files=False)
            self.assertFalse(report["passed"])
            self.assertTrue(any(f["rule"] == "notice_drift" for f in report["findings"]))

    def test_rejects_renamed_octanove_by_content_hash(self) -> None:
        real_octanove = REPO_ROOT / "build" / "f3_eval" / "upstream" / "isolated_cc_by_sa" / "octanove" / "octanove-vocabulary-profile-c1c2-1.0.csv"
        if not real_octanove.exists():
            self.skipTest("Upstream Octanove file not cached locally")
        with tempfile.TemporaryDirectory() as td:
            repo, upstream_dir, gloss_dir = _make_clean_fixture(Path(td))
            renamed = repo / "packages" / "engine_language" / "c1c2_renamed.txt"
            renamed.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(real_octanove, renamed)
            report = audit_workspace(repo, upstream_dir=upstream_dir, gloss_db_dir=gloss_dir, verify_upstream_files=False)
            self.assertFalse(report["passed"])
            self.assertTrue(any(f["rule"] == "octanove_not_isolated" for f in report["findings"]), report["findings"])

    def test_rejects_sqlite_gloss_db_contamination_and_namespaced_pronunciation(self) -> None:
        import sqlite3

        with tempfile.TemporaryDirectory() as td:
            repo, upstream_dir, gloss_dir = _make_clean_fixture(Path(td))
            db_p = gloss_dir / "candidate.sqlite"
            con = sqlite3.connect(db_p)
            con.execute("CREATE TABLE glosses (lemma TEXT, gloss TEXT, pinyin TEXT)")
            con.execute("INSERT INTO glosses VALUES ('run', '跑', 'pao3')")
            con.commit()
            con.close()
            db_k = gloss_dir / "source_leak.sqlite"
            con2 = sqlite3.connect(db_k)
            con2.execute("CREATE TABLE glosses (lemma TEXT, gloss TEXT, origin TEXT)")
            con2.execute("INSERT INTO glosses VALUES ('run', '跑', 'kaikki')")
            con2.commit()
            con2.close()
            (gloss_dir / "ns.xml").write_text('<wn:Pronunciation>pao3</wn:Pronunciation>\n', encoding="utf-8")
            (gloss_dir / "underscore.jsonl").write_text('{"lemma":"x","source":"cc_cedict","note":"evp_level"}\n', encoding="utf-8")
            report = audit_workspace(repo, upstream_dir=upstream_dir, gloss_db_dir=gloss_dir, verify_upstream_files=False)
            self.assertFalse(report["passed"])
            rules = {f["rule"] for f in report["findings"]}
            self.assertIn("forbidden_term_in_gloss_db", rules)
            self.assertIn("cow_cc_cedict_pinyin_leak", rules)
            details = " ".join(f["detail"] for f in report["findings"])
            self.assertIn("cc_cedict", details)
            self.assertIn("evp", details)
            self.assertIn("pinyin", details)

    def test_rejects_forbidden_file_inside_pubspec_asset_directory(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            repo, upstream_dir, gloss_dir = _make_clean_fixture(Path(td))
            demo_dir = repo / "apps" / "echo_app" / "assets" / "demo"
            demo_dir.mkdir(parents=True)
            (demo_dir / "phase_a_corpus.jsonl").write_text("{}\n", encoding="utf-8")
            (repo / "apps" / "echo_app" / "pubspec.yaml").write_text(
                "name: echo_app\nflutter:\n  assets:\n    - assets/demo/\n",
                encoding="utf-8",
            )
            report = audit_workspace(repo, upstream_dir=upstream_dir, gloss_db_dir=gloss_dir, verify_upstream_files=False)
            self.assertFalse(report["passed"])
            self.assertTrue(any(f["rule"] == "app_base_bundle_contamination" for f in report["findings"]), report["findings"])

    def test_rejects_modified_legacy_app_asset_and_unexpected_upstream_file(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            repo, upstream_dir, gloss_dir = _make_clean_fixture(Path(td))
            legacy = repo / "apps" / "echo_app" / "assets" / "dict" / "en_core_dict.sqlite"
            legacy.parent.mkdir(parents=True, exist_ok=True)
            legacy.write_bytes(b"tampered-legacy-sqlite")
            extra_iso = upstream_dir / "isolated_cc_by_sa" / "octanove" / "mixed.csv"
            extra_iso.write_text("bad\n", encoding="utf-8")
            extra_up = upstream_dir / "stray.csv"
            extra_up.write_text("bad\n", encoding="utf-8")
            report = audit_workspace(repo, upstream_dir=upstream_dir, gloss_db_dir=gloss_dir, verify_upstream_files=False)
            self.assertFalse(report["passed"])
            rules = {f["rule"] for f in report["findings"]}
            self.assertIn("legacy_asset_modified", rules)
            self.assertIn("unexpected_file_in_isolated_zone", rules)
            self.assertIn("unexpected_upstream_file", rules)

    def test_rejects_corpus_notice_drift(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            repo, upstream_dir, gloss_dir = _make_clean_fixture(Path(td))
            (repo / "tool" / "f3_eval" / "corpus" / "CORPUS_NOTICE.md").write_text("# incomplete\n", encoding="utf-8")
            report = audit_workspace(repo, upstream_dir=upstream_dir, gloss_db_dir=gloss_dir, verify_upstream_files=False)
            self.assertFalse(report["passed"])
            self.assertTrue(any(f["rule"] == "corpus_notice_incomplete" for f in report["findings"]))


if __name__ == "__main__":
    unittest.main()
