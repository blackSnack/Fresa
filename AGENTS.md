# Echo Speak — AI Engineering Constitution (AGENTS.md)

## 1. Project & Platform Priority
- **Product**: Echo Speak — Local-First cross-platform language intensive listening, clipping, dictation & FSRS flashcard app.
- **Primary Targets**: Windows (Win10/11) and iOS / iPadOS (equal first-class citizens). macOS is secondary.
- **Stack**:
  - Client: Flutter 3.x + Riverpod + Drift (SQLite + FTS5) + media_kit (libmpv) + libsodium (sodium_libs).
  - Backend: Cloudflare Workers (TypeScript + Hono + Zod) + KV + Durable Objects (Hibernation WS) + R2.
- **Architecture**: Melos Modular Monolith (`apps/echo_app`, `apps/echo_backend`, `packages/core_*`, `packages/engine_*`, `packages/adapter_*`, `packages/feature_*`).

## 2. Non-Negotiable Architecture Rules
1. **Four-Layer Dependency Direction & Composition Root (ADR-0007)**:
   - **UI layer** (`feature_*/lib/src/ui/`) -> may depend ONLY on its own `application/`, `core_foundation`, and `core_style`. **FORBIDDEN**: importing `engine_*`, `adapter_*`, `core_database`, Drift, any media/network SDK, or another `feature_*` directly (use `DomainEventBus` or router).
   - **Application use-case layer** (`feature_*/lib/src/application/`) -> pure Dart orchestration (confirmations, ordering, cancellation, rollback, late-write ownership). May depend ONLY on domain ports (`engine_*`), `core_foundation` domain models, and `Result`/`CancelToken`. **FORBIDDEN**: importing `package:flutter/`, `dart:ui`, Drift, `adapter_*`, or sibling `feature_*`.
   - **Port layer** (`engine_*`) -> may depend ONLY on `core_foundation`, Dart-only `package:riverpod` (for port placeholders), and pure Dart utilities. **FORBIDDEN**: importing `core_database`, Drift, `sqlite3`, `media_kit*`, `smb_connect`, native plugins, `core_style`, Flutter UI (`flutter/*`, `dart:ui`), or other `engine_*` packages (cross-domain value types belong in `core_foundation`).
   - **Adapter layer** (`adapter_*` and platform glue in `apps/echo_app/lib/src/adapters/`) -> may depend on domain ports (`engine_*`), `core_foundation`, `core_database`, and concrete SDKs. **FORBIDDEN**: importing other `adapter_*` packages, `feature_*`, or `apps/echo_app`.
   - **Core contract package** (`core_foundation`) -> pure Dart contracts and immutable domain models only (`meta` and pure Dart stdlib). **FORBIDDEN**: Flutter, `dart:ui`, Drift, SQLite, concrete SDKs, or reverse dependencies on `engine_*`, `feature_*`, or `adapter_*`.
   - **Composition Root** (`apps/echo_app`) -> the SOLE place allowed to construct concrete adapters and override port placeholders via `ProviderScope`. Do NOT introduce a global service locator; `DomainEventBus` is for notifications only, not command invocation.
   - **Concrete Implementations** (`EchoDatabase`, `MediaKit*`, `Smb*Adapter`, `Platform*`) -> allowed ONLY inside `adapter_*`, `apps/echo_app/lib/src/adapters/`, and composition-root wiring files.
   - `core_style` -> pure 4-dimension design tokens (`EchoStyleTokens` via `ThemeExtension`): colors, radii/borders, subtitle font family, vocab highlight variant. **FORBIDDEN**: hardcoding hex colors, border widths, or `if (styleId == ...)` inside any `feature_*` widget.
2. **Table Write Ownership, Port Placeholders & Zero-Waiver Guard (ADR-0007)**:
   - **Table Write Ownership**: ONLY `adapter_storage` may perform database table writes (`insert`/`update`/`delete`/`into`/raw SQL). Drift generated row classes and database objects MUST remain confined to `adapter_storage` and `core_database`; storage port methods MUST explicitly carry `StudyLibraryId` instead of reading a global current library.
   - **Port Placeholders**: Every port `Provider` placeholder is declared alongside its port interface and MUST throw an explicit error when not overridden in `apps/echo_app`. Usable default or fallback implementations are **FORBIDDEN**.
   - **Zero-Waiver Guard**: Architecture rules are enforced with zero waivers, no baseline files, and no ignore comments; each rule turns into a hard failure in the same PR that clears its violations, backed by positive and negative fixtures.
3. **Device Identity & Platform Capability Boundary (ADR-0005)**:
   - **Device Identity**: `DeviceClass` (real OS, `DeviceFormFactor`, orientation) is a pure Dart value object in `core_foundation` produced solely by the single signal source in `apps/echo_app`. Window width MUST NEVER masquerade as device identity (allowed only for refinement tiers such as column counts, panel clamps, and sidebar full/icon-rail width variants).
   - **Platform Capabilities**: Each capability port declares its own support and returns `Result<T, EchoError>`. Device identity carries NO capability flags and no centralized capability table.
   - **Platform Check Allowlist**: `Platform.is*` / `defaultTargetPlatform` are allowed ONLY in `apps/echo_app/lib/src/platform_*.dart` and the single device-identity signal source. **FORBIDDEN** in `engine_*` and `feature_*`.
4. **Error & Async Contract**:
   - All cross-package methods return `Result<T, EchoError>` (never throw uncaught exceptions across package boundaries).
   - Long-running tasks (>300ms) MUST accept `CancelToken` and emit `Stream<TaskProgress>`.
5. **TDD Gate for Pure Logic**:
   - Before implementing parsers (SRT/ASS/VTT/encoding), CEFR lemmatization, FSRS scheduling, loose dictation grading, or Smart Delete reference counting, write failing unit tests FIRST and verify green before finishing.

## 3. Frozen Product Invariants (NEVER Regress)
- **Navigation**: iPhone and iPad Portrait MUST use bottom 5-Tab (`资料库 | 听写 | 闪卡 | 导入 | 我的`). Desktop and iPad Landscape use left fixed sidebar.
- **Unified Library**: Media Library NEVER hides videos/audios by language. Learning language is auto-detected from the bound primary subtitle; vocab, flashcards, and dictation are strictly isolated by `language_code`.
- **Import Center**:
  - Local labels: `导入视频`, `导入音频`, `导入剧集` (NO language badges on import cards).
  - Remote labels: `SMB` (never "NAS"), `WebDAV`, `RSS 播客`, `在线视频链接`.
  - Series import: folder scans current directory only (non-recursive); natural sort (`Ep2` before `Ep10`); duplicate series name blocks submission (no merge); duplicate single-file path blocks re-import.
  - Local big files use path / iOS Security-Scoped Bookmark reference (NEVER duplicate large videos into app sandbox).
- **Smart Delete**: NEVER delete user's original local files on disk. If clips/flashcards exist, default option is `仅移除原资源，保留学习记录` (sets `is_source_detached = 1`, keeping ~80KB stripped Opus/AAC audio fully playable).
- **Subtitles**:
  - Playback quick-cycle has ONLY 3 states (`双语` <-> `仅学习语` <-> `盲听`) plus independent hide toggle.
  - User-facing copy MUST use `AI 生成字幕` (never "Whisper") and `智能翻译` (for secondary track translation).
  - Unsubtitled media shows inline 3-action guide (`本地外挂字幕` / `在线检索字幕` / `AI 生成字幕`).
- **Dictation**:
  - Entry page shows ONLY current language+level and centered breathing circular `开始` button (NO deck preview list, NO checkboxes on entry page; deck config lives in Settings).
  - Zen Mode hides all navigation; supports word-by-word instant feedback (default) & full-sentence blind diff; loose grading ignores case/punctuation/missing apostrophe (`dont == don't`).
- **Flashcards**:
  - Bottom action bar MUST preserve all 5 consistent controls: `...`, `简单`, `翻转`, `忘记`, and original media circular thumbnail.
  - Auto-add unfamiliar words to flashcards defaults to OFF.
- **Relay Sync**: Minimalist Orca-style pairing UI (QR + 6-digit code). Never display sync table/schema jargon to users.

## 4. Stage Discipline (Prevent Scope Creep)
- **Stage 1**: Use stock prebuilt `media_kit` packages. Do NOT touch C++ cross-compilation, LGPL rebuilds, custom `libmpv` `stream_cb`, or Cloudflare backend until Stage 1 single-device English loop is complete.
- **Stage 2**: Implement WebDAV/RSS before SMB. Keep iOS native Swift plugins (`SecurityBookmarkPlugin`, `AudioSessionPlugin`) under 150 lines each and test in isolation on physical hardware.

## 5. CI Gates, Selective Module Testing & Release Lifecycle
- **Selective Module CI (Daily PR & Normal `master` Integration)**: `.github/workflows/ci.yml` keeps all 4 Ruleset `30492511` required status checks (`verify`, `verify-backend`, `build-windows`, `build-ios`) behind fail-closed aggregators driven by `tool/ci/scope_resolver.py` + `tool/ci/run_scoped_tests.py`. Daily PRs and normal `master` pushes test ONLY affected modules (including transitive dependencies, dynamic `DomainEventBus` subscribers, and static-import `echo_app` slices). Unrelated modules, Windows builds, and iOS E2E suites are skipped unless impacted. See `docs/agents/ci-gates.md`.
- **Mandatory Agent Pre-Push Self-Check & Trust Boundary**:
  - Before opening or updating a PR, run `python3 tool/ci/scope_resolver.py --event local --emit-local-commands` to get and run the exact affected module tests locally. Do **NOT** rely on verbal claims of impact scope; CI's `scope_resolver.py` is the sole authority.
  - Agents may **expand** (never shrink) CI scope via opt-in PR labels (`ci:full`, `ci:full-unit`, `ci:windows`, `ci:backend`, `full-ios`, `e2e:group-a`, `e2e:group-b`, `e2e:smb_align`, `e2e:issue296`, `e2e:subtitle_layout`, `e2e:playback_progress`, `e2e:clip_save`) whenever implicit cross-module risk exists.
  - **Adding New Modules / Multi-Directory Changes**: Never hardcode module directories in CI. New Dart/Flutter modules with a `pubspec.yaml` (and Node modules with `package.json`) are discovered automatically anywhere in the repo. Any unmapped non-doc path, missing `base_sha`, git diff failure, or CI/workflow self-change fails closed and escalates safely instead of silently skipping tests.
- **Formal Release Full Verification Gate & Failure Loop (`.github/workflows/release.yml`)**:
  - Full cross-platform integration (`verify` full unit + `smb_connect` strict + `verify-backend` + `package-windows` with real `libmpv-2.dll`/SMB/SFX native tests + `package-ios` + single build-once `ios-sim-build` feeding Group A & Group B all 5 iOS E2E suites + `verify-ios-e2e` fail-closed aggregation) runs on formal release (`v*` tag or `workflow_dispatch` with `publish: false` for RC dry-run). Published assets bind `PROVENANCE.txt`, `SHA256SUMS.txt`, and `RELEASE_VERIFICATION_MANIFEST.json` to the exact verified SHA/run.
  - If a release gate fails: read `release-failure-triage` module attribution → open targeted module issue(s) → land focused fix PR(s) with targeted re-verify (e.g. `e2e:<suite>` label) → merge to `master` → re-run full release verification on the new SHA (prior SHA acceptance is invalidated).
- **Verification Records (4-Value Contract)**: Record every item strictly as `PASS`, `FAIL`, `NOT_RUN`, or `ENV_BLOCKED` with evidence (`run id` / screenshot / `SHA-256`) and batch ID; never mark `NOT_RUN` or `ENV_BLOCKED` as `PASS`. See `docs/testing/verification-records.md`.
- **Tags, Batches & Ticket Closure**: Place `vX.Y.Z` tags ONLY on a green `origin/master` SHA (never stale local `master`). Release/issue state stays `待真集成` until verified; changing a batch's baseline SHA invalidates prior acceptance. Use `Fixes`/`Closes` only for merge-equals-done tickets with a green run ID; physical-device & design-gate tickets MUST use `Ref` with `批次 Bx / 基线 SHA / 构建 run id / 包 SHA-256`. See `docs/agents/issue-tracker.md` & `docs/agents/triage-labels.md`.
- **Branch Cleanup Criterion**: `git branch --merged` is **FORBIDDEN** (broken by squash-merge). Verify **ancestor (`ahead=0`) OR tree identity (`^{tree}`) + not in `git worktree list` + not an open PR head**; candidates require human review before `git push origin --delete` (no tag/worktree delete, no `git branch -D`; see `docs/agents/branch-lifecycle.md`):
  ```bash
  BASE=$(git rev-parse origin/master); BT=$(git rev-parse "$BASE^{tree}")
  for b in $(git ls-remote --heads origin | awk '{sub("^refs/heads/","",$2); print $2}'); do
    s=$(git rev-parse "origin/$b" 2>/dev/null) || continue
    [ "$(git rev-list --count "$BASE..$s")" = 0 ] && echo "ANCESTOR $b"
    [ "$(git rev-parse "$s^{tree}")" = "$BT" ] && echo "SAME-TREE $b"
  done # also exclude git worktree list --porcelain and gh pr list --state open
  ```

## Agent skills

### Issue tracker

GitHub Issues on `blackSnack/Fresa` (via `gh` CLI, with native sub-issues and blocking dependencies). See `docs/agents/issue-tracker.md`.

### Triage labels

Canonical five triage roles (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context layout (`GLOSSARY.md` at repo root + `docs/adr/`). See `docs/agents/domain.md`.

