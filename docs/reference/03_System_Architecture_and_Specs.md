# Echo Speak — 系统架构与工程技术规范（Architecture Specification）

## 1. 总体架构：Local-First 模块化单体

系统遵循 **本地优先（Local-First）** 与 **清晰分层（Clean Architecture）** 原则，通过 Melos 在编译期强制约束依赖方向：

```text
┌────────────────────────────────────────────────────────────────────────────┐
│ L4 · Presentation & Feature Modules（界面与业务特性层）                      │
│  [apps/echo_app: 响应式壳层]   [core_style: 4维纯Token皮肤引擎]              │
│  [feature_library] [feature_player] [feature_dictation]                    │
│  [feature_flashcards] [feature_import] [feature_settings]                  │
├═════════════════════ 三轨混合通信机制 (Service / EventBus / Stream) ═════════┤
│ L3 · Core Capability Engines（核心能力引擎层 · 严禁依赖 Flutter UI）          │
│  [engine_vfs]          统一存储协议（Local / WebDAV / libsmb2 / RSS / URL）   │
│  [engine_media]        libmpv 播放、A-B循环、抽帧、80KB Opus/AAC 音频剥离     │
│  [engine_subtitle]     编码探测、多格式解析、ASS清洗、双轨对齐、非破坏性补丁   │
│  [engine_language]     CEFR分级、词形还原、离线ECDICT、短语Trie、多语种包      │
│  [engine_audio_shadow] AudioSession蓝牙防降质、PCM波形与F0语调曲线、评测钩子   │
│  [engine_ai]           whisper.cpp FFI 端侧推理、批量智能翻译与视觉帧扩展口    │
│  [engine_sync]         libsodium XChaCha20-Poly1305 密文信封 + Relay 增量同步 │
├────────────────────────────────────────────────────────────────────────────┤
│ L2 · Persistence & Foundation（数据持久化与基础契约）                        │
│  [core_database: Drift SQLite + FTS5 + CAS Asset Pool + Backup/GC]         │
│  [core_foundation: Result<T, EchoError> / CancelToken / EventBus / Logger]  │
├────────────────────────────────────────────────────────────────────────────┤
│ L1 · Cloud & Native Adapters（云端基础设施与双端原生桥接）                    │
│  [Windows Win32/C++: WASAPI设备/拖拽/无边框窗] [iOS Swift: Bookmark/Audio]   │
│  [Cloudflare Backend: Workers(Hono) + KV + Durable Objects(WS) + Dual R2]   │
└────────────────────────────────────────────────────────────────────────────┘
```

### 1.1 模块间三轨通信规范
1. **Service Registry（强类型接口调用）**：用于请求-响应操作（如 `vfs.listEntries(uri)`、`dict.lookup(word)`），所有跨包方法统一返回 `Result<T, EchoError>`，禁止跨包抛未受检异常。
2. **Domain Event Bus（领域事件总线）**：用于跨模块松耦合通知（如 `ClipCreatedEvent` 触发听写题库与 Sync 日志更新；`MediaDetachedEvent` 触发切片独立归档态刷新）。
3. **Reactive Data Streams（高频数据流）**：用于播放进度（30ms 节流）、录音音量电平、AI 推理进度推送（所有耗时 `>300ms` 任务必须接收 `CancelToken` 并暴露 `Stream<TaskProgress>`）。

---

## 2. 核心子系统技术设计

### 2.1 统一媒体源（Unified Media VFS）
所有本地与远程资源抽象为统一 URI 寻址：
- `local-bookmark://<bookmark_id>/rel_path`（iOS 保存 Security-Scoped Bookmark，Windows 保存标准路径）
- `smb://<conn_id>/share/path`、`webdav://<conn_id>/path`
- `rss://<feed_id>/<episode_guid>`、`stream://<url_hash>`
- `asset://clips/<sha256>.opus`（原片移除后仍永久有效的剥离音频）

**远程流式播放架构**：放弃容易在 iOS 锁屏时断流的本地 HTTP 代理端口，直接通过 **`libmpv` 自定义流回调（`stream_cb`）+ 进程内环形预读缓存（Ring Buffer）**，把 WebDAV HTTP Range 与 `libsmb2` 分片读取直接喂给解复用器，实现 1GB+ 远程视频秒级起播与随机拖动。

### 2.2 音视频内核与 80KB 轻量资产剥离
- **解码渲染**：基于 `media_kit (libmpv)`，Windows 启用 D3D11VA 硬解与 HDR Tone-Mapping，全端支持 `0.6x–1.6x` 变速不变调与多音轨切换。Stage 3 上架前通过 `native_libs/build_libmpv_lgpl.sh` 剔除所有 GPL 编码器以符合 App Store 合规要求。
- **资产剥离（CAS 内容寻址存储）**：保存切片或收藏闪卡时，后台调用 FFmpeg / `AVAssetExportSession` 无损抽取对应区间音轨并转码为 **`Opus / AAC 64kbps`**（10 秒仅约 `80KB`），以内容 `sha256` 存入 `PersistentAssets/` 并登记 `asset_blobs` 引用计数，供离线播放与 Relay 跨端同步。

### 2.3 字幕解析流水线与非破坏性补丁
采用五级管道过滤器：
1. **EncodingDetector**：自动探测 UTF-8 / GBK / Big5 / Shift-JIS / EUC-KR，杜绝老式字幕乱码。
2. **FormatParser**：解析 `SRT / ASS / SSA / VTT / LRC / SMI`；遇蓝光 `.sup`/`.sub` 图片字幕标记 `UnsupportedImageTrack` 并引导在线检索或 AI 生成。
3. **Normalizer**：清洗 ASS 定位/字体特效代码；自动识别双语混排文件并提示拆分至主/副两轨。
4. **DualTrackAligner**：以学习语主轨为时间戳基准，按时间重叠率动态匹配母语副轨，并叠加独立 `±100ms` 延迟偏移。
5. **Non-Destructive Patch Layer（`subtitle_patches`）**：用户修改单句起止时间或文本时，绝不篡改内嵌或只读远程原文件，仅将增量补丁写入 SQLite `subtitle_patches` 表动态合并。

### 2.4 跨端蓝牙跟读防降质（AudioSessionManager）
- **iOS / iPadOS**：播放原声阶段维持纯播放类别（保留蓝牙耳机 A2DP 高音质立体声）；点击麦克风跟读瞬间，通过原生 Swift 插件调用 `setPreferredInput` 强制切换至设备内置麦克风采集人声，避免蓝牙协议跌落至 8kHz 单声道通话模式（HFP）。
- **Windows**：通过原生 WASAPI 插件在设置中支持独立绑定「音频输出设备」与「麦克风输入设备」，绕开蓝牙 Hands-Free AG Audio 通道。

### 2.5 4 维纯 Token 换肤引擎（`core_style`）
通过 Flutter `ThemeExtension<EchoStyleTokens>` 注入以下 4 类纯样式变量，锁死所有页面的布局骨架与交互元素：
1. **色彩令牌**：`bgCanvas` / `bgSurface` / `bgElevated` / `textPrimary` / `textSecondary` / `accentPrimary` / `accentAcoustic` / `borderSubtle`。
2. **几何与描边**：`borderWidth`（`1.0px` 或 `1.5px`）、`cardRadius`（`6px` 博朗工业 / `12px` 纸墨钴蓝 / `14px` 京都纸墨）。
3. **排版字体**：`subtitleFontFamily`（衬线体 vs 无衬线体）、`monoFontFamily`（等宽时间码与听写槽位）。
4. **生词标注变体**：`VocabHighlightStyle`（`underline` 底部色线 / `brush` 抹茶笔刷扫底 / `bracket` 博朗技术方括号）。

### 2.6 多模态 AI 扩展预留契约
所有未来 AI 能力（字幕语法精讲、当前视频帧画面解析、智能跟读评测）均接收只读上下文快照 `LearningContextSnapshot`（含当前语种、用户 CEFR 等级、当前句与前后上下文、按需调用 `captureCurrentFrame()` 获取的 720p 帧字节流），不直接耦合播放器实例。

---

## 3. Cloudflare 全家桶统一后端架构（`apps/echo_backend`）

后端采用单仓 **TypeScript + Hono + Zod + Wrangler** 部署于 Cloudflare 边缘网络（绑定自有域名 `api.echospeak.app`）：

1. **Workers (Hono)**：提供 `/v1/subtitles/search`、`/v1/subtitles/download`、`/v1/translate`、`/v1/manifests` 与 `/v1/relay/*` 接口及速率限制。
2. **KV**：存储字幕检索与下载的 **24 小时短期代理缓存**（自动过期销毁，合规不存永久版权库）以及 Relay **6 位临时配对码**（TTL 180 秒）。
3. **Durable Objects（启用 WebSocket Hibernation API）**：每个已配对设备组对应 1 个 `RelayRoom` 实例，内置 DO SQLite 维护设备公钥信任表与 30 天内加密增量操作日志（`sync_ops`），连接空闲时自动休眠零计费。
4. **R2 双存储桶**：
   - `echo-public-assets`：绑定 CDN 域名托管 Whisper 量化模型、多语种词典包与 `manifest.json`。
   - `echo-relay-blobs`：私有桶中转 ~80KB E2EE 加密切片音频，采用 Presigned URL 预签名直传，并配置 **30 天自动过期 Lifecycle 清理规则**。
