# Echo Speak — AI Engineering Constitution (AGENTS.md)

## 1. Project & Platform Priority
- **Product**: Echo Speak — Local-First cross-platform language intensive listening, clipping, dictation & FSRS flashcard app.
- **Primary Targets**: Windows (Win10/11) and iOS / iPadOS (equal first-class citizens). macOS is secondary.
- **Stack**:
  - Client: Flutter 3.x + Riverpod + Drift (SQLite + FTS5) + media_kit (libmpv) + libsodium (sodium_libs).
  - Backend: Cloudflare Workers (TypeScript + Hono + Zod) + KV + Durable Objects (Hibernation WS) + R2.
- **Architecture**: Melos Modular Monolith (`apps/echo_app`, `apps/echo_backend`, `packages/core_*`, `packages/engine_*`, `packages/feature_*`).

## 2. Non-Negotiable Architecture Rules
1. **Strict Dependency Direction**:
   - `feature_*` -> may depend on `engine_*`, `core_*`. Never import another `feature_*` directly (use `DomainEventBus` or router).
   - `engine_*` -> may depend ONLY on `core_foundation` / `core_database`. **FORBIDDEN**: importing `flutter/material.dart` or `flutter/cupertino.dart`.
   - `core_style` -> pure 4-dimension design tokens (`EchoStyleTokens` via `ThemeExtension`): colors, radii/borders, subtitle font family, vocab highlight variant. **FORBIDDEN**: hardcoding hex colors, border widths, or `if (styleId == ...)` inside any `feature_*` widget.
2. **Error & Async Contract**:
   - All cross-package methods return `Result<T, EchoError>` (never throw uncaught exceptions across package boundaries).
   - Long-running tasks (>300ms) MUST accept `CancelToken` and emit `Stream<TaskProgress>`.
3. **TDD Gate for Pure Logic**:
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

## Agent skills

### Issue tracker

GitHub Issues on `blackSnack/Fresa` (via `gh` CLI, with native sub-issues and blocking dependencies). See `docs/agents/issue-tracker.md`.

### Triage labels

Canonical five triage roles (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context layout (`GLOSSARY.md` at repo root + `docs/adr/`). See `docs/agents/domain.md`.

