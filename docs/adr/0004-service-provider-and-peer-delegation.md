# ADR-0004: Modular Service Provider Layer & E2EE Peer-Delegated Execution

- **Status**: Proposed (2026-12-21 — Revised after Adversarial Review & `/grill-me`)
- **Detailed Design**: [service-provider-architecture.md](../design/service-provider-architecture.md)
- **Scope**: `core_foundation`, `core_database`, `engine_subtitle`, `engine_media`, `engine_vfs`, `engine_sync`, `feature_settings`, `feature_player`, `feature_import`, `apps/echo_app`, `apps/echo_backend`
- **Related**: [ADR-0001](0001-product-decisions-dec-01-to-14.md), [ADR-0002](0002-architecture-decisions-adr-01-to-08.md), [ADR-0003](0003-stage-1-engineering-decisions.md)

---

## Context

Echo Speak's external and built-in capabilities grew through separate ad-hoc seams: `SubtitleGatewayClient` tightly coupled subtitle search and translation to a single self-hosted Cloudflare Worker URL; `CoverScraperService` stored plaintext TMDB credentials under bespoke `cover.*` keys; built-in media importers (Local, SMB, WebDAV, RSS, Direct URL) lacked a unified capability contract for streaming/downloading and future extensions (YouTube, social media, cloud drives); and Relay lacked a safe abstraction for delegating desktop-only operations (e.g., PC-hosted YouTube resolution/downloading) from iOS/iPadOS.

Because iOS prohibits downloading/executing dynamic native binaries at runtime, Echo Speak's plugin-ready architecture follows Flutter's `platform_interface` + factory registry pattern combined with declarative HTTP/JSON protocols, keeping room for future desktop FFI/Sidecar or sandboxed script loaders without modifying callers.

---

## Decisions

1. **String-Keyed Modular Service Layer (`core_foundation`)**:
   - Use string identifiers (`domain`, `typeId`, `instanceId` UUID) with well-known constants instead of closed Dart enums so future plugins and cross-version synced configs never break deserialization.
   - Separate static code-only `ServiceProviderDescriptor` (`typeId`, config schema, metadata) from persisted `ServiceProviderInstance` (`instanceId`, `typeId`, user config).
   - Determine capabilities strictly by implemented Dart interfaces (e.g., `BrowsableImportProvider`, `DownloadableImportProvider`) — do **not** duplicate capabilities in a separate `Set` enum.
   - `core_foundation` owns interfaces and the registry only; concrete providers live in their respective `engine_*` / `apps/*` packages and register via factories at app bootstrap (preserving `AGENTS.md` dependency direction).

2. **Dedicated Persistence, Encrypted Secrets & Sync Scope (`core_database`, `core_foundation`)**:
   - Store provider instances in a dedicated Drift table `service_provider_instances` (never a single `app_settings` JSON array) with `schema_version`, `priority`, `config_json`, `credential_ref`, and `sync_scope`.
   - Never store API keys or tokens in plaintext. Introduce `SecretStore` backed by the existing `CredentialCipher` (`ChaCha20+HMAC`, drop-in compatible with Stage 3 `libsodium`), migrating existing `cover.tmdbApiKey` as well.
   - Default `sync_scope`: external service configs & encrypted secrets default to `synced` (E2EE via Relay, with per-instance opt-out to `syncedWithoutSecret`), while device-bound sources (Local/SMB/download dirs) stay `deviceLocal`.
   - Ship a transactional, idempotent legacy migrator (`cloud.subtitleGatewayBaseUrl`, `cover.*`) alongside the new table in **Stage 2.7**.

3. **Unambiguous Task & Error Contracts (`core_foundation`)**:
   - Extend `EchoErrorCode` with `unsupportedFormat`, `peerOffline`, and `permissionDenied`.
   - Introduce `TaskHandle<T>` exposing both `Stream<TaskProgress> progress` and `Future<Result<T, EchoError>> result` (satisfying `AGENTS.md` while eliminating result-delivery ambiguity). Peer RPC defines an explicit `PeerRpcTerminalEvent` (`result` or `error`).
   - Add unified `OutboundUrlPolicy` (SSRF protection: `http`/`https` allowlist, per-hop redirect validation, default private/localhost/metadata IP denial with explicit exception for user-configured LAN SMB/WebDAV).

4. **Multi-Provider Subtitle Search, Translation & Cover Scraping (`engine_subtitle`, `engine_media`, `apps/echo_backend`)**:
   - **First-Use Consent for Keyless Public Sources**: On first online subtitle search, display a one-time transparent consent dialog pre-selecting keyless public providers (`Wyzie Subs`, `OpenSubtitles 公共索引`); transmit queries only after user confirmation.
   - **Drop Defunct Hash Sources & Add Universal OSDB Hash**: Remove Shooter/Thunder hash; implement **OSDB 64-bit file hashing** (first 64KB + last 64KB + file size), working for both local files and remote SMB/WebDAV via `VfsAdapter.readRange`.
   - **Non-Film Fallback**: When IMDb-indexed film sources return empty (common for English-learning YouTube videos and podcasts), surface a direct empty-state action to `AI 生成字幕`.
   - **Official Presets & Custom Providers**: Provide official free-key presets (`Assrt` prioritizing `filelist` single-file direct links, `SubDL`, `OpenSubtitles REST v1`) and multi-instance custom `echo_http_v1` providers (optional `Authorization: Bearer <key>`, omitted when empty; `apps/echo_backend` adds optional `GATEWAY_API_KEY`). No fragile HTML scrapers in core.
   - **Isolate ZIP Extraction**: Add pure-Dart `archive` in `engine_subtitle` running inside an `Isolate` with zip-bomb byte/ratio/entry caps and path-traversal guards (1 subtitle -> auto-bind; >1 -> sorted picker; `.rar`/`.7z` -> `EchoErrorCode.unsupportedFormat` with actionable guidance).
   - **Translation & Cover Scraping**: Split `SubtitleTranslationProvider` (`echo_http_v1` + `openai_compatible_v1` with cue-ID fidelity) and migrate `CoverScraperProvider` (`TVmaze`, `iTunes`, `TMDB`) onto the unified registry, sharing `MediaTitleParser`.
   - **Settings & Search UI**: Add `设置 → 字幕` (`字幕供应商`, `翻译供应商`, `AI 字幕模型管理`, retiring the legacy gateway card), keep `设置 → 刮削器` on the shared components, and refactor `OnlineSubtitleSearchDialog` into a concurrent, progressive, responsive tabbed UI (left rail on `width >= 560`, top bar on iPhone Portrait).

5. **Media Import Capability Seams & Host Device Tracking (`engine_vfs`, `core_database`)**:
   - Keep `VfsAdapter` as the low-level transport seam; layer `MediaImportProvider` with optional capability interfaces (`Browsable`, `UrlResolvable`, `Streamable`, `Downloadable`, `Subscribable`) and distinct `ResolvedMediaManifest` (transient, never synced), `ImportIntent`, and `MediaDownloadReceipt`.
   - Add `media_items.host_device_id`: PC-downloaded large videos stay on PC and display as `位于电脑端` on mobile (subtitles, vocab, ~80KB clips, dictation, and flashcards work everywhere; same-LAN streaming/pull enabled once LAN transport lands).

6. **Pluggable Transport Channel & Dual-Plane E2EE Peer Delegation (`engine_sync`)**:
   - Keep Relay **outside** `ServiceProviderRegistry` as a dedicated pluggable transport abstraction (`PeerTransport` / `RelayChannel`), allowing Cloudflare Relay, self-hosted Relay, and future LAN transport to swap behind one interface.
   - Separate Relay into two planes: **durable append-only data sync log** (existing) and **ephemeral TTL RPC channel** (never persisting signed stream URLs or temporary tokens). Track PC execution in a local `remote_jobs` table for reconnect status recovery.
   - Enforce PC-side authorization on remote delegation: master switch (`允许已配对设备远程下载`), per-device allowlist, PC-locked download directory & disk quota (mobile never passes `destinationDir`), short-TTL cached `manifestId` & track-ID validation, replay protection, and bounded concurrency (default max 2). Wrap peer-delegatable desktop providers with `PeerDelegated<T>`.

---

## Stage Roadmap (Aligned with Repo Stages)

- **Stage 2.6** *(Completed at `02b1ea7`)*: Shadowing, subtitle segmentation, audio device tests, cover scraper, WebDAV/SMB streaming.
- **Stage 2.7 — Service Foundation & Multi-Provider Subtitles**: `core_foundation` plugin base + `TaskHandle<T>` + `SecretStore` + `OutboundUrlPolicy` + Drift `service_provider_instances` & migration + multi-provider subtitle search/translation + OSDB 64-bit hash + Isolate ZIP + `设置 → 字幕` + responsive tabbed search UI.
- **Stage 2.8 — Cover Scraper & Media Import Unification**: Migrate `CoverScraperProvider` onto registry & `SecretStore`; add `MediaImportProvider` capability seams + thin registration of Local/SMB/WebDAV/RSS/DirectURL + `media_items.host_device_id`.
- **Stage 2.9 — Pluggable Peer Transport & Remote RPC Contracts**: `PeerTransport` / `RelayChannel` dual-plane abstraction + `PeerRpcService` + `PeerDelegated<T>` + `remote_jobs` + PC auth/queue policy + local mock E2E contract tests (**no YouTube/social downloader binaries yet**).
- **Stage 3A — Live Relay & E2EE Sync**: Cloudflare Durable Objects WebSocket Hibernation Relay deployment + real cross-device sync & `PeerRpcService` hardware testing.
- **Stage 3B / V1.1 — Desktop Media Extensions & LAN Transfer**: `yt-dlp -J` prototype + legal/store distribution review (Microsoft Store/MSIX, LGPL muxing) -> PC-hosted YouTube/social import, unified network offline download queue, same-LAN peer streaming/pull, and cloud drive plugins.

---

## Consequences

- **Positive**: Zero plaintext secrets; crash-safe schema migrations; extensible string-keyed plugin registry safe across app versions; zero-ops subtitle usability with explicit privacy consent; strict separation between durable sync logs and ephemeral RPC; App Store compliance preserved for iOS.
- **Trade-offs**: Adds a Drift table (`service_provider_instances` + secret store table) and staged refactoring across `Stage 2.7`–`2.9`, intentionally deferring live YouTube/social downloaders until Relay transport and legal/distribution review are complete.
