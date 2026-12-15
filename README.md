# Echo Speak (`blackSnack/Fresa`)

Local-First cross-platform language intensive listening, magnetic audio clipping, dictation & FSRS flashcard workbench for **Windows (Win10/11)** and **iOS / iPadOS** (secondary macOS).

## Architecture Overview

Echo Speak is built as a **Melos Modular Monolith** enforcing strict compile-time dependency boundaries:

- `apps/echo_app` — Responsive Flutter shell (`资料库 | 听写 | 闪卡 | 导入 | 我的`: bottom 5-Tab on phone & iPad Portrait, fixed left sidebar on desktop & iPad Landscape)
- `packages/core_foundation` — `Result<T, EchoError>`, `CancelToken`, `TaskProgress`, `DomainEventBus`, rolling sanitized logger, `FeatureFlags`, UUIDv7
- `packages/core_database` — Drift SQLite + FTS5 schema, CAS asset pool (`PersistentAssets/`), migrations & query repositories
- `packages/core_style` — Decoupled 4-dimension `EchoStyleTokens` (`ThemeExtension`) with Cobalt Paper (`纸墨钴蓝`) light/dark defaults
- `packages/engine_*` — Pure-Dart capability engines (no Flutter UI imports)
- `packages/feature_*` — Feature presentation modules (isolated via `DomainEventBus` and routing, never cross-importing sibling features)

## Roadmap

- **Stage 1 (Active)**: Single-device English intensive listening loop (built-in bilingual demo media, unified media library, stock `media_kit` playback, 5-stage subtitle pipeline, offline core EN dictionary & CEFR lemmatization, local single/series import, ~80KB M4A CAS clipping, Smart Delete, FSRS flashcards, Zen dictation, Settings & CI).
- **Stage 2 (Planned)**: Cloudflare subtitle & smart translation gateway, WebDAV/RSS/SMB in-process `stream_cb` streaming, anti-HFP Bluetooth shadowing, extra skins (`京都纸墨` / `博朗声学`) & 3-step onboarding.
- **Stage 3 (Planned)**: Cloudflare Relay E2EE sync, on-device `whisper.cpp` AI subtitles, encrypted `.echobackup`, LGPL `libmpv` rebuild & dual-platform release packaging.

## Engineering & Domain Docs

- Engineering Constitution: [`AGENTS.md`](./AGENTS.md)
- Domain Vocabulary: [`GLOSSARY.md`](./GLOSSARY.md)
- Architecture Decision Records: [`docs/adr/`](./docs/adr/)
- Issue Tracker & Skill Rules: [`docs/agents/`](./docs/agents/)
- Reference Design Package (PRD, Decisions, Architecture, Task Breakdown, V6 HTML Prototype): [`docs/reference/`](./docs/reference/)

## License

MIT — see [`LICENSE`](./LICENSE).
