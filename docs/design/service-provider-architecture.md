# Echo Speak — Unified Service Provider & Peer-Delegated Execution Design

> **Parent ADR**: [ADR-0004](../adr/0004-service-provider-and-peer-delegation.md)  
> **Status**: Proposed (2026-12-21 — Pending Final Review before Stage 2.7 Kickoff)  
> **Roadmap Alignment**: Stage 2.7 → Stage 2.8 → Stage 2.9 → Stage 3A → Stage 3B / V1.1

---

## 1. Architecture Topology

```mermaid
flowchart TD
  subgraph CF["packages/core_foundation (Pure Dart)"]
    DOM["ServiceDomains & ProviderTypeIds (String IDs)"]
    DESC["ServiceProviderDescriptor (Code-only Metadata)"]
    INST["ServiceProviderInstance (Persisted Row Model)"]
    REG["ServiceProviderRegistry (Bootstrap Factories)"]
    SEC["SecretStore Interface"]
    URL["OutboundUrlPolicy (SSRF Guard)"]
    TASK["TaskHandle and EchoErrorCode"]
    MTP["MediaTitleParser"]
  end

  subgraph DB["packages/core_database (Drift SQLite)"]
    T1["service_provider_instances"]
    T2["service_secrets (Ciphertext via CredentialCipher)"]
    T3["media_items.host_device_id (Stage 2.8)"]
    T4["remote_jobs (Stage 2.9)"]
  end

  subgraph ES["packages/engine_subtitle (Pure Dart)"]
    SSP["SubtitleSearchProvider + Aggregator"]
    HASH["OsdbFileHasher (Local + VFS Range)"]
    ZIP["SubtitleArchiveExtractor (Isolate ZIP)"]
    STP["SubtitleTranslationProvider (Echo + OpenAI)"]
  end

  subgraph EM["packages/engine_media / apps/echo_app"]
    CSP["CoverScraperProvider (TVmaze / iTunes / TMDB)"]
  end

  subgraph EV["packages/engine_vfs (Pure Dart)"]
    MIP["MediaImportProvider + Capability Seams"]
    VFS["VfsAdapter (Local / SMB / WebDAV / RSS / DirectURL)"]
    YTP["PeerDelegated Wrapper (YouTube / Social Reserved)"]
  end

  subgraph EN["packages/engine_sync (Pluggable Transport Infra)"]
    PT["PeerTransport / RelayChannel"]
    SYNC["Durable Data Sync Plane (SyncRelayTransport)"]
    RPC["Ephemeral TTL RPC Plane (PeerRpcService)"]
    SEAL["SyncSealer (XChaCha20-Poly1305)"]
  end

  subgraph UI["Feature Packages"]
    FS["feature_settings: 设置 -> 字幕 / 刮削器"]
    FP["feature_player: Responsive Tabbed Search Dialog"]
    FI["feature_import: Import Center and Track Selector"]
  end

  SSP --> REG
  STP --> REG
  CSP --> REG
  MIP --> REG
  MIP --> VFS
  YTP --> MIP
  YTP --> RPC

  PT --> SYNC
  PT --> RPC
  SYNC --> SEAL
  RPC --> SEAL

  REG --> T1
  SEC --> T2
  RPC --> T4

  FP --> SSP
  FP --> ZIP
  FP --> HASH
  FS --> REG
  FS --> SEC
  FI --> MIP
```

### Dependency Invariants (Per `AGENTS.md`)
- `core_foundation` **never** imports concrete `engine_*`, `feature_*`, or Flutter UI packages.
- Concrete providers live in `engine_subtitle`, `engine_media`, `engine_vfs`, and `apps/echo_app`, and are registered via factory callbacks during app bootstrap.
- `PeerTransport` / `RelayChannel` lives in `engine_sync` as pluggable transport infrastructure — **not** inside `ServiceProviderRegistry` — so Cloudflare Relay, self-hosted Relay, and future LAN transport swap cleanly behind one contract.

---

## 2. Core Foundation Contracts (`packages/core_foundation`)

### 2.1 String-Keyed Domains, Types & Instances

Closed Dart enums break forward compatibility when plugins are added or when older devices receive newer synced configs. All domain and protocol identifiers use string constants with explicit separation between **type** (`typeId`) and **instance** (`instanceId`):

```dart
abstract final class ServiceDomains {
  static const String subtitleSearch = 'subtitle_search';
  static const String subtitleTranslation = 'subtitle_translation';
  static const String coverScraper = 'cover_scraper';
  static const String mediaImport = 'media_import';
}

abstract final class ProviderTypeIds {
  // Subtitle Search
  static const String wyzieSubs = 'builtin.subtitle.wyzie';
  static const String openSubtitlesPublic = 'builtin.subtitle.osv3';
  static const String assrtOfficial = 'official.subtitle.assrt';
  static const String subdlOfficial = 'official.subtitle.subdl';
  static const String openSubtitlesOfficial = 'official.subtitle.opensubtitles';
  static const String echoHttpSubtitle = 'custom.subtitle.echo_http_v1';

  // Subtitle Translation
  static const String echoHttpTranslate = 'custom.translation.echo_http_v1';
  static const String openAiCompatibleTranslate =
      'custom.translation.openai_compatible_v1';

  // Cover Scraper
  static const String tvmazeCover = 'builtin.cover.tvmaze';
  static const String itunesCover = 'builtin.cover.itunes';
  static const String tmdbCover = 'official.cover.tmdb';

  // Media Import (Stage 2.8+)
  static const String localImport = 'builtin.import.local';
  static const String smbImport = 'builtin.import.smb';
  static const String webdavImport = 'builtin.import.webdav';
  static const String rssImport = 'builtin.import.rss';
  static const String directUrlImport = 'builtin.import.direct_url';
}

enum ProviderSyncScope {
  /// Never leaves this device (e.g., Local paths, SMB mounts, download dirs).
  deviceLocal('device_local'),

  /// Non-secret config and encrypted credential envelope sync via E2EE Relay.
  synced('synced'),

  /// Non-secret config syncs; secret credential remains local to this device.
  syncedWithoutSecret('synced_without_secret');

  const ProviderSyncScope(this.dbValue);
  final String dbValue;
}
```

### 2.2 Descriptor vs. Persisted Instance

- **`ServiceProviderDescriptor`** (code-only, never persisted): `typeId`, `domain`, `defaultDisplayName`, `subtitle`, `builtIn`, `requiresSecret`, `supportsMultipleInstances`, `defaultSyncScope`, `configFields` (declarative metadata for rendering simple URL/Key/Model fields — strictly bounded to text/secret/url/select fields, never an unbounded form DSL).
- **`ServiceProviderInstance`** (persisted DB row): `instanceId` (UUID), `domain`, `typeId`, `displayName`, `enabled`, `priority`, `configJson` (non-secret JSON), `schemaVersion`, `credentialRef` (nullable pointer into `SecretStore`), `syncScope`, `updatedAt`.
- **Optional `HealthCheckable` interface**: only providers that support connectivity probing implement `Future<Result<bool, EchoError>> checkHealth({CancelToken? cancelToken})`. Local-only or no-op built-ins are not forced to implement meaningless health checks.
- **Capabilities by Interface**: No `capabilities: Set` field on descriptors. Callers check interface conformance (`provider is DownloadableImportProvider`, `provider is HealthCheckable`) as the single source of truth.

### 2.3 Secrets, URLs, Errors & Long-Running Tasks

1. **`SecretStore` (`core_foundation`)**:
   - `Future<Result<String, EchoError>> putSecret({String? existingRef, required String plaintext})`
   - `Future<Result<String?, EchoError>> getSecret(String ref)`
   - `Future<Result<void, EchoError>> deleteSecret(String ref)`
   - Production implementation in `core_database` / `engine_vfs` reuses existing `ChaCha20HmacCredentialCipher` (drop-in upgradeable to `libsodium` in Stage 3A). Diagnostic log export redacts all `credentialRef` payloads and `Authorization` / `Api-Key` headers.
2. **`EchoErrorCode` additions (`packages/core_foundation/lib/src/result.dart`)**:
   - Add `unsupportedFormat`, `peerOffline`, `permissionDenied`.
3. **`TaskHandle<T>` (`packages/core_foundation/lib/src/cancel_token.dart`)**:
   - Resolves the ambiguity where `TaskProgress` (`completed`, `total`, `message`, `isDone`) cannot carry a typed completion artifact:
   ```dart
   final class TaskHandle<T> {
     const TaskHandle({
       required this.progress,
       required this.result,
       required this.cancelToken,
     });

     final Stream<TaskProgress> progress;
     final Future<Result<T, EchoError>> result;
     final CancelToken cancelToken;
   }
   ```
4. **`OutboundUrlPolicy` (`core_foundation`)**:
   - Enforces `http`/`https` scheme allowlist.
   - Blocks loopback (`127.0.0.0/8`, `::1`), RFC 1918 private networks, link-local / cloud metadata (`169.254.169.254`, `fe80::/10`), and DNS rebinding by default, validating every HTTP redirect hop (`followRedirects = false` manual redirect loop with max 5 hops).
   - Explicitly permits private LAN endpoints ONLY for user-confirmed `SMB` / `WebDAV` / `custom_lan_gateway` connections marked with `allowPrivateNetwork = true`.
5. **`MediaTitleParser` (`core_foundation`)**:
   - Extracted from `SeriesTitleParser` in `apps/echo_app/lib/src/cover_scraper_service.dart`.
   - Returns `ParsedMediaQuery { cleanedTitle, fallbackQueries, year, season, episode }`, reused identically by cover scraping and subtitle search.

---

## 3. Drift Schema & Transactional Migration (`packages/core_database`)

### 3.1 New Tables & Columns

| Stage | Table / Column | Key Columns | Purpose |
| :---: | :--- | :--- | :--- |
| **2.7** | `service_provider_instances` | `instance_id PK`, `domain`, `type_id`, `display_name`, `enabled`, `priority`, `config_json`, `schema_version`, `credential_ref`, `sync_scope`, `updated_at` | Row-isolated, indexed (`domain`, `priority`) provider storage. Eliminates single-JSON concurrent write loss. |
| **2.7** | `service_secrets` | `secret_ref PK`, `cipher_version`, `ciphertext_blob`, `updated_at` | Encrypted storage for all provider secrets (`CredentialCipher`). |
| **2.8** | `media_items.host_device_id` | Nullable `TEXT` (`NULL` = local to current device) | Identifies which paired device holds the full media file (`位于电脑端` UI state on mobile). |
| **2.9** | `remote_jobs` | `job_id PK`, `requester_device_id`, `service_type_id`, `manifest_id`, `status`, `progress_fraction`, `result_media_id`, `error_code`, `created_at`, `expires_at` | Tracks PC-executed remote download jobs so mobile can recover progress/status after disconnect. |

### 3.2 Stage 2.7 Transactional Legacy Migration

Runs once inside a Drift transaction on database open/bootstrap (guarded by `services.migration.v1` flag, idempotent & rollback-safe):
1. Seed built-in defaults (`Wyzie Subs`, `OpenSubtitles 公共索引` initially `enabled = false` until first-use consent; official presets `Assrt`, `SubDL`, `OpenSubtitles REST` `enabled = false`; cover scrapers `TVmaze`, `iTunes` `enabled = true`, `TMDB` per legacy config).
2. If legacy `cloud.subtitleGatewayBaseUrl` is non-empty -> create enabled `custom.subtitle.echo_http_v1` and `custom.translation.echo_http_v1` rows with `baseUrl` and empty `credentialRef`.
3. If legacy `cover.*` keys exist -> populate `TVmaze`/`iTunes`/`TMDB` rows, encrypt non-empty `cover.tmdbApiKey` into `service_secrets` via `SecretStore`, then wipe plaintext `cover.tmdbApiKey` after commit verification.
4. Keep legacy non-secret keys intact until migration flag commits so failed upgrades never lose settings.

---

## 4. Subtitle Search, Translation & Archive Pipeline (`packages/engine_subtitle`, `apps/echo_backend`)

### 4.1 Subtitle Search Providers & Universal OSDB Hash

| Provider | `typeId` | Auth | Default | Matching Capabilities |
| :--- | :--- | :--- | :---: | :--- |
| **Wyzie Subs** | `builtin.subtitle.wyzie` | None | Consent opt-in | IMDb ID (auto-resolved & cached) + season/episode |
| **OpenSubtitles 公共索引** | `builtin.subtitle.osv3` | None | Consent opt-in | IMDb ID + season/episode + **OSDB 64-bit hash** |
| **Assrt 伪射手** | `official.subtitle.assrt` | Token | Off until key | Keyword; prioritizes `detail.sub.subs[0].filelist` direct files before archives |
| **SubDL** | `official.subtitle.subdl` | API Key | Off until key | Keyword + season/episode; returns `.zip` handled by extractor |
| **OpenSubtitles 官方 API** | `official.subtitle.opensubtitles` | API Key | Off until key | Keyword + season/episode + **OSDB 64-bit hash** |
| **自定义 Echo 字幕服务** | `custom.subtitle.echo_http_v1` | Optional Bearer | Multi-instance | `GET /health`, `POST /v1/subtitles/search`, `POST /v1/subtitles/download` |

- **Removed**: Defunct Shooter/Thunder hash provider.
- **Added — `OsdbFileHasher`**: Computes the standard OpenSubtitles 64-bit hash from `fileSize + first 64KB + last 64KB`. Works on both local files (`RandomAccessFile`) AND remote SMB/WebDAV files (`VfsAdapter.readRange(0, 65536)` + `readRange(size - 65536, 65536)`), giving accurate hash matches for NAS/WebDAV media at ~128KB bandwidth cost.
- **`ImdbIdResolver` with TTL Cache**: Resolves `cleanedTitle` -> `imdbId` via TVmaze (primary) and IMDb suggest (fallback), cached locally (7-day TTL in memory/temp cache) with per-source rate limiting and circuit breaker so it never becomes a repeated bottleneck.
- **Non-Film Awareness**: English-learning YouTube videos and podcasts lack IMDb IDs. When search completes with 0 matches, the dialog renders an explicit inline CTA: `未命中影视字幕？试试「AI 生成字幕」`.

### 4.2 Concurrent Aggregator (`SubtitleSearchAggregator`)

- Accepts `SubtitleSearchQuery { rawQuery, cleanedTitle, season, episode, language, imdbId, osdbHash, fileSizeBytes, limit }`.
- Fans out across enabled `SubtitleSearchProvider` instances with bounded concurrency (max 4), independent `10s` per-provider timeout, and per-provider circuit breaker (opens briefly after repeated 429/5xx).
- Emits `Stream<ProviderSearchEvent>` (`providerStarted`, `providerResults`, `providerFailed`, `allDone`).
- Supports `retryProvider(instanceId)` without re-running providers that succeeded.
- Deduplicates inside the `全部` tab by `(instanceId, downloadToken)` and normalizes metadata (`language`, `format`, `releaseName`, `downloadCount`, `hearingImpaired`, `matchHint`).

### 4.3 Isolate ZIP Extraction (`SubtitleArchiveExtractor`)

- Dependency: pure-Dart `archive` in `packages/engine_subtitle/pubspec.yaml`.
- Execution: Runs inside `Isolate.run(...)` so large archives never jank the 60/120fps Flutter UI thread.
- Security guards:
  - Magic-byte detection (`PK\x03\x04` for ZIP; `Rar!` / `7z\xBC\xAF\x27\x1C` -> `Err(EchoErrorCode.unsupportedFormat)` with actionable copy advising single-file/ZIP selection; RAR support tracked in P2 backlog).
  - Download cap (`5 MB`), per-entry decompressed cap (`5 MB`), total decompressed cap (`15 MB`), max entry count (`200`), max compression ratio (`50x`), reject nested archives, reject symlinks and path-traversal entries (`../`, absolute paths), ignore `__MACOSX/` and `._*`.
  - Keep only `.srt`, `.ass`, `.ssa`, `.vtt`, `.lrc`, `.smi`.
- UX behavior:
  - Plain text or 1 subtitle in ZIP -> directly decode (`EncodingDetector`) -> parse (`FormatParser`) -> normalize (`SubtitleNormalizer`) -> optional bilingual split dialog -> `SubtitleRepository.bindLocalSubtitle(..., originType: SubtitleOriginType.onlineDl)`.
  - Multiple subtitles in ZIP -> rank by target language + season/episode match and display a compact picker dialog.

### 4.4 Subtitle Translation (`SubtitleTranslationProvider`)

- **`EchoHttpTranslationProvider` (`custom.translation.echo_http_v1`)**: `POST {baseUrl}/v1/translate`, optional `Authorization: Bearer <key>` (omitted if empty).
- **`OpenAiCompatibleTranslationProvider` (`custom.translation.openai_compatible_v1`)**: Base URL + optional API Key (supports keyless Ollama/LM Studio as well as OpenAI/DeepSeek) + `model`. Preserves per-cue indices in structured JSON output, enforces batch size/character caps, returns partial results cleanly on batch failure, and prompts explicit user confirmation before sending subtitles to external cloud endpoints.
- **`apps/echo_backend` alignment**: Add optional `GATEWAY_API_KEY` env var — when configured, require `Authorization: Bearer <GATEWAY_API_KEY>` on `/v1/*`; when unset, remain open for private self-hosting.

---

## 5. Cover Scraper & Media Import Contracts (`Stage 2.8`)

### 5.1 Cover Scraper Migration (`engine_media` / `apps/echo_app`)
- Define `CoverScraperProvider` with `TvMazeCoverProvider`, `ItunesCoverProvider`, `TmdbCoverProvider` registered in `ServiceProviderRegistry` under `ServiceDomains.coverScraper`.
- Reuse `MediaTitleParser`, `SecretStore` (encrypted TMDB Key), and `OutboundUrlPolicy`.

### 5.2 Media Import Capability Seams (`packages/engine_vfs`)

Keep `VfsAdapter` intact as the low-level transport seam. Layer `MediaImportProvider` with optional capability interfaces (no no-op methods forced on Local/RSS):
- `BrowsableImportProvider`: `listDirectory(dirPath, {cancelToken})` (Local, SMB, WebDAV, future Cloud Drives)
- `UrlResolvableImportProvider`: `Future<Result<ResolvedMediaManifest, EchoError>> resolveUrl(Uri url, {cancelToken})` (Direct URL, RSS, future YouTube/Social)
- `StreamableImportProvider`: `Future<Result<MediaStreamDescriptor, EchoError>> prepareStream(ImportIntent intent, {cancelToken})` (SMB, WebDAV, Direct URL, RSS, future Cloud Drives)
- `DownloadableImportProvider`: `TaskHandle<MediaDownloadReceipt> downloadMedia(ImportIntent intent, {required String destinationDir})` (Network sources -> local offline file + sidecar subtitles)
- `SubscribableImportProvider`: `fetchUpdates(Uri feedUrl, {since, cancelToken})` (RSS, future channels)

#### Clean Separation of Transient vs. Persisted Import Models
- **`ResolvedMediaManifest`** (*strictly transient — never written to DB or durable sync log* because stream URLs may carry expiring tokens/headers): `manifestId` (short-TTL local cache key), `sourceUrl`, `providerInstanceId`, `title`, `thumbnailUrl`, `durationMs`, `videoStreams`, `audioStreams`, `subtitleTracks`, `canStream`, `canDownload`, `expiresAt`.
- **`ImportIntent`**: `manifestId` (or `sourceUrl`), `providerInstanceId`, `transferMode` (`localReference` | `stream` | `download`), `videoStreamId`, `audioStreamId`, `subtitleTrackIds`.
- **`MediaDownloadReceipt`**: `localMediaPath`, `subtitlePaths`, `title`, `durationMs`, `sourceUrl`, `hostDeviceId`.

#### Mobile Consumption of PC-Downloaded Media (`host_device_id`)
- When PC downloads a large video (e.g., via YouTube in Stage 3B), PC stores `media_items.host_device_id = pcDeviceId`.
- Relay Data Sync replicates metadata, bound subtitles, vocabulary, ~80KB stripped audio clips, and FSRS flashcards to mobile (**never** the large video file).
- Mobile library displays the item with a clean `位于电脑端` badge:
  - **Anywhere (5G / Offline)**: full subtitle reading, word lookup, ~80KB clip audio playback, dictation, and flashcards work without obstruction.
  - **Same LAN (Stage 3B / V1.1)**: via pluggable LAN `PeerTransport`, mobile can stream the original video directly from PC or pull an offline copy to mobile storage.

---

## 6. Pluggable Transport & Dual-Plane E2EE Peer Delegation (`Stage 2.9`)

### 6.1 Transport Abstraction (`packages/engine_sync`)

Relay is **not** a `ServiceProviderRegistry` entry; it is a pluggable **Transport Channel** abstraction:
- **`PeerTransport` / `RelayChannel`**: pluggable implementations for Cloudflare Workers + DO (`CloudflareRelayTransport`), self-hosted Relay, and future same-LAN direct transport (`LanPeerTransport`).
- **Dual-Plane Separation (Critical Security Invariant)**:
  1. **Durable Data Sync Plane** (existing `SyncRelayTransport`: `createPairing`, `joinPairing`, `push`, `pull` with cursor): carries persistent study mutations (`SyncOperation` sealed via `SyncSealer`).
  2. **Ephemeral TTL RPC Plane** (`PeerRpcChannel`): carries short-lived, non-persisted, E2EE-sealed RPC frames (`PeerRpcRequest`, `PeerRpcProgressEvent`, `PeerRpcTerminalEvent`) with strict TTL (e.g., `60s` for resolve). Signed URLs and temporary tokens **never** enter the durable sync log.

### 6.2 PC-Side Authorization & Safety Policy

Encryption (`SealedSyncEnvelope`) proves confidentiality, **not** authorization. Every PC acting as a peer execution host enforces:
1. **Master Switch & Per-Device Allowlist**: PC setting `允许已配对设备远程下载` (default OFF until explicitly enabled) + per-paired-device capability grant (`deviceId -> allowedActions: ['resolve', 'download']`).
2. **PC-Owned Storage & Quota**: Mobile requests NEVER pass `destinationDir`. PC always writes into its own configured library download directory and checks free-disk/quota thresholds before starting.
3. **Cached `manifestId` & Track-ID Binding**: When PC runs `resolve`, PC caches `ResolvedMediaManifest` locally in memory with short TTL (e.g., `15 min`) keyed by `manifestId`. Mobile's `download` RPC may ONLY reference `(manifestId, videoStreamId, audioStreamId, subtitleTrackIds)` from that cached manifest — never arbitrary URLs or command flags.
4. **Replay, Rate-Limit & Bounded Queue**: Deduplicate `requestId`, reject expired timestamps, enforce bounded concurrent downloads on PC (default max `2` active, remaining queued, cancellable via `cancel(jobId)`), and persist job status in PC's `remote_jobs` table so mobile can query progress after reconnect.
5. **`PeerDelegated<T>` Wrapper**: Mobile wraps desktop-only providers (e.g., future YouTube) with `PeerDelegated<T>`, checking online authorized PC peers first and surfacing a clear Chinese prompt (`请先在已配对电脑端启动 Echo Speak 并开启远程下载授权`) when unavailable.

### 6.3 End-to-End Mobile <-> E2EE Ephemeral Relay <-> PC Sequence

```mermaid
sequenceDiagram
  actor User as User (iPhone / iPad)
  participant UI as Import and Track Selector
  participant Wrap as PeerDelegated Wrapper
  participant Ephemeral as Relay Ephemeral RPC Plane (E2EE)
  participant PC as Paired PC (Authorized Host)
  participant Jobs as PC remote_jobs and Library
  participant Sync as Relay Durable Data Sync

  User->>UI: Paste YouTube URL
  UI->>Wrap: resolveUrl(url)
  Wrap->>Ephemeral: listAuthorizedPeers("builtin.import.youtube")
  alt No online authorized PC
    Ephemeral-->>Wrap: []
    Wrap-->>UI: Err(peerOffline / permissionDenied) + clear guide
  else Online authorized PC found
    Wrap->>Ephemeral: Seal PeerRpcRequest(action: "resolve", url)
    Ephemeral-->>PC: Deliver ciphertext (non-persisted, TTL 60s)
    PC->>PC: Verify device allowlist -> run local resolveUrl(url)
    PC->>PC: Cache manifestId (TTL 15m)
    PC->>Ephemeral: Seal PeerRpcTerminalEvent(ResolvedMediaManifest)
    Ephemeral-->>Wrap: Deliver ciphertext response
    Wrap-->>UI: Show Video / Audio / Subtitle selector
    User->>UI: Confirm ImportIntent(manifestId, track IDs)
    UI->>Wrap: downloadMedia(intent)
    Wrap->>Ephemeral: Seal PeerRpcRequest(action: "download", manifestId, track IDs)
    Ephemeral-->>PC: Deliver ciphertext command
    PC->>Jobs: Validate manifestId + quota -> enqueue (max 2 concurrent)
    loop While downloading
      PC->>Ephemeral: Seal PeerRpcProgressEvent(jobId, fraction, bytes)
      Ephemeral-->>UI: Update progress bar
    end
    PC->>Jobs: Ingest file (host_device_id = pcId) + subtitles
    PC->>Ephemeral: Seal PeerRpcTerminalEvent(MediaDownloadReceipt)
    Jobs->>Sync: Push metadata / subtitles / clips (no big video)
    Sync-->>User: Library shows item ("位于电脑端"); study anytime, LAN stream later
  end
```

---

## 7. Settings IA & Responsive Search UI (`feature_settings`, `feature_player`)

### 7.1 Settings Navigation (Single Source of Truth for CRUD)

```text
设置
├── 字幕 (_SettingsSubView.subtitles)                      [Stage 2.7]
│   ├── 字幕供应商 (_SettingsSubView.subtitleProviders)
│   │   ├── 免 Key 公共源（Wyzie Subs / OpenSubtitles 公共索引 + 隐私说明）
│   │   ├── 官方免费 API 预设（Assrt / SubDL / OpenSubtitles 官方 API）
│   │   └── 自定义供应商（+ 添加：名称 / 地址 / 可选 Key 留空无鉴权 / 连通测试 / 同步范围）
│   ├── 翻译供应商 (_SettingsSubView.translationProviders)
│   │   ├── Echo 网关翻译（echo_http_v1）
│   │   └── OpenAI 兼容 AI 翻译（Base URL / 可选 Key / Model / 连通测试）
│   └── AI 字幕模型管理 (_SettingsSubView.models)           [仅本地模型，移除旧网关卡片]
└── 刮削器 (_SettingsSubView.scraper)                       [Stage 2.8 迁至新底座]
```

- Built-in import sources continue to surface strictly inside the **Import Center** (`导入视频`, `导入音频`, `导入剧集`, `SMB`, `WebDAV`, `RSS 播客`, `在线视频链接`).
- Relay continues to surface strictly through the minimalist **Orca-style pairing UI** in `我的` (zero sync schema jargon), with PC-side remote download toggle & device authorization living inside paired-device management.

### 7.2 Responsive `OnlineSubtitleSearchDialog`

- **First-Use Consent Gate**: If keyless public providers have not yet been acknowledged and no other subtitle provider is enabled, show a one-time consent prompt explaining that titles/OSDB hashes will be sent to selected third-party subtitle services, with keyless providers pre-checked for one-tap `同意并启用`.
- **Top Bar**: Auto-cleaned editable query input (from `MediaTitleParser`), editable `S/E` chips when detected, slot selector (`学习语主轨` / `母语副轨`), language filter chips, search button.
- **Wide Layout (`width >= 560`)**: Left provider rail (`~160px`) with pinned `全部 (<total>)` tab + one tab per enabled provider (spinner / count badge / warning icon); right result list with `下载绑定` action and per-provider inline error + `重试` button.
- **Narrow Layout (`width < 560`, iPhone Portrait)**: Left rail automatically collapses into a horizontal scrollable provider tab strip above the full-width result list.
- **`SubtitleTrackManagerSheet`**: Delegates directly to `OnlineSubtitleSearchDialog` (removes duplicated inline search code).

---

## 8. Stage-by-Stage Execution & Verification Plan

| Stage | Packages | Key Deliverables (TDD First for Pure Logic) | Exit Gate |
| :---: | :--- | :--- | :--- |
| **Stage 2.7** | `core_foundation`, `core_database`, `engine_subtitle`, `apps/echo_backend`, `feature_settings`, `feature_player`, `apps/echo_app` | String-keyed provider base, `TaskHandle<T>`, `EchoErrorCode` additions, `SecretStore`, `OutboundUrlPolicy`, `MediaTitleParser`; Drift `service_provider_instances` + `service_secrets` + transactional legacy migration; `SubtitleSearchProvider` / `SubtitleTranslationProvider` / `OsdbFileHasher` (local + VFS range) / Isolate `SubtitleArchiveExtractor` / `SubtitleSearchAggregator` / `ImdbIdResolver` cache; optional `GATEWAY_API_KEY` in `echo_backend`; `设置 → 字幕` UI + consent gate + responsive tabbed `OnlineSubtitleSearchDialog` + multi-file ZIP picker. | All unit/widget tests & `vitest` green; `flutter analyze --fatal-infos` clean; Windows release smoke test green. |
| **Stage 2.8** | `core_database`, `engine_media`, `engine_vfs`, `feature_settings`, `apps/echo_app` | `CoverScraperProvider` migrated onto registry & `SecretStore` (TMDB Key encrypted); `MediaImportProvider` capability interfaces + `ResolvedMediaManifest` / `ImportIntent` / `MediaDownloadReceipt` + thin registration of Local/SMB/WebDAV/RSS/DirectURL; `media_items.host_device_id` schema column + `位于电脑端` badge support. | Existing `cover_scraper_service_test.dart` & VFS tests green; migration & capability contract tests green. |
| **Stage 2.9** | `core_database`, `engine_sync`, `engine_vfs` | Pluggable `PeerTransport` / `RelayChannel` dual-plane interfaces (durable sync log vs ephemeral TTL RPC); `PeerRpcService`, `PeerDelegated<T>`, `remote_jobs` table, PC authorization allowlist + `manifestId` lock + bounded queue (max 2) + local mock end-to-end RPC contract tests (**no YouTube/social downloader binaries yet**). | Contract tests covering resolve/download/cancel/offline/unauthorized/replay/reconnect recovery all green. |
| **Stage 3A** | `apps/echo_backend`, `engine_sync`, `feature_settings` | Cloudflare Durable Objects WebSocket Hibernation Relay deployment + live E2EE data sync & `PeerRpcService` cross-device hardware verification. | Real Windows <-> iOS pairing, encrypted sync, and ephemeral RPC verified on physical devices. |
| **Stage 3B / V1.1** | `engine_vfs`, `engine_sync`, `feature_import`, `apps/echo_app` | Throwaway `yt-dlp -J` manifest prototype + legal/store distribution review -> PC-hosted YouTube/social import, unified network offline download queue (SMB/WebDAV/RSS/YouTube), same-LAN `PeerTransport` video streaming/pull, cloud drive plugins, optional `.rar`/`.7z` extraction. | Legal/store sign-off + end-to-end PC/mobile verification. |

---

## 9. Risk & Mitigation Matrix

| Risk | Severity | Mitigation |
| :--- | :---: | :--- |
| Plaintext API keys in SQLite | High | `SecretStore` + `CredentialCipher` from Stage 2.7; migrate and wipe plaintext `cover.tmdbApiKey`; redact secrets in log exports. |
| SSRF via custom provider URL / RSS / direct link / PC remote download | High | Unified `OutboundUrlPolicy` blocking private/localhost/metadata IPs with per-hop redirect checks (LAN exception strictly scoped to confirmed SMB/WebDAV). |
| Signed stream URLs leaked into durable sync log | High | Separate Ephemeral TTL RPC Plane from Durable Data Sync Plane; `ResolvedMediaManifest` never persisted to sync logs. |
| Unauthorized or abusive PC remote downloads from paired mobile | High | PC master toggle + per-device allowlist + PC-locked download root/quota + short-TTL cached `manifestId` + `requestId` replay guard + bounded concurrency (max 2). |
| Non-film media (YouTube/podcasts) failing IMDb-based subtitle search | Medium | Empty-state CTA directly linking to `AI 生成字幕`; Stage 3B YouTube manifest surfaces native subtitle tracks directly. |
| Zip-bomb / path-traversal in downloaded subtitle archives | Medium | Isolate execution + byte/ratio/entry caps + strict filename sanitization; clear `unsupportedFormat` copy for `.rar`/`.7z`. |
| Microsoft Store / MSIX & App Store policies for YouTube downloading; LGPL muxing; `yt-dlp` breakage | High (Stage 3B) | iOS never ships downloader binaries (PC delegation only); formal legal/distribution review and LGPL ffmpeg check required before Stage 3B implementation; modular downloader allows updating/disabling without core changes. |
| Keyless public subtitle sources (Wyzie / OSv3) rate-limiting or sunsetting | Medium | One-time user consent + per-provider timeout/circuit breaker + `ImdbIdResolver` TTL cache + reliable official free-key presets & custom `echo_http_v1`. |
