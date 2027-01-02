#!/usr/bin/env python3
"""Unit tests for tool/ci/release_notes.py (Ref #333, #310)."""

from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

CI_DIR = Path(__file__).resolve().parent.parent
if str(CI_DIR) not in sys.path:
    sys.path.insert(0, str(CI_DIR))

import release_notes as rn  # noqa: E402


def _make_summary(
    *,
    status: str = "PASS",
    sha: str = "9cdbdfd79ac7e85f4e24720193909aa34cdb77cf",
    tree: str = "3cda316179e3a756b1b980fc8be71ce4a10be244",
    run_id: str = "52850837380",
    clip_env_blocked: bool = True,
) -> dict:
    clip_gate: dict
    if clip_env_blocked:
        clip_gate = {
            "job": "ios-e2e-group-b",
            "suite": "clip_save",
            "evidence_status": "ENV_BLOCKED",
            "verified": True,
            "sim_steps_1_to_6": "PASS",
            "real_audio_gate_ios_sim": "ENV_BLOCKED",
            "physical_device_audio_acceptance_required": True,
            "env_blocked_reason": (
                "upstream media_kit_libs_ios_video 1.1.4 disables ao on iossimulator "
                "(enabled on ios-arm64; real device audio acceptance required)"
            ),
        }
    else:
        clip_gate = {
            "job": "ios-e2e-group-b",
            "suite": "clip_save",
            "evidence_status": "PASS",
            "verified": True,
        }
    return {
        "schema_version": 1,
        "job": "build-ios",
        "sha": sha,
        "short_sha": sha[:7],
        "tree_sha": tree,
        "run_id": run_id,
        "status": status,
        "required_gates": [
            "package-ios",
            "smb_align",
            "smb_modal_keyboard",
            "subtitle_layout",
            "playback_progress",
            "clip_save",
        ],
        "gates": {
            "package-ios": {"evidence_status": "PASS", "verified": True},
            "smb_align": {"evidence_status": "PASS", "verified": True},
            "smb_modal_keyboard": {"evidence_status": "PASS", "verified": True},
            "subtitle_layout": {"evidence_status": "PASS", "verified": True},
            "playback_progress": {"evidence_status": "PASS", "verified": True},
            "clip_save": clip_gate,
        },
        "failures": [],
    }


class TestReleaseNotesGenerator(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="fresa_rel_notes_")
        self.tmp = Path(self._tmp.name)
        self.win_zip = self.tmp / "EchoSpeak-v0.2.8-windows-x64.zip"
        self.ios_ipa = self.tmp / "EchoSpeak-v0.2.8-ios-unsigned.ipa"
        self.win_zip.write_bytes(b"PK\x03\x04dummy-win-zip")
        self.ios_ipa.write_bytes(b"PK\x03\x04dummy-ios-ipa")
        self.summary_path = self.tmp / "ios_gate_summary.json"

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_env_blocked_sim_audio_is_honestly_surfaced_and_install_tutorial_is_not_duplicated(self) -> None:
        self.summary_path.write_text(json.dumps(_make_summary(clip_env_blocked=True)), encoding="utf-8")
        manifest, notes = rn.build_manifest_and_notes(
            tag="v0.2.8",
            expected_sha="9cdbdfd79ac7e85f4e24720193909aa34cdb77cf",
            expected_tree="3cda316179e3a756b1b980fc8be71ce4a10be244",
            run_id="52850837380",
            run_url="https://github.com/blackSnack/Fresa/actions/runs/52850837380",
            win_zip=self.win_zip,
            ios_ipa=self.ios_ipa,
            ios_summary_path=self.summary_path,
        )

        self.assertEqual(manifest["schema_version"], 2)
        self.assertEqual(manifest["ios_e2e_status"], "PASS")
        self.assertEqual(manifest["ios_gate_verdicts"]["clip_save"], "ENV_BLOCKED")
        audio = manifest["real_device_audio_acceptance"]
        self.assertEqual(audio["status"], "ENV_BLOCKED")
        self.assertTrue(audio["needs_physical_device"])
        self.assertEqual(audio["ios_simulator_audio_gate"], "ENV_BLOCKED")
        self.assertEqual(audio["windows_real_libmpv_audio_test"], "PASS")

        # Concise README link replaces duplicated install tutorial (#333)
        self.assertIn("https://github.com/blackSnack/Fresa#安装与下载--download--install", notes)
        self.assertNotIn("## 安装说明", notes)
        self.assertNotIn("Sideloadly", notes)
        # Honest 4-value real-device audio notice (#310)
        self.assertIn("ENV_BLOCKED", notes)
        self.assertIn("needs-physical-device", notes)
        self.assertIn("9cdbdfd79ac7e85f4e24720193909aa34cdb77cf", notes)

    def test_simulator_pass_audio_gate_never_infers_physical_device_pass(self) -> None:
        self.summary_path.write_text(json.dumps(_make_summary(clip_env_blocked=False)), encoding="utf-8")
        manifest, notes = rn.build_manifest_and_notes(
            tag="v0.2.9",
            expected_sha="9cdbdfd79ac7e85f4e24720193909aa34cdb77cf",
            expected_tree="3cda316179e3a756b1b980fc8be71ce4a10be244",
            run_id="52850837380",
            run_url="https://github.com/blackSnack/Fresa/actions/runs/52850837380",
            win_zip=self.win_zip,
            ios_ipa=self.ios_ipa,
            ios_summary_path=self.summary_path,
        )
        audio = manifest["real_device_audio_acceptance"]
        self.assertEqual(manifest["ios_gate_verdicts"]["clip_save"], "PASS")
        self.assertEqual(audio["ios_simulator_audio_gate"], "PASS")
        self.assertEqual(audio["status"], "NOT_RUN")
        self.assertTrue(audio["needs_physical_device"])
        self.assertIn("NOT_RUN", notes)
        self.assertIn("needs-physical-device", notes)
        self.assertNotIn("ENV_BLOCKED", notes)

    def test_alex_review_negative_regressions_all_fail_closed(self) -> None:
        base_kwargs = dict(
            tag="v0.2.8",
            expected_sha="9cdbdfd79ac7e85f4e24720193909aa34cdb77cf",
            expected_tree="3cda316179e3a756b1b980fc8be71ce4a10be244",
            run_id="52850837380",
            run_url="https://github.com/blackSnack/Fresa/actions/runs/52850837380",
            win_zip=self.win_zip,
            ios_ipa=self.ios_ipa,
            ios_summary_path=self.summary_path,
        )

        # Case 1: gates={} while top-level status=PASS -> must fail-closed
        s1 = _make_summary()
        s1["gates"] = {}
        self.summary_path.write_text(json.dumps(s1), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "missing non-empty gates mapping"):
            rn.build_manifest_and_notes(**base_kwargs)

        # Case 1b: missing a single required gate from gates -> must fail-closed
        s1b = _make_summary()
        del s1b["gates"]["smb_align"]
        self.summary_path.write_text(json.dumps(s1b), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "required gate 'smb_align' missing"):
            rn.build_manifest_and_notes(**base_kwargs)

        # Case 1c: required_gates missing canonical release gate -> must fail-closed
        s1c = _make_summary()
        s1c["required_gates"] = ["package-ios"]
        self.summary_path.write_text(json.dumps(s1c), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "required_gates missing canonical release gates"):
            rn.build_manifest_and_notes(**base_kwargs)

        # Case 2: top-level PASS but single gate smb_align evidence_status=FAIL -> must fail-closed
        s2 = _make_summary()
        s2["gates"]["smb_align"]["evidence_status"] = "FAIL"
        self.summary_path.write_text(json.dumps(s2), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "gate 'smb_align' evidence_status='FAIL'"):
            rn.build_manifest_and_notes(**base_kwargs)

        # Case 2b: single gate verified=False or missing evidence_status -> never default PASS
        s2b = _make_summary()
        s2b["gates"]["smb_modal_keyboard"]["verified"] = False
        self.summary_path.write_text(json.dumps(s2b), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "gate 'smb_modal_keyboard' verified=False"):
            rn.build_manifest_and_notes(**base_kwargs)

        s2c = _make_summary()
        del s2c["gates"]["smb_modal_keyboard"]["evidence_status"]
        self.summary_path.write_text(json.dumps(s2c), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "missing or invalid evidence_status"):
            rn.build_manifest_and_notes(**base_kwargs)

        # Case 2d: non-clip_save ENV_BLOCKED rejected; malformed clip_save ENV_BLOCKED rejected
        s2d = _make_summary()
        s2d["gates"]["playback_progress"]["evidence_status"] = "ENV_BLOCKED"
        self.summary_path.write_text(json.dumps(s2d), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "only 'PASS' allowed"):
            rn.build_manifest_and_notes(**base_kwargs)

        s2e = _make_summary(clip_env_blocked=True)
        s2e["gates"]["clip_save"]["sim_steps_1_to_6"] = "FAIL"
        self.summary_path.write_text(json.dumps(s2e), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "neither PASS nor legal simulator ENV_BLOCKED"):
            rn.build_manifest_and_notes(**base_kwargs)

        # Case 3: empty run_id in summary or argument, or run_id mismatch -> must fail-closed
        s3 = _make_summary(run_id="")
        self.summary_path.write_text(json.dumps(s3), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "missing non-empty run_id"):
            rn.build_manifest_and_notes(**base_kwargs)

        s3b = _make_summary()
        self.summary_path.write_text(json.dumps(s3b), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "run_id is empty"):
            rn.build_manifest_and_notes(**{**base_kwargs, "run_id": ""})

        with self.assertRaisesRegex(ValueError, "run_id mismatch"):
            rn.build_manifest_and_notes(**{**base_kwargs, "run_id": "99999999999"})

        # Case 3b: per-gate sha/tree/run_id mismatch or non-empty top-level failures -> fail-closed
        s3c = _make_summary()
        s3c["gates"]["smb_align"]["sha"] = "0" * 40
        self.summary_path.write_text(json.dumps(s3c), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "gate 'smb_align' sha mismatch"):
            rn.build_manifest_and_notes(**base_kwargs)

        s3d = _make_summary()
        s3d["failures"] = ["unexpected error"]
        self.summary_path.write_text(json.dumps(s3d), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "contains failures"):
            rn.build_manifest_and_notes(**base_kwargs)

    def test_fail_closed_on_sha_mismatch_or_non_pass_summary_or_missing_asset(self) -> None:
        # Non-PASS summary
        self.summary_path.write_text(json.dumps(_make_summary(status="FAIL")), encoding="utf-8")
        with self.assertRaises(ValueError):
            rn.build_manifest_and_notes(
                tag="v0.2.8",
                expected_sha="9cdbdfd79ac7e85f4e24720193909aa34cdb77cf",
                expected_tree="3cda316179e3a756b1b980fc8be71ce4a10be244",
                run_id="52850837380",
                run_url="https://example.invalid/run/1",
                win_zip=self.win_zip,
                ios_ipa=self.ios_ipa,
                ios_summary_path=self.summary_path,
            )

        # SHA mismatch
        self.summary_path.write_text(json.dumps(_make_summary(sha="deadbeef" * 5)), encoding="utf-8")
        with self.assertRaises(ValueError):
            rn.build_manifest_and_notes(
                tag="v0.2.8",
                expected_sha="9cdbdfd79ac7e85f4e24720193909aa34cdb77cf",
                expected_tree="3cda316179e3a756b1b980fc8be71ce4a10be244",
                run_id="52850837380",
                run_url="https://example.invalid/run/1",
                win_zip=self.win_zip,
                ios_ipa=self.ios_ipa,
                ios_summary_path=self.summary_path,
            )

        # Missing asset
        self.summary_path.write_text(json.dumps(_make_summary()), encoding="utf-8")
        with self.assertRaises(ValueError):
            rn.build_manifest_and_notes(
                tag="v0.2.8",
                expected_sha="9cdbdfd79ac7e85f4e24720193909aa34cdb77cf",
                expected_tree="3cda316179e3a756b1b980fc8be71ce4a10be244",
                run_id="52850837380",
                run_url="https://example.invalid/run/1",
                win_zip=self.tmp / "nonexistent.zip",
                ios_ipa=self.ios_ipa,
                ios_summary_path=self.summary_path,
            )

    def test_cli_generate_and_preview_diff_categorize_changes(self) -> None:
        self.summary_path.write_text(json.dumps(_make_summary(clip_env_blocked=True)), encoding="utf-8")
        manifest_out = self.tmp / "RELEASE_VERIFICATION_MANIFEST.json"
        notes_out = self.tmp / "release_notes.md"
        rc = rn.main(
            [
                "generate",
                "--tag",
                "v0.2.8",
                "--expected-sha",
                "9cdbdfd79ac7e85f4e24720193909aa34cdb77cf",
                "--expected-tree",
                "3cda316179e3a756b1b980fc8be71ce4a10be244",
                "--run-id",
                "52850837380",
                "--run-url",
                "https://github.com/blackSnack/Fresa/actions/runs/52850837380",
                "--win-zip",
                str(self.win_zip),
                "--ios-ipa",
                str(self.ios_ipa),
                "--ios-summary",
                str(self.summary_path),
                "--manifest-out",
                str(manifest_out),
                "--notes-out",
                str(notes_out),
            ]
        )
        self.assertEqual(rc, 0)
        self.assertTrue(manifest_out.is_file())
        self.assertTrue(notes_out.is_file())

        changes_json = self.tmp / "changes.json"
        changes_json.write_text(
            json.dumps(
                [
                    {"title": "feat(player): top-align phone portrait subtitles", "labels": ["enhancement"], "ref": "#338"},
                    {"title": "fix(import): skip blocking libmpv metadata probe on raw phasset://", "labels": ["bug"], "ref": "#337"},
                    {"title": "ci: modular selective testing", "labels": ["ci"], "ref": "#336"},
                    {"title": "ignored internal bump", "labels": ["ignore-for-release"], "ref": "#999"},
                ]
            ),
            encoding="utf-8",
        )
        preview_out = self.tmp / "preview.md"
        rc2 = rn.main(
            [
                "preview-diff",
                "--tag",
                "v0.2.8",
                "--prev-tag",
                "v0.2.7",
                "--changes-json",
                str(changes_json),
                "--header-file",
                str(notes_out),
                "--out",
                str(preview_out),
            ]
        )
        self.assertEqual(rc2, 0)
        text = preview_out.read_text(encoding="utf-8")
        self.assertIn("✨ 新功能 / New Features", text)
        self.assertIn("🐛 问题修复 / Bug Fixes", text)
        self.assertIn("🛠️ 工程与 CI / Engineering & CI", text)
        self.assertNotIn("ignored internal bump", text)
        self.assertIn("compare/v0.2.7...v0.2.8", text)

    def test_renderer_never_drops_unproven_wrappers_and_classifies_by_prefix(self) -> None:
        # Case 1: collector already expanded #345 -> only verified children + #340 reach renderer.
        expanded_only = [
            {"title": "fix(library,ios): persist backfill quarantine to break startup crash loop", "labels": [], "ref": "#342"},
            {"title": "fix(subtitle,media): harden sparse auto-align reliability & cross-platform diagnostics", "labels": [], "ref": "#343"},
            {"title": "feat(player): durable non-blocking clip save <=3s (#131) & clipper playhead sync (#341)", "labels": [], "ref": "#344"},
            {"title": "ci(release,docs): separate install guide, surface 4-value audio status", "labels": [], "ref": "#340"},
        ]
        rendered = rn.render_preview_notes(
            tag="v0.2.9",
            prev_tag="v0.2.8",
            changes=expanded_only,
            header_md="> 安装步骤与侧载前提请见 [README](https://github.com/blackSnack/Fresa#安装与下载--download--install)。",
        )
        self.assertNotIn("F2 batch combining", rendered)
        self.assertNotIn("Other Changes", rendered)
        self.assertIn("✨ 新功能 / New Features", rendered)
        self.assertIn("🐛 问题修复 / Bug Fixes", rendered)
        self.assertIn("🛠️ 工程与 CI / Engineering & CI", rendered)
        self.assertIn("compare/v0.2.8...v0.2.9", rendered)

        # Case 2: unproven pure-title wrapper passed WITH all 3 children MUST be preserved by renderer.
        unproven_pure = [
            {"title": "feat(integration): F2 batch combining #342 (#334), #343 (#263), and #344 (#131)", "labels": ["integration-pr"], "ref": "#345"},
            {"title": "fix(library,ios): quarantine", "labels": [], "ref": "#342"},
            {"title": "fix(subtitle,media): align", "labels": [], "ref": "#343"},
            {"title": "feat(player): clip save", "labels": [], "ref": "#344"},
        ]
        r_unproven = rn.render_preview_notes(
            tag="v0.2.9", prev_tag="v0.2.8", changes=unproven_pure, header_md="hdr"
        )
        self.assertIn("F2 batch combining #342 (#334), #343 (#263), and #344 (#131)", r_unproven)

        # Case 3: prose-prefix title MUST survive renderer even when all child refs are present.
        prose_prefix = [
            {"title": "Fix independent data loss while integrating #342, #343, and #344", "labels": ["integration-pr"], "ref": "#345"},
            {"title": "fix(library,ios): quarantine", "labels": [], "ref": "#342"},
            {"title": "fix(subtitle,media): align", "labels": [], "ref": "#343"},
            {"title": "feat(player): clip save", "labels": [], "ref": "#344"},
        ]
        r_prose = rn.render_preview_notes(
            tag="v0.2.9", prev_tag="v0.2.8", changes=prose_prefix, header_md="hdr"
        )
        self.assertIn("Fix independent data loss while integrating #342, #343, and #344", r_prose)

        # Case 4: unrelated ignore-for-release item is excluded without dropping wrapper.
        with_excluded = [
            {"title": "feat(integration): batch combining #342 and #343", "labels": [], "ref": "#345"},
            {"title": "internal bump", "labels": ["ignore-for-release"], "ref": "#999"},
        ]
        r_excl = rn.render_preview_notes(
            tag="v0.2.9", prev_tag="v0.2.8", changes=with_excluded, header_md="hdr"
        )
        self.assertIn("batch combining #342 and #343", r_excl)
        self.assertNotIn("internal bump", r_excl)

        # Case 5: wrapper with extra integration-only prose MUST survive render_preview_notes.
        extra_prose = [
            {
                "title": "F2 integration combining #342, #343, and #344 plus a new integration-only fix",
                "labels": ["integration-pr"],
                "ref": "#345",
            },
            {"title": "fix(library,ios): quarantine", "labels": [], "ref": "#342"},
            {"title": "fix(subtitle,media): align", "labels": [], "ref": "#343"},
            {"title": "feat(player): clip save", "labels": [], "ref": "#344"},
        ]
        r_extra = rn.render_preview_notes(
            tag="v0.2.9", prev_tag="v0.2.8", changes=extra_prose, header_md="hdr"
        )
        self.assertIn("plus a new integration-only fix", r_extra)

    def test_generate_with_changes_json_and_invalid_json_fails_closed(self) -> None:
        self.summary_path.write_text(json.dumps(_make_summary()), encoding="utf-8")
        changes_json = self.tmp / "changes.json"
        changes_json.write_text(
            json.dumps(
                [
                    {"title": "fix(library): quarantine crash loop", "labels": [], "ref": "#342"},
                    {"title": "ci(release): harden notes", "labels": [], "ref": "#340"},
                ]
            ),
            encoding="utf-8",
        )
        manifest_out = self.tmp / "manifest.json"
        notes_out = self.tmp / "notes.md"
        rc = rn.main(
            [
                "generate",
                "--tag",
                "v0.2.9",
                "--prev-tag",
                "v0.2.8",
                "--changes-json",
                str(changes_json),
                "--expected-sha",
                "9cdbdfd79ac7e85f4e24720193909aa34cdb77cf",
                "--expected-tree",
                "3cda316179e3a756b1b980fc8be71ce4a10be244",
                "--run-id",
                "52850837380",
                "--run-url",
                "https://example.invalid/run/1",
                "--win-zip",
                str(self.win_zip),
                "--ios-ipa",
                str(self.ios_ipa),
                "--ios-summary",
                str(self.summary_path),
                "--manifest-out",
                str(manifest_out),
                "--notes-out",
                str(notes_out),
            ]
        )
        self.assertEqual(rc, 0)
        notes = notes_out.read_text(encoding="utf-8")
        self.assertIn("quarantine crash loop", notes)
        self.assertIn("compare/v0.2.8...v0.2.9", notes)
        self.assertNotIn("Other Changes", notes)

        # Fail-closed on corrupt changes-json
        changes_json.write_text("{bad", encoding="utf-8")
        rc_bad = rn.main(
            [
                "generate",
                "--tag",
                "v0.2.9",
                "--prev-tag",
                "v0.2.8",
                "--changes-json",
                str(changes_json),
                "--expected-sha",
                "9cdbdfd79ac7e85f4e24720193909aa34cdb77cf",
                "--expected-tree",
                "3cda316179e3a756b1b980fc8be71ce4a10be244",
                "--run-id",
                "52850837380",
                "--run-url",
                "https://example.invalid/run/1",
                "--win-zip",
                str(self.win_zip),
                "--ios-ipa",
                str(self.ios_ipa),
                "--ios-summary",
                str(self.summary_path),
                "--manifest-out",
                str(manifest_out),
                "--notes-out",
                str(notes_out),
            ]
        )
        self.assertEqual(rc_bad, 1)


        self.assertEqual(rc_bad, 1)

    def test_select_previous_release_tag_skips_future_prerelease_and_non_ancestor(self) -> None:
        tags = ["v0.2.0-alpha.1", "v0.2.7", "v0.2.8", "v0.2.9-rc.1", "v0.2.9", "v0.2.10", "v0.3.0"]
        ancestors = {"v0.2.7", "v0.2.8"}
        # Re-releasing v0.2.9 when v0.2.10/v0.3.0 exist MUST select v0.2.8.
        self.assertEqual(
            rn.select_previous_release_tag(
                tags, current_tag="v0.2.9", is_ancestor_fn=lambda t: t in ancestors
            ),
            "v0.2.8",
        )
        # If v0.2.8 is not an ancestor, falls back to reachable v0.2.7.
        self.assertEqual(
            rn.select_previous_release_tag(
                tags, current_tag="v0.2.9", is_ancestor_fn=lambda t: t == "v0.2.7"
            ),
            "v0.2.7",
        )
        # Genuine first release returns empty string.
        self.assertEqual(
            rn.select_previous_release_tag(
                ["v0.1.0"], current_tag="v0.1.0", is_ancestor_fn=lambda _: True
            ),
            "",
        )

    def test_parse_commit_entry_handles_merge_pr_header_and_internal_merges(self) -> None:
        merge_pr = rn.parse_commit_entry(
            "Merge PR #345: F2 integration combining #342 (#334), #343 (#263), and #344 (#131)"
        )
        self.assertIsNotNone(merge_pr)
        assert merge_pr is not None
        self.assertEqual(merge_pr["ref"], "#345")
        self.assertIn("integration-pr", merge_pr["labels"])
        self.assertIsNone(rn.parse_commit_entry("Merge branch 'pr-344' into feat/f2-integration"))
        self.assertIsNone(rn.parse_commit_entry("Merge remote-tracking branch 'origin/master' into foo"))

        normal = rn.parse_commit_entry("fix(player): sync clipper playhead (#341)")
        self.assertEqual(normal, {"title": "fix(player): sync clipper playhead", "labels": [], "ref": "#341"})

    def test_resolve_git_changes_fails_closed_on_shallow_and_reads_real_v028_v029_range(self) -> None:
        import subprocess
        from unittest.mock import patch

        with patch.object(subprocess, "check_output", return_value="true\n"):
            with self.assertRaisesRegex(ValueError, "Shallow checkout"):
                rn.resolve_git_changes(
                    repo_root=Path("."),
                    current_tag="v0.2.9",
                    target_sha="HEAD",
                )

        # Real repo dry-run on v0.2.8..v0.2.9 when full history & tags are available.
        repo_root = Path(__file__).resolve().parents[3]
        shallow = subprocess.check_output(
            ["git", "-C", str(repo_root), "rev-parse", "--is-shallow-repository"],
            text=True,
        ).strip()
        if shallow == "false":
            # Case A: fake verified PR metadata expands #345 -> 3 children + #340 = 4 unique entries.
            fake_prs = {
                342: {
                    "number": 342,
                    "merged": True,
                    "base": {"ref": "master"},
                    "title": "fix(library,ios): persist backfill quarantine to break startup crash loop (Ref #334)",
                    "merge_commit_sha": "7faff2d0143906410b3fb02691751bb9ca34ce0e",
                    "head": {"sha": "0c4b545ef5553467fb4b1060669fd847864462d4"},
                    "labels": [],
                },
                343: {
                    "number": 343,
                    "merged": True,
                    "base": {"ref": "master"},
                    "title": "fix(subtitle,media): harden sparse auto-align reliability & cross-platform diagnostics (Ref #263)",
                    "merge_commit_sha": "7faff2d0143906410b3fb02691751bb9ca34ce0e",
                    "head": {"sha": "ce19ea26b4fe520b6ae38543b5d02536cda60d68"},
                    "labels": [],
                },
                344: {
                    "number": 344,
                    "merged": True,
                    "base": {"ref": "master"},
                    "title": "feat(player): durable non-blocking clip save <=3s (#131) & clipper playhead sync (#341)",
                    "merge_commit_sha": "7faff2d0143906410b3fb02691751bb9ca34ce0e",
                    "head": {"sha": "189551a7f922311c840719eee254b766fbef5e15"},
                    "labels": [],
                },
            }
            # Case A: with remerge-diff verified clean, #345 expands -> 3 children + #340 = 4 unique entries.
            with patch.object(rn, "_is_clean_merge_remerge_diff", return_value=True):
                prev_tag, items = rn.resolve_git_changes(
                    repo_root=repo_root,
                    current_tag="v0.2.9",
                    target_sha="v0.2.9",
                    pr_fetcher=lambda _repo, num: fake_prs.get(num),
                )
            self.assertEqual(prev_tag, "v0.2.8")
            self.assertEqual([it["ref"] for it in items], ["#342", "#343", "#344", "#340"])

            # Case A2: unmocked live git behavior on real v0.2.8..v0.2.9.
            # On Git >= 2.36 (--remerge-diff supported), expands to 4 unique entries;
            # on older Git (< 2.36), fails closed and keeps ['#345', '#340'].
            remerge_probe = subprocess.run(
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
                    "7faff2d0143906410b3fb02691751bb9ca34ce0e",
                    "--",
                ],
                capture_output=True,
                text=True,
            )
            _, live_items = rn.resolve_git_changes(
                repo_root=repo_root,
                current_tag="v0.2.9",
                target_sha="v0.2.9",
                pr_fetcher=lambda _repo, num: fake_prs.get(num),
            )
            if remerge_probe.returncode == 0 and remerge_probe.stdout.strip() == "":
                self.assertEqual([it["ref"] for it in live_items], ["#342", "#343", "#344", "#340"])
            else:
                self.assertEqual([it["ref"] for it in live_items], ["#345", "#340"])

            # Case B: one child GET fails -> MUST keep wrapper #345 and #340 (never drop unique info).
            _, fallback_items = rn.resolve_git_changes(
                repo_root=repo_root,
                current_tag="v0.2.9",
                target_sha="v0.2.9",
                pr_fetcher=lambda _repo, num: None if num == 343 else fake_prs.get(num),
            )
            self.assertEqual([it["ref"] for it in fallback_items], ["#345", "#340"])

            # Case C: one child unmerged -> MUST keep wrapper #345.
            unmerged = dict(fake_prs)
            unmerged[344] = {**fake_prs[344], "merged": False}
            _, unmerged_items = rn.resolve_git_changes(
                repo_root=repo_root,
                current_tag="v0.2.9",
                target_sha="v0.2.9",
                pr_fetcher=lambda _repo, num: unmerged.get(num),
            )
            self.assertEqual([it["ref"] for it in unmerged_items], ["#345", "#340"])

            # Case D: extra integration-only fix prose in wrapper title -> MUST keep wrapper.
            self.assertIsNone(
                rn._try_expand_wrapper_children(
                    wrapper_item={
                        "title": "F2 integration combining #342, #343, and #344 plus a new integration-only fix",
                        "labels": ["integration-pr"],
                        "ref": "#345",
                    },
                    merge_sha="7faff2d0143906410b3fb02691751bb9ca34ce0e",
                    repo_root=repo_root,
                    repo="blackSnack/Fresa",
                    pr_fetcher=lambda _repo, num: fake_prs.get(num),
                )
            )

            # Case D2: arbitrary prose prefix before integrating/combining -> MUST keep wrapper.
            self.assertIsNone(
                rn._try_expand_wrapper_children(
                    wrapper_item={
                        "title": "Fix independent data loss while integrating #342, #343, and #344",
                        "labels": ["integration-pr"],
                        "ref": "#345",
                    },
                    merge_sha="7faff2d0143906410b3fb02691751bb9ca34ce0e",
                    repo_root=repo_root,
                    repo="blackSnack/Fresa",
                    pr_fetcher=lambda _repo, num: fake_prs.get(num),
                )
            )
            self.assertFalse(
                rn._is_pure_combination_title(
                    "Fix independent data loss while integrating #342, #343, and #344"
                )
            )
            self.assertTrue(
                rn._is_pure_combination_title(
                    "F2 integration combining #342 (#334), #343 (#263), and #344 (#131)"
                )
            )

            # Case E: mismatched merge_commit_sha (old ancestor PR) -> MUST keep wrapper.
            old_ancestor = dict(fake_prs)
            old_ancestor[342] = {**fake_prs[342], "merge_commit_sha": "0" * 40}
            self.assertIsNone(
                rn._try_expand_wrapper_children(
                    wrapper_item={
                        "title": "F2 integration combining #342 (#334), #343 (#263), and #344 (#131)",
                        "labels": ["integration-pr"],
                        "ref": "#345",
                    },
                    merge_sha="7faff2d0143906410b3fb02691751bb9ca34ce0e",
                    repo_root=repo_root,
                    repo="blackSnack/Fresa",
                    pr_fetcher=lambda _repo, num: old_ancestor.get(num),
                )
            )

            # Case F: incomplete metadata (missing number / wrong base.ref) -> MUST keep wrapper.
            bad_num = dict(fake_prs)
            bad_num[343] = {**fake_prs[343], "number": 999}
            self.assertIsNone(
                rn._try_expand_wrapper_children(
                    wrapper_item={
                        "title": "F2 integration combining #342 (#334), #343 (#263), and #344 (#131)",
                        "labels": ["integration-pr"],
                        "ref": "#345",
                    },
                    merge_sha="7faff2d0143906410b3fb02691751bb9ca34ce0e",
                    repo_root=repo_root,
                    repo="blackSnack/Fresa",
                    pr_fetcher=lambda _repo, num: bad_num.get(num),
                )
            )
            bad_base = dict(fake_prs)
            bad_base[344] = {**fake_prs[344], "base": {"ref": "dev"}}
            self.assertIsNone(
                rn._try_expand_wrapper_children(
                    wrapper_item={
                        "title": "F2 integration combining #342 (#334), #343 (#263), and #344 (#131)",
                        "labels": ["integration-pr"],
                        "ref": "#345",
                    },
                    merge_sha="7faff2d0143906410b3fb02691751bb9ca34ce0e",
                    repo_root=repo_root,
                    repo="blackSnack/Fresa",
                    pr_fetcher=lambda _repo, num: bad_base.get(num),
                )
            )

            # Case G: missing a child head SHA leaves extra non-child commits -> MUST keep wrapper.
            self.assertFalse(
                rn._has_only_child_commits_in_merge(
                    repo_root=repo_root,
                    merge_sha="7faff2d0143906410b3fb02691751bb9ca34ce0e",
                    child_head_shas=[
                        "0c4b545ef5553467fb4b1060669fd847864462d4",
                        "ce19ea26b4fe520b6ae38543b5d02536cda60d68",
                    ],
                )
            )

            # Case H (repro ef6a4f1): synthetic merge-only file edit MUST be rejected.
            synth = self.tmp / "merge_only_tree_repo"
            synth.mkdir(parents=True, exist_ok=True)

            def _sgit(*args: str) -> str:
                return subprocess.check_output(
                    ["git", "-C", str(synth), *args],
                    stderr=subprocess.STDOUT,
                    text=True,
                ).strip()

            _sgit("init", "-b", "master")
            _sgit("config", "user.name", "synthetic")
            _sgit("config", "user.email", "synthetic@example.invalid")
            (synth / "base.txt").write_text("base\n", encoding="utf-8")
            _sgit("add", ".")
            _sgit("commit", "-m", "base")
            _sgit("checkout", "-b", "child")
            (synth / "child.txt").write_text("child\n", encoding="utf-8")
            _sgit("add", ".")
            _sgit("commit", "-m", "child")
            child_sha = _sgit("rev-parse", "HEAD")
            _sgit("checkout", "master")
            _sgit("merge", "--no-ff", "--no-commit", "child")
            (synth / "integration-only.txt").write_text("fix\n", encoding="utf-8")
            _sgit("add", ".")
            _sgit("commit", "-m", "Merge PR #2: integration combining #1")
            merge_sha = _sgit("rev-parse", "HEAD")
            self.assertFalse(
                rn._has_only_child_commits_in_merge(
                    repo_root=synth,
                    merge_sha=merge_sha,
                    child_head_shas=[child_sha],
                )
            )

            # Case I: _is_clean_merge_remerge_diff contract (empty+rc0 -> True; non-empty or rc!=0 -> False).
            with patch.object(
                subprocess,
                "run",
                return_value=subprocess.CompletedProcess([], 0, stdout="", stderr=""),
            ):
                self.assertTrue(rn._is_clean_merge_remerge_diff(repo_root, "abc"))
            with patch.object(
                subprocess,
                "run",
                return_value=subprocess.CompletedProcess([], 0, stdout="diff --git a/x b/x\n", stderr=""),
            ):
                self.assertFalse(rn._is_clean_merge_remerge_diff(repo_root, "abc"))
            with patch.object(
                subprocess,
                "run",
                return_value=subprocess.CompletedProcess([], 129, stdout="", stderr="unknown option"),
            ):
                self.assertFalse(rn._is_clean_merge_remerge_diff(repo_root, "abc"))


if __name__ == "__main__":
    unittest.main()
