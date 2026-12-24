# F3 Phase A-1 Offline Evaluation & Compliance Harness (`tool/f3_eval`)

Reproducible, stdlib-only Python tooling for Echo Speak Stage 2.95 **F3-01 (#160)** under parent Spec **#140** and decision **#136 §2–§3**.

- **Zero impact on F1/F2**: Does not touch `apps/` or `packages/`.
- **Zero app bundle delta**: All corpora and fetched upstream archives live strictly outside `apps/echo_app/` (fetched archives stay gitignored under `build/f3_eval/upstream/`).
- **Zero third-party dependencies**: Uses Python stdlib only (`>=3.11,<3.14`, verified on Python `3.12.10`). See `pyproject.toml` and `requirements.lock`.

## Quick Start (PowerShell)

```powershell
$env:PYTHONPATH = "tool/f3_eval"

# 1. Run full unit & compliance tests
py -3.12 -m unittest discover -s tool/f3_eval/tests -v

# 2. One-command offline clean-checkout audit & structured JSON report
py -3.12 -m f3_eval.harness run --output build/f3_eval/phase_a1_report.json

# 3. Full upstream fetch + byte-exact SHA-256 verification (requires network)
py -3.12 -m f3_eval.harness run --fetch-upstream --require-upstream-files --output build/f3_eval/phase_a1_full_report.json

# 4. Regenerate or verify NOTICE drift
py -3.12 -m f3_eval.notice_gen --check

# 5. Refetch & rebuild Phase A real English corpus from pinned URLs/revids
py -3.12 -m f3_eval.corpus_builder build --refetch

# 6. Cross-check zero-overlap exclusions against a local read-only blind_gold git ref
py -3.12 -m f3_eval.disjointness --blind-gold-git-ref 69582ea

# 7. Run F3-02 (Phase A-2) A2-C1 Tier-1 coverage & deterministic 50-word B1/B2 sampler
py -3.12 -m f3_eval.phase_a2 run --output build/f3_eval/phase_a2_report.json

# 8. Reproduce committed Phase A-2 metrics JSON (unweighted + token-weighted rates; zero CC BY-SA gloss text)
py -3.12 -m f3_eval.phase_a2 report --output docs/qa/f3-phase-a2-metrics.json

# 9. Verify Phase B-1 (#162) sealed >=300-occurrence golden set & 3-way zero overlap
py -3.12 -m f3_eval.golden_isolation verify --blind-gold-git-ref 69582ea

# 10. Rebuild Pareto 3k-5k unreviewed prescreen pack & 200-item random blind audit sampler
py -3.12 -m f3_eval.pareto_prescreen --target-count 4600
py -3.12 -m f3_eval.blind_audit_200 sample
py -3.12 -m f3_eval.license_audit --require-upstream-files --gloss-db-dir tool/f3_eval/artifacts
```

## Key Compliance Isolation Guarantees

1. **Octanove CC BY-SA 4.0** (`octanove-vocabulary-profile-c1c2-1.0.csv`) is stored exclusively inside `isolated_cc_by_sa/octanove/` as a standalone data file. Placing any `octanove*` file outside that path fails `license_audit`.
2. **COW v1.1 CC-CEDICT Pinyin**: Raw `cow-1.1.xml` contains `82,506` `<Pronunciation>` elements derived from CC-CEDICT. `license_audit --gloss-db-dir <path>` fails if any extracted gloss DB file retains `<Pronunciation>`, `"pronunciation":`, or `"pinyin":`.
3. **COW v1.1 Rescued Senses**: `corrections/senses.tsv` contains `1,078` `add` rows rescued from excluded automatic sources (BOW/SEW/Wiktionary) via two blind Opus runs + adjudicator. These are flagged in `upstream_sources.json` and `NOTICE` for F3-04 human quarantine/sign-off.
4. **Zero-Overlap Proof**: `config/stage295_blind_gold_exclusions.json` stores one-way SHA-256 digests only (zero Alex branch code or raw synthetic text) derived read-only from historical `69582ea`.
