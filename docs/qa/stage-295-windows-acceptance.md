# Stage 2.95 F1-18 — Windows Three-Layer Acceptance Evidence Package & CI Unsigned iOS Build

- **Issue**: [#158](https://github.com/blackSnack/Fresa/issues/158) (`F1-18: Windows 三层留痕验收证据包与 CI iOS 未签名构建`)
- **Parent Spec**: [#138](https://github.com/blackSnack/Fresa/issues/138) (`docs/specs/stage-2.95-f1-architecture-and-cross-platform.md`, decisions [#126 §1–§3](https://github.com/blackSnack/Fresa/issues/126))
- **Upstream Fixes Re-verified**:
  - PR [#202](https://github.com/blackSnack/Fresa/pull/202) (`#171` F2-04) -> merged `01ddfbc3299e15eb1120823c8a0ebb197beda35c` (Round 2)
  - PR [#203](https://github.com/blackSnack/Fresa/pull/203) (`#145` P0 split-DB persistence fix) -> merged `d1a84afa00bf55426a9b6a80fec624d148bb6ac4` (Round 2)
  - PR [#204](https://github.com/blackSnack/Fresa/pull/204) (`#143` P1 `showEchoModal` incl. `apps/echo_app/lib/src/series_cover_scraper_dialog.dart:30`) -> merged `c17f7d0efb1eaab71d8dfe405b2c2e62e3a88671` (Round 2)
  - PR [#206](https://github.com/blackSnack/Fresa/pull/206) (`#152` P2 #11 libmpv gain filter & P2 #12 cross-media track leak) -> merged `90191b25fd6ccba031d92ebb7a625be3c1043d77` (Round 3)
  - PR [#207](https://github.com/blackSnack/Fresa/pull/207) (`#205` P2 #3 narrow `字幕流` pill overlap & P2 #4 unsubtitled 3-action guide) -> merged `ec8614065db6d56960f033c605b1248de4cb981b` (Round 3)
  - PR [#210](https://github.com/blackSnack/Fresa/pull/210) (`#208` P3 #5 Track Manager 5-language registry picker) -> merged `509a4c9e352792ae3015c7c85feb0731e4392dc9` (Round 5)
  - PR [#211](https://github.com/blackSnack/Fresa/pull/211) (`#209` P3 #13 Dictation `_poolEmpty` entry refresh) -> merged `e6f7b4858c5bdd900bbfb7580a17ba5875cfcafc` (Round 5)
  - PR [#213](https://github.com/blackSnack/Fresa/pull/213) (`#212` / `#209` `DictationSessionController`, `_startSession`/Summary cross-library guards & `saveDictationAttemptAtomically`) -> merged `14942320c9b293d6166862651ab829005be64f06` (Round 6)
- **Production Code Modified by This PR**: **NONE** (docs and screenshot evidence only; temporary `main_qa_isolated.dart` entrypoint and R5 `_qa_start_session_isolation_probe_test.dart` fixture used solely during isolated Windows runs and deleted before commit)
- **Round 6 Tested Commit SHA (Current)**: `14942320c9b293d6166862651ab829005be64f06` (`origin/master`, master CI run [`51900889278`](https://github.com/blackSnack/Fresa/actions/runs/51900889278) — 4/4 `success`)
- **Historical Round 5 Tested Commit SHA**: `e6f7b4858c5bdd900bbfb7580a17ba5875cfcafc` (master CI run [`51879330260`](https://github.com/blackSnack/Fresa/actions/runs/51879330260) — 4/4 `success`)
- **Historical Round 3 & 4 Tested Commit SHA**: `ec8614065db6d56960f033c605b1248de4cb981b` (master CI run [`51859827568`](https://github.com/blackSnack/Fresa/actions/runs/51859827568) — 4/4 `success`)
- **Historical Round 2 Tested Commit SHA**: `c17f7d0efb1eaab71d8dfe405b2c2e62e3a88671` (master CI run [`51840928521`](https://github.com/blackSnack/Fresa/actions/runs/51840928521) — 4/4 `success`)
- **Historical Round 1 Tested Commit SHA**: `715a8d3c` (master CI run `51816163331`)
- **Follow-Up Fix Issues**:
  - **All 7 Verified (`5` already `CLOSED`; `#209` & `#212` close upon PR #201 merge)**: [#145](https://github.com/blackSnack/Fresa/issues/145), [#143](https://github.com/blackSnack/Fresa/issues/143), [#152](https://github.com/blackSnack/Fresa/issues/152), [#205](https://github.com/blackSnack/Fresa/issues/205), [#208](https://github.com/blackSnack/Fresa/issues/208) (`CLOSED`), [#209](https://github.com/blackSnack/Fresa/issues/209), [#212](https://github.com/blackSnack/Fresa/issues/212) (`FIXED / PASS`, pending close with PR #201 merge) — **zero open P0/P1/P2/functional blockers**.
- **PR #201 Status**: **Ready for Merge** (after PR #201 4/4 CI green and two-axis review PASS; closes `#209`, `#212`, and `#158`; do **not** start `#159`).
- **Overall Milestone Verdict on `14942320`**: **`Windows 已验收 / 待 iOS 真机统一验收`** — all L1 automated gates (`927/927`), loopback E2E, and L2 Windows Release + Debug verifications pass (`207` archived PNGs; Debug 4+1 viewport matrix carried from R3–R5; `0` overflow; zero real DB pollution); external `ENV_BLOCKED` & 6 physical iOS gates (`#159`) remain honestly `ENV_BLOCKED` / `NOT_RUN`.
  - **Layer 1 (Automated Hard Gates & Loopback E2E)**: **PASS** (`924` CI passed + `3` CI-skipped tests **all passed locally on real Windows host** = **`927/927` passing**: `879` melos CI + `3` local Windows host + `40` `arch_guard_test` + `5` `echo_backend`; `26/26` zero-waiver AST rules `0 violations`, `365` Dart files, `23` pubspecs; `verify_fixtures.ps1` `0 failures` carried from R2)
  - **Layer 2 (Windows Release + Debug Live Verification)**:
    - **P0 #1 (`#145` / PR #203)**: **FIXED / PASS** (Round 2 `c17f7d0e`: `DIFF_COUNT=0` across 3 SQLite DBs + 5 CAS files on Release cold restart)
    - **P1 #2 (`#143` / PR #204)**: **FIXED / PASS** (Round 2 `c17f7d0e`: 6/6 bottom rounded Sheets on `iPhone 390×844`, `skip_intro_outro_dialog.dart:136` centered per `#120`, cold-start `--dart-define`, `0` overflow logs)
    - **P2 #11 & P2 #12 (`#152` / PR #206)**: **FIXED / PASS** (Round 3 `ec861406`: Release GUI `+2 dB` / `重置 0 dB` / `-2 dB` / active playback `00:01.867` / switch to `Ep1` -> **zero** `AVFilterGraph`/`,alimiter` toast; SQLite `media_audio_track_settings` after rapid switch `clip_test_dual_audio` -> `dialogue_no_subtitles` contains **only** `Track 1`; real Windows `libmpv-2.dll` test **`2/2` PASS** — re-verified `2/2` on `14942320`)
    - **P2 #3 & P2 #4 (`#205` / PR #207)**: **FIXED / PASS** (Round 3 `ec861406`: Debug `760×720`, `iPad 竖 768×1024`, `iPad 横 1024×768`, `iPad Slide Over 375×1024` all show `字幕流` pill cleanly docked and tapping opens `同步字幕流` modal; `dialogue_no_subtitles.mp4` shows inline 3-action guide and all 3 buttons invoke real existing callbacks; `主轨` label reads `本地外挂字幕`; `0` overflow logs)
    - **Round 4 Closure (`ec861406`, `round4_ec86140/`)**: **PASS** — all 3 iPad presets completed across **5/5 tabs + modal + fullscreen** (`0` overflow logs), desktop min **`640×480`** re-verified, **magnetic clipper drag** (`已吸附句尾` at `00:03.800`), and **Dictation Zen Mode** `Shift`-EN physical `VK_SPACE` + loose grading (`i` == `I`, `nights` == `night's`, `100%` first-try!). See §2.6 for exact unrun/API-only reasons.
    - **Round 5 (`e6f7b485`, `round5_e6f7b48/`)**: **`#208` PASS** (Release `1280×800` primary & secondary tracks + `智能翻译` honest unconfigured-provider toast; Debug `760×720`, `640×480`, `iPhone 竖 390×844` bottom Sheet, `iPad Slide Over 375×1024` — all 5 languages `英语 | 西班牙语 | 日语 | 中文 | 韩语` cleanly rendered & selectable, `0` overflow logs); `#209` entry refresh PASS; Alex `_startSession` probe uncovered pre-existing race (`#212`).
    - **Round 6 (`14942320`, `round6_1494232/`)**: **`#209` & `#212` FIXED / PASS** — local Windows test runs green (`dictation_session_guards_test` + `controller` + `pool_refresh`: **`36/36`**, `storage_integration_test`: **`12/12`**, real `libmpv-2.dll`: **`2/2`**, real `winmm`: **`8/8`**) covering Probe A/B/C, `EN→JA→EN` round-trip, retry & post-commit lost-ACK immutable replay, atomic `saveDictationAttemptAtomically`, and Summary cross-library protection; live isolated Release (`r6_rel_01`–`08`) confirmed empty→clip→ready, `en→zh→en` switch, live Zen launch (`1 / 6`), **cross-library Summary block** (`当前学习语库已切换，未将原会话错词收入闪卡`), matching `en` save (`已将 morning 收入闪卡`), and SQLite isolation (`study_zh.sqlite` all `0`). *(Non-blocking P3 observations **#6, #8–#10, #14–#18** remain deferred; **#7** did not reproduce on `clip_test_opus`.)*
  - **Layer 3 (External Env & iOS Status)**: Real LAN SMB/WebDAV storage server hardware, external API Keys & acoustic ear/mic checks **`ENV_BLOCKED`**; CI `flutter build ios --release --no-codesign` **`BUILD_ONLY PASS`** (`run 51900889278`, job `160469019572`, artifact `echo-speak-dev-ios-unsigned`, `id: 17894064253`, `32,826,550 B`); all 6 physical iOS/iPadOS hardware gates **`NOT_RUN（待用户 iOS 真机统一验收）`** (handed off to `#159` — **do NOT start `#159`**)
- **Substitutability Drills Reference**: [stage-295-substitutability-drills.md](stage-295-substitutability-drills.md) (Drill 1 `drill/issue156-ffmpeg-timeline` @ `f74d37f3`; Drill 2 Spike `spike/issue156-mf-playback` @ `aa90af5a`, sealed and **never merged**)

---

## Test Environment & Isolation

- **OS**: Microsoft Windows 11 (`windows-x64`, `zh-CN`, primary monitor `1920×1080` @ `96 DPI`, scale `1.0`)
- **Active IME**: `zh-Hans-CN` Microsoft Pinyin
- **Visual Studio Toolchain**: `D:\vs2019` (built via temporary `subst R:` to stay under Windows 260-char `MAX_PATH`; unmapped afterward)
- **Round 2 Data Isolation (Zero Contact With Real `%APPDATA%\app.echospeak`)**:
  - `path_provider_windows` `2.2.1` resolves `SHGetKnownFolderPath(FOLDERID_RoamingAppData)` directly, so overriding `$env:APPDATA` does not isolate data.
  - Round 2 used a temporary, uncommitted `apps/echo_app/lib/main_qa_isolated.dart` (identical to `main.dart`, only substituting `getApplicationSupportDirectory()` with `Directory(const String.fromEnvironment('ECHO_QA_DATA_DIR'))`, fail-fast if empty) plus process-level `TEMP`/`TMP` redirected into the scratch directory.
  - Exported diagnostic log (`r1_16f`, unarchived local scratch capture) also landed inside `isolated_data\exported_logs\`, proving full path isolation.
  - Post-QA metadata comparison of real `%APPDATA%\app.echospeak\echo_app` confirmed **zero files added, removed, or modified** (all SQLite timestamps unchanged: `echo_speak.sqlite` `2026-12-24T17:59:01.5243977Z`, `en_core_dict.sqlite` `2026-12-21T16:51:11.5671037Z`, `global.sqlite` / `study_en.sqlite` `2026-12-25T17:51:56Z`–`17:52:44Z`, identical to pre-run baseline).
  - `main_qa_isolated.dart` was deleted, `subst R: /d` was unmapped, and 4 Flutter-regenerated registrant files were restored via `git checkout --`.
- **Round 6 Windows Release Binary (`14942320`)**:
  - Release (`flutter build windows --release -t lib/main_qa_isolated.dart --dart-define=ECHO_QA_DATA_DIR=<retest_r6\isolated_data_rel>`, `134.7s`): `297,984 B`, SHA-256 `a74480d7af7393db01d6bd572303d32d537403c49a13ea4e9151c77359bbb115`
  - Bundled `libmpv-2.dll`: `29,764,622 B`, SHA-256 `d5f0694b08c124e785d858d00082f3e3b158dd9138bfc48c0382bf1eb443a5fc` (used directly for local `mpv_audio_filter_real_libmpv_test.dart` `2/2`)
  - *(Debug was not rebuilt in Round 6; R3/R4/R5 Debug 4+1 viewport evidence carries forward. Note: PR #213 added one conditional Zen-mode retry hint — `SizedBox(height: 10)` + `Text('上次提交待确认，请点击「下一句 →」重放原记录', key: ValueKey('dictation_pending_retry_hint'))` in `dictation_view.dart` — covered by `dictation_session_guards_test.dart` widget tests rather than a live Debug screenshot in Round 6.)*
  - **Round 6 Real `%APPDATA%\app.echospeak\echo_app` Isolation Check**: post-QA metadata listing (zero content reads) matched pre-run baseline verbatim across every file, size, and `LastWriteTimeUtc`. Temporary `main_qa_isolated.dart` deleted, `subst R: /d` unmapped, 4 Flutter-regenerated registrant files restored via `git checkout --`, zero stray `echo_app` processes, and clean `check_architecture.dart` confirmed `365` Dart files / `0 violations` matching CI `51900889278`.
- **Round 5 Windows Binaries (`e6f7b485`)**:
  - Release (`flutter build windows --release -t lib/main_qa_isolated.dart --dart-define=ECHO_QA_DATA_DIR=<retest_r5\isolated_data_rel>`, `124.1s`): `297,984 B`, SHA-256 `81a7833e43918fb8c5cedf6f6cb07b7a425dbf0c8d2176e956cdb278cfc7705d`
  - Bundled `libmpv-2.dll`: `29,764,622 B`, SHA-256 `d5f0694b08c124e785d858d00082f3e3b158dd9138bfc48c0382bf1eb443a5fc` (used directly to run `mpv_audio_filter_real_libmpv_test.dart` locally)
  - Debug (`flutter build windows --debug --no-pub -t lib/main_qa_isolated.dart --dart-define=ECHO_QA_DATA_DIR=<retest_r5\isolated_data_dbg>`, `115.3s`): `1,213,952 B`, SHA-256 `2080d13c526b4d48621c6efa7f9561266fb1a172e8c4fb652973272b1e004ae0`
  - **Round 5 Real `%APPDATA%\app.echospeak\echo_app` Isolation Check**: post-QA metadata listing (zero content reads) matched pre-run baseline verbatim across every file, size, and `LastWriteTimeUtc`; exported diagnostic log also landed inside `retest_r5\isolated_data_rel\exported_logs\`. Temporary `main_qa_isolated.dart` and `_qa_start_session_isolation_probe_test.dart` deleted, `subst R: /d` unmapped, 4 Flutter-regenerated registrant files restored via `git checkout --`, zero stray `echo_app` processes.
- **Round 3 Windows Release Binary (`ec861406`)**:
  - Built via `flutter build windows --release -t lib/main_qa_isolated.dart --dart-define=ECHO_QA_DATA_DIR=<retest_v3\isolated_data>` (`74.0s`)
  - Size: `297,984 B`
  - SHA-256: `63f07c7288227eb8d4a0de727a0d750dc4efb247984d1bdf9bc4bcc5baec2546`
  - Bundled `libmpv-2.dll`: `29,764,622 B` (used directly to run `adapter_media/test/mpv_audio_filter_real_libmpv_test.dart` locally)
- **Round 2 Windows Release Binary (`c17f7d0e`)**:
  - Built via `flutter build windows --release --no-pub --target=lib/main_qa_isolated.dart --dart-define=ECHO_QA_DATA_DIR=<isolated_data>`
  - Size: `297,984 B`
  - SHA-256: `712d6af7f77e5ecefccaeb7bacc29ed3dfd752b949ddb97e8d1e00f70037f3a3`
- **Round 1 Windows Release Binary (`715a8d3c`)**:
  - Size: `297,984 B`
  - SHA-256: `6fc8860ca6ba090b717fd4885278a2d1c008d20e07f807a49a343f51b037aa18`
- **Round 3 Real `%APPDATA%\app.echospeak\echo_app` Isolation Check**:
  - Post-QA metadata listing (zero content reads) matched the pre-run baseline documented above verbatim across every file, size, and `LastWriteTimeUtc`. Temporary `main_qa_isolated.dart` deleted, `subst R: /d` unmapped, 4 Flutter-regenerated registrant files restored via `git checkout --`, zero stray `echo_app` processes.
- **Round 2 Isolated Fixtures (`retest_v2/fixtures/`)**: `CaseA/` (`dialogue_short.mp4` + `.en.srt` + `.zh.srt`), `CaseB/` (`dialogue_no_subtitles.mp4`), `CaseC/`, `CaseD/` (`Ep1`, `Ep2`, `Ep10`, `Extras/Trailer`), `CaseE/` (`podcast_dialogue.m4a` + `.en.srt` + `.zh.srt`), `codecs/` (`clip_test_opus.mkv`, `clip_test_flac.mkv`, `clip_test_dual_audio.mkv` + `.en.srt`), `webdav_root/` (`webdav_lesson.mp4` + `.en.srt`), `zh_sample/` (`zh_isolation_demo.mp4` + `.zh.srt`), local loopback WebDAV/RSS/Stream server on `http://127.0.0.1:18080/` (`qa_user` / `qa_pass_123`).

---

## Summary Comparison Matrix (Round 1 `715a8d3c` vs Round 2 `c17f7d0e` vs Round 3/4 `ec861406` vs Round 5 `e6f7b485` vs Round 6 `14942320`)

| Layer / Ticket | Item | R1 (`715a8d3c`) | R2 (`c17f7d0e`) | R3 (`ec861406`) | R5 (`e6f7b485`) | R6 (`14942320`) | Evidence / Note |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :--- |
| **L1** | Zero-waiver AST guard (`tool/check_architecture.dart`) | **PASS** (`348`) | **PASS** (`360`) | **PASS** (`361`) | **PASS** (`362`) | **PASS** (`365`) | `0 violations (26 enabled rules, 0 pending ratchet rules, 365 Dart files, 23 pubspecs scanned)` |
| **L1** | AST guard fixtures (`tool/arch_guard_test.dart`) | **PASS** (`40/40`) | **PASS** (`40/40`) | **PASS** (`40/40`) | **PASS** (`40/40`) | **PASS** (`40/40`) | CI `51900889278` job `160463843003` |
| **L1** | Full unit & widget suite (`melos run test:unit`) | **PASS** (`769`) | **PASS** (`824`) | **PASS** (`836+3`) | **PASS** (`853+3`) | **PASS** (`879+3`) | CI skipped `2` real `libmpv` + `1` `winmm`; **all 3 passed locally on Windows** (`882/882`) |
| **L1** | Backend gateway (`apps/echo_backend` Vitest) | **PASS** (`5/5`) | **PASS** (`5/5`) | **PASS** (`5/5`) | **PASS** (`5/5`) | **PASS** (`5/5`) | CI `51900889278` job `160463842787` (`924` CI + `3` host = **`927/927`**) |
| **L1** | Loopback E2E + Case A–E fixtures | **PASS** | **PASS** | **PASS** | **PASS** | **PASS** | `adapter_sources` `39/39` (CI `51900889278`); `verify_fixtures.ps1` `0 failure(s)` (R2) |
| **L2 / `#145`** | **P0 #1** Release cold-restart persistence | **FAIL** | **FIXED / PASS** | **PASS** | **PASS** | **PASS** (carried) | R2 `DIFF_COUNT=0`; R5 Debug resumed Release `isolated_data_dbg` |
| **L2 / `#143`** | **P1 #2** `iPhone 390×844` bottom Sheet & 4+1 matrix | **FAIL** | **FIXED / PASS** | **PASS** | **PASS** | **PASS** (carried) | R2 6/6 bottom Sheets + `skip_intro_outro_dialog` centered (`#120`) + `--dart-define` cold start |
| **L2 / `#152`** | **P2 #11** libmpv gain filter (`+2`/`0`/`-2` dB, switch) | — | **FAIL** | **FIXED / PASS** | **PASS** (`2/2`) | **PASS** (host `2/2`) | R3 zero error toast + R6 real `libmpv-2.dll` `2/2` PASS |
| **L2 / `#152`** | **P2 #12** Quick-switch audio track leak | — | **FAIL** | **FIXED / PASS** | **PASS** | **PASS** (carried) | R3 SQLite `dialogue_no_subtitles` has **only** `Track 1` |
| **L2 / `#205`** | **P2 #3** Narrow/tablet `字幕流` pill overlap | **FAIL** | **FAIL** | **FIXED / PASS** | **PASS** | **PASS** (carried) | R3 4 viewports + R5 `760×720`/`375×1024` clear & `0` overflow |
| **L2 / `#205`** | **P2 #4** Unsubtitled 3-action guide & `主轨` label | **FAIL** | **FAIL** | **FIXED / PASS** | **PASS** | **PASS** (carried) | R3 Debug all 3 real callbacks + canonical `本地外挂字幕` |
| **L2 / `#208`** | **P3 #5** Track Manager 5-language registry picker | — | — | **FAIL** | **FIXED / PASS** | **PASS** (carried) | R5 Release primary/secondary + `智能翻译` + Debug `760`/`640`/`390`/`375` (`0` overflow) |
| **L2 / `#209` / `#212`** | **P3 #13** Dictation refresh, `_startSession` & Summary guards | — | **FAIL** | **FAIL** | **HOLD** (`#212`) | **FIXED / PASS** | R6 `36/36` dictation + `12/12` storage + live `r6_rel_01`–`08` (cross-lib block + SQLite `zh=0`) |
| **L3** | Real LAN SMB/WebDAV storage server & external API Keys | **`ENV_BLOCKED`** | **`ENV_BLOCKED`** | **`ENV_BLOCKED`** | **`ENV_BLOCKED`** | **`ENV_BLOCKED`** | No separate LAN SMB/WebDAV host or `TMDB`/`OPENSUBTITLES`/`OPENAI` keys |
| **L3** | CI `flutter build ios --release --no-codesign` | **`BUILD_ONLY PASS`** (`51816163331`) | **`BUILD_ONLY PASS`** (`51840928521`) | **`BUILD_ONLY PASS`** (`51859827568`) | **`BUILD_ONLY PASS`** (`51879330260`) | **`BUILD_ONLY PASS`** (`51900889278`) | Artifact `echo-speak-dev-ios-unsigned` (`id: 17894064253`, `32,826,550 B`; unsigned build check only) |
| **L3 / `#159`** | Physical iOS / iPadOS 6 hardware gates | **`NOT_RUN`** | **`NOT_RUN`** | **`NOT_RUN`** | **`NOT_RUN`** | **`NOT_RUN`** | Deferred human scope (`#159` not started) |

---

## 1. Layer 1 — Automated Hard Gates & Loopback E2E (`14942320`, Historical R1–R5 Included)

### 1.1 Per-Package Unit & Widget Test Counts (CI Runs `51840928521`, `51859827568`, `51879330260` & [`51900889278`](https://github.com/blackSnack/Fresa/actions/runs/51900889278))

Parsed directly from CI `verify` job [`160463843003`](https://github.com/blackSnack/Fresa/actions/runs/51900889278/job/160463843003) (`14942320`), plus `dart test tool/arch_guard_test.dart` and `verify-backend` job [`160463842787`](https://github.com/blackSnack/Fresa/actions/runs/51900889278/job/160463842787):

| Package | R1 (`715a8d3c`) | R2 (`c17f7d0e`) | R3 (`ec861406`) | R5 (`e6f7b485`) | R6 (`14942320`) | R5→R6 Delta |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `adapter_media` | 7 | 7 | 8 *(+2 host)* | 8 *(+2 host)* | 8 *(+2 host)* | 0 |
| `adapter_providers` | 16 | 16 | 16 | 16 | 16 | 0 |
| `adapter_sources` | 39 | 39 | 39 | 39 | 39 | 0 |
| `adapter_storage` | 101 | 101 | 101 | 101 | 102 | +1 *(PR #213)* |
| `core_database` | 8 | 8 | 8 | 8 | 8 | 0 |
| `core_foundation` | 64 | 64 | 64 | 64 | 64 | 0 |
| `core_style` | 13 | 14 | 14 | 14 | 14 | 0 |
| `echo_app` | 101 | 111 | 111 *(+1 host)* | 111 *(+1 host)* | 111 *(+1 host)* | 0 |
| `engine_audio_shadow` | 23 | 23 | 23 | 23 | 23 | 0 |
| `engine_language` | 49 | 49 | 49 | 49 | 49 | 0 |
| `engine_library` | 10 | 10 | 10 | 10 | 10 | 0 |
| `engine_media` | 21 | 21 | 21 | 21 | 21 | 0 |
| `engine_playback` | 11 | 11 | 11 | 11 | 11 | 0 |
| `engine_srs` | 13 | 13 | 13 | 13 | 13 | 0 |
| `engine_subtitle` | 48 | 48 | 48 | 48 | 48 | 0 |
| `engine_sync` | 14 | 14 | 14 | 14 | 14 | 0 |
| `engine_vfs` | 8 | 8 | 8 | 8 | 8 | 0 |
| `feature_dictation` | 37 | 37 | 37 | 48 | 73 | +25 *(PR #213)* |
| `feature_flashcards` | 10 | 10 | 10 | 10 | 10 | 0 |
| `feature_import` | 19 | 35 | 35 | 35 | 35 | 0 |
| `feature_library` | 19 | 22 | 22 | 22 | 22 | 0 |
| `feature_player` | 116 | 132 | 143 | 149 | 149 | 0 |
| `feature_settings` | 22 | 31 | 31 | 31 | 31 | 0 |
| **Melos Subtotal (23 packages)** | **769** | **824** | **836 (+3 host)** | **853 (+3 host)** | **879 (+3 host)** | **+26 CI** |
| `tool/arch_guard_test.dart` | **40** | **40** | **40** | **40** | **40** | **0** |
| `apps/echo_backend` (`vitest run`) | **5** | **5** | **5** | **5** | **5** | **0** |
| **Grand Total** | **814** | **869** | **881 (+3 = 884)** | **898 (+3 = 901)** | **924 (+3 = 927)** | **+26 CI** |

Local check on clean `14942320` (after deleting temporary `main_qa_isolated.dart`) matched CI `51900889278`: `AST architecture guard passed: 0 violations (26 enabled rules, 0 pending ratchet rules, 365 Dart files, 23 pubspecs scanned).`

### 1.2 Static Audit of `showDialog` (`#143` / PR #204)

`git grep -n "showDialog" -- packages/ apps/echo_app/lib/` returned **0** unintended production call sites:
- `packages/core_style/lib/src/echo_modal.dart:76` (the centralized helper itself)
- `packages/feature_player/lib/src/ui/skip_intro_outro_dialog.dart:136` (explicitly centered by `#120` ruling)
- Test-only widget identifiers in `packages/feature_player/test/online_subtitle_search_dialog_test.dart`

### 1.3 Master CI Artifacts (`14942320`, Run [`51900889278`](https://github.com/blackSnack/Fresa/actions/runs/51900889278))

- `verify` (`160463843003`): `success` (`05:08:10Z`→`05:23:23Z`) — AST guard `0 violations` (`26` enabled rules, `0` pending ratchet rules, `365` Dart files, `23` pubspecs); `tool/arch_guard_test.dart` **`40/40`**; `melos exec flutter test` **`879 passed, 3 skipped`** (`adapter_storage` `102` [+1], `feature_dictation` `73` [+25], `adapter_media` `8 passed, 2 skipped`, `echo_app` `111 passed, 1 skipped`; all other 19 packages unchanged).
- **Local Windows Host Clearance of All 3 CI-Skipped Tests + `#212`/`#209` Suites** (on `14942320`):
  - `packages/adapter_media/test/mpv_audio_filter_real_libmpv_test.dart` (with `PATH` prepended with freshly built `Release\libmpv-2.dll`, `29,764,622 B`, SHA-256 `d5f0694b…`): **`+2: All tests passed!`**
  - `apps/echo_app/test/dictation_sfx_player_test.dart` (real Windows `winmm` `waveOut` pool): **`+8: All tests passed!`** (clears the 1 CI-skipped `winmm` test; `924 + 3 = 927/927`).
  - `packages/feature_dictation/test/{dictation_session_guards_test,dictation_session_controller_test,dictation_pool_refresh_test}.dart`: **`+36: All tests passed!`**
  - `packages/adapter_storage/test/storage_integration_test.dart`: **`+12: All tests passed!`**
- `verify-backend` (`160463842787`): `success` (`tsc --noEmit` + `vitest run`: `5/5` passed).
- `build-windows` (`160469019458`): `success`, artifact `echo-speak-dev-windows-x64` (`id: 17893969091`, `50,411,896 B`, created `2026-12-26T05:28:05Z`).
- `build-ios` (`160469019572`): `BUILD_ONLY PASS`, artifact `echo-speak-dev-ios-unsigned` (`id: 17894064253`, `32,826,550 B`, created `2026-12-26T05:30:53Z`).

**Historical Round 5 Master CI Artifacts (`e6f7b485`, Run [`51879330260`](https://github.com/blackSnack/Fresa/actions/runs/51879330260))**:

- `verify` (`160394767062`): `success` (`01:44:47Z`→`01:56:09Z`) — AST guard `0 violations` (`26` enabled rules, `0` pending ratchet rules, `362` Dart files, `23` pubspecs); `tool/arch_guard_test.dart` **`40/40`**; `melos exec flutter test` **`853 passed, 3 skipped`** (`feature_dictation` `48` [+11 PR #211], `feature_player` `149` [+6 PR #210], `adapter_media` `8 passed, 2 skipped`, `echo_app` `111 passed, 1 skipped`; all other 19 packages unchanged).
- **Local Windows Host Clearance of All 3 CI-Skipped Tests** (on `e6f7b485`):
  - `packages/adapter_media/test/mpv_audio_filter_real_libmpv_test.dart` (with `PATH` prepended with freshly built `Release\libmpv-2.dll`, `29,764,622 B`, SHA-256 `d5f0694b…`): **`+2: All tests passed!`**
  - `apps/echo_app/test/dictation_sfx_player_test.dart` (real Windows `winmm` `waveOut` pool): **`+8: All tests passed!`** (clears the 1 CI-skipped `winmm` test; `898 + 3 = 901/901`).
- `verify-backend` (`160394765660`): `success` (`tsc --noEmit` + `vitest run`: `5/5` passed).
- `build-windows` (`160398596830`): `success`, artifact `echo-speak-dev-windows-x64` (`id: 17884903344`, `50,407,495 B`, created `2026-12-26T02:01:13Z`).
- `build-ios` (`160398596734`): `BUILD_ONLY PASS`, artifact `echo-speak-dev-ios-unsigned` (`id: 17886245745`, `32,828,028 B`, created `2026-12-26T02:09:06Z`).

**Historical Round 3 Master CI Artifacts (`ec861406`, Run [`51859827568`](https://github.com/blackSnack/Fresa/actions/runs/51859827568))**:

- `verify` (`160331958601`): `success` — AST guard `0 violations` (`26` enabled rules, `0` pending ratchet rules, `361` Dart files, `23` pubspecs); `tool/arch_guard_test.dart` **`40/40`**; `melos exec flutter test` **`836 passed, 3 skipped`** (`adapter_media` `8 passed, 2 skipped` [+1 passed, +2 real `libmpv`]; `feature_player` `143 passed` [+11 from PR #207]; `echo_app` `111 passed, 1 skipped`; all other 20 packages unchanged from Round 2).
- **Local Windows Host Clearance of All 3 CI-Skipped Tests** (on `ec861406`):
  - `packages/adapter_media/test/mpv_audio_filter_real_libmpv_test.dart` (with `PATH` prepended with built `Release\libmpv-2.dll`, `29,764,622 B`): **`+2: All tests passed!`** (`real libmpv accepts MpvAudioFilterBuilder gain settings with zero AVFilterGraph errors and accurate dB output`; `real libmpv resets gain cleanly across sequential loads on one handle and bounds hot peaks`).
  - `apps/echo_app/test/dictation_sfx_player_test.dart` (real Windows `winmm` `waveOut` pool): **`+8: All tests passed!`** (incl. `DictationSfxPlayer real Windows winmm waveOut pool handles rapid silent writes and voice stealing`).
- `verify-backend` (`160331958969`): `success` (`vitest run`: `5/5` passed).
- `build-windows` (`160337075031`): `success`, artifact `echo-speak-dev-windows-x64` (`id: 17878058579`, `50,400,003 B`, created `2026-12-25T23:07:30Z`).
- `build-ios` (`160337074980`): `BUILD_ONLY PASS`, artifact `echo-speak-dev-ios-unsigned` (`id: 17877683767`, `32,825,504 B`, created `2026-12-25T23:08:41Z`).
- *(Note on prior master run `51855743210` for `90191b25`: initial `verify` attempt failed on unrelated flaky SQLite Seek test `blind_gloss_pre_analysis_storage_test.dart`; re-run completed `success` at `2026-12-25T22:52:11Z`. Latest `ec861406` run `51859827568` passed 4/4 on first attempt.)*

**Historical Round 2 Master CI Artifacts (`c17f7d0e`, Run `51840928521`)**:

- `verify` (`160271264743`): `success`
- `verify-backend` (`160271265171`): `success`
- `build-windows` (`160276335351`): `success`, artifact `echo-speak-dev-windows-x64` (`id: 17870807943`, `50,393,404 B`, created `2026-12-25T20:23:39Z`)
- `build-ios` (`160276335375`): `BUILD_ONLY PASS`, artifact `echo-speak-dev-ios-unsigned` (`id: 17870971510`, `32,815,042 B`, created `2026-12-25T20:29:48Z`)

### 1.4 Loopback E2E, Scenario Fixtures & 9-Dimension Substitutability Matrix

- **Scenario Fixtures (`tool/fixtures/verify_fixtures.ps1`)** — re-run directly on `c17f7d0e`: **`RESULT: 0 failure(s)`** (`effects_bilingual.ass`, `styled.vtt`, `timed.lrc`, `gbk.srt` CP936, `shift_jis.srt` CP932, `CaseD` `Ep1`/`Ep2`/`Ep10`/`Extras\Trailer` pairs).
- **Loopback E2E & `#158` Specialist Regressions (green in CI `51900889278`)**:
  - `adapter_sources` (`39/39`): `live_webdav_e2e_test.dart` (401 auth rejection, SSRF block when `allowPrivateNetwork: false`, Range byte-slice match, sidecar `.en.srt` download) and `live_rss_and_stream_e2e_test.dart` (SSRF block by default, subscribe/dedupe, deleted-connection `来源不可用`, Range/404 direct stream probe).
  - Multi-DB background Isolate + WAL concurrency: `packages/adapter_storage/test/cross_library_background_task_e2e_test.dart`, `apps/echo_app/test/background_task_cross_switch_test.dart`, `packages/adapter_storage/test/multi_library_isolation_146_test.dart`.
  - Verify-before-switch rollback: `apps/echo_app/test/study_library_switch_test.dart`.
  - Single-transaction Smart Delete + `asset_blob_refs` cleanup: `packages/adapter_storage/test/atomic_clip_commit_test.dart`, `packages/adapter_storage/test/storage_integration_test.dart`.
  - D24 / UUIDv4 regression: `packages/adapter_storage/test/d24_task_writeback_test.dart`, `packages/core_foundation/test/library_entities_test.dart`, `packages/adapter_storage/test/mapper_roundtrip_test.dart`.
- **9-Dimension Substitutability Matrix** (contract tests green in CI `51900889278`; Windows real drills linked via [stage-295-substitutability-drills.md](stage-295-substitutability-drills.md)):
  1. 6th Language Pack (`fr`) — `synthetic_language_pack_substitutability_test.dart`
  2. Subtitle Search Provider — `provider_substitutability_test.dart` #1
  3. Subtitle Translation Provider — `provider_substitutability_test.dart` #2 (zero backfill)
  4. Cover Scraper Provider — `provider_substitutability_test.dart` #3
  5. Playback Transport & Render Surface — `TransportMediaEngineBridge` + sealed Spike `aa90af5a`
  6. Frame Thumbnailer — `MediaKitFrameThumbnailAdapter` + sealed Drill 1 `f74d37f3`
  7. Audio Extractor — `PlatformAudioExtractionAdapter`
  8. Clip Timeline / Snap Strategy — `clip_timeline_strategy_test.dart` + sealed Drill 1 `f74d37f3`
  9. Review Scheduler (`ReviewSchedulerPort`) — `srs_substitutability_contract_test.dart`

---

## 2. Layer 2 — Windows Live Verification (Rounds 2–6)

### 2.1 Release Cold-Restart Persistence Proof (`#145` / PR #203 — **FIXED / PASS**)

Using the exact same Release `echo_app.exe` (`297,984 B`, SHA-256 `712d6af7f77e5ecefccaeb7bacc29ed3dfd752b949ddb97e8d1e00f70037f3a3`) against `isolated_data`:

1. **Before Cold Restart (`before_restart.json`)** — after onboarding, hot skin switch to `京都纸墨`, local/series/WebDAV imports, Opus clip extraction, manual `gate` flashcard, `忘记` review, Smart Delete (`仅移除原资源，保留学习记录`), `CaseD` `应用到整个剧集`, dual-audio track switch + delay/gain, Dictation Zen session, `en → zh` switch + `zh_isolation_demo` import + `zh → en` switch, cache cleanup, and global WebDAV connection deletion:
   - `global.sqlite` (`4,096 B` + `259,592 B` WAL): `app_settings=7` (`app.onboardingCompleted=true`, `app.styleId="kyoto"`), `language_level_mirrors=2` (`en`/`A1`, `zh`/`HSK1`), `remote_connections=0`, `service_provider_instances=7`, `service_secrets=0`.
   - `study_en.sqlite` (`262,144 B`): `media_items=8`, `media_containers=1` (`CaseD`), `clips=1` (`is_source_detached=1`), `flashcards=2` (`clip` `lapses=1, fsrs_stability=0.35` + `word` `gate`), `review_logs=1` (`source_module='flashcard', rating=1`), `dictation_items=2` (`intensive` + `mistake`), `subtitle_bindings=7`, `subtitle_payloads=6`, `subtitle_fts=23`, `asset_blobs=11`, `asset_blob_refs=22`, `media_audio_track_settings=5`.
   - `study_zh.sqlite` (`262,144 B`): `media_items=1` (`zh_isolation_demo`, `8,021 ms`), `subtitle_bindings=1` (`primary_target`, `zh`), `subtitle_payloads=1`, `subtitle_fts=2`, `flashcards=0`, `clips=0`, `dictation_items=0`, `asset_blobs=1`, `asset_blob_refs=2`.
   - `PersistentAssets/`: **5 CAS files** — `en/23/237afa65...m4a` (`33,679 B`) + 4 `.jpg` covers (`43,970 B`, `117,721 B`, `120,013 B`, `118,377 B`).
2. **Cold Restart (`r2_01`–`r2_06` & `after_restart.json`)**:
   - Skipped onboarding completely and landed directly on Library with **`京都纸墨`** skin (`r2_01_cold_restart_landing.png`).
   - All 6 `en` Library cards persisted, including `webdav_lesson` displaying red **`来源不可用`** badge (`r2_01`, `r2_04`).
   - Detached `clip` flashcard (`r2_03`) and `gate` word card (`r2_05`) persisted.
   - Switching `en → zh` displayed persisted `zh_isolation_demo` (`r2_06_zh_library_persisted.png`).
   - SQLite field spot-checks after restart:
     - `clips`: `('01a2aef0-ac9f-7d07-bff7-4d32be7d88ef', 1, '237afa65dbf132ddd35077085f97774e3b6b2f6b6d51e1b09f704412d96bbb79')`
     - `clip_test_dual_audio`: `selected_audio_track_id = '2'`, `track_settings = [('1', 0, 0, 'English 440Hz'), ('2', 100, 2, 'Japanese 880Hz')]`
     - `CaseD`: `[('Ep1', 0, 10000), ('Ep2', 0, 10000), ('Ep10', 0, 10000)]`
     - `review_logs`: `[('flashcard', 1)]`
     - `flashcards`: `[('clip', 'Hold on, the gate is open.', 1, 0.35), ('word', 'gate', 0, 0.0)]`
   - **Automated Comparison Result**: **`DIFF_COUNT= 0`** (all table row counts across 3 DBs and all 5 CAS SHA-256 digests matched identically before vs after restart).

### 2.2 Release Functional Verification Checklist (6 Product Domains, 9 Rows)

| Domain | Round 2 Live Result | Key Evidence |
| :--- | :--- | :--- |
| **Onboarding & Skin** | **PASS** — 3-step onboarding + hot switch to `京都纸墨` persisted across cold restart | `r1_01`, `r1_02b`, `r1_02c`, `r2_01` |
| **CaseD Series Import** | **PASS** — non-recursive (`Extras/Trailer` excluded), natural sort `#1 Ep1 -> #2 Ep2 -> #3 Ep10`, duplicate series name blocked (`已存在同名剧集，请修改名称`, `完成导入` disabled) | `r1_04b`, `r1_04c`, `r1_05a` |
| **Opus Clip + Smart Delete + Detached Playback** | **PASS** — `clip_test_opus.mkv` (libopus) extracted via `libmpv → MF` to `33,679 B` `.m4a` CAS file with 3 independent `asset_blob_refs` (`clip`/`flashcard`/`dictation`); Smart Delete defaulted to `仅移除原资源，保留学习记录`, left source MKV intact on disk, set `is_source_detached=1`, and offline audio playback toggled cleanly into playing state (`||`) with zero error toast | `r1_06b`, `r1_06c`, `r1_06g`, `r1_17a`, `r1_18d` |
| **Dual Audio + Skip Series** | **PARTIAL (2 NEW P2s)** — level-1 detects `English 440Hz` / `Japanese 880Hz` cleanly; level-2 saves `delay_ms=100, gain_db=2` and `selected_audio_track_id='2'`; `应用到整个剧集` confirmation propagates `skip_outro_ms=10000` to `Ep1`/`Ep2`/`Ep10`. **Defects**: **P2 #11** (`gain_db=+2` emits `AVFilterGraph` toast `,alimiter=...`), **P2 #12** (quick switch leaked dual-audio track rows onto `dialogue_no_subtitles`) | `r1_10e`, `r1_10g`, `r1_11d`, `r1_11e`, `r1_11f` |
| **Shadowing Mic Button** | **UI PASS / Acoustic `ENV_BLOCKED`** — tapping mic toggled live terracotta recording state (`•••`) without crash; real voice waveform quality requires human speech | `r1_10h`, `r1_14g` |
| **WebDAV Loopback & SSRF** | **PASS** — Basic Auth loopback `http://127.0.0.1:18080/dav/` connected, encrypted credential blob stored in `global.sqlite` (`auth_encrypted`), imported `webdav_lesson.mp4` + matched `.en.srt`; deleting global connection showed multi-language warning and marked `webdav_lesson` `来源不可用` (persisted across restart). RSS (`127.0.0.1:18080/feed.xml`) & Stream URL (`127.0.0.1:18080/stream/sample.mp4`) both blocked live with `已拦截私有或受限网段地址（127.0.0.1）` | `r1_12f`, `r1_12h`, `r1_12i`, `r1_13b`, `r1_13d`, `r1_18a`, `r1_18b`, `r2_04` |
| **Dictation Zen Mode** | **PASS w/ P3 #13** — Zen Mode launched `1 / 10`, hid all nav, hint button revealed `o` in slot 2, `Enter` graded error red, `...` toggled `逐词即时 | 整句盲打` and `0.75x | 1.0x`, early exit summarized `本轮已提前结束` with `on + 收入闪卡`. (Note: **P3 #13** stale empty hint `暂无可用听写素材` appeared on entry prior to clicking `开始`; synthetic `SendUnicode` space does not trigger physical Space slot-advance — use VK tests manually.) | `r1_08a`, `r1_08b`, `r1_08f`, `r1_08g`, `r1_08i`, `r1_08l`, `r1_08m`, `r1_14d` |
| **Flashcards & Language Isolation** | **PASS w/ P3 #15** — `忘记` on detached `clip` card created `review_logs` (`rating=1`), updated FSRS (`lapses=1`, `stability=0.35`), and inserted `dictation_items` (`source_kind='mistake'`); `en → zh` created `study_zh.sqlite` (`zh_isolation_demo` only, `0` flashcards), `zh → en` preserved all `en` items without `zh` leakage; `本地缓存清理` executed cleanly and preserved `33,679 B` `.m4a` *(Stage 2.95 baseline intentionally ships 3-button bottom bar `简单`/`翻转`/`忘记` + top-right `...` per `#124 Q7` / `#126 §1.2`, deferring `AGENTS.md` §3's 5-control bar)* | `r1_09d`, `r1_14f`, `r1_16i`, `r1_16l`, `r1_16m`, `r1_16n`, `r2_03`, `r2_05`, `r2_06` |
| **Settings / Relay / Diagnostics** | **PASS w/ P3 #8** — Release zero-compiles Debug `诊断`; Relay pairing modal renders minimalist Orca QR + 6-digit code with zero sync schema jargon (still displays static placeholder `Alex` / `iPhone 16 Pro` / `iPad Pro` / `842 916`); accidental `发送日志` also verified log export stayed inside `isolated_data\exported_logs\` | `r1_14f`, `r1_14g`, `r1_15a` |

### 2.3 Debug 4+1 Device Identity Matrix & `#143` Bottom Sheet Verification (`c17f7d0e`)

Debug stdout/stderr logs (`debug_stdout.log`, `debug_stderr.log`, `dd_stdout.log`, `dd_stderr.log`) recorded **`0` `RenderFlex overflow` / `FlutterError` / exceptions**.

| Preset / Check | Effective `DeviceClass` | Nav Skeleton | Modal Form | Overflow | Evidence |
| :--- | :--- | :--- | :--- | :---: | :--- |
| `iPhone 竖 390×844` (runtime) | `windows · phone · portrait` | Bottom 5-Tab (**PASS**) | **6/6 Bottom Rounded Sheets PASS**: `在线视频链接` (`d10`, fixes Round 1 `dbg_08`), `添加 WebDAV 连接` (`d11`), `Relay 跨端配对` (`d13`), **`刮削剧集封面` (`apps/echo_app/lib/src/series_cover_scraper_dialog.dart:30`, `d15`)**, `轨道管理` (`d18`), `清理本地缓存` (`d19c`); **`跳过片头片尾` stayed centered per `#120` (`d17`)** | 0 | `d03`, `d06`–`d18`, `d19c` |
| `iPhone 竖 390×844` **cold-start `--dart-define`** | `windows · phone · portrait` | Bottom 5-Tab Library directly on boot (**PASS**, 6 persisted cards, `京都纸墨`) | — | 0 | `d30_coldstart_dartdefine_iphone.png` |
| `iPad 竖 768×1024` | `windows · tablet · portrait` | Bottom 5-Tab (**PASS**, `资料库`/`导入`/`闪卡` captured; note P2 #3 pill visible in `d21`) | Centered Dialog | 0 | `d20`–`d23` |
| `iPad 横 1024×768` | `windows · tablet · landscape` | Left Sidebar `208px` (**PASS**; note P2 #3 pill visible in `d25`) | **Centered Dialog PASS** (`d27`) | 0 | `d24`–`d27` |
| `iPad Slide Over 375×1024` | `windows · tablet · portrait` | Bottom 5-Tab preserved (**PASS**; note P2 #3 pill visible in `d29`) | Centered Dialog | 0 | `d28`–`d29` |
| `桌面` (`1280×800` / `760×720`) | `windows · desktop · landscape` | Left Sidebar -> Icon Rail (**PASS**; P2 #3 overlap still reproduces at `760×720`) | Centered Dialog (**PASS**) | 0 | `r1_06f`, `r2_01` |

### 2.4 Supplemental Local Isolated Windows QA (`c17f7d0e`) — Closed / Remaining Matrix

**Completed locally in supplemental isolated Windows run (`s02d`–`s06`)**:
- **`clip_test_flac.mkv` (FLAC) → `libmpv → MF` AAC clip extraction**: **PASS** (`s02d_flac_clipper_zoomed.png`, `s02e_flac_clip_committed.png`) — extracted `33,672 B` `PersistentAssets/en/f7/f75414362de6b1a949a84e528a9ada108cdc902353c6ecbebea5c32d61cea59e.m4a` with exact SHA-256 disk match and all 3 independent `asset_blob_refs` (`clip`, `flashcard`, `dictation`). Clipper zoom `-`/`+` slider adjusted cleanly (`s02d`).
- **6 Dictation SFX configuration page**: **UI PASS** (`s03_dictation_sfx_6sets.png`) — all 6 sets (`01 轻柔`–`06 机械/低频`), volume slider, `试听当前组合`, and `自由混搭` rendered cleanly (acoustic speaker audition remains human-ear check / `ENV_BLOCKED`).
- **Live Microsoft Pinyin IME composition guard in Zen Mode**: **PASS** (`s04f_zen_after_vk_space.png`) — active Chinese Pinyin IME typing `a` + physical `Space` composed `啊` inside slot 1 (`D啊b_`) without prematurely advancing the slot or submitting.
- **3-step Replay Onboarding (`重新播放新手引导`)**: **PASS** (`s05b_replay_onboarding_1.png`, `s05e_after_replay_onboarding.png`) — walked all 3 steps back to Profile with **`app.onboardingCompleted='true'`** and zero data loss (`EN_MEDIA=9`, `EN_CLIPS=2`, `EN_FLASHCARDS=3`, `dictation.sfx` restored enabled).
- **`iPhone 竖 390×844` portrait fullscreen (`ECHO_DEBUG_FORM_FACTOR=iphone_portrait`)**: **PASS** (`s06_iphone_fullscreen_framed.png`, cropped strictly to the `422×876` centered app viewport to exclude an unrelated OS desktop toast outside the app window; `S24_DBG_OVERFLOW=0`).
- **Corrections (not missing GUI tests)**:
  - **`postponeCard`**: API/repository-only (`adapter_storage` unit tests green); no UI caller exists in `feature_flashcards` (consistent with V7's 3-button bottom bar).
  - **`字幕` card type creation**: blocked in UI solely by pre-existing known stub [#137](https://github.com/blackSnack/Fresa/issues/137) (`sentence_study_sheet.dart` fake toast; bookmark button toggles favorite cue).

**Remaining unrun / non-GUI items after Round 4 closure** *(details & source citations in §2.6)*:
- **Dictation pure `en-US` OS keyboard layout (`00000409`)**: host only has `zh-Hans-CN` Microsoft Pinyin installed; Round 4 verified live Zen Mode physical `VK_SPACE` + apostrophe-stripping grading (`nights == night's`, same rule as `dont == don't`) via Microsoft Pinyin **`Shift` → English mode**.
- **RSS live subscription vs single-episode import**: loopback `127.0.0.1` is SSRF-blocked by default in production GUI (verified live `r1_13b`/`r1_13d`); subscription dedupe/delete verified by L1 `live_rss_and_stream_e2e_test.dart`.
- **Shared-download cross-library preservation (GUI)**: not GUI-reachable today (storage-API-only; see §2.6).
- **Acoustic hardware self-test**: live mic/speaker voice quality & 6-SFX ear audition remain `ENV_BLOCKED`.

---

### 2.5 Round 3 Isolated Windows Re-Verification (`ec861406`) — `#152` & `#205`

#### 2.5.1 Release `#152` Verification (P2 #11 Gain Filter & P2 #12 Cross-Media Track Leak — **FIXED / PASS**)

Using a **fresh** isolated database (`retest_v3\isolated_data`, keeping `retest_v2` untouched as historical baseline) and the fresh `ec861406` Release `echo_app.exe` (`297,984 B`, SHA-256 `63f07c7288227eb8d4a0de727a0d750dc4efb247984d1bdf9bc4bcc5baec2546`):

1. **Imported 3 clean fixtures** (`r3_rel_04_library.png`): `clip_test_dual_audio.mkv` (+ `.en.srt`), `dialogue_no_subtitles.mp4` (no subtitle), and `CaseD\Ep1.mp4` (+ `.en.srt`).
2. **P2 #12 — Rapid Switch Audio Track Isolation (`PASS`)**:
   - **Round 2 BEFORE Baseline (`retest_v2\isolated_data\study_en.sqlite`)**: `dialogue_no_subtitles` (`a85edd75-…`) contained 2 leaked rows: `('1', 0, 0, 'eng', 'English 440Hz')` and `('2', 0, 0, 'jpn', 'Japanese 880Hz')`.
   - **Round 3 AFTER (`retest_v3\isolated_data\study_en.sqlite`)**: opened `clip_test_dual_audio` (`r3_rel_06_player_dual.png`, registering `English 440Hz` & `Japanese 880Hz` under `6e1e3367-…`), then rapidly exited (`120 ms` / `180 ms`) and opened `dialogue_no_subtitles` (`r3_rel_07_after_rapid_switch.png`).
   - **SQLite Result**: `dialogue_no_subtitles` (`dfb23cf4-…`) contained **ONLY** `('1', 0, 0, null, 'Track 1')` — **zero** `English 440Hz` or `Japanese 880Hz` leaked rows.
3. **P2 #11 — Audio Gain Matrix & Cross-Media Switch (`PASS`)**:
   - Selected `Japanese 880Hz` (track `"2"`, `r3_rel_10_audio_tab.png`) and exercised `+2 dB` (`r3_rel_12_gain_plus2.png`, SQLite `gain_db = 2`), `重置` -> `0 dB` (`r3_rel_13_gain_reset0.png`, button disabled), `-2 dB` (`r3_rel_14_gain_minus2.png`), back to `+2 dB`, closed sheet and played live to `00:01.867` frame `28` (`r3_rel_15_play_plus2.png`), then switched to `Ep1` (`r3_rel_16_switch_ep1.png`).
   - **Result**: **Zero** `AVFilterGraph`, `,alimiter`, `lavfi`, `FlutterError`, or `Exception` toasts/logs across both UI captures and `rel_run1.out.log` / `rel_run1.err.log` (only expected `Cannot load nvcuda.dll`). Post-exit SQLite retained `selected_audio_track_id = '2'`, `gain_db = 2` solely under `clip_test_dual_audio`; `Ep1` had only `Track 1` (`gain_db = 0`). *(Live GUI exercised `+2/0/-2 dB`; `±20 dB` bounds and `delayMs` are covered by unit/real-`libmpv` tests plus Round 2 `delay_ms=100`.)*
   - **Stage 1 Transparency Note**: Per `packages/adapter_media/lib/src/mpv_audio_filter_builder.dart`, stock prebuilt Windows `media_kit` `libmpv` omits FFmpeg `volume`/`alimiter`/`aresample`, so `buildAudioFilterChain` returns `''` and live playback applies per-track gain via native `libmpv` `volume` (`volume-max = 250`, covering `+20 dB`). Soft-knee `0.95` peak limiting runs during native clip/PCM extraction (`media_extractor_core.cpp`); the UI slider sub-label `启用防削波保护` (`audio_track_detail_page.dart:228`) remains unchanged.
   - *(Also confirmed `轨道管理 → 主轨` (UI label for `学习语主轨`) renders canonical `本地外挂字幕` in Release: `r3_rel_09b_sub_primary_label.png`.)*

#### 2.5.2 Debug `#205` Verification (P2 #3 Four-Viewport Layout & P2 #4 Unsubtitled 3-Action Guide — **FIXED / PASS**)

Copied cleanly closed `retest_v3\isolated_data` -> `retest_v3\isolated_data_dbg` and launched fresh `ec861406` Debug `echo_app.exe` with stdout/stderr redirected to `dbg_run1.out.log` / `dbg_run1.err.log` (bonus cold-restart confirmation: `clip_test_dual_audio` resumed at `00:02.200` frame `33`):

| Check | Result | Evidence |
| :--- | :---: | :--- |
| Desktop Narrow **`760×720`** (playing + controls bar + modal) | **PASS** — `字幕流` pill docked in `Row` beside `_SubtitleStageCard`, zero overlap with video/fullscreen button; tapping opens `同步字幕流` modal with 3 cues | `r3_dbg_03`, `r3_dbg_04`, `r3_dbg_04b` |
| **`iPad 竖 768×1024`** (playing + controls bar + modal) | **PASS** — bottom 5-Tab intact, zero overlap with video/fullscreen button; tapping `字幕流` opens `同步字幕流` modal | `r3_dbg_10`, `r3_dbg_11` |
| **`iPad 横 1024×768`** (playing + controls bar) | **PASS** — left fixed sidebar intact, `字幕流` pill docked cleanly beside card, zero overlap with video/fullscreen button | `r3_dbg_13` |
| **`iPad Slide Over 375×1024`** (playing + controls bar + modal) | **PASS** — bottom 5-Tab intact, single-column stacked inspector, zero overlap with video/fullscreen button; tapping `字幕流` opens `同步字幕流` modal | `r3_dbg_15`, `r3_dbg_16` |
| `dialogue_no_subtitles.mp4` inline **3-action guide** | **PASS** — renders `本地外挂字幕`, `在线检索字幕`, `AI 生成字幕` inline | `r3_dbg_17_nosub_guide.png` |
| Click **`本地外挂字幕`** | **PASS** — opens `轨道管理` (`_openDefaultTrackManager`) | `r3_dbg_21_nosub_local_cb.png` |
| `轨道管理 → 主轨` label | **PASS** — displays canonical **`本地外挂字幕`** (`SRT / ASS / VTT`) | `r3_dbg_21b_track_mgr_primary.png` |
| Click **`在线检索字幕`** | **PASS** — opens real privacy-first `在线检索字幕` modal (`OpenSubtitles`, `暂不开启` / `同意并启用`) | `r3_dbg_22_nosub_online_cb.png` |
| Click **`AI 生成字幕`** | **PASS** — honest unavailable SnackBar **`AI 生成字幕：未安装 / 本阶段不提供`** (zero `Whisper` text, zero fake progress bar) | `r3_dbg_20_nosub_ai_cb.png` |
| Debug log audit (`dbg_run1.out.log` / `dbg_run1.err.log`) | **PASS** — **`0`** `RenderFlex overflow` / `FlutterError` / `Exception` / `AVFilterGraph` hits | Only `Impeller` info & `Cannot load nvcuda.dll` |

*(Minor non-blocking polish observation logged as **P3 #16**: the 3 inline buttons in `_EmptySubtitleGuide` render at `~15px` visual pill height on `1280×800` due to `minimumSize: Size.zero` + `tapTargetSize: MaterialTapTargetSize.shrinkWrap`, making borders hug text tightly; clickable and readable.)*

---

### 2.6 Round 4 Local Gap Closure (`ec861406`) — 3 iPad Presets, `640×480`, Magnetic Snap & Loose Dictation

Isolated Debug `echo_app.exe` built from `ec8614065db6d56960f033c605b1248de4cb981b` targeting a fresh copy of `retest_v2\isolated_data` -> `retest_v4\isolated_data` (real `%APPDATA%\app.echospeak\echo_app` untouched; verified verbatim post-exit; `ZERO_OVERFLOW_OR_ERROR` across `dbg_run1.out.log` / `dbg_run1.err.log`; `NO_STRAY_CHECK=0`).

| Check | Result | Evidence |
| :--- | :---: | :--- |
| Desktop min **`640×480`** (`ec861406`, Debug Library) | **PASS** — 2-column grid + icon rail (`A1`), `京都纸墨` skin, `0` overflow logs *(Release `640×480` stays historical R1 `rel_44`)* | `r4_01_desk_640x480_lib.png` |
| **Magnetic clipper drag & snap** (`dialogue_short`) | **PASS (cue-edge snap)** — real mouse drag on Out handle (`314->376px`) snapped cleanly to exact cue end **`00:03.800`** showing white vertical snap guide & **`已吸附句尾`** badge (`r4_04`), staying locked post-release (`r4_05`, `00:00.800 — 00:03.800`, `3.00s`); separately opened & saved cue `I did, but the river moved after last night's rain.` (`4200–7600ms`, `r4_05c`, SQLite verified). *(Note: `magnetic_clipper_panel.dart` has **no** `±150ms` stepper UI; `150` is only `MagneticSnapMath.defaultToleranceMs`, and exact `±150ms` boundary tolerance is covered by unit tests, not measured by mouse pixels.)* | `r4_03`, `r4_04`, `r4_05`, `r4_05c` |
| **Dictation Zen physical `Space` & loose grading** | **PASS (via Pinyin `Shift`-EN)** — host only has `zh-Hans-CN` Microsoft Pinyin installed (no `00000409` `en-US` layout). Toggling Pinyin **`Shift` → English mode** allowed physical `VK_SPACE` (`0x20`) to advance slots cleanly across comma `,`, matched lowercase **`i`** (`'I'`), matched missing apostrophe **`nights`** (`night's` — same apostrophe-stripping rule as `dont == don't`, though literal `dont` was not in fixtures), completed on `rain`+`Enter` (`2 / 10`), and summary reported **`1 / 10`，`一次拼对率 100%`** (`Shift` toggled back afterward) | `r4_06`, `r4_07b`, `r4_08`, `r4_08b`, `r4_10` |
| **`iPad 竖 768×1024` complete 5-Tab + modal + fullscreen** | **PASS** — R2 `d21` (`资料库`), `d22` (`导入`), `d23` (`闪卡`) + R3 `r3_dbg_10`/`11` (player + modal) + R4 **`r4_10`/`r4_10b` (`听写` summary & clean entry)**, **`r4_11` (`我的`)**, **`r4_12_ipad_p_fullscreen_cropped.png` (cropped `776×1032` fullscreen)**; `0` overflow logs | `r4_10`, `r4_10b`, `r4_11`, `r4_12_ipad_p_fullscreen_cropped.png` |
| **`iPad 横 1024×768` complete 5-Tab + modal + fullscreen** | **PASS** — R2 `d25` (`资料库`), `d26` (`导入`), `d27` (centered dialog) + R3 `r3_dbg_13` (player) + R4 **`r4_13` (`听写`)**, **`r4_14` (`闪卡`)**, **`r4_15` (`我的`)**, **`r4_16_ipad_l_fullscreen_cropped.png` (cropped `1032×776` fullscreen)**; `0` overflow logs | `r4_13`, `r4_14`, `r4_15`, `r4_16_ipad_l_fullscreen_cropped.png` |
| **`iPad Slide Over 375×1024` complete 5-Tab + modal + fullscreen** | **PASS w/ P3 #17 note** — R2 `d29` (`资料库`) + R3 `r3_dbg_15`/`16` (player + modal) + R4 **`r4_17` (`听写`)**, **`r4_18` (`闪卡`)**, **`r4_19` (`导入`)**, **`r4_20` (`我的`)**, **`r4_21_so_fullscreen_cropped.png` (cropped `382×1032` fullscreen)**; `0` overflow logs *(bottom bar scrolls horizontally when `<540px` per `fullscreen_player_overlay.dart:1839-1845`; top-left `< 退出全屏` remains visible)* | `r4_17`–`r4_20`, `r4_21_so_fullscreen_cropped.png` |
| **Cross-library shared download (GUI)** | **Not GUI-reachable (code verified)** — `upsertSharedDownloadWithRef` / `sharedDownloadRefs` have zero callers in `apps/`, `packages/feature_*/`, or `packages/adapter_sources/`; covered by L1 `packages/adapter_storage/test/storage_integration_test.dart:658` | Source grep + L1 test |

*(The 3 fullscreen screenshots `r4_12`, `r4_16`, `r4_21` were captured at `1920×1080` and cropped strictly to their centered app viewport boxes to exclude an unrelated OS notification popup outside the app window.)*

---

### 2.7 Round 5 Isolated Windows Verification (`e6f7b485`) — `#208`, `#209` & Alex `_startSession` Isolation Probe

#### 2.7.1 Release & Debug Live Verification (`#208` **PASS**, `#209` Entry Refresh **PASS**)

Fresh empty isolated DB `retest_r5\isolated_data_rel` (Release `echo_app.exe`, `81a7833e…`) copied to `retest_r5\isolated_data_dbg` (Debug `echo_app.exe`, `2080d13c…`); real `%APPDATA%\app.echospeak\echo_app` matched pre-run baseline verbatim; Debug logs reported **`ZERO_OVERFLOW_OR_ERROR`**.

| Check | Mode / Viewport | Result | Evidence |
| :--- | :--- | :---: | :--- |
| `#209` empty English pool mounts `DictationTabView` inside `IndexedStack` | Release `1280×800` | **PASS** — shows `暂无可用听写素材，去精听切片或配置题库` | `r5_rel_01_dictation_empty_initial.png` |
| `#209` import `CaseA\dialogue_short.mp4` + save clip (`Morning, Maya.`) | Release `1280×800` | **PASS** — toast `已保存切片：Morning, Maya.` (`study_en.sqlite`: `media_items=1, clips=1, flashcards=1, dictation_items=1`) | `r5_rel_02_clip_saved.png` |
| `#209` return to `听写` tab **without restart** | Release `1280×800` | **PASS** — empty hint **gone** immediately | `r5_rel_03_dictation_after_clip_no_empty_hint.png` |
| `#209` switch `en → zh` (empty `study_zh.sqlite`: all counts `0`) | Release `1280×800` | **PASS w/ P3 #18** — empty hint **appears** immediately for `zh` *(minor pre-existing label P3 #18: sidebar shows `HSK1`, center subtitle shows `中文 · A1 入门` via `dictation_view.dart:906`)* | `r5_rel_04_dictation_switched_zh_empty.png` |
| `#209` switch back `zh → en` | Release `1280×800` | **PASS** — empty hint **gone** again for `en` | `r5_rel_05_dictation_switched_back_en_ready.png` |
| `#208` `轨道管理 → 主轨` 5 languages + select `西班牙语` | Release `1280×800` | **PASS** — `英语 | 西班牙语 | 日语 | 中文 | 韩语` rendered & `西班牙语` selected cleanly | `r5_rel_06_track_mgr_5langs_en.png`, `r5_rel_07_track_mgr_es_selected.png` |
| `#208` `轨道管理 → 副轨` select `西班牙语` + click `智能翻译` | Release `1280×800` | **PASS** — `西班牙语` selected cleanly; `智能翻译` returns honest unconfigured-provider toast `端侧本地模型未安装，请先选择已启用的翻译供应商` with zero crash | `r5_rel_08_track_mgr_secondary_es.png`, `r5_rel_09_smart_translate_es.png` |
| `#208` Desktop narrow **`760×720`** | Debug | **PASS** — 5 languages single row, `字幕流` pill docked clear, `0` overflow logs | `r5_dbg_01_desk_760_5langs.png` |
| `#208` Desktop min **`640×480`** (scrolled inside modal) | Debug | **PASS** — 5 languages single row, `0` overflow logs | `r5_dbg_02_desk_640x480_5langs.png` |
| `#208` **`iPhone 竖 390×844`** bottom Sheet + select `西班牙语` | Debug | **PASS** — 5 languages single row, `西班牙语` selected cleanly, `0` overflow logs | `r5_dbg_03_iphone_390_5langs_sheet.png` |
| `#208` **`iPad Slide Over 375×1024`** centered dialog | Debug | **PASS** — 5 languages single row, `0` overflow logs | `r5_dbg_04_slideover_375_5langs.png` |

*(Release `rel_run2.err.log` & Debug `dbg_run1.err.log` contained only expected `Impeller` info & `Cannot load nvcuda.dll`. Bonus cold-restart confirmation: Debug opened Release's `isolated_data_dbg` and showed persisted `dialogue_short` immediately.)*

#### 2.7.2 Alex `_startSession` Cross-Language Stale-Result Probe (`e6f7b485` — **CONFIRMED PRE-EXISTING RACE, [#212](https://github.com/blackSnack/Fresa/issues/212)**)

Using a pure in-memory widget test fixture (`_qa_start_session_isolation_probe_test.dart`, archived to local scratch `retest_r5/logs/` and deleted before commit; zero real DB contact), holding `LearningRecordPort.listDictationItems(StudyLibraryId.en)` on a `Completer<void>`, switching `activeLib = StudyLibraryId.ja` + `dictationActiveLanguageProvider = 'ja'`, then releasing the stale `en` response (`dictation_view.dart:291-312`, `:781`, and `:882-890` all pre-existed PR #211 `ab8c7b6`):

```text
PROBE_A: activeLang=ja activeLib=ja enteredZen=true hasExitBtn=true hasEmptyHint=false
PROBE_A_FIELD_COUNT=1 has1of1=true
PROBE_A_AFTER_SUBMIT_HAS_SUMMARY=true
PROBE_A_DICTATION_WRITES=[]
PROBE_A_REVIEW_WRITES=[]
PROBE_B: activeLang=ja hintBeforeRelease=false hintAfterRelease=true
PROBE_C: activeLang=ja hasStaleSnackBar=true
```

- **Probe A (EN non-empty held -> switch JA empty -> release EN)**: **FAIL** — enters Zen mode on the stale EN item (`enteredZen=true`, `1 / 1`) while `activeLang=ja activeLib=ja`; submitting `Hello` enters Summary (`PROBE_A_AFTER_SUBMIT_HAS_SUMMARY=true`) because `dictation_view.dart:781` discards the `Err` returned by `DictationScheduler.recordAttempt`'s `_requireMatchingLibrary` guard (`dictation_scheduler.dart:443`). Direct dictation/review writes were blocked (`[]`). *(Static code-path note — not dynamically tapped in this probe: tapping `+ 收入闪卡` on Summary calls `_saveMissedWord` at `dictation_view.dart:882-890`, which reads live `dictationActiveLanguageProvider` (`'ja'`) instead of the batch item's language, so `saveMissedWordsToFlashcards` at `dictation_scheduler.dart:644` would pass `_requireMatchingLibrary('ja')` and allow an English missed word to be written into `study_ja.sqlite`.)*
- **Probe B (EN empty held -> switch JA non-empty -> release EN empty)**: **FAIL** — stale EN empty response overwrites ready JA entry (`hintBeforeRelease=false` -> `hintAfterRelease=true`), re-introducing `#209`'s stale empty hint via `_startSession`.
- **Probe C (EN error held -> switch JA -> release EN error)**: **FAIL** — stale EN error `SnackBar` pops while active language is `ja` (`hasStaleSnackBar=true`).
- **Disposition**: zero production code modified in `#158`; filed minimal independent bug issue **[#212](https://github.com/blackSnack/Fresa/issues/212)** (`bug`, `ready-for-agent`), fixed by PR [#213](https://github.com/blackSnack/Fresa/pull/213) (`14942320`) and re-verified **`PASS`** in Round 6 (§2.8).

---

### 2.8 Round 6 Final Windows Verification (`14942320`, PR [#213](https://github.com/blackSnack/Fresa/pull/213)) — `#209` & `#212` **FIXED / PASS**

#### 2.8.1 Controlled Deterministic Re-Verification on Real Windows Host (`36/36` + `12/12` + `2/2` + `8/8` PASS)

- **`packages/feature_dictation/test/dictation_session_guards_test.dart` (`20` tests) + `dictation_session_controller_test.dart` (`5` tests) + `dictation_pool_refresh_test.dart` (`11` tests)** = **`+36: All tests passed!`**:
  - Probe A (`delayed EN non-empty _startSession cannot enter Zen after switching to empty JA`), Probe B (`delayed EN empty _startSession cannot overwrite ready JA entry hint`), Probe C (`delayed EN error _startSession cannot pop stale SnackBar after switching to JA`), and `EN -> JA -> EN` generation guard round-trip.
  - `recordAttempt` cross-library / storage / reverse-order mismatch (`lang=ja, lib=en`) handling; in-flight `recordAttempt` `Ok`/`Err` after switching to `ja`; retry after `appendReviewLog` failure without double-incrementing `mistakeCount` or duplicating `review_logs`.
  - **Lost-ACK immutable outcome replay**: `post-commit lost-ack retry reuses stable attemptId`, `full-sentence lost-ack retry after editing answer to correct replays original wrong attempt without conflict`, `lost-ack retry replays original immutable attempt even when caller flips wasCorrect or elapsedMs`, and `EN -> JA -> EN round-trip after post-commit in-flight attempt replays original immutable outcome on flipped retry`.
  - **Summary cross-library protection**: `_saveMissedWord` refuses writing an EN missed word into `study_ja.sqlite` after switching to JA, refuses reverse-order mismatch (`lang=ja, lib=en`), suppresses stale SnackBar on late completion, and guards Summary replay button.
- **`packages/adapter_storage/test/storage_integration_test.dart`** = **`+12: All tests passed!`** (incl. `saveDictationAttemptAtomically rolls back dictation upsert on log failure and replays idempotently by reviewLog.id`).
- **Real Windows Host Hardware Tests**: `mpv_audio_filter_real_libmpv_test.dart` **`2/2` PASS** (against fresh R6 `Release\libmpv-2.dll`, `d5f0694b…`) and `dictation_sfx_player_test.dart` (`winmm` `waveOut`) **`8/8` PASS**.

#### 2.8.2 Isolated Windows Release Live Flow (`retest_r6\isolated_data_rel`, SHA-256 `a74480d7…`)

| Check | Result | Evidence |
| :--- | :---: | :--- |
| Fresh empty English pool mounts `DictationTabView` inside `IndexedStack` | **PASS** — `暂无可用听写素材，去精听切片或配置题库` | `r6_rel_01_dictation_empty.png` |
| Import `CaseA\dialogue_short.mp4`, save clip (`Morning, Maya.`), return to `听写` **without restart** | **PASS** — empty hint **gone** | `r6_rel_02_dictation_after_clip_ready.png` |
| Switch `en → zh` (empty `study_zh.sqlite`) | **PASS** *(pre-existing P3 #18 unchanged)* — empty hint **appears** immediately | `r6_rel_03_dictation_zh_empty.png` |
| Switch back `zh → en` round-trip | **PASS** — empty hint **gone** again | `r6_rel_04_dictation_en_ready_roundtrip.png` |
| Launch live Zen Mode (`DictationSessionController`) | **PASS** — `1 / 6` live audio/slot screen | `r6_rel_05_dictation_zen_live.png` |
| Submit empty slot -> early exit to Summary (`morning` missed) | **PASS** — `0 / 6`, `0%`, `morning` + `+ 收入闪卡` | `r6_rel_06_dictation_summary.png` |
| Switch `en → zh` while EN Summary stays mounted in `IndexedStack`, click **`+ 收入闪卡`** | **PASS** — blocked with **`当前学习语库已切换，未将原会话错词收入闪卡`** | `r6_rel_07_summary_crosslib_blocked.png` |
| Switch back `zh → en`, click **`+ 收入闪卡`** | **PASS** — saved **`已将 morning 收入闪卡`** | `r6_rel_08_summary_matching_en_saved.png` |
| SQLite post-exit isolation audit | **PASS** — `study_en.sqlite`: `media_items=1, clips=1, flashcards=2 [('en','clip','Morning, Maya.'),('en','word','morning')], dictation_items=1, review_logs=0`; `study_zh.sqlite`: all **`0`**, `cards=[]` | SQLite check |
| `rel_run1.err.log` & real `%APPDATA%\app.echospeak\echo_app` | **PASS** — only expected `Impeller` / `nvcuda.dll`; real `%APPDATA%` unchanged verbatim | Log & metadata diff |

*(Note: `review_logs=0` in the live Release flow is expected because sentence 1 was exited early before completing a sentence; atomic `review_logs` commit/rollback/lost-ACK replay is verified directly by the Windows host tests in §2.8.1.)*

---

## 3. Defects & Regression Records (Zero Production Edits in #158)

### Resolved & Re-Verified on `c17f7d0e` / `ec861406` / `e6f7b485` / `14942320`
- **P0 #1 (`#145` / PR #203) — Split-DB Persistence Across Restart**: **FIXED / PASS** (Round 2 `c17f7d0e`, §2.1, `DIFF_COUNT=0`, `r2_01`–`r2_06`). **CLOSED.**
- **P1 #2 (`#143` / PR #204) — Raw `showDialog` Breaking iPhone Bottom Sheet**: **FIXED / PASS** (Round 2 `c17f7d0e`, §1.2 & §2.3, `d10`/`d11`/`d13`/`d15`/`d17`/`d18`/`d19c`/`d27`/`d30`). **CLOSED.**
- **P2 #11 (`#152` / PR #206) — libmpv Gain Filter `AVFilterGraph: ,alimiter=...` Error**: **FIXED / PASS** (Round 3 `ec861406`, §2.5.1 + R6 real Windows `libmpv-2.dll` `2/2` PASS). **CLOSED.**
- **P2 #12 (`#152` / PR #206) — Cross-Media Audio Track List Leak on Rapid Switch**: **FIXED / PASS** (Round 3 `ec861406`, §2.5.1, `r3_rel_07` + SQLite `Track 1`-only proof). **CLOSED.**
- **P2 #3 (`#205` / PR #207) — Narrow/Tablet Floating `字幕流` Pill Overlap**: **FIXED / PASS** (Round 3 `ec861406`, §2.5.2, `r3_dbg_03`–`r3_dbg_16` across all 4 viewports + modal). **CLOSED.**
- **P2 #4 (`#205` / PR #207) — Unsubtitled 3-Action Guide & `主轨` Label Regression**: **FIXED / PASS** (Round 3 `ec861406`, §2.5.2, `r3_dbg_17`, `r3_dbg_20`–`r3_dbg_22`, `r3_rel_09b`). **CLOSED.**
- **P3 #5 (`#208` / PR #210) — Track Manager Missing `西班牙语 es`**: **FIXED / PASS** (Round 5 `e6f7b485`, §2.7.1, Release `1280×800` primary/secondary + `智能翻译`, Debug `760×720`, `640×480`, `iPhone 竖 390×844` Sheet, `iPad Slide Over 375×1024`, `0` overflow logs). **CLOSED.**
- **P3 #13 (`#209` / PR #211 + PR #213) — Dictation `_poolEmpty` Stale Inside `IndexedStack`**: **FIXED / PASS** (Round 5 + Round 6 `14942320`, §2.8, live `ClipCreatedEvent` & `en→zh→en` + Probe B fixed in `dictation_session_guards_test.dart`). **Pending close with PR #201 merge.**
- **R5 Probe (`#212` / PR #213) — Pre-existing `_startSession` Race, `recordAttempt` `Err` Discard & `_saveMissedWord` Cross-Lib Write Risk**: **FIXED / PASS** (Round 6 `14942320`, §2.8, `36/36` dictation + `12/12` storage atomic/lost-ACK replay + live Release cross-lib block `r6_rel_07` & SQLite `zh=0`). **Pending close with PR #201 merge.**

### Non-Blocking P3 Observations (Deferred, Zero Open Blockers)

| ID | Issue / Owner | Spec Classification | Disposition |
| :--- | :---: | :--- | :--- |
| **P3 #6** | Deferred / non-blocking | **Minor Icon Polish** (`AI 生成字幕` unavailable toast uses green checkmark icon) | Non-blocking observation |
| **P3 #7** | Did not reproduce | **Unconfirmed on `c17f7d0e`** (`clip_test_opus` Smart Delete counts matched `r1_06g`; not re-run on Round 1 `A Better Way`) | Monitor only |
| **P3 #8** | Out of scope (Stage 3) | **Known Static Placeholder** (`我的` / Relay modal `Alex` / `iPhone 16 Pro` / `iPad Pro` / `842 916`, live sync is Stage 3 `#4`) | Not a regression |
| **P3 #9** | By design | **Matches Written Rulings** (`echo-speak-v7-design.md:57` & `stage-295-ui-rulings.md:29` enable keyless `TVmaze`/`iTunes`; `stage-295-decoupling-and-behavior-boundaries.md` freezes `FlashcardSettingsSheet` 4 sidebar toggles) | **Not a defect** |
| **P3 #10** | Out of scope (F2-07/F3) | **Legacy Dictionary Asset** (`en_core_dict.sqlite` tags `don't` as `B2 n.`) | Handled by F2-07/F3 |
| **P3 #14** | Deferred / non-blocking | **Minor UI Polish** (`自动匹配结果` banner lingers across `en → zh` switch; import-time summary prints `未检测到语种元数据` while player detects `eng`/`jpn`) | Non-blocking observation |
| **P3 #15** | Deferred / non-blocking | **Minor Label Observation** (detached `clip` badge reads `待复习·新卡` after `忘记` because `reps=0` even though `lapses=1`) | Non-blocking observation |
| **P3 #16** | Deferred / non-blocking | **Minor Visual Polish** (`_EmptySubtitleGuide` inline buttons render at `~15px` visual pill height on `1280×800` due to `minimumSize: Size.zero` + `MaterialTapTargetSize.shrinkWrap`; clickable & readable) | Non-blocking observation |
| **P3 #17** | Deferred / non-blocking | **Minor Narrow-Viewport Note** (`iPad Slide Over 375×1024` fullscreen bottom bar uses horizontal `SingleChildScrollView` per `fullscreen_player_overlay.dart:1839-1845`, scrolling `1.00x` & bottom exit off-right while top-left `< 退出全屏` stays visible; mic circle sits snug near right subtitle edge; `0` overflow) | Non-blocking observation |
| **P3 #18** | Deferred / non-blocking | **Minor Level Label Mismatch** (`dictation_view.dart:906` binds entry center subtitle to `dictationCefrLevelProvider`, displaying `中文 · A1 入门` while sidebar header shows `中文 / HSK1`; `r5_rel_04`) | Non-blocking observation |

Out-of-scope known bug: [#137](https://github.com/blackSnack/Fresa/issues/137) (`sentence_study_sheet.dart` play button & fake add-to-flashcard toast).

---

## 4. Layer 3 — External Environment Grading & Physical iOS Hand-off

- **Real LAN SMB/WebDAV storage server hardware** (physical remote host; note UI copy strictly uses `SMB` per `AGENTS.md` §3): **`ENV_BLOCKED`** (no separate LAN SMB/WebDAV server available; loopback WebDAV verified live in Round 2 + `live_webdav_e2e_test.dart`).
- **Real External API Keys (TMDB / OpenSubtitles / Translation LLM)**: **`ENV_BLOCKED`** (keys unset; mock/contract tests green).
- **Live Voice Shadowing Acoustic Check**: **`ENV_BLOCKED`** (button recording state verified live `r1_10h`; real human speech evaluation required).
- **CI `flutter build ios --release --no-codesign` (`14942320`, Current)**: **`BUILD_ONLY PASS`** — run [`51900889278`](https://github.com/blackSnack/Fresa/actions/runs/51900889278), job `160469019572`, artifact `echo-speak-dev-ios-unsigned` (`id: 17894064253`, `32,826,550 B`, created `2026-12-26T05:30:53Z`). Unsigned build check only; does not prove signing, installability, or runtime behavior.
- *(Historical Round 5 `e6f7b485` `build-ios`: run [`51879330260`](https://github.com/blackSnack/Fresa/actions/runs/51879330260), job `160398596734`, artifact `id: 17886245745`, `32,828,028 B`, created `2026-12-26T02:09:06Z`.)*
- *(Historical Round 3 `ec861406` `build-ios`: run [`51859827568`](https://github.com/blackSnack/Fresa/actions/runs/51859827568), job `160337074980`, artifact `id: 17877683767`, `32,825,504 B`, created `2026-12-25T23:08:41Z`.)*
- *(Historical Round 2 `c17f7d0e` `build-ios`: run [`51840928521`](https://github.com/blackSnack/Fresa/actions/runs/51840928521), job `160276335375`, artifact `id: 17870971510`, `32,815,042 B`, created `2026-12-25T20:29:48Z`.)*
- **Physical iOS / iPadOS 6 Hardware Gates ([#159](https://github.com/blackSnack/Fresa/issues/159) / F1-19)** — all 6 strictly **`NOT_RUN（待用户 iOS 真机统一验收）`** (**do NOT start `#159`**):
  1. **`NOT_RUN`** — Physical iPhone (`UIUserInterfaceIdiom.phone`) bottom 5-tab + bottom Sheet + portrait fullscreen, and physical iPad (`UIUserInterfaceIdiom.pad`) portrait bottom 5-tab / landscape left sidebar / Split View & Slide Over preserving device skeleton.
  2. **`NOT_RUN`** — Security-Scoped Bookmark persistence across restarts and paired `stopAccessingSecurityScopedResource` cleanup across playback close, existence check, frame grab, clip extraction, and OSDB hash.
  3. **`NOT_RUN`** — `AVAudioSession` real routing, anti-HFP protection, call/alarm/AirPods unplug interruption handling, lock-screen/background playback toggles, and mic permission denial rollback.
  4. **`NOT_RUN`** — `AVAssetReader` real multi-track selection, delay bounds (`±10s`), gain (`±20dB`), anti-clipping extraction, and review playback without double compensation.
  5. **`NOT_RUN`** — Real LAN SMB / WebDAV authenticated streaming & seek, plus delete-connection `来源不可用` & re-link (no unauthenticated fallback).
  6. **`NOT_RUN`** — *(Conditional if F3 Phase C enables Tier-2)* Apple Core ML MLProgram + Background Assets / ODR signing, on-demand uninstall & data isolation, real-device thermal/memory/jetsam check.

---

## 5. Selected Key Round 6 (`14942320`), Round 5 (`e6f7b485`), Round 4 / Round 3 (`ec861406`) & Round 2 (`c17f7d0e`) Screenshots

![Round 6 Dictation Empty Initial (#209)](assets/stage-295-windows-acceptance/round6_1494232/r6_rel_01_dictation_empty.png)
![Round 6 Dictation After Clip No Restart (#209)](assets/stage-295-windows-acceptance/round6_1494232/r6_rel_02_dictation_after_clip_ready.png)
![Round 6 Dictation Switched to Empty Chinese (#209)](assets/stage-295-windows-acceptance/round6_1494232/r6_rel_03_dictation_zh_empty.png)
![Round 6 Dictation Round-Trip Back to English Ready (#209)](assets/stage-295-windows-acceptance/round6_1494232/r6_rel_04_dictation_en_ready_roundtrip.png)
![Round 6 Live Zen Mode 1/6 (#212)](assets/stage-295-windows-acceptance/round6_1494232/r6_rel_05_dictation_zen_live.png)
![Round 6 Summary Cross-Library Save Blocked on Chinese (#212)](assets/stage-295-windows-acceptance/round6_1494232/r6_rel_07_summary_crosslib_blocked.png)
![Round 6 Summary Matching English Save Succeeded (#212)](assets/stage-295-windows-acceptance/round6_1494232/r6_rel_08_summary_matching_en_saved.png)

![Round 5 Dictation Empty Initial (#209)](assets/stage-295-windows-acceptance/round5_e6f7b48/r5_rel_01_dictation_empty_initial.png)
![Round 5 Dictation After Clip No Empty Hint (#209)](assets/stage-295-windows-acceptance/round5_e6f7b48/r5_rel_03_dictation_after_clip_no_empty_hint.png)
![Round 5 Dictation Switched to Empty Chinese (#209 + P3 #18)](assets/stage-295-windows-acceptance/round5_e6f7b48/r5_rel_04_dictation_switched_zh_empty.png)
![Round 5 Dictation Switched Back to English Ready (#209)](assets/stage-295-windows-acceptance/round5_e6f7b48/r5_rel_05_dictation_switched_back_en_ready.png)
![Round 5 Track Manager 5 Languages Primary Spanish Selected (#208)](assets/stage-295-windows-acceptance/round5_e6f7b48/r5_rel_07_track_mgr_es_selected.png)
![Round 5 Smart Translate Spanish Unconfigured Guard (#208)](assets/stage-295-windows-acceptance/round5_e6f7b48/r5_rel_09_smart_translate_es.png)
![Round 5 Debug Narrow 760x720 5 Languages (#208)](assets/stage-295-windows-acceptance/round5_e6f7b48/r5_dbg_01_desk_760_5langs.png)
![Round 5 Debug Min 640x480 5 Languages (#208)](assets/stage-295-windows-acceptance/round5_e6f7b48/r5_dbg_02_desk_640x480_5langs.png)
![Round 5 Debug iPhone 390x844 Bottom Sheet Spanish Selected (#208)](assets/stage-295-windows-acceptance/round5_e6f7b48/r5_dbg_03_iphone_390_5langs_sheet.png)
![Round 5 Debug iPad Slide Over 375x1024 5 Languages (#208)](assets/stage-295-windows-acceptance/round5_e6f7b48/r5_dbg_04_slideover_375_5langs.png)

![Round 4 Desktop Min 640x480 Library](assets/stage-295-windows-acceptance/round4_ec86140/r4_01_desk_640x480_lib.png)
![Round 4 Magnetic Clipper Snap Active 已吸附句尾](assets/stage-295-windows-acceptance/round4_ec86140/r4_04_clip_snap_active.png)
![Round 4 Dictation Zen Loose Apostrophe nights==night's](assets/stage-295-windows-acceptance/round4_ec86140/r4_08_dictation_loose_apostrophe_pass.png)
![Round 4 iPad Portrait 768x1024 Fullscreen](assets/stage-295-windows-acceptance/round4_ec86140/r4_12_ipad_p_fullscreen_cropped.png)
![Round 4 iPad Landscape 1024x768 Fullscreen](assets/stage-295-windows-acceptance/round4_ec86140/r4_16_ipad_l_fullscreen_cropped.png)
![Round 4 iPad Slide Over 375x1024 Fullscreen](assets/stage-295-windows-acceptance/round4_ec86140/r4_21_so_fullscreen_cropped.png)

![Round 3 Gain +2 dB Adjusted (#152 P2 #11)](assets/stage-295-windows-acceptance/round3_ec86140/r3_rel_12_gain_plus2.png)
![Round 3 Active Playback at +2 dB Zero Error Toast (#152 P2 #11)](assets/stage-295-windows-acceptance/round3_ec86140/r3_rel_15_play_plus2.png)
![Round 3 Switched to Ep1 Zero Error Toast (#152 P2 #11)](assets/stage-295-windows-acceptance/round3_ec86140/r3_rel_16_switch_ep1.png)
![Round 3 Rapid Switch to dialogue_no_subtitles Zero Leak (#152 P2 #12)](assets/stage-295-windows-acceptance/round3_ec86140/r3_rel_07_after_rapid_switch.png)
![Round 3 Desktop Narrow 760x720 Playing Zero Overlap (#205 P2 #3)](assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_04b_desk_760_playing.png)
![Round 3 iPad Portrait 768x1024 Playing Zero Overlap (#205 P2 #3)](assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_10_ipad_portrait_player.png)
![Round 3 iPad Landscape 1024x768 Playing Zero Overlap (#205 P2 #3)](assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_13_ipad_land_player.png)
![Round 3 iPad Slide Over 375x1024 Playing Zero Overlap (#205 P2 #3)](assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_15_slide_over_player.png)
![Round 3 AI Subtitle Honest Unavailable SnackBar (#205 P2 #4)](assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_20_nosub_ai_cb.png)
![Round 3 Local Subtitle Callback Opens Track Manager (#205 P2 #4)](assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_21_nosub_local_cb.png)
![Round 3 Primary Track Canonical Label 本地外挂字幕 (#205 P2 #4)](assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_21b_track_mgr_primary.png)
![Round 3 Online Subtitle Callback Opens Privacy Consent Modal (#205 P2 #4)](assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_22_nosub_online_cb.png)

![Round 2 Cold Restart Landing Persisted](assets/stage-295-windows-acceptance/round2_c17f7d0/r2_01_cold_restart_landing.png)
![Round 2 WebDAV Source Unavailable Persisted](assets/stage-295-windows-acceptance/round2_c17f7d0/r2_04_webdav_unavailable_persisted.png)
![Round 2 Detached Clip Playing Offline](assets/stage-295-windows-acceptance/round2_c17f7d0/r1_18d_detached_clip_playing.png)
![Round 2 Chinese Library Persisted](assets/stage-295-windows-acceptance/round2_c17f7d0/r2_06_zh_library_persisted.png)
![Round 2 iPhone Online Video Bottom Sheet (Fixed P1 #2)](assets/stage-295-windows-acceptance/round2_c17f7d0/d10_iphone_sheet_stream_url.png)
![Round 2 iPhone Series Cover Scraper Bottom Sheet](assets/stage-295-windows-acceptance/round2_c17f7d0/d15_iphone_sheet_series_cover_scraper.png)
![Round 2 iPhone Skip Intro/Outro Centered (#120)](assets/stage-295-windows-acceptance/round2_c17f7d0/d17_iphone_skip_intro_centered.png)
![Round 2 Cold-Start dart-define iphone_portrait](assets/stage-295-windows-acceptance/round2_c17f7d0/d30_coldstart_dartdefine_iphone.png)
![Round 2 AVFilterGraph alimiter Defect (Historical P2 #11)](assets/stage-295-windows-acceptance/round2_c17f7d0/r1_11d_ep1_player_menu.png)
![Round 2 Narrow 760 Overlap (Historical P2 #3)](assets/stage-295-windows-acceptance/round2_c17f7d0/r1_06f_p2_3_narrow_760_c17f7d0.png)

---

## 6. Archived Screenshots Manifest

### 6.1 Round 6 (`14942320`) — 8 Files, SHA-256

| File | Bytes | SHA-256 |
| :--- | ---: | :--- |
| `docs/qa/assets/stage-295-windows-acceptance/round6_1494232/r6_rel_01_dictation_empty.png` | `21927` | `359ed1113c85bf94f1a05bec261a6f4e6130da6a314420cf49d5672a6fc4d859` |
| `docs/qa/assets/stage-295-windows-acceptance/round6_1494232/r6_rel_02_dictation_after_clip_ready.png` | `21970` | `3941cd896966fb4f824ead492261514ea8c3099847afd84d318e4a247a939ddc` |
| `docs/qa/assets/stage-295-windows-acceptance/round6_1494232/r6_rel_03_dictation_zh_empty.png` | `23568` | `6ca7c641059958a8f2ddefb83dff3f2f15fc66ace68404332000619b3fbf2088` |
| `docs/qa/assets/stage-295-windows-acceptance/round6_1494232/r6_rel_04_dictation_en_ready_roundtrip.png` | `20758` | `4d886eda8dda2c7c7cd92a4e33a805b5df82aafcb477f962bb46c41290d94d18` |
| `docs/qa/assets/stage-295-windows-acceptance/round6_1494232/r6_rel_05_dictation_zen_live.png` | `10442` | `7f7dd0b0d356251fddc8918ecc4a03c1c3b3270f0e00c549bf3de1c0a7124059` |
| `docs/qa/assets/stage-295-windows-acceptance/round6_1494232/r6_rel_06_dictation_summary.png` | `23868` | `fd5c91a4131211668b49f3097944ce49e1460aac0f51e165cc4153f33fef4aa7` |
| `docs/qa/assets/stage-295-windows-acceptance/round6_1494232/r6_rel_07_summary_crosslib_blocked.png` | `24739` | `e3fb14ecd3076696f6ba12dcf2812c78bb470d08681b34f8e78f12b50db6f012` |
| `docs/qa/assets/stage-295-windows-acceptance/round6_1494232/r6_rel_08_summary_matching_en_saved.png` | `24015` | `2fd73c414772c608242de7e0c39a0381eb1980bbf9e54b739eafe120da63ec2f` |

### 6.2 Round 5 (`e6f7b485`) — 13 Files, SHA-256

| File | Bytes | SHA-256 |
| :--- | ---: | :--- |
| `docs/qa/assets/stage-295-windows-acceptance/round5_e6f7b48/r5_dbg_01_desk_760_5langs.png` | `40131` | `c66aafcfb22730bd824a1b09abb8f9f7a79365c363732d5d3ed86813c57852a4` |
| `docs/qa/assets/stage-295-windows-acceptance/round5_e6f7b48/r5_dbg_02_desk_640x480_5langs.png` | `23842` | `c201b51d904e0da9af30e102c078fadc8da675bb348649ecee97aba68c0a101c` |
| `docs/qa/assets/stage-295-windows-acceptance/round5_e6f7b48/r5_dbg_03_iphone_390_5langs_sheet.png` | `39575` | `5765dccece0b21a0d8bcd4fd525c3b84afe295e2d3bd58380b74a633210b99a3` |
| `docs/qa/assets/stage-295-windows-acceptance/round5_e6f7b48/r5_dbg_04_slideover_375_5langs.png` | `51466` | `6aa9d12fa4b2d6494297ff68ca2dfff28f84513b0024e31e2a52bd6a8b4f401d` |
| `docs/qa/assets/stage-295-windows-acceptance/round5_e6f7b48/r5_rel_01_dictation_empty_initial.png` | `21859` | `0ac425093d3d45f112ba885adc0e6cbef09135760946e16b550be38c1be6bd95` |
| `docs/qa/assets/stage-295-windows-acceptance/round5_e6f7b48/r5_rel_02_clip_saved.png` | `89043` | `b6e7f333bb08b09240525bfd08dc3048354025c4469457815912591cbe1eeeff` |
| `docs/qa/assets/stage-295-windows-acceptance/round5_e6f7b48/r5_rel_03_dictation_after_clip_no_empty_hint.png` | `21996` | `116ec032cd3a0ab750b0e492ada729cce11b7f17925f7029471e9b01c37f6c26` |
| `docs/qa/assets/stage-295-windows-acceptance/round5_e6f7b48/r5_rel_04_dictation_switched_zh_empty.png` | `22170` | `f01b4d3a1f0fa5c4b25bccab12a4c1f9451cf5485b23ff28eb54dd338a69102b` |
| `docs/qa/assets/stage-295-windows-acceptance/round5_e6f7b48/r5_rel_05_dictation_switched_back_en_ready.png` | `20030` | `3b736ded6bbbad125e5e5745339b65197a606a9916e28b31bdea30a8f73742c8` |
| `docs/qa/assets/stage-295-windows-acceptance/round5_e6f7b48/r5_rel_06_track_mgr_5langs_en.png` | `72880` | `69b4d9a41c6a11ed154ebdad1606a3fcfc917523e8c8ca067f8cd7df1e4d0cc5` |
| `docs/qa/assets/stage-295-windows-acceptance/round5_e6f7b48/r5_rel_07_track_mgr_es_selected.png` | `73009` | `9fe6bbaa1403900833368fb307699532991507868f079eb8d4f116d9f143b3ae` |
| `docs/qa/assets/stage-295-windows-acceptance/round5_e6f7b48/r5_rel_08_track_mgr_secondary_es.png` | `73872` | `98cff1e72d39c3c17b66585eeb26dfb356b2de6f48ab2bcaa80863ce23e4147e` |
| `docs/qa/assets/stage-295-windows-acceptance/round5_e6f7b48/r5_rel_09_smart_translate_es.png` | `77591` | `dd8b5346712aab8b742445bb6511ae07cb11877329922ca009c84c763f606fe4` |

### 6.3 Round 4 (`ec861406`) — 22 Files, SHA-256

| File | Bytes | SHA-256 |
| :--- | ---: | :--- |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_01_desk_640x480_lib.png` | `75911` | `5eaafe9bd2a150f7ed41d39858866249801f1cf7bf554771ae13f505160fa8c6` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_03_dialogue_short_clipper.png` | `90096` | `8639a27efc27f43529be1f1b0966636099eb4cb391dc4c4af16f91883d1877cb` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_04_clip_snap_active.png` | `99046` | `613b1ce5802f80f97e59b37de12e08651e8c3a38fe8e2808346d0cd0b3d13d7f` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_05_clip_after_drag.png` | `102579` | `1d9965c0904df9c9f39c9eb63d327c691297bb659ed0ab0f190c77e697b5b860` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_05c_trim_save_modal.png` | `96950` | `4928299c02dcd5a59725ddb2144b057cc436a356e948a3a6397d53224c669cbb` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_06_dictation_zen_start.png` | `10811` | `44a526e87cd17ad9e7e7cfe4434afd74cb785c1fba899095f80fb23123e9ac7d` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_07b_dictation_shift_en.png` | `11172` | `a67d6a5ce7ccfb5bc07b9ae36a1c333aa87b8e5de398b988ea94ddd7cb63f87f` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_08_dictation_loose_apostrophe_pass.png` | `13280` | `4592cb712e7e53ded145338ecf427788cbfddfe6e00698e6840d711e1837f79d` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_08b_dictation_sentence_completed.png` | `10682` | `7e9700eff92e678a68e0c1eb232f5fe5e70a2a48bb860efebabfbaf202630d6b` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_10_ipad_p_dictation.png` | `15599` | `07212fa652b31d075016af1df80d2aef5dc754ff1475a21d16e79637bf3a1e5b` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_10b_ipad_p_dictation_entry.png` | `16227` | `e9460214aad0d6f91da50f1269c7cab0a13b2ed2b0cc53535a21ff45a43d5d2d` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_11_ipad_p_profile.png` | `18378` | `ec0fa7cf7766f97970266897a56d7d51b7a7968e9aeb1dce48748cdb6b932afb` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_12_ipad_p_fullscreen_cropped.png` | `48699` | `734899bdf799f3461c054c0d5e688c54257e4adef60f555f56cd46047585362f` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_13_ipad_l_dictation.png` | `24429` | `1f4e7491126f78d3e9f2ba49691157eba1a0c7abc1516bffac6296a3d50217e6` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_14_ipad_l_flashcards.png` | `22038` | `599053e67646dae259391c48ebf6179c1e850abc15773fb10adfde3c874d4e4b` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_15_ipad_l_profile.png` | `27103` | `910c5c5967566ed26d6b44bcdb0d8ea8c6ee9e0f1ffb3ae974dcc8f7d643324c` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_16_ipad_l_fullscreen_cropped.png` | `65479` | `b03a06f0f21c677984bf49221186c271440c5eaebfefa7d7a5658e5886d5bbd2` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_17_so_dictation.png` | `15209` | `a5c8c35268c28ae33cfb7ed7f1b44b0ec719876511ed63a0552b1041eb3610b7` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_18_so_flashcards.png` | `14458` | `a94c5989b490ece978176e85b8eeba0e57c6ef7716d30bb127f66ca9aa1d2d11` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_19_so_import.png` | `38963` | `195fb1a248cda95c592a71954ad0e75055dfa9179768b8b5b27a3a690898b489` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_20_so_profile.png` | `18342` | `50e08e64a04edb7b874b9e31dac1a557d8eb930a676fe804eb4641fb60ff6368` |
| `docs/qa/assets/stage-295-windows-acceptance/round4_ec86140/r4_21_so_fullscreen_cropped.png` | `25823` | `c96771daaf7aed658f4eb64062867e682f64c4d90cc76660fe5234ef45367b47` |

### 6.4 Round 3 (`ec861406`) — 23 Files, SHA-256

| File | Bytes | SHA-256 |
| :--- | ---: | :--- |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_03_desk_760x720.png` | `64964` | `49e33f651378342ed58fd83ad7b8017fe14341b15e19aa133fff3c835dea4b67` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_04_desk_760_modal.png` | `33648` | `7dd28f005d7330768a0dc27892774aaa4b9804777602ee988d2b0760a375630c` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_04b_desk_760_playing.png` | `67641` | `0ee7f0024ace8d38a3a53fa5fef56720ba94d9f3c763e5e3c319d152b1952ae1` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_10_ipad_portrait_player.png` | `57506` | `055ce5ae4d5656a8fa61e8e33506d508941cb6fafa2210fb5fa966f459bd8e98` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_11_ipad_portrait_modal.png` | `52818` | `5f1dad2e9baf0e776ce9e0d0fdca9b833fd7fccca5ceb01ea571dd190d5fe77a` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_13_ipad_land_player.png` | `81069` | `40311b679b66927df820668f4d3c3fa774f58e0e965aa21a03a790e618b91181` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_15_slide_over_player.png` | `52248` | `393411695a7fb7529f41558b985c4bf98a303e61a39c21c40edb8b04f3d32a40` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_16_slide_over_modal.png` | `44976` | `4ad6a60938c95f73cf71d0be113e7ba987f2cfab3644155c0276d0528d74cb59` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_17_nosub_guide.png` | `88954` | `143ec9078a6efd57a6aea7276dae8f54d75dfecec3652652bd0588480540a674` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_20_nosub_ai_cb.png` | `88196` | `dbd01c9b4b8fa46509a087099b4b82e69c0899c3a817217cb4edbb52830eb9c0` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_21_nosub_local_cb.png` | `64497` | `9b658b095afc9d59464dc39f38d67c7686b5f49b4542e639bfc3875d41fa1f35` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_21b_track_mgr_primary.png` | `64254` | `3049a5c337c5046cbc576295bf689ce834a03f5f6c8c122d353322e1b9ad8bde` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_dbg_22_nosub_online_cb.png` | `38453` | `bf5cc0551bce1291a255bfe849af5dc200d572459ff5f752081be81bb75b5bba` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_rel_04_library.png` | `84019` | `39c02bb9b7e01e19be3cd8e0ddde7eb1fdf88840e9729ac6a9dc9a851cb1b200` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_rel_06_player_dual.png` | `151811` | `cfd9b15fd39640a421ad8ee16e1bdc5d1090ac425f55161175d0f245b0b20d69` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_rel_07_after_rapid_switch.png` | `88954` | `e1758de50c1f33adf4b02032a0b0a3f25f3bf45a75db7915ccb8ccba6692df02` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_rel_09b_sub_primary_label.png` | `81988` | `ef34d01898793399c4ce8ea7a4d11078737e33ffb7ae1a422e99256855eb0431` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_rel_10_audio_tab.png` | `97644` | `49033fe53947e0d911960f0752e194e49e0131c5e622be0864f82109bf3a9483` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_rel_12_gain_plus2.png` | `90517` | `236936a8ca584fedeedff68a1df955ad6685b96cd1c63d728a33e325dec4fd66` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_rel_13_gain_reset0.png` | `90121` | `376c6c1d956f3a3e235e35f48bf2caa9accf77fdad09262e44e0e497a99d0a3c` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_rel_14_gain_minus2.png` | `90524` | `d3caba39e5e2501e5d465eefe8c115a55ccf54d1f8e91f8fff7862af5d98609f` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_rel_15_play_plus2.png` | `164380` | `f424511fab6d115b97afcec0a414ee18afd6839bc8275b014e8c9e4c0b4eb265` |
| `docs/qa/assets/stage-295-windows-acceptance/round3_ec86140/r3_rel_16_switch_ep1.png` | `88337` | `1d431a061224564efaaca675f31892209c9432c7f15afce6e83fa9017a29d26b` |

### 6.5 Round 2 (`c17f7d0e`) — 83 Files, SHA-256

*(Note: 3 pairs share identical SHA-256 digests due to deterministic software rendering of unchanged state — `r1_17a == r2_03` (`bb94bb23…`), `r1_16l == r2_06` (`df6e624d…`), and `round2_c17f7d0/r1_01_onboarding.png == rel_01_onboarding_step1.png` (`79a6fad4…`). `s06_iphone_fullscreen_framed.png` is cropped strictly to the centered `422×876` viewport box to omit an unrelated OS notification popup outside the app window.)*

| File | Bytes | SHA-256 |
| :--- | ---: | :--- |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d01_settings_with_diag.png` | `43593` | `196b2a2dd4d9f6fdc4ad647113deab191d76c3e01ad09ae4daeedb2ff8d7f46f` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d02_diagnostics_preview.png` | `29532` | `b943a927f74ef2cb9ac80d598e1dfbde26fbdaf1da574a47b8415f0e9132a483` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d03_iphone_390_diag.png` | `27894` | `d5495430fea01c41ca34e8b825167016c2b34c95c475c0f812efc23166937471` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d06_iphone_library.png` | `106371` | `efa0612a58f25edab2c50c85cae5b7c70f533a30c2bb3476ac042bf328d3a568` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d07_iphone_dictation.png` | `18658` | `ae7a4b90c1f05c945d2da00eb8dc05fde810737711c0548947973db6de556f87` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d08_iphone_flashcards.png` | `17346` | `bcffbffb3a4dd2ff10b637b62fb84cb277a0fa786678fe422452199f79fa3061` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d09_iphone_import.png` | `50612` | `c3d8e75c85f1a021a14c9f5262601837252f5590a25f0e5ae2ca285aca77bf22` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d10_iphone_sheet_stream_url.png` | `52180` | `7fa4526554fb145b17c4a618583a42f34294d69ba05c891b5a53366a49308b0f` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d11_iphone_sheet_webdav_add.png` | `30638` | `406db714251ea177f3534d37272717f24f7d9342995e3da4f1f5096868a28668` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d12_iphone_profile_root.png` | `21976` | `1a45b55e911c31409ad18a110a7c9b2ceb34d4b7ecfd60fd1a09d965719c8953` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d13_iphone_sheet_relay.png` | `37638` | `de28f237450047f39f30279b104828503fc1ca279e0a4202940ce47393c8d866` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d14_iphone_cased_detail.png` | `33886` | `56fe619edef9d4d8038fc0ffdd5b74ff1905b1d8874e036311e5ef6ee9868164` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d15_iphone_sheet_series_cover_scraper.png` | `29221` | `a7bceb6cdf3f9cc06923e732d1e8eee34e0052f0860bf60417fd5c28b6fd1434` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d16_iphone_player_portrait.png` | `43944` | `ca5efd19a572e7de4df3602b96ffbeb763b3afe75661e7ceaaa518499091bb13` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d17_iphone_skip_intro_centered.png` | `47670` | `5be41587deab9fb1d2e737a0ab310f7ab5c7853abbef7ed221ec3207e878b47d` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d18_iphone_sheet_track_manager.png` | `38713` | `1893a30210956526dcf2d984b4a2caf5cf7570e3a2631b251cb054d51217c509` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d19c_iphone_sheet_cache_cleanup.png` | `42806` | `f57335c390e5df4948a68fe3424b364667707c99409eddb1704731a2920fcf41` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d20_ipad_portrait_diag.png` | `77533` | `6ecf470215e74fde665667ba943c21435536b9312adf4709ab4c2c53c4cd6685` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d21_ipad_portrait_library.png` | `105691` | `f3ee8974ed0a1df12238c8295b86f379dfc7710c9fa3dc4b3201293c7a3abe66` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d22_ipad_portrait_import.png` | `111506` | `59df55b6eb8b7c31fa38f1e1a2765b4117126e9c02d87ace6d14766ec0257fa5` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d23_ipad_portrait_flashcards.png` | `67713` | `fcf7fb01f6af64936df164886f7de7e61dacc4416f9e2cb1505a7739821c6487` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d24_ipad_landscape_diag.png` | `32863` | `eb93e3d585b84cdbf8685a1562e983a29f38570ab2f5e48c9b956574e8a43d72` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d25_ipad_landscape_library.png` | `55855` | `a0f9051fad01adead78f4803fc472294757bc416081c31a91cb1216b0b18fc5c` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d26_ipad_landscape_import.png` | `67000` | `6be6d958a5fa7dbcb9ac40631d2e922fd08bcc4875b6568eaca6ecfd9130d970` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d27_ipad_landscape_dialog_centered.png` | `59000` | `8f1648e8287156eb4ef3b013eab20a430090ec7c0fc9fe372a1182979f688d53` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d28_ipad_slideover_diag.png` | `56009` | `c85ccad6dce25a4ffbf743c682efc099f09c5bf52953eaa4dce8252bac3b7268` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d29_ipad_slideover_tab.png` | `77290` | `8588d2633947afd5e8f47a00886d15d23bbfc799444754970ba256b1983daeb1` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/d30_coldstart_dartdefine_iphone.png` | `105133` | `bdd6103a689b3fc22d7408a7609180c009b9056810025eb500473fab28af5bfc` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_01_onboarding.png` | `29160` | `79a6fad47a85deb00a14aac4165e5b5dabb993ad21c55ba367ea8cf7ddacaa2c` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_02b_skin_picker.png` | `27841` | `a294c99cb5ce7f103720d1fe0c46a75394593e9d03227f7df9d83a6af9ce2cab` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_02c_skin_kyoto.png` | `27027` | `452f80600bf082da61f7fc8f23e85d06019fa9614b8e7258b0e976c6dad8b8c2` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_04b_case_d_natural_sort.png` | `27427` | `367d5733f63757ad945261935b728a482a5b7032f355069f2cfa39b2ee72c466` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_04c_case_d_dup_blocked.png` | `28471` | `c89bf4b5088975057d6026fb889ae7e149bd0c27d748babf89b2d98d37408941` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_05a_cased_detail.png` | `35332` | `cd905cdf99ca75550df345094ef5be19a1a1a8108d2624cf89d7a1e9a472fa27` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_05c_p2_4_unsubtitled_c17f7d0.png` | `86477` | `99434593edb0be13c6d235e7b73e941a020a2062de39dc15bd6b3e2ca11ffd39` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_06b_opus_clipper.png` | `136660` | `396e3a4c0a50425cbe054efe65da19b9e36bec7e8de921eac6eabef71b2c6ab8` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_06c_opus_clip_saved.png` | `135823` | `001d8682b1c4c6e77fde5f2e5f106f81cbcb4aa893c685c6a91bf8393302a2e8` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_06e_word_gate_lookup.png` | `154209` | `dae15b6d3108d10991bac7f6fd137d72c6d9fd5faf743af55f8dab4c7f698c33` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_06f_p2_3_narrow_760_c17f7d0.png` | `71582` | `11ea8691378e09e4f35c3628e7b0a6d5c56c506e5e268198251e97b53b008e36` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_06g_opus_smart_delete_prompt.png` | `41972` | `2de45edd9f971b4db15fe145088ada67b77cdfe31529bb96e24b20ff9dbafd33` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_08a_dictation_entry_with_item.png` | `22283` | `4169013d6a514e08eb52a90770344281450e236b35cac72c47cb0bdf9561cd34` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_08b_dictation_zen_mode.png` | `10684` | `4220e4dcef88f3e84164d45b01ef00e442a58fe62ec144d08c9fcc38332f544d` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_08f_zen_menu.png` | `15684` | `4a69f54e128eb1ac2678fc3f48b1ad9addfa7b1742f17476c8426b38759d1cdc` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_08g_zen_hint_clicked.png` | `15698` | `dee88ddca9c01be091d90adbc4e323263cbb65fcbb57bccac15f525f3a6dc537` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_08i_zen_after_enter.png` | `16735` | `ba7dfd05271100173ec3408e69c59b88164dbbea1163eb2f4777c6d24183b8b3` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_08l_zen_blind_switched.png` | `12425` | `0cf38fa6bf0a05beeb902a2fc39eaa4ea4db005ec7abd6fddc0e14ec311a21a8` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_08m_after_zen_exit.png` | `24014` | `c711e193c0ed254bd5b2e1d174012d021038e54877f38975ae83488be5cf6a53` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_09d_flashcard_more_menu.png` | `34464` | `e21f62e391430f1c7070f0ed71187344cc4dbc6e7e2c1f074823c874cd30d95d` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_10e_audio_tracks.png` | `97826` | `b8b934d9081a83231cdb00fc30197609d41c3d0553ae0497cf877c2524d9dc00` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_10g_audio_track_adjusted.png` | `90674` | `32bfa05ff32f6db7f09269d870a743be8b32d0bc711c369733df491421e8f95f` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_10h_shadowing_mic.png` | `157199` | `4a0a73810c5dc9b645afa9923a9479f78a9dfc98d20c1d55907dbcfc48d82537` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_11d_ep1_player_menu.png` | `91074` | `b5748c18884d29022c44b059c542b8a82f889e84cf75b5e31def6d9ab9456fd6` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_11e_skip_intro_outro_dialog.png` | `77261` | `de1555342591df09bc37da29d39ae499f21fe9ee3dae93c9c56210ccff869d20` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_11f_skip_applied_series.png` | `73199` | `15bfc5ef8d4ffcea95e123fdf2553f85cbcee3a23bc48caa82ed4474f6f524b5` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_12f_webdav_test_ok.png` | `30051` | `090e6c53c07479d5548d48818f24e412adb09ebebd3a89f3df3d64b9571c9199` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_12h_webdav_browse.png` | `24046` | `6c625a6b6b369ddf1823ce195bb8b505913ef536f1dda8421b9f6f725464f12b` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_12i_webdav_imported.png` | `33561` | `9963907a78fa1f9b4d1801b960724218c50296735de351ca07f4979041a0de38` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_13b_rss_ssrf_result.png` | `21159` | `c0c15452d65a004b0ff024d527d9af6b6cd3582f3a40582c4e908d043e9a8e0f` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_13d_stream_ssrf_result.png` | `55946` | `26e02f55486e9f55c7084a98aaab0a8ece8889a65666fde2ff5d8222c05b0b53` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_14d_dictation_config.png` | `34008` | `aae3cf29efe4e9b189e78f8579ab61daf835ceea6d7a1ea4982c559e46f337e7` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_14f_cache_cleanup_dialog.png` | `43056` | `f0a294d85f593ed6579c6662478cda6e92aa8541a68c9d4411f64ca2c46d6ebf` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_14g_shadowing_devices.png` | `53074` | `1095e93f35b7ad7c154e44e8ef128088476349724388cedaa9fcd86b4592caf6` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_15a_relay_modal.png` | `40211` | `210e9329db29845a5a8f76ae1e787e2e889d2cf8c2fc3bab99081cb24ae5e802` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_16i_zh_library_empty.png` | `23896` | `78f7d6374155bfc808eafbb214aebbe6326032064a5e3a3fab7bd7696f74e1ed` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_16l_zh_library_with_demo.png` | `33684` | `df6e624dfb15af94e60483307034ef9e5daf52e3f71f3f5b324887234c132f3e` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_16m_zh_flashcards_empty.png` | `19127` | `3cffe511ac87ebaa40e3c4ad12d3b156860952c56dede8cd474afd92aad9e475` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_16n_back_to_en_library.png` | `140820` | `17ecdac1e9b39d036ae97180ae37b6ced6487f24f06b6dc6789a78c723e6a7f5` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_17a_flashcard_clip_detached.png` | `27249` | `bb94bb23e06c3855248bf3532bb99145f9e5713c7bebf2afd53f66f3b86604a6` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_18a_webdav_delete_warning.png` | `34021` | `2d1c95fb8ba02c09fe83cfba176a10f5308dc6457cf853571aa6438e6efe07f1` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_18b_webdav_source_unavailable.png` | `47227` | `6695a8df6646e96752b65ce9bd6fff814d4b0b7f96d03d56fd013abc1bb7edf3` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r1_18d_detached_clip_playing.png` | `27278` | `70cc9e89be68d1ea98d4972ecd781e33ae47fcedf6eda07c94472545c91d7d0a` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r2_01_cold_restart_landing.png` | `141132` | `e065bb5800317cfbe33df4f95376ecc21d1edf4b1b7405edcc3b9b112aa67861` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r2_03_flashcard_clip_persisted.png` | `27249` | `bb94bb23e06c3855248bf3532bb99145f9e5713c7bebf2afd53f66f3b86604a6` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r2_04_webdav_unavailable_persisted.png` | `41406` | `aa41158f03a0402be1954c782e8326dd3c907c3ea1635c6167149e66093d8eed` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r2_05_flashcard_word_gate_persisted.png` | `29061` | `7b192f39f8becb6ebad354e5e1b248a5767b2f20efdcec96b31d8b01504da73c` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/r2_06_zh_library_persisted.png` | `33684` | `df6e624dfb15af94e60483307034ef9e5daf52e3f71f3f5b324887234c132f3e` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/s02d_flac_clipper_zoomed.png` | `157722` | `59f996e360c29cd62e7c6fa7aecedee79a619519694661ea88381d280e45b02f` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/s02e_flac_clip_committed.png` | `156087` | `55d2819be6c962d003e7b9cbb11c018195e66eabf6ab6eace07b71757aa940c3` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/s03_dictation_sfx_6sets.png` | `63529` | `9201702289ee7748a7cde44024cf07091828946be7f4711905e18a01c9664dfc` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/s04f_zen_after_vk_space.png` | `11266` | `6521dd6f62b8629d1bf1de610c25b06cf68f41e68636e4db137d172483de034c` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/s05b_replay_onboarding_1.png` | `30171` | `80e327b166f57250b849309df504c00497d39e9c853dd200c7df1ee35aa69e09` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/s05e_after_replay_onboarding.png` | `24264` | `46615243410e287480c060b97a61979cc4ba44be555d5bc6abf6ba6b48affb87` |
| `docs/qa/assets/stage-295-windows-acceptance/round2_c17f7d0/s06_iphone_fullscreen_framed.png` | `35281` | `2c5d078be69170dc9b33fa1903f88eedaf5fe154f0a30a77b082650de9ac2ed1` |

### 6.6 Round 1 (`715a8d3c`, Historical HOLD Baseline) — 58 Files, SHA-256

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

## 7. Ticket Decisions & Acceptance Criteria Checklist

- [x] `#145` (PR #203): **FIXED / PASS** on `c17f7d0e` (`DIFF_COUNT=0` across 3 SQLite DBs + 5 CAS files across Release cold restart) — **CLOSED**.
- [x] `#143` (PR #204): **FIXED / PASS** on `c17f7d0e` (0 unintended `showDialog` sites; 6 live bottom Sheets incl. `apps/echo_app/lib/src/series_cover_scraper_dialog.dart:30`; `skip_intro_outro_dialog.dart:136` centered per `#120`; cold-start `--dart-define=ECHO_DEBUG_FORM_FACTOR=iphone_portrait`; 0 overflow logs) — **CLOSED**.
- [x] `#152` (PR #206): **FIXED / PASS** on `ec861406` (P2 #11 `+2`/`0`/`-2` dB + active playback `00:01.867` + switch to `Ep1` with zero `AVFilterGraph`/`,alimiter` toast; P2 #12 rapid switch `dialogue_no_subtitles` has only `Track 1` in SQLite; real Windows `libmpv-2.dll` `2/2` PASS; Stage 1 stock prebuilt limiter note disclosed) — **CLOSED**.
- [x] `#205` (PR #207): **FIXED / PASS** on `ec861406` (P2 #3 `760×720`, `768×1024`, `1024×768`, `375×1024` clear of video/fullscreen overlap + `同步字幕流` modal opens; P2 #4 inline 3-action guide all 3 real callbacks verified + `主轨` label `本地外挂字幕` in Release & Debug; `0` overflow logs) — **CLOSED**.
- [x] `#208` (PR #210): **FIXED / PASS** on `e6f7b485` (Release `1280×800` primary/secondary 5 languages + `西班牙语` selected + `智能翻译` honest unconfigured-provider toast; Debug `760×720`, `640×480`, `iPhone 竖 390×844` Sheet, `iPad Slide Over 375×1024`; `0` overflow logs) — **CLOSED**.
- [x] `#209` (PR #211 + PR #213): **FIXED / PASS** on `14942320` (live `ClipCreatedEvent` & `en→zh→en` round-trip + Probe B fixed in `dictation_session_guards_test.dart`).
- [x] `#212` (PR #213): **FIXED / PASS** on `14942320` (`36/36` dictation guards/controller/refresh + `12/12` storage atomic/lost-ACK immutable replay + live Release cross-lib Summary block `r6_rel_07` & matching `en` save `r6_rel_08` + SQLite `study_zh.sqlite` all `0`).
- [x] Evidence package archived with Round 1 (`715a8d3c`, 58 PNGs) + Round 2 (`c17f7d0e`, 83 PNGs) + Round 3 (`ec861406`, 23 PNGs) + Round 4 (`ec861406`, 22 PNGs) + Round 5 (`e6f7b485`, 13 PNGs) + Round 6 (`14942320`, 8 PNGs) = **207 PNGs**, SHA-256 manifest, `ENV_BLOCKED` grading, CI `build-ios` `BUILD_ONLY PASS` (`17894064253`), and `#159` 6 physical iOS gates marked `NOT_RUN`.
- [x] All 3 CI-skipped tests (`2` real `libmpv-2.dll` + `1` real `winmm` waveOut) cleared locally on Windows hardware (`924` CI + `3` local = **`927/927` passing**).
- [x] Round 4 local GUI closure completed: 3 iPad presets across **5/5 tabs + modal + fullscreen** (`0` overflow), desktop min `640×480`, magnetic clipper snap drag (`已吸附句尾` @ `00:03.800`), Dictation Zen Mode `Shift`-EN physical `VK_SPACE` + loose grading (`nights` == `night's`, `100%` first-try).

**Merge / Close Decision**: **Advance milestone to `Windows 已验收 / 待 iOS 真机统一验收`.** `#145`, `#143`, `#152`, `#205`, and `#208` are already `CLOSED`; upon PR #201 4/4 CI green and merge, close **`#209`**, **`#212`**, and **`#158`**. External `ENV_BLOCKED` (real LAN SMB/WebDAV hardware, external API keys, acoustic checks), shared-download storage-API-only status, SSRF loopback block, native `en-US` layout absence, non-blocking P3 #6/#8–#10/#14–#18, and `#159` 6 physical iOS gates remain honestly disclosed; do **not** start `#159`.
