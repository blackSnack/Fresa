# Echo Speak (`blackSnack/Fresa`)

Local-First cross-platform language intensive listening, magnetic audio clipping, dictation & FSRS flashcard workbench for **Windows (Win10/11)** and **iOS / iPadOS** (secondary macOS).

## 安装与下载 / Download & Install

所有正式安装包均发布在 GitHub Releases 最新版本入口：

- **最新正式版本下载**：[GitHub Releases — Latest](https://github.com/blackSnack/Fresa/releases/latest)
- 每次正式发布附带 `SHA256SUMS.txt` 与 `RELEASE_VERIFICATION_MANIFEST.json`，可用于校验安装包完整性与同 SHA 验证追溯。

### Windows (x64 免安装便携版)

- **系统要求**：Windows 10 / Windows 11 (x64)。
- **安装步骤**：
  1. 在 [Latest Release](https://github.com/blackSnack/Fresa/releases/latest) 下载 `EchoSpeak-vX.Y.Z-windows-x64.zip`。
  2. 解压到任意可写文件夹。
  3. 双击运行 `echo_app.exe`（本地数据库、精听切片与设置持久化保存在用户 `AppData` 目录，无需安装程序）。

### iPhone / iPad (未签名 `.ipa`)

- **系统要求**：iOS / iPadOS 真机。当前 Release 提供的是**未签名（unsigned）`.ipa`**，尚未上架 App Store，需通过侧载工具签名安装。
- **安装步骤**：
  1. 在 [Latest Release](https://github.com/blackSnack/Fresa/releases/latest) 下载 `EchoSpeak-vX.Y.Z-ios-unsigned.ipa`。
  2. 使用 **Sideloadly** 或 **AltStore / SideStore**（普通免费 Apple ID 即可）将 `.ipa` 签名并安装到 iPhone / iPad。
  3. 首次启动前需在 iOS **设置 → 通用 → VPN 与设备管理** 中信任开发者证书；使用免费 Apple ID 侧载需每 7 天续签一次。

### 平台支持与安装包校验说明

- **暂未提供安装包**：当前 Release **仅**发布 Windows x64 便携版与 iOS/iPadOS 未签名 `.ipa`；macOS 打包版、Android 与 App Store 正式签名版暂未发布。
- **校验 SHA-256（可选）**：下载同版本 `SHA256SUMS.txt` 后，在 Windows PowerShell 运行 `Get-FileHash .\EchoSpeak-vX.Y.Z-windows-x64.zip -Algorithm SHA256` 或在 macOS/Linux 运行 `shasum -a 256 -c SHA256SUMS.txt` 核对一致。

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
