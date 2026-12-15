# ADR-0003: Stage 1 Repository, Schema & Toolchain Decisions

- **Status**: Accepted (2026-12-16)
- **Context**: Concrete engineering decisions resolved prior to Stage 1 kickoff on `blackSnack/Fresa`.

## Decisions

1. **Public MIT Repository (`blackSnack/Fresa`)**:
   - Hosted publicly under the **MIT License** on GitHub (`https://github.com/blackSnack/Fresa`) to unlock free GitHub Actions minutes for Windows and macOS/iOS continuous integration.
   - Repository strictly excludes private credentials, API keys, and unlicensed media/proprietary dictionaries.
2. **Flutter Toolchain & Dual-Platform CI Gate**:
   - Local SDK upgraded to current Flutter stable; CI pins the exact matching Flutter stable version.
   - Every PR/push to `master` and `feat/**` runs architecture dependency guard checks, `flutter analyze --fatal-infos`, all unit/widget tests (`windows-latest`), Windows release build (`flutter build windows --release`), and unsigned iOS release build (`flutter build ios --release --no-codesign` on `macos-latest`). Physical iOS hardware testing of native Swift plugins is deferred to Stage 2/3 device verification.
3. **Stage 1 Schema Extensions (Resolving PRD Gaps Before Launch)**:
   - Extend `docs/reference/scaffolding/schema.sql` from the initial draft in Stage 1 `core_database` so no destructive migrations are needed later:
     - `custom_groups` + `custom_group_members`: decouples user-created organization groups (e.g., `美剧精听`) from `media_containers` (`series` | `podcast`), allowing a whole virtual series or individual media item to belong to custom groups.
     - `dictation_items`: persists curated smart intensive sentences and the mistake review pool (`source_kind`: `'intensive' | 'mistake'`, linked by `media_id` / `clip_id` / `language_code` / `cue_index` / `audio_blob_hash`).
     - `app_settings`: key-value persistence for active learning language, native language, theme mode, style ID, vocab highlight toggles (3 switches), auto-pause, dictation batch size (`5/10/20/unlimited`), per-source/per-media dictation deck filters, and onboarding completion flag.
     - `subtitle_bindings.file_blob_hash`: consistently references normalized local CAS subtitle content so Single Media Detail full-transcript flow and FTS5 rebuilds work deterministically offline.
   - Enable `PRAGMA foreign_keys = ON` in Drift `beforeOpen` (critical for SQLite cascade deletes and referential checks).
4. **Stage 1 Lightweight Audio Stripping (`~80KB` CAS Target)**:
   - Replace external `ffmpeg` / iOS-only `AVAssetExportSession` assumptions with an abstract `AudioExtractor` interface outputting **M4A (`AAC-LC` 64kbps)** (`audio/mp4`, ~80KB per 10 seconds), supported natively by both Windows (Media Foundation) and iOS (AudioToolbox) with zero GPL dependencies, fed by decoded PCM intervals from `libmpv`/media pipeline (with deterministic test doubles in unit/widget tests).
5. **Stage 1 Bundled English Dictionary, CEFR & Double-Accent TTS**:
   - Bundle a compact (`<10MB`) core English dictionary SQLite + CEFR (`A1`–`C2`) wordlist + lemmatization table inside the app for 100% offline zero-download Stage 1 usage; defer full 770k-entry ECDICT and multi-language dynamic packs to Stage 2/3 R2 distribution.
   - Default `UK` / `US` dual-accent pronunciation to offline system TTS (`en-GB` / `en-US`) behind `PronunciationSpeaker`, keeping an optional cached-audio lookup hook.
6. **Stage 1 Built-In Demo Video (`I-03` Dev Asset)**:
   - Bundle a lightweight (`≤3MB`) compliant demo MP4 + full bilingual EN/ZH SRT covering all Stage 1 flows (intensive listening, CEFR vocab lookup, blind listening, magnetic clipping, dictation, flashcards) during Stage 1/2 development, swapping in the high-resolution *Sprite Fright* cut before final release packaging.
