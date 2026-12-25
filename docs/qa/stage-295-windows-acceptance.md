# Stage 2.95 F1-18 — Windows Three-Layer Acceptance Evidence Package & CI Unsigned iOS Build

- **Issue**: [#158](https://github.com/blackSnack/Fresa/issues/158) (`F1-18: Windows 三层留痕验收证据包与 CI iOS 未签名构建`)
- **Parent Spec**: [#138](https://github.com/blackSnack/Fresa/issues/138) (`docs/specs/stage-2.95-f1-architecture-and-cross-platform.md`, decisions [#126 §1–§3](https://github.com/blackSnack/Fresa/issues/126))
- **Completed Dependency**: [#157](https://github.com/blackSnack/Fresa/issues/157) (merged as PR #200 -> `715a8d3c`)
- **Parallel Non-Overlapping Ticket**: [#171](https://github.com/blackSnack/Fresa/issues/171) (`F2-04`) — **0 player / production source files modified by this PR**
- **Tested Commit SHA**: `715a8d3c6f520b94b0f01272af3a3100fc7207de` (`origin/master`, Merge PR #200)
- **Overall Verdict**: **HOLD / OPEN — NOT ACCEPTED (`#158` remains `OPEN`)**
  - **Layer 1 (Automated Hard Gates & Loopback E2E)**: **PASS** (`814/814` tests, `26/26` zero-waiver AST rules `0 violations`, `echo_backend` green, Case A–E fixture check `0 failures`)
  - **Layer 2 (Windows Release 6-Domain Live QA + Debug 4+1 Layout Matrix)**: **FAIL / PARTIAL** — uncovered **1 pre-existing P0 data-loss bug** across restart (`composition_root.dart:825` + `providers.dart`), **1 P1 phone modal form-factor defect** (`import_center_view.dart:190` reproduced live; 15 other unintended raw `showDialog` candidates in `feature_*` + 4 in `apps/echo_app`; `skip_intro_outro_dialog.dart:136` excluded as intentionally centered by `#120`), **2 P2 visual/UX defects**, **6 P3 non-blocking observations**, plus explicit **`NOT_RUN_GUI / PARTIAL`** sub-items listed in §2.3
  - **Layer 3 (External Env & iOS Status)**: Real LAN NAS hardware & external API Keys **`ENV_BLOCKED`** (environment limitation); CI `flutter build ios --release --no-codesign` **`BUILD_ONLY PASS`** (`run 51816163331`, unsigned IPA `17860678036` — does not prove signing, installability, or runtime behavior); all 6 physical iOS/iPadOS hardware gates **`NOT_RUN（待用户 iOS 真机统一验收）`** (deferred human scope handed off to `#159`, distinct from `ENV_BLOCKED`)
  - **Stage Status**: **HOLD** — do **not** advance to `Windows 已验收 / 待 iOS 真机统一验收` until the P0/P1 blockers are fixed in dedicated implementation PRs and all §2.3 `NOT_RUN_GUI` gaps are closed on a fresh commit SHA. Note: this PR contains **docs and screenshots only** (no regression introduced by this PR).
- **Substitutability Drills Reference**: [stage-295-substitutability-drills.md](stage-295-substitutability-drills.md) (Drill 1 `drill/issue156-ffmpeg-timeline` @ `f74d37f3`; Drill 2 Spike `spike/issue156-mf-playback` @ `aa90af5a`, sealed and **never merged**)

---

## Test Environment

- **OS**: Microsoft Windows 11 (`windows-x64`, `zh-CN`, primary monitor `1920×1080` @ `96 DPI`, scale `1.0`)
- **Active IME**: `zh-Hans-CN` Microsoft Pinyin (`0804:{81D4E9C9-1D3B-41BC-9E6C-4B40BF79E35E}{FA550B04-5AD7-411F-A5AC-CA038EC515D7}`)
- **Flutter / Dart**: `3.50.3` stable (`493b58a7f9`) / Dart `3.14.3`
- **Node.js / npm**: `v22.22.0` / `10.9.4`
- **Visual Studio Toolchain**: `D:\vs2019` (note: Windows `MAX_PATH` 260-char limit triggered MSVC `C1083` on `media_kit_libs_windows_video_plugin_c_api.h` under the full worktree path; built via temporary `subst R:` mapping and unmapped cleanly afterward)
- **Data Isolation**: Original `%APPDATA%\app.echospeak` was backed up and atomically renamed to `.bak_issue158` before QA, and restored verbatim after QA (`echo_speak.sqlite`, `en_core_dict.sqlite`, `logs/`, `exported_logs/`, `PersistentAssets/`, `TempCache/` intact). Zero user source media files on disk were modified or deleted.
- **Windows Release Binary**:
  - Path: `apps/echo_app/build/windows/x64/runner/Release/echo_app.exe` (built from `715a8d3c` via `flutter build windows --release --no-pub`)
  - Size: `297,984 B`
  - SHA-256: `6fc8860ca6ba090b717fd4885278a2d1c008d20e07f807a49a343f51b037aa18`
- **Local Media & Fixtures Tested**:
  - `H:\video-test\A Better Way to Learn English Vocabulary [480p].mp4` (`87,868,973 B`) + `.en.srt`
  - `H:\video-test\无耻之徒\S01\Shameless.US.S01E01.2011.1080p.Blu-ray.x265.10bit.AC3￡cXcY@FRDS.mkv` (1080p x265 10bit AC3 MKV)
  - `D:\orca-workspace\Fresa\.swarm\w-257-qa\build\test_fixtures\` (`CaseA_Bilingual`, `CaseB_NoSubtitles`, `CaseC_MultiFormatDirtySubtitles`, `CaseD_SeriesNaturalSort`, `CaseE_AudioSmartDelete`)

---

## Summary Matrix

| Layer | Item | Result | Evidence / Note |
| :--- | :--- | :---: | :--- |
| **L1** | `flutter pub get --offline` & `flutter gen-l10n` | **PASS** | Exit 0 (no repo changes) |
| **L1** | Zero-waiver AST guard (`tool/check_architecture.dart`) | **PASS** | `0 violations (26 enabled rules, 0 pending ratchet rules, 348 Dart files, 23 pubspecs scanned)` |
| **L1** | AST guard bidirectional fixtures (`tool/arch_guard_test.dart`) | **PASS** | `40/40` passed |
| **L1** | Static analysis (`melos run analyze`: `flutter analyze --fatal-infos`) | **PASS** | `23/23` packages passed (`ANALYZE_EXIT=0`) |
| **L1** | Full unit & widget suite (`melos run test:unit`) | **PASS** | `769/769` passed across `23` packages (`TEST_EXIT=0`) |
| **L1** | Backend gateway (`apps/echo_backend`: `npm ci`, `tsc --noEmit`, `vitest run`) | **PASS** | Typecheck exit 0; `5/5` tests passed |
| **L1** | Loopback E2E (WebDAV 401/Range/SRT, RSS dedupe, direct stream Range/404, SSRF) | **PASS** | `live_webdav_e2e_test.dart` & `live_rss_and_stream_e2e_test.dart` |
| **L1** | Scenario fixtures (`tool/fixtures/verify_fixtures.ps1` Case A–E) | **PASS** | `RESULT: 0 failure(s)` (`ass`, `vtt`, `lrc`, `gbk.srt`, `shift_jis.srt`, `CaseD` pairs) |
| **L1** | Multi-library WAL / rollback / Smart Delete / `asset_blob_refs` / D24 / UUIDv4 | **PASS** | Unit/adapter tests green (note: real `main.dart` wiring still fails — see **P0 Defect #1**) |
| **L1** | 9-dimension substitutability baseline + 2 Windows real drills | **PASS** | All 9 contract tests green + [stage-295-substitutability-drills.md](stage-295-substitutability-drills.md) |
| **L2** | Release 6-domain live walkthrough & screenshots | **FAIL / PARTIAL** | **P0 #1** restart data loss; **P2 #3/#4**, **P3 #5–#10**; unexecuted GUI sub-items listed in §2.3 (`NOT_RUN_GUI`) |
| **L2** | Debug `设置 → 诊断` 4+1 device identity layout matrix | **FAIL / PARTIAL** | Zero `RenderFlex overflow` in logs; **P1 #2** `showDialog` breaks iPhone bottom Sheet (`dbg_08_defect_iphone_showdialog.png`); uncaptured preset tabs/fullscreen/cold-start `--dart-define` listed in §2.3 |
| **L3** | Separate LAN NAS real SMB/WebDAV connection | **`ENV_BLOCKED`** | Only localhost `EchoTest -> H:\video-test` exists; non-admin `net share EchoTest` returns `Access is denied` |
| **L3** | Real external API Keys (TMDB / OpenSubtitles / translation LLM) | **`ENV_BLOCKED`** | `TMDB_API_KEY=False`, `OPENSUBTITLES_API_KEY=False`, `OPENAI_API_KEY=False` |
| **L3** | CI `flutter build ios --release --no-codesign` (`715a8d3c`) | **`BUILD_ONLY PASS`** | `run 51816163331`, job `160198030669`, unsigned IPA `echo-speak-dev-ios-unsigned` (`32,821,400 B`; build check only, non-installable/unsigned) |
| **L3** | Physical iOS / iPadOS 6 hardware gates (`#159` / F1-19) | **`NOT_RUN`** | Deferred human scope pending physical iPhone + iPad unified acceptance |

---

## 1. Layer 1 — Automated Hard Gates & Loopback E2E (`715a8d3c`)

### 1.1 Per-Package Unit & Widget Test Counts (`melos run test:unit`)

Total executed and passed across **23 workspace packages**: **`769/769`** (`0` failures, `ANALYZE_EXIT=0`, `TEST_EXIT=0`). Combined with `tool/arch_guard_test.dart` (`40/40`) and `apps/echo_backend` Vitest (`5/5`), total automated tests verified green on `715a8d3c`: **`814/814`**.

| Package | Passed |
| :--- | ---: |
| `adapter_media` | 7 |
| `adapter_providers` | 16 |
| `adapter_sources` | 39 |
| `adapter_storage` | 101 |
| `core_database` | 8 |
| `core_foundation` | 64 |
| `core_style` | 13 |
| `echo_app` | 101 |
| `engine_audio_shadow` | 23 |
| `engine_language` | 49 |
| `engine_library` | 10 |
| `engine_media` | 21 |
| `engine_playback` | 11 |
| `engine_srs` | 13 |
| `engine_subtitle` | 48 |
| `engine_sync` | 14 |
| `engine_vfs` | 8 |
| `feature_dictation` | 37 |
| `feature_flashcards` | 10 |
| `feature_import` | 19 |
| `feature_library` | 19 |
| `feature_player` | 116 |
| `feature_settings` | 22 |
| **Melos Subtotal** | **769** |
| `tool/arch_guard_test.dart` | **40** |
| `apps/echo_backend` (`vitest run`) | **5** |
| **Grand Total** | **814** |

### 1.2 Loopback E2E, Fixtures & Key Regression Suites

- **Authenticated WebDAV Loopback E2E** (`packages/adapter_sources/test/live_webdav_e2e_test.dart`): **PASS** — enforces SSRF block when `allowPrivateNetwork: false`, rejects bad credentials with HTTP `401` (`authFailed`), lists directory, validates `Range` byte slices (`0..63`, `256..767`) against disk bytes, downloads sidecar `.en.srt`.
- **RSS Podcast & Direct Stream Loopback E2E** (`packages/adapter_sources/test/live_rss_and_stream_e2e_test.dart`): **PASS** — blocks loopback by default (`permissionDenied`), subscribes feed, deduplicates refresh (`addedCount=0`, `skippedDuplicateCount=1`), increments new episode (`addedCount=1`, `totalEpisodeCount=2`), deleted connection returns `来源不可用` with zero extra network hits, direct URL probes `Range` support and rejects `404`.
- **Scenario Fixtures Case A–E** (`tool/fixtures/verify_fixtures.ps1` + `packages/engine_subtitle/test/scenario_fixtures_subtitle_test.dart`): **PASS** (`RESULT: 0 failure(s)` across `effects_bilingual.ass`, `styled.vtt`, `timed.lrc`, `gbk.srt` CP936, `shift_jis.srt` CP932, and `CaseD` `Ep1`/`Ep2`/`Ep10`/`Extras\Trailer` pairs).
- **Multi-Library WAL / Rollback / Atomic Smart Delete / `asset_blob_refs` / D24**:
  - `apps/echo_app/test/study_library_switch_test.dart` & `composition_root_cold_start_test.dart`: **PASS** (note: neither test passes `database:`/`transitionalDatabase:` or verifies cold-restart UI persistence of media items, subtitles, or flashcards across two `bootstrapEchoCompositionRoot` invocations without `transitionalDatabase` — both seed `SqliteStorageBundle` directly; see **P0 Defect #1** below!).
  - `packages/adapter_storage/test/atomic_clip_commit_test.dart`: **PASS** (single-transaction blob + 3 independent `asset_blob_refs` + disk cleanup only at ref count zero).
  - `packages/adapter_storage/test/blind_gloss_pre_analysis_storage_test.dart`: **PASS** (real WAL `cue_gloss_cache`, Seek resume, D24 rejects stale write after delete or non-destructive patch edit).
  - `packages/feature_dictation/test/dictation_ime_composing_test.dart`: **PASS** (IME composition guard).
  - `apps/echo_app/test/audio_session_and_routing_test.dart`, `bookmark_lifecycle_test.dart`, `source_unavailable_playback_test.dart`: **PASS**.

### 1.3 9-Dimension Substitutability Matrix

| # | Dimension | Contract / Dual-Implementation Evidence | Real Windows Drill |
| :---: | :--- | :--- | :--- |
| 1 | 6th Language Pack (`fr`) | `apps/echo_app/test/synthetic_language_pack_substitutability_test.dart` (**PASS**) | — |
| 2 | Subtitle Search Provider | `packages/adapter_providers/test/provider_substitutability_test.dart` #1 (**PASS**) | — |
| 3 | Subtitle Translation Provider | `packages/adapter_providers/test/provider_substitutability_test.dart` #2 (**PASS**, zero backfill) | — |
| 4 | Cover Scraper Provider | `packages/adapter_providers/test/provider_substitutability_test.dart` #3 (**PASS**) | — |
| 5 | Playback Transport & Render Surface | `packages/adapter_media/test/adapter_media_test.dart` (`TransportMediaEngineBridge`, **PASS**) | Sealed Spike `spike/issue156-mf-playback` @ `aa90af5a` ([drills report](stage-295-substitutability-drills.md)) |
| 6 | Frame Thumbnailer | `packages/adapter_media/test/adapter_media_test.dart` (`MediaKitFrameThumbnailAdapter`, **PASS**) | Sealed Drill 1 `drill/issue156-ffmpeg-timeline` @ `f74d37f3` ([drills report](stage-295-substitutability-drills.md)) |
| 7 | Audio Extractor | `packages/adapter_media/test/adapter_media_test.dart` (`PlatformAudioExtractionAdapter`, **PASS**) | — |
| 8 | Clip Timeline / Snap Strategy | `packages/engine_media/test/clip_timeline_strategy_test.dart` (**PASS**) | Sealed Drill 1 `IndexedClipTimelineStrategy` `tol=0` vs `tol=250` ([drills report](stage-295-substitutability-drills.md)) |
| 9 | Review Scheduler (`ReviewSchedulerPort`) | `apps/echo_app/test/srs_substitutability_contract_test.dart` (**PASS**) | — |

---

## 2. Layer 2 — Real Windows Release 6-Domain Walkthrough & Debug 4+1 Layout Matrix

### 2.1 Release 6-Domain Checklist (`echo_app.exe`, `715a8d3c`)

| Domain | Verified Live Behavior (PASS) | Defects / Honest Sub-Gaps |
| :--- | :--- | :--- |
| **Onboarding** | 3-step flow renders cleanly (`rel_01`–`rel_03`); `母语（释义语言）` clarifies no UI locale change; `自动添加生词并生成闪卡` defaults **OFF** | Restart re-shows onboarding due to **P0 #1** (`onboardingCompleted` wired through in-memory `SettingsRepository`) |
| **资料库 / 剧集 / 智能删除** | Unified library displays `Shameless` 1080p MKV (`57:28`), `podcast_dialogue` Case E audio (`0:19`), `A Better Way` (`18:04`), `dialogue_short` (`0:20`) (`rel_05`); Smart Delete without records (`rel_06`) & with 1 flashcard (`rel_07`) defaults to `仅移除原资源，保留学习记录`, preserves `H:\video-test\A Better Way...` (`87,868,973 B`) on disk, preserves `vocabulary` flashcard (`rel_31`), drops item from library (`rel_08`) | **P0 #1** restart wipes all `media_items` & `flashcards`; **P3 #7** detail tab reads `单词 (0)` while Smart Delete counts `1 张闪卡` and `字幕 (317)` vs track manager `412 句`. **GUI sub-gap**: `CaseD_SeriesNaturalSort` native `IFileOpenDialog` folder picker UI not driven in this pass (`verify_fixtures.ps1` + unit tests PASS) |
| **导入中心** | Exact labels `导入视频`/`导入音频`/`导入剧集` (no language badges), `SMB` (never `NAS`)/`WebDAV`/`RSS 播客`/`在线视频链接` (`rel_09`–`rel_13`); duplicate local path blocked with `资料库中已存在相同路径媒体` (`rel_14`); narrow desktop `760×720` & `640×480` min-window clamp (`WM_GETMINMAXINFO`) keep icon rail & centered dialog (`rel_43`, `rel_44`) | **P1 #2** `在线视频链接` (and other raw `showDialog` calls) renders centered instead of bottom Sheet on iPhone identity |
| **播放器 / 字幕 / 轨道 / 跳过片头片尾 / 单句** | Real `libmpv` MP4 playback (`rel_15`, synced `"IF"` frame + cue), manual word lookup `vocabulary` (`A2`, `UK`/`US`, `+ 收入闪卡` -> `删除闪卡`, `rel_16`), 3-state cycle `盲听` strictly blank (`rel_17`), centered `跳过片头片尾` modal (`rel_18`), unified `轨道管理` subtitle + audio level-1 (no delay, `rel_19`/`rel_20`) & level-2 (`±10s`/`±20dB`/anti-clipping/independent reset, `rel_21`), real 1080p x265 AC3 MKV playback past `01:21` (`rel_22`, `rel_27`), `AI 生成字幕` honest unavailable (`rel_24`), `单句精学 · #1` (`rel_25`, #137 known stubs untouched), narrow `760×720` fullscreen preserves desktop appearance (`rel_27`) | **P2 #3** narrow `760×720` floating `字幕流` tab overlaps fullscreen button (`rel_26`); **P2 #4** unsubtitled stage lacks inline 3-action guide (`rel_22` vs `rel_23`); **P3 #5** `主轨字幕` omits `西班牙语` chip; **P3 #6** unavailable toast shows green checkmark icon (`rel_24`). **GUI sub-gap**: live Release shadowing mic recording & clip extraction not re-run via GUI mic in this pass (verified via #156 Drill 1 & automated tests) |
| **听写** | Entry page shows **only** `英语 · A1 入门` + centered breathing circular `开始` button + honest empty notice (`rel_28`); zero deck preview list or checkboxes | Real Windows Pinyin IME popup was active on `F` key press; Zen Mode IME composing guard verified via `feature_dictation` package tests (`37/37`, including `dictation_ime_composing_test.dart`). See §2.3 for unrun live Zen GUI items |
| **闪卡** | Matches Stage 2.95 baseline (`#124 Q7` / `#126 §1.2`): `master` **3-button bar** (`简单`、`翻转`、`忘记`) + top-right `...` (`rel_29`, `rel_30`); `vocabulary` card survives Smart Delete (`rel_31`) | Note: `AGENTS.md` §3 still specifies the 5-control bar (missing bottom `...` and circular media thumbnail), intentionally deferred from Stage 2.95 per `#124 Q7` / `#126 §1.2`. **P3 #9** `闪卡设置` defaults `边栏·删除/归档/定义` ON & `边栏·网络` OFF. See §2.3 for unrun flashcard GUI items |
| **设置 / 我的 / 任务中心** | Release **zero-compiles** Debug `诊断` entry (`rel_34` vs `dbg_01`); `盲听显示极简释义` disabled with honest explanation; 5 languages (`A1`/`A1`/`N5`/`HSK1`/`TOPIK 1`), only active badge editable (`rel_35`), single-confirm switch (`rel_36`) creates live `study_zh.sqlite` (`262,144 B`, `rel_37`); `通用字幕偏好` above tabs (`rel_38`); `智能翻译` empty without legacy gateway (`rel_39`); `AI 字幕模型` static `未安装 / 本阶段不提供` (`rel_40`); `跟读与音频` (`rel_41`); `刮削器` shows `供应商` + `首选刮削源` (`rel_42`); `任务中心` (`rel_33`) | **P3 #8** clean-install `我的` displays `已连接 · 2 台` placeholder (`rel_32`); **P3 #9** `TVmaze` & `iTunes` default `已启用` (keyless public cover scrapers; `OpenSubtitles`/`TMDB` default OFF/unconfigured) |

### 2.2 Debug `设置 → 诊断` 4+1 Device Identity Layout Matrix

Built with `flutter build windows --debug --no-pub` and exercised via `设置 → 诊断` (`dbg_01`, `dbg_02`). Runtime console logs (`debug_stdout.log` / `debug_stderr.log`) recorded **0 `RenderFlex overflow` / Flutter exceptions** across all presets.

*(Note: `--dart-define=ECHO_DEBUG_FORM_FACTOR` cold-start launch is covered by `apps/echo_app/test/device_identity_source_test.dart`, sharing `DevicePreviewOverride` with `设置 → 诊断`; GUI matrix shots used the runtime switcher.)*

| Injected Identity | Effective `DeviceClass` | Nav Skeleton | Modal Form | Overflow | Evidence |
| :--- | :--- | :--- | :--- | :---: | :--- |
| `iPhone 竖 390×844` | `windows · phone · portrait` | Bottom 5-Tab (**PASS**) | **FAIL — Centered Dialog** (`在线视频链接`, **P1 #2**) | 0 | `dbg_03`–`dbg_08` |
| `iPad 竖 768×1024` | `windows · tablet · portrait` | Bottom 5-Tab (**PASS**) | Centered Dialog | 0 | `dbg_09` |
| `iPad 横 1024×768` | `windows · tablet · landscape` | Left Fixed Sidebar `208px` (**PASS**) | Centered Dialog | 0 | `dbg_10`, `dbg_11` |
| `iPad Slide Over 375×1024` | `windows · tablet · portrait` | Bottom 5-Tab preserved (**PASS**) | Centered Dialog | 0 | `dbg_12`–`dbg_14` |
| `桌面` (`1280×800` / `760×720` / `640×480`) | `windows · desktop · landscape` | Left Sidebar -> `64px` Icon Rail (**PASS**, clamped at `640×480`) | Centered Dialog (**PASS**); Fullscreen keeps desktop look (**PASS**) | 0 | `rel_05`, `rel_27`, `rel_43`, `rel_44` |

### 2.3 Explicit `NOT_RUN_GUI / PARTIAL` Sub-Items (Not Covered by Live GUI Shots in This Pass)

These `#126 §1.2` / `§2.2` GUI sub-items were **not** live-driven in this Windows pass (automated/unit tests pass where noted, which does **not** substitute GUI acceptance):

- **Library / Smart Delete**: `CaseD_SeriesNaturalSort` native Win32 `IFileOpenDialog` folder picker, non-recursive UI preview, natural-sort display, duplicate series-name block; detached ~80KB audio offline playback after Smart Delete; series cover & shared-download preservation; deleted-connection `来源不可用` UI flow.
- **Import**: RSS *"订阅为音频剧集"* (hide `+ 添加分集`) vs *"导入选中单集"* and managing saved RSS sources; real WebDAV/SMB connection creation & browsing dialogs.
- **Player**: Magnetic clipper UI (`1x–8x`, `±150ms`), Windows Release `libmpv → MF` MKV/Opus/FLAC clip extraction (previously drilled in `#156` Drill 1 @ `f74d37f3`), shadowing mic recording/compare/waveform, *"应用到整个剧集"* batch dialog.
- **Dictation**: Zen Mode live session, instant word-by-word / full-sentence blind diff, Enter error loop, space check, loose grading (`dont == don't`), 6 SFX sets, live Pinyin IME composition inside Zen Mode.
- **Flashcards**: 3 card types (`单词`/`字幕`/`片段`), FSRS scheduling progression, `忘记 → 听写错题池`, `postponeCard`.
- **Settings**: Live mic/speaker hardware test, confirmed cache cleanup execution (dialog only inspected), hot skin switching, live Replay Onboarding completion, Orca-style Relay QR + 6-digit pairing modal.
- **Debug 4+1 Matrix Coverage**: `iPhone` omitted `我的`/settings home & portrait fullscreen; `iPad 竖 768×1024` captured 1 tab (`dbg_09`); `iPad 横 1024×768` captured 2 views (`dbg_10`–`dbg_11`); `iPad Slide Over 375×1024` captured 3 views (`dbg_12`–`dbg_14`) — remaining tabs, modals, and fullscreen per preset are pending re-test. `--dart-define=ECHO_DEBUG_FORM_FACTOR` cold-start launch was unit-tested only (`device_identity_source_test.dart`), not live-launched.

---

## 3. Defects & Regression Records (No Production Edits in #158)

### P0 #1 — All Core Business Data & Onboarding Lost Across Restart (**PRE-EXISTING RELEASE BLOCKER on `715a8d3c`**)

- **Observed on**: Real Windows Release `echo_app.exe` (`715a8d3c`) -> stop -> Debug `echo_app.exe` (`715a8d3c`) against the same `%APPDATA%\app.echospeak\echo_app`. Not introduced by this docs-only PR.
- **Symptom**: After completing onboarding, switching `en -> zh -> en`, importing 4 real media files (`Shameless`, `podcast_dialogue`, `A Better Way`, `dialogue_short`), and adding flashcard `vocabulary` (surviving Smart Delete in-session), restarting the app showed **onboarding again** and **0 items in Library** (`dbg_04_iphone_390x844_library_dataloss.png`).
- **Direct SQLite Forensics** (QA `%APPDATA%\app.echospeak\echo_app`):
  - `global.sqlite`: `app_settings` = `[('app.activeStudyLibraryId', '"en"')]`; `language_level_mirrors` = `[('en', 'A1'), ('zh', 'HSK1')]` — **persisted**.
  - `PersistentAssets/`: 2 real JPEG thumbnails written to disk (`1666ad31...jpg` `1,142,896 B`, `beca9d36...jpg` `118,377 B`) — **orphaned on disk**.
  - `study_en.sqlite`: `media_items = 0`, `flashcards = 0`, `asset_blob_refs = 0`. `study_zh.sqlite`: `media_items = 0`.
- **Root Cause (Active Wiring, Not Stale Shadow Override)**: `apps/echo_app/lib/main.dart:34` invokes `bootstrapEchoCompositionRoot(...)` without `transitionalDatabase`. Consequently, `apps/echo_app/lib/src/composition_root.dart:823-825` constructs `ownedTransitionalDb = EchoDatabase.inMemory()` and line `830` passes `database: effectiveLegacyDb`, overriding `echoDatabaseProvider` (`apps/echo_app/lib/src/providers.dart:988`) with that ephemeral in-memory database. The real disk `study_<lang>.sqlite` files inside `storageBundle` are **never wired** to the **20 provider bindings (`21` `ref.watch(echoDatabaseProvider)` sites)** in `apps/echo_app/lib/src/providers.dart`:
  - `310` (`CasAssetStore`), `317` (`DriftSubtitleRepository`), `334` (`ServiceProviderStore`), `339` (`ProviderQuotaTracker`), `344` (`DriftMediaMetadataWriteAdapter`), `349` (`DriftAppSettingsStore`), `701` / `1246` (`ServiceProviderRegistry`), `1402` (`DriftSubtitlePayloadStore`), `1406` (`LibraryRepository`), `1416` (`SmartDeleteService`), `1423` (`DemoSeeder`), `1447` (`libraryMetadataBackfiller`), `1479` (`ImportRepository`), `1489` (`RemoteConnectionRepository`), `1494` (`DriftPodcastLibraryStore`), `1561` (`DriftLanguageProfileService`), `1585` (`DriftFlashcardRepository`), `1615` (`SettingsRepository`), `1622` (`StorageMaintenanceService`), `1628` (`DriftSettingsProviderCatalog`).
- **Why Unit Tests Missed It**: `study_library_switch_test.dart` and `composition_root_cold_start_test.dart` seed `SqliteStorageBundle` directly and do not cold-restart the UI stack across two `bootstrapEchoCompositionRoot` calls without `transitionalDatabase`.
- **Recommended Follow-up**: Separate fix PR migrating all 20 provider bindings (`21` `ref.watch` sites) onto `storageBundle` (`global.sqlite` + active `study_<lang>.sqlite`), plus an automated cold-restart persistence integration test exercising `bootstrapEchoCompositionRoot` twice against the same temp `storageRoot` without `transitionalDatabase`.

### P1 #2 — Raw `showDialog` Bypasses `showEchoModal` (Breaks iPhone Bottom Sheet Contract)

- **Observed live on**: `iPhone 竖 390×844` (`windows · phone · portrait`) **only** — `在线视频链接` (`packages/feature_import/lib/src/ui/import_center_view.dart:190`) rendered as a centered dialog instead of a bottom rounded Sheet (`dbg_08_defect_iphone_showdialog.png`). Not yet visually exercised on other phone orientations or all remaining call sites.
- **Static Audit Breakdown** (`16` unintended candidates in `packages/feature_*/lib/src/ui/` + `1` excluded by-design + `4` additional sites in `apps/echo_app/lib/src/`):
  - **Reproduced live (1)**: `packages/feature_import/lib/src/ui/import_center_view.dart:190` (`在线视频链接`)
  - **Excluded by design (1)**: `packages/feature_player/lib/src/ui/skip_intro_outro_dialog.dart:136` (explicitly centered by `#120` ruling)
  - **Unintended static-audit candidates in `feature_*` (15)**: `remote_connections_view.dart:78,125`, `rss_podcast_import_view.dart:154`, `library_home_view.dart:456,499`, `audio_track_tab_view.dart:277`, `intensive_player_view.dart:266`, `online_subtitle_search_dialog.dart:574,623`, `subtitle_track_manager_sheet.dart:472,530`, `cover_scraper_settings_section.dart:130`, `profile_home_view.dart:70`, `subtitle_providers_settings_page.dart:155,193`
  - **Additional static-audit sites in `apps/echo_app/lib/src/` (4)**: `echo_shell.dart:931,1019,1228`, `series_cover_scraper_dialog.dart:30`
- **Recommended Follow-up**: Route non-explicitly-centered modals through `showEchoModal` so `DeviceFormFactor.phone` displays bottom rounded Sheets while tablet/desktop stay centered. Coordinate any `feature_player` edits after `#171` merges.

### P2 #3 — Narrow Desktop (`760×720`) `字幕流` Tab Overlaps Fullscreen Button

- **Evidence & Scope**: `rel_26_defect_narrow_760_overlap.png` — observed at desktop narrow window `760×720` (clear at `1280×800`, `rel_15`); floating right-edge `字幕流` pill overlaps the bottom-right fullscreen icon on the video hover bar. Coordinate with `#171` before editing `intensive_player_view.dart`.

### P2 #4 — Unsubtitled Player Stage Lacks Inline 3-Action Guide

- **Evidence & Scope**: `rel_22_player_mkv_unsubtitled.png` — observed on unsubtitled `Shameless.US.S01E01...mkv` at `1280×800` (static `当前资源尚未绑定字幕` on player stage). The 3 actions live inside `轨道管理 → 主轨` (`rel_23_player_primary_sub_actions.png`), where the first button label also reads `导入本地字幕` rather than canonical `AGENTS.md` §3 copy `本地外挂字幕`. Coordinate with `#171` before editing `intensive_player_view.dart`.

### P3 Observations (#5–#10 — Non-blocking for P0/P1 Remediation Path)

5. **i18n gap**: `主轨字幕` language chips show `英语 / 中文 / 日语 / 韩语`, omitting `西班牙语` (`rel_23_player_primary_sub_actions.png`).
6. **Status icon mismatch**: `AI 生成字幕：未安装 / 本阶段不提供` toast displays a green checkmark icon (`rel_24_player_ai_sub_unavailable.png`).
7. **Count inconsistency (triage recommended)**: `A Better Way` detail page reads `单词 (0)` while Smart Delete correctly counts `1 张闪卡`, and detail tab reads `字幕 (317)` while Track Manager reads `412 句` (`rel_07`, `rel_19`).
8. **Placeholder copy**: Clean-install `我的` displays `已连接 · 2 台` placeholder pill (`rel_32_profile_home.png`).
9. **Default toggles (verify against spec)**: `刮削器` enables `TVmaze` and `iTunes` by default on clean install (keyless public cover scrapers; `OpenSubtitles`/`TMDB` default OFF/unconfigured, `rel_42`); `闪卡设置` defaults `边栏·删除/归档/定义` ON & `边栏·网络` OFF (`rel_30`, matches `master` baseline).
10. **Dictionary tagging**: `en_core_dict.sqlite` tags `don't` as `B2 n. (= do not)不要；禁忌` (consistent across player stage and single-sentence panel, `rel_15`, `rel_25`).

*(Unchanged known bug out of scope: [#137](https://github.com/blackSnack/Fresa/issues/137) single-sentence panel play button & fake add-to-flashcard toast.)*

---

## 4. Layer 3 — External Environment Grading & CI Unsigned iOS Build

### 4.1 External Environment (`ENV_BLOCKED` — Never Reported as PASS)

| External Dependency | Status | Reason & Automated Fallback Coverage |
| :--- | :---: | :--- |
| Real LAN NAS (SMB / WebDAV hardware) | **`ENV_BLOCKED`** | Only localhost share `EchoTest -> H:\video-test` exists; non-admin shell fails `net share EchoTest` with `Access is denied`. Loopback WebDAV (`live_webdav_e2e_test.dart`) & in-memory SMB / delete-connection `来源不可用` tests **PASS**. |
| External Third-Party API Keys (TMDB / OpenSubtitles / Translation LLM) | **`ENV_BLOCKED`** | `TMDB_API_KEY`, `OPENSUBTITLES_API_KEY`, and `OPENAI_API_KEY` are unset. Loopback/mock provider substitutability, zero-backfill, SSRF, and zero-fake-health tests (`provider_substitutability_test.dart` `16/16`) **PASS**. |

### 4.2 CI `flutter build ios --release --no-codesign` (`715a8d3c` — `BUILD_ONLY PASS`)

- **Workflow Run**: [`51816163331`](https://github.com/blackSnack/Fresa/actions/runs/51816163331) on `master` (`715a8d3c6f520b94b0f01272af3a3100fc7207de`) — **all 4 required ruleset checks `success`**:
  - `verify`: `success` ([job `160192238075`](https://github.com/blackSnack/Fresa/actions/runs/51816163331/job/160192238075))
  - `verify-backend`: `success` ([job `160192237791`](https://github.com/blackSnack/Fresa/actions/runs/51816163331/job/160192237791))
  - `build-windows`: `success` ([job `160198030680`](https://github.com/blackSnack/Fresa/actions/runs/51816163331/job/160198030680)) — artifact `echo-speak-dev-windows-x64` (`id: 17861686308`, `50,407,822 B`)
  - `build-ios`: `BUILD_ONLY PASS` ([job `160198030669`](https://github.com/blackSnack/Fresa/actions/runs/51816163331/job/160198030669)) — artifact **`echo-speak-dev-ios-unsigned`** (`id: 17860678036`, `32,821,400 B`, created `2026-12-25T17:02:23Z`, unsigned `.ipa` zip; **compilation/packaging check only — does not prove code signing, installability, or any physical iOS runtime gate**)

### 4.3 Physical iOS / iPadOS 6 Hardware Gates — Hand-off to [#159](https://github.com/blackSnack/Fresa/issues/159) (`F1-19`)

All 6 gates are strictly **`NOT_RUN（待用户 iOS 真机统一验收）`** (deferred human hardware-acceptance scope — **not** `ENV_BLOCKED`, and neither Windows nor iOS Simulator may substitute physical hardware):

1. **`NOT_RUN`** — Physical iPhone (`UIUserInterfaceIdiom.phone`) bottom 5-tab + bottom Sheet + portrait fullscreen, and physical iPad (`UIUserInterfaceIdiom.pad`) portrait bottom 5-tab / landscape left sidebar / **Split View & Slide Over preserving device skeleton**.
2. **`NOT_RUN`** — Security-Scoped Bookmark persistence across restarts and paired `stopAccessingSecurityScopedResource` cleanup across playback close, existence check, frame grab, clip extraction, and OSDB hash (zero handle leaks).
3. **`NOT_RUN`** — `AVAudioSession` real routing, anti-HFP protection, call/alarm/AirPods unplug interruption handling, lock-screen/background playback toggles, and mic permission denial rollback (zero fake success).
4. **`NOT_RUN`** — `AVAssetReader` real multi-track selection, delay bounds (`±10s`), gain (`±20dB`), anti-clipping extraction, and review playback without double compensation.
5. **`NOT_RUN`** — Real LAN SMB / WebDAV authenticated streaming & seek, plus delete-connection `来源不可用` & re-link (no unauthenticated fallback).
6. **`NOT_RUN`** — *(Conditional if F3 Phase C enables Tier-2)* Apple Core ML MLProgram + Background Assets / ODR signing, on-demand uninstall & data isolation, real-device thermal/memory/jetsam check.

---

## 5. Selected Key Screenshots

![Windows Release Onboarding Step 1](assets/stage-295-windows-acceptance/rel_01_onboarding_step1.png)
![Windows Release Populated Library](assets/stage-295-windows-acceptance/rel_05_library_populated.png)
![Windows Release Real Video Player](assets/stage-295-windows-acceptance/rel_15_player_real_mp4.png)
![Windows Release Blind Mode Blank](assets/stage-295-windows-acceptance/rel_17_player_blind_blank.png)
![Windows Release Audio Track Level-2](assets/stage-295-windows-acceptance/rel_21_player_tracks_audio_l2.png)
![Windows Release Smart Delete Keep Records](assets/stage-295-windows-acceptance/rel_07_smart_delete_keep_records.png)
![Windows Release Narrow 760 Centered Dialog](assets/stage-295-windows-acceptance/rel_43_desktop_760_centered_dialog.png)
![Windows Release Min 640x480 Clamp](assets/stage-295-windows-acceptance/rel_44_desktop_min_640x480.png)
![Windows Release Fullscreen from 760](assets/stage-295-windows-acceptance/rel_27_player_fullscreen_from_760.png)
![Windows Release Settings Without Diagnostics](assets/stage-295-windows-acceptance/rel_34_settings_main_no_diag.png)
![Windows Release Switched to Chinese Study DB](assets/stage-295-windows-acceptance/rel_37_settings_switched_zh.png)
![Windows Debug Diagnostics Preview](assets/stage-295-windows-acceptance/dbg_02_diagnostics_preview.png)
![Windows Debug iPhone 390x844 Library Empty Data Loss (P0 #1)](assets/stage-295-windows-acceptance/dbg_04_iphone_390x844_library_dataloss.png)
![Windows Debug iPhone showDialog Defect (P1 #2)](assets/stage-295-windows-acceptance/dbg_08_defect_iphone_showdialog.png)
![Windows Debug iPad Portrait 768x1024](assets/stage-295-windows-acceptance/dbg_09_ipad_portrait_768x1024.png)
![Windows Debug iPad Landscape 1024x768](assets/stage-295-windows-acceptance/dbg_10_ipad_landscape_1024x768.png)
![Windows Debug iPad Slide Over 375x1024 Import](assets/stage-295-windows-acceptance/dbg_14_ipad_slideover_375x1024_import.png)
![Windows Release Narrow 760 Tab Overlap (P2 #3)](assets/stage-295-windows-acceptance/rel_26_defect_narrow_760_overlap.png)

---

## 6. Archived Screenshots Manifest (58 Files, SHA-256)

| File | Bytes | SHA-256 |
| :--- | ---: | :--- |
| `docs/qa/assets/stage-295-windows-acceptance/dbg_01_settings_has_diag.png` | `41812` | `1ba2c90a24321dcb02ca2ba02024d259ac9c3ece12fb133b8b37abc8fbf231b7` |
| `docs/qa/assets/stage-295-windows-acceptance/dbg_02_diagnostics_preview.png` | `31477` | `081544e6b0121e8f67e53b7b9918cd704de9e2a0e8f6ac30fabb93cf24fe174e` |
| `docs/qa/assets/stage-295-windows-acceptance/dbg_03_iphone_390x844_diag.png` | `27511` | `c77ed2646af085ab87eac2d4456421b8a56f3f83b2b8e43a5efd7eb9d9de9580` |
| `docs/qa/assets/stage-295-windows-acceptance/dbg_04_iphone_390x844_library_dataloss.png` | `22029` | `bf691e8a00e4b64f61d8a0473c326d39d3ea89685bf1f3a5fce39443b8c758e1` |
| `docs/qa/assets/stage-295-windows-acceptance/dbg_05_iphone_390x844_dictation.png` | `19818` | `7d014365013d32ac28aa46df425b245102aee7f8c00f82ede0f3a1489f62294b` |
| `docs/qa/assets/stage-295-windows-acceptance/dbg_06_iphone_390x844_flashcards.png` | `17187` | `a36b04faf5ea454e2000647330e20afefb39a3eab24955342985fb678c78af89` |
| `docs/qa/assets/stage-295-windows-acceptance/dbg_07_iphone_390x844_import.png` | `50861` | `687ebb8674475fd2b797383ba96caba99d377825ea0f9b83e13d03feadd64cbd` |
| `docs/qa/assets/stage-295-windows-acceptance/dbg_08_defect_iphone_showdialog.png` | `53272` | `3fa175f81c0380d0315babf2fb09d901187c331a8e6a2005b3baa79f142b63dd` |
| `docs/qa/assets/stage-295-windows-acceptance/dbg_09_ipad_portrait_768x1024.png` | `26566` | `25d617304d9e0ee840bbbb3dd74460e3775a7aaeb9c3ce3a49bc63063a3029ab` |
| `docs/qa/assets/stage-295-windows-acceptance/dbg_10_ipad_landscape_1024x768.png` | `32801` | `9b00f0c8982511ac6bf4ca81bdcee4fc371f584e6ebb5aae19f568f342f2c58b` |
| `docs/qa/assets/stage-295-windows-acceptance/dbg_11_ipad_landscape_import.png` | `67950` | `2db65ea73d201a079310e6aedd322f0ac4cabb0c1415ef61f42829b7bfc05114` |
| `docs/qa/assets/stage-295-windows-acceptance/dbg_12_ipad_slideover_375x1024_diag.png` | `26153` | `9ea194109b8f10cd231293f797dd46ff2359033438ec13fb622a549376d4312e` |
| `docs/qa/assets/stage-295-windows-acceptance/dbg_13_ipad_slideover_375x1024_library.png` | `20874` | `070c6e2fbc34afe3845f4bd11fde97e9ee902ae093333f984dd7a0efa6210c61` |
| `docs/qa/assets/stage-295-windows-acceptance/dbg_14_ipad_slideover_375x1024_import.png` | `45621` | `a4552a162def0b0a9baad58626ccccd557733f6514bb8270a5a52acdec8dc3d8` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_01_onboarding_step1.png` | `29160` | `79a6fad47a85deb00a14aac4165e5b5dabb993ad21c55ba367ea8cf7ddacaa2c` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_02_onboarding_step2.png` | `18896` | `7e0e849bd0257a685e4c7752eaa9bdb171e34cc37b6124fcaca1340b4bede40b` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_03_onboarding_step3.png` | `21558` | `2a6299d6107d681ed9e2bc8a860b90a2293947f5fc252a233fc10a8bbd8c9f4f` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_04_library_empty.png` | `24437` | `c1f116246f8f248de665919ade515a2612747aa6e7a5e4987677785a76bb4a8b` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_05_library_populated.png` | `112467` | `153bfc4bc30e3a725769f7a2dd1e86bfa442aabdb78a8dca4083e3a69fc0327e` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_06_smart_delete_no_records.png` | `27334` | `a40210004d7afc530eb0bbd71fb5a12a1f8d120ae425698b3c46a866641368f3` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_07_smart_delete_keep_records.png` | `54477` | `c230000155d040c5ccbfe9a30606bbb452d8c3816735d8a689b20381ea062c0c` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_08_library_after_smart_delete.png` | `99688` | `c2d5350a58a6cbaba6a5bb187a4684f18e3b318dbf0e0e78381a69e0c42d0ac3` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_09_import_center.png` | `57048` | `acc468efd501a8660d673da4fd1a399c76f61ee1895a4e5178f649456aaa61ba` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_10_import_smb.png` | `22360` | `c46310b578f85674f644c23f2b5beed4a9b0cf045dfba4034280240be1917884` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_11_import_webdav.png` | `22199` | `64a3619d82c602a3307e661fe128b715073646904a972aa4324775b7b81a2188` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_12_import_rss.png` | `18820` | `2a9912855fe58e3481c0e39ed8f588178f710a25ae2da37248c59b8bb722262c` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_13_import_stream_url.png` | `51383` | `fe8236a0b0fc2db4da54ebd201b60f417871d5ee4dccbe43debc1588acbb02e0` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_14_import_duplicate_blocked.png` | `61038` | `48c4099dcbb79838295158dc7c29cf7a4527660cf88ba89e73c6453fc28af66e` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_15_player_real_mp4.png` | `687828` | `c766e40a254c77aad9ac2c4b4731f317a55b764bc73ec086f36f1ab3b3589900` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_16_player_word_lookup.png` | `688956` | `68a38c1f653c54c442b72c806ea773d2795c8a13f077525321797782eae92779` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_17_player_blind_blank.png` | `686894` | `58c8283f927776e89440f6585f597d4abfd9d4f8734d4171df522e75edada63c` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_18_player_skip_intro_modal.png` | `433649` | `c6d48470cc4c606ff46eede969de94c186b9f23d63ccf240237851a377fa4ddd` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_19_player_tracks_subtitle.png` | `408032` | `00241a25e755ed46cbac1f5d12aceed7ca12e4ce8e84fee7f7deadcf92dc14c1` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_20_player_tracks_audio_l1.png` | `432601` | `95cec4f4bb001df2b004dfe53714aae9b8fed6aedae55de757117e32cb047c93` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_21_player_tracks_audio_l2.png` | `252349` | `4f5d45afc35558b7eb49f3b5a4c4fee1dcb2f451a9adda342555dc11c4366a47` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_22_player_mkv_unsubtitled.png` | `38397` | `b61b2a5bab528b0bea6ed0ce056c4561e854fbfed82b845a53a23ec181f6566a` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_23_player_primary_sub_actions.png` | `159225` | `a9a94827b2b3aaa687f2299b6242fc60d4fdb55c951886cb18aeae22a2a9ce1c` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_24_player_ai_sub_unavailable.png` | `220458` | `566e9668ebbd2fae7518f7866fdeda5735ca00ef49fa64e6651599888bd89a50` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_25_player_single_sentence.png` | `250505` | `bc7fdf7c0b34cf336214d99632645e56faf1f69f9791ed48d07800e72bd39626` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_26_defect_narrow_760_overlap.png` | `210372` | `5f323993b307dd2c83116e8224bc31dbcc7253a1d690814f38317f47d054f1d7` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_27_player_fullscreen_from_760.png` | `2266194` | `f91c080c8f62e995cbb472285ee369e9cb02183675f48dd7345bdb53f3b045dc` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_28_dictation_entry.png` | `21997` | `fe1cee91dc10b2fa9cad75c55e0829b893bdd89c65c43fda4681aa9924292838` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_29_flashcards_3btn.png` | `31846` | `e724d99b45c3b64956baf1c85c12862e62848aa3125a393c9ed4149916e75465` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_30_flashcards_menu.png` | `33856` | `87f97d841d122b4e1586bcf7473361e575d67f8d51627cfa7d999f2ba993a13a` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_31_flashcard_survived_delete.png` | `33626` | `be92b4ecffcb5c036add11749f613c776cd773c592a13627e3af8c9554dc394c` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_32_profile_home.png` | `24146` | `0210cd5951fdf832fdccfee993cfc2cdc5209555e060de948c55f2a4ca09ed83` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_33_task_center.png` | `15689` | `5873a590ecde3f30ea61110b8a6d78371a2e2e9c7ad055868d399a96d89af159` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_34_settings_main_no_diag.png` | `39380` | `dbddb161e436a255f3452c20f0df1bb6d8629f93d4effbcd7e0348878727e205` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_35_settings_languages_en.png` | `36959` | `597ec0ff58edffaaa0ac11f4c23f7bb648a7efaaae7792d6e0e24e679a568553` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_36_settings_switch_confirm.png` | `42412` | `a59ca177e8aacf493bbf175ca8409b68c848caf7596acc27c51d08da58b7bae5` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_37_settings_switched_zh.png` | `40659` | `f37118149d6f0f1c1b6a6cd2434daa457afae3b3a667545e442638e5ec4eb49a` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_38_settings_subtitles_providers.png` | `46638` | `432fa8eb8a3e8a760a23385671c4e2deeb09c45c50e3904725ec40727bed7104` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_39_settings_translation.png` | `28829` | `438c25cfa51f6659ca0f70c1a69571bfbb96104cb5fbcee474f1baa778145a4d` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_40_settings_ai_asr.png` | `37591` | `a87124f44c7e25710287afd567ba3795036242e5029a03a7ef4afe49edf92afe` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_41_settings_audio.png` | `52007` | `76489e07ded6cc9fc03c9e350a00d2f7ac7924d60edcbec726dbd082a9e497c9` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_42_settings_scraper.png` | `36755` | `05d7ab31ed3451435f04fc743e0227b532a7cddfe113a5703720ba0df9ef482e` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_43_desktop_760_centered_dialog.png` | `48304` | `1a74702d12679b1d75f4df330b4b98b7274659d029d659893ff33a508c81b31b` |
| `docs/qa/assets/stage-295-windows-acceptance/rel_44_desktop_min_640x480.png` | `30240` | `5892137b026fd72671c81e47c4487ccddb111d747867b504eecf3486e75873bc` |

---

## 7. Acceptance Criteria Checklist (`#158`)

- [x] `docs/qa/stage-295-windows-acceptance.md` committed and bound to exact commit SHA `715a8d3c6f520b94b0f01272af3a3100fc7207de`, linking [stage-295-substitutability-drills.md](stage-295-substitutability-drills.md) and all 58 real Windows screenshots with 64-char SHA-256 digests.
- [ ] Layer 1 automated hard gates & loopback E2E 100% PASS (`814/814`), **BUT** Layer 2 **FAILS** due to pre-existing **P0 #1** (`EchoDatabase.inMemory()` data loss across restart), **P1 #2** (`import_center_view.dart:190` raw `showDialog` breaking iPhone bottom Sheet), and unexecuted §2.3 `NOT_RUN_GUI / PARTIAL` sub-items.
- [x] External environment gaps honestly graded `ENV_BLOCKED`; CI `flutter build ios --release --no-codesign` green (`BUILD_ONLY PASS`, `run 51816163331`, unsigned IPA `17860678036`); all 6 iOS physical gates honestly marked `NOT_RUN` and handed off to `#159` (`F1-19`).

**Merge / Close Decision**: Keep **#158 `OPEN`**. Do **not** merge acceptance as PASS or close `#158` until P0 #1, P1 #2, and §2.3 `NOT_RUN_GUI` gaps are resolved and re-verified on a fresh commit SHA.
