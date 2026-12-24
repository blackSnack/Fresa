# F3-01 (Phase A-1) Compliance Audit, License Isolation & Corpus Evidence

- **Issue**: [#160](https://github.com/blackSnack/Fresa/issues/160) (`F3-01: Phase A-1 — 免费合规源锁定、许可证/CC BY-SA 隔离审计与独立真实语料构建`)
- **Parent Spec**: [#140](https://github.com/blackSnack/Fresa/issues/140) (decision [#136](https://github.com/blackSnack/Fresa/issues/136) §2–§3)
- **Base Commit**: `origin/master` (`9503b468328e05ce2054b2ce75d207418fbadf84`)
- **Branch**: `issue160_phase_a1`
- **Scope Boundary**: Phase A-1 ONLY. Zero changes to `apps/`, `packages/`, F1/F2 production code, user data, or UI. Zero code/branches reused from prior `alex/*` branches.
- **Verified Environment**: Python `3.12.10` (`Windows-11-10.0.26300-SP0`, `AMD64`), stdlib-only (`requirements.lock` SHA-256 `a600c7282c6e8387ae300dfe018cd1eb748e366b17251bacfee56d37bb6854b5`).

---

## 1. Locked Free & Commercially Permissible Upstream Sources

Manifest: [upstream_sources.json](../../tool/f3_eval/config/upstream_sources.json) (SHA-256 `0d322e8bec8055828097fad6401738bc27b552ae189b271cae2c6601db947efc`)  
Generated Notice: [NOTICE](../../tool/f3_eval/NOTICE) (SHA-256 `fd2c0b44923d699ed602ac1086db3921180547b3b5364aee6f0ab1d7723a1beb`)

| Source ID | Release / Tag | Commit SHA | Bytes | SHA-256 | License | Isolation Zone | Gloss DB | App Base Bundle |
| :--- | :--- | :--- | ---: | :--- | :--- | :--- | :---: | :---: |
| `pwn-3.0` | `3.0` | N/A (official tarball) | 10,518,425 | `658b1ba191f5f98c2e9bae3e25c186013158f30ef779f191d2a44e5d25046dc8` | Princeton WordNet 3.0 License (`WordNet`) | `permissive_lexicon` | Allowed | Forbidden |
| `cow-1.1` | `v1.1` | `75d76e52c80895052e181ee22859c405474015ff` | 2,902,528 | `93e9357dda50a38ce626904c2229479afa177df74d9c504aebfeba06ff2f241e` | COW WordNet-style permissive (`docs/LICENSE`) | `permissive_lexicon` | Allowed (post-audit) | Forbidden |
| `cefrj-vocabulary-profile-1.5` | `1.5` | `d4e45b75b38f27b30dfc5c44d8c571aec7e7092f` | 233,214 | `b0dd3c635f1c9a4fdf1490c7e5b7c48e8bbe55b652ad0c9860a95f98e10ae498` | Free for research & commercial w/ attribution (`© Tono Laboratory, TUFS`) | `layer0_wordlist_permissive` | Forbidden | Forbidden |
| `octanove-vocabulary-profile-c1c2-1.0` | `1.0` | `d4e45b75b38f27b30dfc5c44d8c571aec7e7092f` | 46,462 | `18c33a407f2f89f7b8de9671c6d45fe3ea0bce45e7d2d7dcaab48d73e0f7b380` | `CC-BY-SA-4.0` | `isolated_cc_by_sa/octanove` | Forbidden | Forbidden |

Auxiliary locked files verified byte-for-byte:
- `cow11/LICENSE.txt`: 1,614 B (`83057684550fb35f34125f49bc5027dd419b856b9347ed76fd53fdc632a33b2b`, verified identical to `cow/LICENSE` inside `cow-1.1.tar.xz`)
- `cow11/citation.bib`: 3,536 B (`84061cb131713a8fc60ec2ee831765f65bbbbe6c6f15159acc91a618a0695895`)
- `cow11/corrections_senses.tsv`: 770,647 B (`a5d880fdcec98b440add18efa4eb6329cf0a1a09bbd379e6c6a852f89ef77ce6`)
- `cefrj15/README.md`: 1,956 B (`8b69f7366fa3c7be328cb9ba02ceb7b3725697f36125bb75b85131d664b5e359`)

### Critical Upstream Provenance Findings (COW v1.1)

Inspecting `cow-1.1.tar.xz` (`cow/cow-1.1.xml`, 31,024,330 B) and `corrections/senses.tsv` uncovered three mandatory controls that MUST remain enforced in Phase B:

1. **CC-CEDICT Pinyin inside Raw XML**: Upstream `README.md` states `Pinyin is added from CC-CEDICT.` Measured XML contains **82,506 `<Pronunciation>` elements**. Phase B gloss-DB extraction MUST strip all `<Pronunciation>` elements; `license_audit --gloss-db-dir <path>` fails closed on any `<(?:[a-z0-9_]+:)?pronunciation\b`, `"pronunciation":`, `"pinyin":`, or `"pronunciation_ipa":` (including inside SQLite `.sqlite`/`.db` files).
2. **1,078 Rescued Senses Without Per-Sense `dc:source`**: `corrections/senses.tsv` has **1,078 `add` rows** (`rescue: 2 blind opus`: 1,062; `rescue: 2 blind opus (adjudicated)`: 16) rescued from excluded automatic sources (BOW, SEW, **Wiktionary**). Because `cow-1.1.xml` carries **0 `dc:source` attributes**, Phase B MUST cross-reference `corrections/senses.tsv` (`action=='add'`) to quarantine all 1,078 entries for human compliance review in F3-04 (`#163`) or exclude them prior to shipping.
3. **Upstream README vs TSV Remove Count**: Upstream `README.md` summary cites `4,948` removed senses, whereas both the README bullet breakdown (`4,185 + 705 + 42 = 4,932`) and `corrections/senses.tsv` (`3,156 + 1,030 + 661 + 85 = 4,932`) contain exactly **4,932 `remove` rows** (delta = 16; `rename` = 539, `lower` = 120 match README).
4. **Build-Time LLM Review**: Per `#136 §2` and `#160`, COW v1.1's upstream build-time LLM cleaning (`Claude Haiku` triage + two blind `Claude Opus` runs + adjudicator) is explicitly accepted; runtime remains strictly zero-cloud and zero-LLM.

### Measured Source Inventory Sizes

- **PWN 3.0**: `index.noun` 117,798 / `index.verb` 11,529 / `index.adj` 21,479 / `index.adv` 4,481 lemmas.
- **COW v1.1**: 46,189 synsets / 82,660 lexical entries / 105,175 senses / 7,858 definitions (`6,534` zh + `1,324` en) / 614 examples / 82,506 `<Pronunciation>` (to strip).
- **CEFR-J v1.5**: 7,799 rows (`A1`: 1,164, `A2`: 1,411, `B1`: 2,446, `B2`: 2,778).
- **Octanove C1/C2 v1.0** (isolated CC BY-SA 4.0): 2,136 rows (`C1`: 1,111, `C2`: 1,025).

---

## 2. Independent Real English Subtitle Corpus (39,034 Tokens, 3 Genres)

- Corpus file: [phase_a_corpus.jsonl](../../tool/f3_eval/corpus/phase_a_corpus.jsonl) (`985,544` B, SHA-256 `96e21702333efb8f4e25fe6d8a2ed927d7ff89083f13a6397892688d707ee9cd`)
- Locked source manifest: [corpus_sources.json](../../tool/f3_eval/config/corpus_sources.json) (SHA-256 `4aee7dffd468b6342e9a50223f18648e318fa3887948900e70805549f66ad6c3`)
- Corpus attribution notice: [CORPUS_NOTICE.md](../../tool/f3_eval/corpus/CORPUS_NOTICE.md)
- Policy: **Only** `Public domain`, `CC0`, `CC BY 3.0`, `CC BY 4.0` accepted (explicitly rejected CC BY-SA candidates such as Blender's *Cosmos Laundromat* and VPRO *The Mind of the Universe* during screening). All 24 Wikimedia Commons `TimedText:` pages verified free of restrictive category tags; 1 modern podcast interview is NASA Johnson Space Center *Houston We Have a Podcast* Ep. 425 (US Gov Public Domain HTML verbatim transcript, `format: "nasa_html"`, `start_ms: null`).

| Genre | Sources | Cues | Word Tokens | Share |
| :--- | ---: | ---: | ---: | ---: |
| `drama_dialogue` | 3 | 1,530 | 10,962 | 28.1% |
| `podcast_interview` | 6 | 980 | 13,806 | 35.4% |
| `science_talk` | 16 | 1,303 | 14,266 | 36.5% |
| **Total** | **25** | **3,813** | **39,034** | **100.0%** |

Target budget `30,000–50,000` word tokens: **PASS**.  
Pinned-revid byte-exact refetch spot-checks:
- `sintel` (`revid=175198974`): SHA-256 match `True` (`e4bcbc8874dd7b9d0c278f2abbf6aaae25a572e1ccc788a8570425a20ba4b581`, 1,512 B)
- `charade_1963` (`revid=195310580`): SHA-256 match `True` (`db24761e0d0a264effd0ce595a7e1712262622ce99b055dcaade7183765ee7d5`, 107,326 B)

Note: `nasa_hwhap_ep425` (`8,440` tokens, ~21.6% of corpus) is pinned by retrieval `raw_sha256` rather than a Wikimedia `revid`; if the live NASA page ever changes, `corpus_builder build --refetch` fails closed on hash mismatch.

---

## 3. Zero-Overlap Proof vs Historical `stage295_blind_gold`

- Exclusion digest manifest: [stage295_blind_gold_exclusions.json](../../tool/f3_eval/config/stage295_blind_gold_exclusions.json) (SHA-256 `e419b875fcf8f33226db8cc0ca52f261b4b09727ecae39f72a24bd511e2ccbc6`)
- Contains **one-way SHA-256 hashes only** (zero Alex branch code or raw synthetic text), derived read-only from historical commit `69582ea7cd06105f488431f1fe91c83b2b79e515` (`manifest_corpus_hash: 9bfcfbcc2861a1ba6802838ef58388e659441c44ef397dca648c008e92ad32f0`).
- Live cross-check (`--blind-gold-git-ref 69582ea`): **`matches_exclusion_manifest: true`**, `mismatched_keys: []`.

| Check | Overlap Count | Result |
| :--- | ---: | :--- |
| `source_text_sha256` | `0` | PASS |
| `exact_cue_sha256` | `0` | PASS |
| `normalized_cue_sha256` | `0` | PASS |
| `normalized_ngram8_sha256` (incl. cross-cue adjacent boundary) | `0` | PASS |
| `normalized_ngram5_sha256_diagnostic` | `0` | PASS (0 diagnostic hits) |

---

## 4. Compliance Policy Hardening & Automated Checks

Policy: [compliance_policy.json](../../tool/f3_eval/config/compliance_policy.json) (SHA-256 `0332e81ac6b546b7c4bac4c68d384ffeb78347ffc13265b0760c0c65196217d5`)

Two independent third-party blind compliance reviews (`group/deepseek-group`, `group/architect`) flagged potential evasion paths; the following were hardened immediately with regression tests:
1. **Octanove content-hash + zone allowlist isolation**: Rejects `octanove*` filenames *and* any renamed file matching Octanove's SHA-256 outside `isolated_cc_by_sa/octanove/`, and rejects any unapproved file placed inside `isolated_cc_by_sa/octanove/` or `upstream_dir`.
2. **Pre-existing legacy asset SHA-256 pin**: `apps/echo_app/assets/dict/en_core_dict.sqlite` (Stage-1 F1/F2 asset, untouched) is pinned to its `9503b46` baseline SHA-256 (`0462055c6b93dbf66d65f08c45864a2136f7a6b38de865b1d68b05d723f86e08`) rather than granted a blanket exemption; all `apps/*/pubspec.yaml` and `packages/*/pubspec.yaml` asset entries are scanned.
3. **Deep gloss-DB scan**: Covers text/JSONL/XML/CSV/TSV/SQL *and* SQLite (`.sqlite`/`.sqlite3`/`.db` read-only dump), namespaced XML `<(?:[a-z0-9_]+:)?pronunciation\b`, `cc_cedict`, and token-bounded short terms (`evp` catches `evp_level`).
4. **Corpus attribution drift check**: `license_audit` verifies `corpus/CORPUS_NOTICE.md` retains every `id`, `license`, and `source_url` from `corpus_sources.json`.
5. **Explicit verification mode**: Harness JSON report explicitly emits `verification_mode: "full_with_upstream_hashes"` vs `"clean_checkout_offline_manifest_only"` plus `upstream_bytes_verified: bool` so CI/reviewers cannot conflate offline clean-checkout checks with full tarball hash verification.
6. **Cross-cue 8-gram disjointness**: Checks adjacent cue pairs within each source to catch overlaps spanning subtitle splits.

---

## 5. Verification Results & Repro Commands

| Command | Result |
| :--- | :--- |
| `py -3.12 -m unittest discover -s tool/f3_eval/tests -v` | **19/19 PASS** (`2.420s`) |
| `py -3.12 -m f3_eval.harness run --require-upstream-files --blind-gold-git-ref 69582ea --output build/f3_eval/phase_a1_report.json` | **EXIT 0** (`overall_passed=True`, `mode=full_with_upstream_hashes`, `findings=0`, `upstream_bytes_verified=True`, `tokens=39034`, `hard_overlap=0`, `ngram5_diag=0`, `live_match=True`) |
| `py -3.12 -m f3_eval.harness run --upstream-dir <empty_temp_dir> --output build/f3_eval/phase_a1_clean_checkout_report.json` | **EXIT 0** (`overall_passed=True`, `mode=clean_checkout_offline_manifest_only`, `findings=0`, `upstream_bytes_verified=False`, `tokens=39034`, `hard_overlap=0`) |
| `py -3.12 -m f3_eval.notice_gen --check` | **EXIT 0** (`OK`) |
| `dart run tool/check_architecture.dart` | **EXIT 0** (`Architecture guard passed: 0 violations.`) |

Note on `upstream_sources.json` typo caught by self-audit: The first harness run failed closed on a 1-nibble transcription typo in Octanove's SHA-256 (`f8b8` → `f7b8`), confirming live hash enforcement works as intended; fixing the digest turned all 8/8 upstream file checks green.

### Next Gate

Wait for Phase A-1 (`#160`) acceptance/sign-off before starting F3-02 (`#161`, Phase A-2 50-word blind-listening check & A2–C1 Tier-1 coverage probe). Do NOT start F3-02 in this PR.
