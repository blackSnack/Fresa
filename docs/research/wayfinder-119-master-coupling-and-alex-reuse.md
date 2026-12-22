# Wayfinder #119 — master baseline coupling inventory & Alex branch reuse classification

**Method:** primary sources only — actual code, `pubspec.yaml` graphs, imports, `git log`/`git diff`/`git show`. Read-only; nothing modified.
**Baselines:** `master` = `0939fb9` (5 commits ahead of Alex divergence). Alex integration = `alex/stage-2.95-integration` @ `7f2d6cd`. Merge base = **`0076c2d`** — Alex branched there, so master's SMB/mobile fixes (`b076d15`,`0939fb9`) are absent from the branch; any reuse must rebase first.

---

# Part 1 — master (`0939fb9`) baseline coupling & boundary violations

## 1.1 `feature_*` -> `core_database`/Drift/concrete SDK/sibling
Every `feature_*` depends on `core_database`; the F1 target treats direct Drift/table use as the violation even though current `AGENTS.md` permits `core_*`.
- `feature_player`: deps `media_kit ^1.2.5`, `media_kit_libs_video ^1.0.7`, `media_kit_video ^2.0.1`, `core_database`, `http`. Imports: `lib/src/media_kit_engine_adapter.dart` (`media_kit`,`media_kit_video`), `lib/src/intensive_player_view.dart` (`media_kit_video`).
- `feature_import`: `drift ^2.26.0`,`core_database`,`http`,`engine_media/subtitle/vfs`; `import_repository.dart` imports `drift`.
- `feature_library`: `drift`,`core_database`,`engine_subtitle`,`engine_vfs`; `library_repository.dart`,`smart_delete_service.dart`,`demo_seeder.dart` import `drift`/`core_database`.
- `feature_settings`: `drift`,`core_database`,`engine_audio_shadow`,`engine_language`; `settings_repository.dart`,`storage_maintenance_service.dart` import `drift`.
- `feature_dictation`: `drift`,`core_database`,`engine_language`; `dictation_scheduler.dart` imports `drift`.
- `feature_flashcards`: `core_database`,`engine_language`,`engine_srs` (drift dev-only).
- Sibling `feature_*` coupling: **none** (guard enforces it; no pubspec/import references another feature).

## 1.2 `engine_*` -> Drift/`core_database`/concrete impls
6 of 7 engines depend on `core_database`; 4 import `drift`:
- `engine_language`: `language_profile_service.dart` (core_database+drift); `core_en_dictionary.dart` imports `sqlite3`.
- `engine_media`: `clip_repository.dart` (core_database); deps `drift`,`http`.
- `engine_srs`: `flashcard_repository.dart` (core_database+drift).
- `engine_subtitle`: `subtitle_repository.dart` (core_database+drift); deps `drift`,`http`,`archive`,`charset`,`cp949_codec`.
- `engine_sync`: `drift_sync_operation_queue.dart`,`peer_rpc_service.dart`.
- `engine_vfs`: `credential_cipher.dart`,`rss_podcast_service.dart` (core_database+drift); `smb_connect_transport.dart` imports `smb_connect` incl. internal `src/` paths.
- `engine_audio_shadow`: clean (only `core_foundation`).

## 1.3 Concrete adapters outside composition root
- Inside feature: `feature_player/lib/src/media_kit_engine_adapter.dart` (619 lines).
- App-scattered platform adapters: `apps/echo_app/lib/src/platform_{audio_extractor,audio_session,bookmarks,file_pickers,pronunciation_speaker,shadow_recorder}.dart`, `silero_vad_runner.dart`, `dictation_sfx_player.dart` — each with its own `Platform.is*`.

## 1.4 Scattered `Platform.is*` / `defaultTargetPlatform` / width-only layout
- Platform: `engine_vfs/lib/src/smb_connect_transport.dart:399`; `engine_vfs/lib/src/smb_vfs_adapter.dart:215,321,356,430,483,564`; `feature_settings/lib/src/settings_providers.dart:276`; `apps/echo_app/lib/src/echo_shell.dart:875,922,926`; `apps/echo_app/lib/src/platform_*.dart`; `silero_vad_runner.dart:76`; `dictation_sfx_player.dart:141`.
- Width-as-device-identity: `echo_shell.dart:30,206` (`desktopBreakpoint=1024`); `core_style/lib/src/echo_modal.dart:7,25` (600); `feature_player/lib/src/intensive_player_view.dart:339-359,1104-1119,1476,2091,2482,2507`; `fullscreen_player_overlay.dart:402,405`; `online_subtitle_search_dialog.dart:913`; `feature_library/lib/src/library_home_view.dart:122,312-314`; `feature_import/lib/src/import_center_view.dart:389-392`; `feature_flashcards/lib/src/flashcards_view.dart:49,201` + `flashcard_settings_sheet.dart:68`; `feature_dictation/lib/src/dictation_view.dart:1523`; `feature_settings/lib/src/settings_view.dart:1149`. No unified platform strategy.

## 1.5 Legacy gateway / implicit fallback / fake success / demo seeding
- Legacy `SubtitleGatewayClient` still the implicit translation fallback: `engine_subtitle/lib/src/subtitle_gateway_client.dart`; `feature_player/lib/src/player_providers.dart:224-360` defines `subtitleGatewayBaseUrlProvider`,`subtitleGatewayClientProvider`, and `_DynamicRegistryTranslationProvider.translateBatch` falls back to `fallbackGateway` when no configured provider resolves; `smartTranslationServiceProvider` always injects `gateway: fallback` -> forbidden "旧网关/旧实现兜底".
- `feature_player/lib/src/online_subtitle_search_dialog.dart:349-350` and `subtitle_track_manager_sheet.dart:151-152` use `widget.gatewayClient ?? ref.read(subtitleGatewayClientProvider)`.
- Legacy settings: `feature_settings/lib/src/settings_repository.dart:203` (`cloud.subtitleGatewayBaseUrl`); `main.dart:128,161`; `apps/echo_app/lib/src/providers.dart:522-527,570-571,767-782`.
- `core_foundation/lib/src/feature_flags.dart`: `onlineSubtitleGatewayEnabled=false` (path retained).
- Demo seeding/cleanup: `feature_library/lib/src/demo_seeder.dart`; `seedBundledDemoProvider=Provider((_)=>true)` (`library_providers.dart:77`); `main.dart:83-101` `_cleanupLegacyDemoIfUnused()`; `main.dart:55` passes `seedBundledDemo:false` (partly retired, provider still defaults true).
- "fake ASR toggle": **none found** in master. AI-ASR exists only as enum `SubtitleOriginType.aiAsr('ai_asr')` (`engine_subtitle/lib/src/subtitle_models.dart:15`) + UI copy "AI 生成字幕", no generator (Stage 3). Closest fake-success surfaces = legacy-gateway fallback and `FakeMediaEngine` (tests only).

## 1.6 Single-DB & multi-language settings coupling
- One physical DB: `apps/echo_app/lib/main.dart:28-32` opens `${supportDir}/echo_speak.sqlite`; `echo_database.dart:360-368` `schemaVersion=>4`.
- Language-scoped tables (`Clips`,`Flashcards`,`DictationItems` carry `languageCode`; `LanguageProfiles` keyed) in the SAME DB — no per-language physical DB.
- Three independent single-string "active language" states all default 'en': `feature_settings/lib/src/settings_providers.dart:96` `settingsActiveLanguageProvider`; `feature_dictation/lib/src/dictation_providers.dart:41`; `feature_flashcards/lib/src/flashcard_providers.dart:39` — not synchronized.
- Active CEFR shared: `settingsCefrLevelProvider` single value; `_languageLevels` in settings_view is in-memory.
- Native language auto-changes UI locale (forbidden): `feature_settings/lib/src/settings_view.dart:303-307` and `onboarding_flow_view.dart:34-38`: `uiLocale = code.startsWith('zh')?Locale('zh'):Locale('en'); set settingsLocaleProvider; saveLocaleCode(...)`.
- Language switch is a one-step in-memory flip, not confirm->level->confirm->DB switch: `settings_view.dart:201-236` `_selectLanguage` only sets `settingsActiveLanguageProvider`; no confirm dialog, no ladder, no physical swap, no rollback.

## 1.7 Blind-listening gloss inconsistency + dictionary provenance/CEFR
- Normal player: `feature_player/lib/src/intensive_player_view.dart:1987,2017-2044` `_compactBlindGloss(analyzer.lookup(tok.normalized))` — first Chinese sense, strips POS, truncates 8 chars (zh)/18 chars (en fallback); key `tok.normalized`.
- Fullscreen: `feature_player/lib/src/fullscreen_player_overlay.dart:1017,1196` passes raw `analyzer.lookup(tok.surface)?.meaningZh`; key `tok.surface`.
- Same subtitle => different gloss (truncated single sense vs raw multi-sense); both from static dictionary first sense, not contextual WSD (forbidden auto-fallback). Baseline QA itself lists as unfixed F2: "全屏/非全屏提示不一致、语气词 Hmm 的缩写误义…".
- `CoreEnDictionary` asset `apps/echo_app/assets/dict/en_core_dict.sqlite` = 3,956,736 bytes, table `en_core_dict`, **28,488 rows** (verified via SQLite). CEFR: A1 1850/A2 2430/B1 2351/B2 4539/C1 11068/C2 6250 (~61% C1/C2). Single grade per lemma, frequency-heuristic, not a citable standard; proper names graded high (a-road=C1, aa=C1, aah=C2, aargh=C2, ababa=C2, aaron=C1); 2,137 empty `meaning_en`, 2,894 empty IPA. `docs/adr/0003` §5 implies it's an ECDICT subset with computed CEFR. **Provenance defect:** `assets/dict/` has only the .sqlite — no LICENSE/NOTICE/provenance file (contrast `assets/demo/LICENSE.txt`) -> rights/attribution undocumented (F2 §3 blocker).

## 1.8 Smart Delete CAS ref-count / cross-workspace / missing destructive tx
- Single global CAS pool: `packages/core_database/lib/src/cas_asset_store.dart` + `AssetBlobs` (sha256->ref_count) in the single DB; no workspace/owner/operation scope on refs (ADR-0005 §4 wants these).
- Non-atomic RMW: `putBytes` (select->refCount+1->update) and `releaseRef` (select->refCount-1->update/delete) are separate statements, not `UPDATE ... ref_count=ref_count+1`, not in a transaction -> lost updates/double-free under concurrency.
- CAS release outside the DB transaction: `feature_library/lib/src/smart_delete_service.dart` `_deleteSingleMedia` wraps row deletes in `db.transaction(...)` but the `casStore.releaseRef(...)` loop runs AFTER commit -> DB vs physical bytes not atomic.
- Destructive mode leaks card/dictation blobs: release loop only iterates `clips` (audio+thumb) + `media.coverBlobHash`; deleting `flashcards`/`dictationItems` rows never `releaseRef`s `flashcards.audioBlobHash`/`thumbBlobHash`/`dictationItems.audioBlobHash` -> orphaned blobs.
- Cross-workspace risk: shared content-hash pool + inaccurate ref-counts; under target per-language-DB a global `asset_blobs` shared across workspaces can delete another workspace's bytes.

## 1.9 `check_architecture.dart` / `arch_guard.dart` coverage & gaps
Master `tool/arch_guard.dart` rules: `engine-dep-direction` (bans engine->feature_/core_style/flutter/material_ui/cupertino_ui, ALLOWS core_database/drift/sqlite3/smb_connect/http); `engine-no-ui-or-feature-import` (same allow-list); `feature-no-sibling-dep`/`feature-no-sibling-import`; presentation tokens (hardcoded color / styleId branch). Gaps (each a real violation reported as 0):
1) no feature->core_database/drift rule; 2) no feature/engine->media_kit* rule; 3) no engine->drift/core_database rule; 4) no engine->concrete transport (smb_connect src); 5) no concrete-adapter-location rule; 6) no Platform.is*/width-as-device check; 7) no DB-table ownership rule; 8) token scan only packages/+apps/*/lib, regex-based (not comment/string safe), skips core_database internals. Guard coverage (not the tree) is why CI is green.

---

# Part 2 — Alex branch artifact classification (`alex/stage-2.95-integration` @ `7f2d6cd`)

## 2.0 Topology & commit map
- 50 commits on `0076c2d..alex/stage-2.95-integration`; net **364 files changed, +39,555 / -7,645**.
- Sub-branch tips (thin slices aggregated on integration; 0-2 commits off common base): f124-boundaries@295fb72 (no waivers file), f125-replace@ca0a331 (33 waivers/48 occurrences), database@e00e69a, migration@dcc82a6, language@80212ce, f203-dictionary@afb0aa7, smartdelete@d7f8a47, blind-gold@69582ea, fixtures@e36dfcb.
- Key commits: F1-03 `6105f1c`,`5e630db`; F1-04 `61b60fe`; F1-06 `87465f0`,`a0db24d`; F1-07 `01f0a16`; F1-08 `13cd888`,`58bee73`; F1-09 `75b2d88`; F1-10 `330c5d3`,`1e082c6`,`cabdea5`; F1-11 `92f1d4b`,`a9155a5`; F1-12 `8aa84bc`; F1-13 `bde3c90`,`3ffb0ef`; F1-14 `524dcce`; F1-15 `2f5fcf6`,`5b18cfb`; F1-16 `c851aa7`; F1-17 `3b4241f`; F1-18 `f811411`; F1-19 `a093960`,`91a98ff`; F1-20 `230f5ee`; F1-21 `d154213`; F1-22 `ac5c5b5`; F1-23 `59a1bdd`,`5bd97c8`,`31dac73`,`59429d6`; F1-24 `fa945d2`; F1-25 `d7f8a47`; F2-02 `4f7d90e`,`8382a08`; F2-03 `d8cf11b`; F2-04 `068ed2d`; F2-05 `3ff8c20`; F2-06 `ca0d273`; docs `ee3301b`,`723b1e6`,`7d22ede`; settings `7a1b4ca`,`7f2d6cd`,`cbcd5fe`,`5b2b88d`.

Legend: **A**=direct reuse (pure contract/research/fixture); **B**=adapt-after-review; **C**=discard (production-unwired / out-of-scope migration / UI regression / over-engineering).

## 2.1 Classification by area

### A. `tool/architecture*` — A (tooling), B caveat on waivers
- Files: `tool/arch_guard.dart`(+81), `tool/architecture_boundaries.dart`(new 222), `tool/architecture_waivers.dart`(new 85), `tool/architecture_waivers.json`(new), `tool/check_architecture.dart`(+37), `tool/arch_guard_test.dart`(+198). Commit F1-04 `61b60fe`.
- Why A: `architecture_boundaries.dart` is a real Dart-analyzer AST visitor catching engine->engine edges, feature->concrete-adapter/`media_kit*`, protected type names (`MediaKitEngineAdapter`,`CoreEnDictionary`,`SubtitleGatewayClient`,`SmbVfsAdapter`…), and Drift table-write ownership — closes the 1.9 gaps. Pure build-time.
- Caveat -> B for waivers file: `architecture_waivers.json` is baseline-specific. Integration tip = **29 groups / 41 occurrences across 10 paths** (all data-write-ownership; retireWith F1-09/F1-18/F1-11); f125-replace = 33 groups / 48 occurrences. Must be regenerated against master `0939fb9`, not copied.

### B. `core_foundation` contracts — A (direct reuse)
- New: `study_language.dart`,`study_language_context.dart`,`study_language_occurrence.dart`,`study_language_pack.dart`,`study_language_pack_settings.dart`; modified `cancel_token.dart`,`dictation_sfx.dart`,`feature_flags.dart`,`service_provider.dart`; tests `study_language_test.dart`,`study_pack_settings_contract_test.dart`,`stage295_provider_selection_test.dart`. Commits `bde3c90`,`3ffb0ef`,`75c9f1a`,`3ff8c20`. Flutter-free ports/contracts — the F1 stable-abstraction vocabulary.

### C. `core_database` workspace/CAS/migration — B (workspace/CAS) vs C (migration)
- Workspace/storage/CAS (B): `workspace_storage.dart`,`workspace_schema.dart`,`workspace_cas.dart`,`workspace_cas_leases.dart`,`workspace_cas_maintenance.dart`,`workspace_cas_schema.dart`,`workspace_generated_asset.dart`,`workspace_profile_intent.dart`,`cover_poster_committer.dart`,`cover_provider_selection.dart`, modified `cas_asset_store.dart`,`service_provider_store.dart`, docs `WORKSPACE_CAS.md`,`WORKSPACE_STORAGE.md`. Commits F1-06 `87465f0`,`a0db24d`, F1-07 `01f0a16`. Correct direction (per-language workspace + scoped CAS leases fixing 1.8) but targets an unwired host; reconcile with master + prove on device.
- Migration (C): `legacy_migration.dart`,`legacy_replay.dart`,`legacy_inventory.dart`, v4 rehearsal + tests. Commit F1-08 `13cd888`,`58bee73`. **User ruled Stage 2* no DB migration** -> research/fixtures only, do not merge as production migration.

### D. `engine_language` pack/dictionary/lexical — A (contracts) / B (data candidate) / C (partial multi-language impl)
- Contracts (A): `dictionary_provider.dart`,`dictionary_types.dart`,`headword_lookup.dart`,`lexical_candidates.dart`. Commits `d8cf11b`,`3ff8c20`.
- Open-dictionary data candidate (B): `open_wordnet_dictionary.dart`, `dictionaries/pwn30-v1/dictionary.zip`+`release.lock.json` (pwn-3.0, 12,806,532 bytes, SHA256 locked), `tool/open_dictionary/*` (build_pack, corpus, english.sql, zh.sql, editorial/provenance.json, review.md, zh-Hans.tsv, sources.lock.json, 9.37MB input zip, test_build). Commit F2-04 `068ed2d`. `editorial/provenance.json`: `humanReviewed:false`, `productReleaseApproved:false`, `status: original-local-candidate`, "Local candidate only; separate final distribution review." Not wired to production.
- English bridge (B): `english_study_language_pack.dart`,`english_lexical_candidates.dart`, modified `cefr_analyzer.dart`/`core_en_dictionary.dart` (`createTransientHeadwordLookup`,`HeadwordLookup` refactor). `createTransientHeadwordLookup()` = in-memory seed dict, default in `feature_player/player_providers.dart:333` & `feature_dictation/dictation_providers.dart:37`; underlying 28,488 asset defects unchanged.
- ES/JA/ZH/KO partial packs -> C (impl): branch QA "日本语/西班牙语仅作为测试 metadata pack，不代表完整词典、分词、听写能力已交付." Only `StudyLanguagePack`/`StudyPackCatalog` boundary reusable.

### E. Tests/fixtures `tool/fixtures/stage295*` — A (research/fixtures)
- `tool/fixtures/stage295/*` (index.json, fixture.py, make_seed.py, export_v4.dart, probe_v4.dart, probe_windows_*.ps1, v4.sql, assets legacy-v4.sqlite/clip.m4a/samples). Commit F1-03 `6105f1c`,`5e630db`. A as reproducible fixtures; migration-specific ones carry C intent if migration dropped.
- `tool/fixtures/stage295_blind_gold/*` (human MASC freeze, 432 anchor targets, reference gate, evaluator heldout). F2-02 `4f7d90e`,`8382a08`. A research/evidence.

### F. QA docs `tool/qa/*` + `docs/qa/*` — A (research/evidence)
- `tool/qa/stage295_wsd/*` (offline WSD matrix, evidence.json 835 lines, policy/rank/sources.lock). F2-06 `ca0d273` (records **Windows no-go**). A.
- `docs/qa/stage-295-*.md` (29 docs incl. architecture-guard, audio-focus, baseline, blind-gold, dictionary-sources, language-settings, provider-selection, strict-translation, v4-migration, stage295-replacement-contract, stage295-retired-implementation, stage295-ui-parity). A acceptance templates; record real-device **NOT_RUN** and blind-gloss/Hmm as unfixed.

### G. ADRs — A (docs, needs product sign-off)
- `docs/adr/0005-stage-2.95-study-workspaces-and-capability-boundaries.md` (`ee3301b`), `docs/adr/0006-stage-2.95-future-peer-and-learning-ai-boundaries.md` (`fa945d2`), `docs/qa/stage-295-dictionary-sources.md` (`723b1e6`). A. **Flag:** ADR-0005 **supersedes ADR-0001 DEC-08** (single cross-language library + derive learning language from primary subtitle) and states "production behavior remains unverified" — product-decision change requiring explicit approval.

### H. UI/settings/player changes — B (adapt-after-review) + C subset (host wiring / regression)
- Rewrites: `feature_settings/lib/src/settings_view.dart`(+1224), `feature_player/lib/src/magnetic_clipper_panel.dart`(~854), `feature_player/lib/src/media_kit_engine_adapter.dart`(~288, split into transport/rendering/PCM ports F1-14 `524dcce`), `feature_player/lib/src/online_subtitle_search_dialog.dart`(~656), `feature_player/lib/src/player_providers.dart`(~375), `feature_player/lib/src/subtitle_track_manager_sheet.dart`(~452), plus new `study_workspace_switch_dialog.dart`,`basic_language_descriptors.dart`,`pack_preferences_store.dart`,`pack_settings_fields.dart`. Commits F1-10 `330c5d3/1e082c6/cabdea5`,`7a1b4ca`,`7f2d6cd`,`cbcd5fe`, F1-19 `a093960/91a98ff`, F1-22 `ac5c5b5`.
- Why B: port splits (media_kit adapter -> transport/rendering/PCM; player_providers injection) are reusable/desirable; widget rewrites must pass page-by-page UI parity (`docs/qa/stage295-ui-parity.md`).
- Why C subset: the two-step confirm/ladder/switch flow (`study_workspace_switch_dialog`) only reaches implementation via `ScopedStudyApp`, **not launched in production** (2.3). In real `EchoApp`, settings still drives single `settingsActiveLanguageProvider` -> scoped flow is dead code in shipped host. Treat widget rewrites as C as-shipped until host wired + parity proven, then B.

## 2.2 Explicit out-of-scope flags (as requested)
1. **DB migration out of scope (user ruled Stage 2* no DB migration).** `packages/core_database/lib/src/legacy_*.dart` + v4/rehearsal migration + tests + migration fixtures = C for production; research/evidence only. `docs/qa/stage-295-baseline.md` says fixtures "不是拆库迁移本身", real migration deferred.
2. **ES/JA/ZH/KO partial packs — only architecture boundary needed.** `docs/qa/stage295-replacement-contract.md`: "日本语/西班牙语仅作为测试 metadata pack…不代表完整词典、分词、听写能力已交付." Keep `StudyLanguagePack`/`StudyPackCatalog` contract (A); discard partial impls (C).
3. **41 remaining architecture waivers — branch does NOT close architecture.** Integration tip `tool/architecture_waivers.json` = **29 groups / 41 occurrences** (sum of count); `docs/qa/stage295-replacement-contract.md` states strict `--no-waivers` still shows **48** findings (41 data-write-ownership + 7 concrete-adapter) and "此项阻止将 F1-25 宣布为无豁免的最终验收通过." Guard tooling reusable (A); tree not clean; waivers must be re-derived for master.
4. **Broken/unwired production host.** `apps/echo_app/lib/main.dart` still launches legacy single-DB `EchoApp` (`echo_speak.sqlite`, `buildRootProviderOverrides`, still loads `assets/dict/en_core_dict.sqlite`); uses `ServiceProviderStore.importLegacyConfiguration()` but DB remains one file. `ScopedStudyApp`/`StudyWorkspaceCoordinator`/`WorkspaceLanguageFlow` referenced **only by tests** (`apps/echo_app/test/stage295_*`), never by `main.dart`/`EchoApp`. `EchoApp` keeps `EchoShell`+`OnboardingFlowView` + single `settingsActiveLanguageProvider`. => per-language physical DB, confirmed switch, per-language CAS leases, and open dictionary are built but NOT wired. ADR-0005: "production behavior remains unverified."
5. **Branch behind master.** Merge base `0076c2d` is 5 commits behind `0939fb9`; master SMB range-decode + mobile-import fixes absent. Rebase/merge and re-run (synthetic-only) suites on real device before reuse.

## 2.3 Reuse recommendation (sequencing)
1. **Lift first (A):** `tool/architecture_boundaries.dart`+new `arch_guard.dart`+`check_architecture.dart` (regenerate `architecture_waivers.json` for master `0939fb9`); `core_foundation` study-language/port contracts; `engine_language` dictionary/lexical **contracts**; all `tool/fixtures/stage295*`+`tool/qa/stage295_wsd`+`docs/qa/*` evidence; ADRs 0005/0006 (explicit product sign-off for DEC-08 supersession).
2. **Adapt after review (B):** `core_database` workspace/storage/CAS lease code (re-wire + reconcile with master single DB); `engine_language` open WordNet candidate + English bridge (rights/release review + F2-06 evidence; not production-approved); engine_media/subtitle port splits; player/settings widget rewrites (page-by-page parity).
3. **Discard for Stage 2* (C):** `core_database` legacy migration/replay/inventory + v4 rehearsal + migration fixtures; ES/JA/ZH/KO partial packs; scoped-switch UI as-shipped until ScopedStudyApp host is launched in `main.dart`.

## Appendix — highest-value evidence pointers
- Single DB: `apps/echo_app/lib/main.dart:28-32`; `packages/core_database/lib/src/echo_database.dart:368` (`schemaVersion=>4`).
- Concrete player adapter in feature: `packages/feature_player/lib/src/media_kit_engine_adapter.dart` (619 lines).
- Legacy gateway fallback: `feature_player/lib/src/player_providers.dart:224-360`; `engine_subtitle/lib/src/subtitle_gateway_client.dart`.
- Native-language->locale coupling: `feature_settings/lib/src/settings_view.dart:303-307`; `onboarding_flow_view.dart:34-38`.
- Blind-gloss divergence: `intensive_player_view.dart:1987,2017-2044` vs `fullscreen_player_overlay.dart:1017,1196`.
- Dictionary asset: `apps/echo_app/assets/dict/en_core_dict.sqlite` (28,488 rows; C1 11,068 / C2 6,250; no LICENSE in `assets/dict/`).
- CAS race/leak: `packages/core_database/lib/src/cas_asset_store.dart`; `feature_library/lib/src/smart_delete_service.dart` `_deleteSingleMedia`.
- Guard gap: `tool/arch_guard.dart` (master) engine/feature rule sets only.
- Unwired host: `apps/echo_app/lib/main.dart` (launches `EchoApp`); `ScopedStudyApp` referenced only from tests.
