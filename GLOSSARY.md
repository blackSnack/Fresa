# Echo Speak Domain Glossary

Canonical vocabulary for Echo Speak specs, issues, code identifiers, UI copy, and tests. Always prefer these terms over avoided synonyms.

| Canonical Term (UI / Domain) | Code / Schema Identifier | Definition | Avoided Synonyms |
| :--- | :--- | :--- | :--- |
| **统一影音资料库** (Unified Media Library) | `MediaItems` (`feature_library`) | 当前学习语库中所有已导入的音视频。音轨和字幕语言不改变条目归属，也不隐藏已导入条目。 | 按音轨语种过滤 |
| **学习语库** (Study Library) | — | 一种学习语言下独立的媒体、分组、学习档案和学习记录。相同原片可以分别导入多个学习语库。 | 全局媒体列表 |
| **来源配置** (Source Configuration) | — | 各学习语共用的连接或订阅信息。用户在目标库主动导入后才产生媒体条目。 | 已导入内容 |
| **音频轨道** (Audio Track) | — | 媒体中可单独选择的声音轨道。每条音轨有自己的延迟和增益，同语种可以有多条音轨。 | 学习语主轨 |
| **单资源** (Media Item) | `MediaItems` (`media_type`: `'video' \| 'audio'`) | A single video or audio resource referenced by local path / Security-Scoped Bookmark or remote/stream URI. | File entry, media asset (when referring to library items) |
| **虚拟剧集** (Virtual Series) | `MediaContainers` (`kind`: `'series' \| 'podcast'`) | Logical multi-episode container (`media_containers`) whose episodes (`media_items`) can mix local, SMB, and WebDAV sources with natural episode ordering (`Ep2` before `Ep10`) and unique series title enforcement. | Folder-bound series, directory playlist |
| **自定义合集分组** (Custom Group) | `CustomGroups`, `CustomGroupMembers` | User-created organization bucket (e.g., `美剧精听`, `播客磨耳朵`) that can hold both standalone media items and virtual series. | Tag, smart folder |
| **SMB** | `source_scheme = 'smb'`, `RemoteConnections.protocol = 'smb'` | Windows/Samba file share protocol. UI label MUST be `SMB`. | `NAS` (forbidden on import cards) |
| **WebDAV** | `source_scheme = 'webdav'` | HTTP/HTTPS WebDAV remote storage protocol. | Cloud drive |
| **RSS 播客** (RSS Podcast) | `source_scheme = 'rss'`, `MediaContainers.kind = 'podcast'` | Audio podcast feed imported via RSS URL as a subscribable podcast container or selected episodes. | Audio stream |
| **在线视频链接** (Online Stream URL) | `source_scheme = 'stream'` | Direct `.m3u8` / `.mp4` or supported online media URL validated before adding to library. | Remote link |
| **学习语主轨** (Primary Target Track) | `SubtitleBindings` (`slot = 'primary_target'`) | 承载学习文本的字幕轨道。语种用于判断相关学习功能是否可用，换轨不切换学习语库。 | Main subtitle |
| **母语副轨** (Secondary Native Track) | `SubtitleBindings` (`slot = 'secondary_native'`) | Optional native-language subtitle track aligned against the primary target track with independent `±0.1s` (`offset_ms`) delay adjustment. | Translation track (as slot name) |
| **盲听模式** (Blind Mode) | `SubtitleDisplayMode.blind` | Playback subtitle mode masking common words with underlines while revealing only vocabulary above the user's CEFR threshold. | Hidden subtitles (separate from independent hide toggle) |
| **AI 生成字幕** (AI-Generated Subtitles) | `origin_type = 'ai_asr'` | User-facing term for on-device ASR subtitle generation (`whisper.cpp` in Stage 3). | `Whisper` (forbidden in user-facing UI copy) |
| **智能翻译** (Smart Translation) | `origin_type = 'ai_translate'` | User-facing term for batch-translating the primary target track into the secondary native track. | Machine translate, LLM translate |
| **非破坏性字幕补丁** (Non-Destructive Subtitle Patch) | `SubtitlePatches` | Per-cue timestamp or text edit stored in SQLite without ever mutating embedded or read-only remote subtitle files. | In-place subtitle edit |
| **内容寻址资产池** (CAS Asset Pool) | `AssetBlobs` (`PersistentAssets/`) | 各学习语库独立保管的派生文件集合，包括学习切片、缩略图和字幕副本。完整原始媒体下载独立管理。 | Temp cache, media copy |
| **磁吸切片剪辑器** (Magnetic Clipper) | `Clips` (`feature_player`) | Zoomable (`1x–8x`) dual-track (frames/waveform + subtitle cues) in-place clipper whose In/Out handles snap magnetically (`±150ms`) to subtitle boundaries. | Video trimmer, cutter |
| **脱离原片资产** (Detached Asset) | `Clips.is_source_detached = 1` | A clip/flashcard/dictation item whose original media item was removed via Smart Delete while preserving its stripped ~80KB CAS audio playable offline. | Orphan clip |
| **智能删除** (Smart Delete) | Smart Delete state machine (`feature_library`) | Deletion workflow that NEVER deletes user's original local files on disk and, when learning records exist, defaults to `仅移除原资源，保留学习记录` (`is_source_detached = 1`). | File delete, hard delete |
| **全屏专注听写** (Zen Mode) | `feature_dictation` | Full-screen distraction-free dictation workspace hiding all outer navigation, offering word-by-word instant feedback (default) and full-sentence blind diff. | Quiz mode, test mode |
| **宽松判分** (Loose Grading) | `DictationGrader` | Dictation grading ignoring case, punctuation, and missing apostrophes (`dont == don't`). | Strict string match |
| **FSRS 闪卡** (FSRS Flashcard) | `Flashcards`, `ReviewLogs` (`feature_flashcards`) | Spaced-repetition flashcards scheduled via FSRS (`fsrs_stability`, `fsrs_difficulty`, `due_at`) across `word`, `subtitle`, and `clip` categories (plus future `phrase`), isolated by `language_code`. | SRS cards, Anki cards |
| **冻结 5 键操作栏** (Frozen 5-Control Bar) | Flashcard bottom action bar | Mandatory immutable 5-control flashcard footer: `...`, `简单` (Easy), `翻转` (Flip), `忘记` (Forgot), and original media circular thumbnail. | Custom card toolbar |
| **语言等级配置** (Language Profile) | `LanguageProfiles` | Per-language isolated CEFR level (`A1`–`C2`) and installed offline resource pack metadata. | Global proficiency |
| **Relay 跨端配对** (Relay Pairing) | `SyncOps` (`engine_sync`, Stage 3) | Minimalist Orca-style device pairing (QR + 180s 6-digit code) using E2EE encrypted op logs and ~80KB CAS blobs without exposing database/sync jargon. | Sync table setup, CRDT mesh |
| **结果契约** (Result Contract) | `Result<T, EchoError>` (`core_foundation`) | Mandatory return type for all cross-package service/engine calls; uncaught exceptions MUST NOT cross package boundaries. | Raw throws |
| **服务供应商** (Service Provider) | `ServiceProviderInstance`, `ServiceProviderRegistry` (`core_foundation`) | Modular, string-keyed (`domain`, `typeId`, `instanceId`) service plugin covering subtitle search, subtitle translation, cover scraping, and media import, configured in `service_provider_instances`. | Hardcoded gateway, monolithic client |
| **供应商凭据库** (Secret Store) | `SecretStore`, `service_secrets` (`core_foundation` / `core_database`) | Encrypted credential storage backed by `CredentialCipher` (`ChaCha20+HMAC`, upgradeable to `libsodium`) referenced by `credential_ref`; secrets are never stored in plaintext. | Plaintext API key setting |
| **跨端传输通道** (Peer Transport) | `PeerTransport`, `RelayChannel` (`engine_sync`) | Pluggable E2EE transport infrastructure (Cloudflare Relay, self-hosted Relay, future LAN direct) separated from `ServiceProviderRegistry` and split into a durable Data Sync Plane and an ephemeral TTL RPC Plane. | Relay provider (as content supplier) |
| **远程代执行** (Peer-Delegated Execution) | `PeerRpcService`, `PeerDelegated<T>`, `remote_jobs` (`engine_sync`) | Authorized, E2EE delegation where mobile/tablet sends `resolve`/`download` intents over the ephemeral RPC plane to an online paired PC (e.g., for desktop-only media sources) under PC-enforced path, `manifestId`, and concurrency limits. | Remote shell, unauthenticated RPC |
| **宿主设备** (Host Device) | `media_items.host_device_id` (`core_database`) | Paired device storing the full original media file; mobile shows `位于电脑端` while allowing full offline study of subtitles, vocab, ~80KB clips, dictation, and flashcards (and same-LAN streaming/pull in Stage 3B). | Cloud media copy |
| **学习语种切换** (Study Language Switch) | `settingsActiveLanguageProvider` → workspace rebind | Switching the active study language with a single confirmation and no level step inside the switch; after the switch the shared ladder shows the now-active language's level (its saved level, or its starting level on first use), and only then can that level be edited. Cancel or failure leaves the previous language, workspace and page untouched. | 立即切换, 一键换库, 二次选级确认 |
| **等级徽章** (Level Badge) | language row / ladder header badge | The per-language level marker on a language row. Shows only that language's own scale label (`N5`, `HSK1`, `TOPIK 1`, `A1`). Only the active study language's badge is editable and opens that language's ladder; the other rows' badges are read-only and do not respond to taps — a language's level can only be edited after switching to it. Onboarding language + level selection is a separate flow. | CEFR 双标签, `A1 · N5` |
| **起始等级** (Starting Level) | language pack `defaultLevel` | The level a language starts at when its profile is first created: the lowest level of that language's own scale. Never inherited from another language's level. | 统一 B1, 写死英语等级 |
| **母语（释义语言）** (Native / Gloss Language) | `app.nativeLanguage` | The language used for dictionary short glosses and the translation target. Changing it never changes the UI locale, the study library, or existing media subtitles. | 翻译与界面语言, 界面语言（as a synonym） |
| **首选刮削源** (Preferred Scrape Source) | `cover.scraper*` / enabled provider order | The ordered list of enabled cover providers whose order is the scrape priority; only enabled providers appear in it. | 自动推荐, 刮削源自动排序 |
| **基础盲听短释** (Basic Blind Gloss) | `GlossResolutionSource.basicFirstSense` (`isContextVerified = false`) | 无增强语义包/模型、增强故障降级或增强单条无法确定词义时，经 `BasicLexiconGlossPort` 从基础词库取得的目标语言首义短释；严格受明确 CEFR 等级、熟悉度、语气词/缩写大小写与必拒过滤约束，内部保留未验证来源，绝不伪装为语境消歧短释。 | 已验证语境义, 机器翻译释义, 缩写展开 |
| **盲听语境短释** (In-context Blind Hint) | `blindShowGloss` + `GlossResolutionSource.enhanced*` + shared `BlindGlossHint` | One short sense of a word as used in the current cue produced by a ready enhanced semantic pack/model (`isContextVerified = true`), shown identically in normal playback, fullscreen and single-sentence study. When enhanced resolution cannot determine a sense, per ADR-0010 the pipeline may fall back to **基础盲听短释** while preserving provenance; missing/unleveled/filtered words remain strictly blank. | 机器翻译释义, 缩写展开 |
| **设备身份** (Device Identity) | `DeviceClass` (`core_foundation`) | 集中识别的三要素：真实操作系统（Windows / macOS / iOS）、设备形态（桌面 / 平板 / 手机）与朝向；由组合根的单一信号源生产，供布局骨架、弹层容器与播放器外观读取，不随窗口宽度改变。 | 平台策略（PlatformPolicy）, 窗口宽度判定, 屏幕断点 |
| **设备形态** (Device Form Factor) | `DeviceFormFactor` | 桌面 / 平板 / 手机三档；iOS 由系统 idiom 判定，桌面恒为桌面。窗口宽度不是形态，只用于呈现细化分档（列数、面板尺寸、侧栏宽度变体）。 | 手机/PC 断点, 分辨率分类 |
| **端口** (Port) | `*Port` 接口（`engine_*` / `core_foundation`） | 业务可依赖的稳定抽象：只描述能力与结果，不暴露具体 SDK、数据库表、算法或供应商。实现由适配层提供，注入由组合根完成。 | 接口（泛指）, 服务（作端口同义词） |
| **适配器** (Adapter) | `adapter_*` 包、`apps/echo_app/lib/src/adapters/` | 端口的具体实现，持有 SDK、数据库或系统能力；可整包替换，替换时其它层零改动。 | 驱动, 插件, 底层库 |
| **组合根** (Composition Root) | `apps/echo_app` | 唯一构造适配器并注入端口的位置；其它任何模块不得构造具体实现。 | 启动器, 依赖注入容器 |
| **应用用例** (Application Use Case) | `feature_*/lib/src/application/` | 一个用户动作的编排：确认、顺序、取消、回滚与迟到写归属；无 Flutter、无数据库，只调用端口。 | 业务逻辑（泛指）, service（作用例同义词） |
| **领域模型** (Domain Model) | `core_foundation` 纯 Dart 类 | 跨端口传递的不可变值对象，不带数据库注解与表语义。 | 数据类（Drift 生成类）, 实体 |
| **端口占位** (Port Placeholder) | 端口模块内的占位 provider | 端口模块声明的默认可注入点；未在组合根覆盖时必须抛错，绝不提供可用默认实现。 | 默认实现, 兜底实现 |
| **表写所有权** (Table Write Ownership) | `adapter_storage` 与 `core_database` | 只有存储适配器可写表；其它模块只能经端口表达意图，不得出现插入、更新、删除或原生 SQL。 | 仓储直接写库, 就地更新 |
| **粗粒度义项** (Coarse-Grained Sense) | `CoarseSense` (`engine_language`) | 面向学习者的归并义项：同一词元与词性下，核心短释相同或无感知差异的细粒度词网义项合为一项，明显跨义分支保留拆分。 | 原始细粒度 synset, 词典全部义项 |
| **零模型单义快路径** (Monosemy Fast Path) | Tier-1 (`engine_language`) | 不调用神经网络，仅对单义词或粗粒度诸义同释词直接输出已审校盲听语境短释的确定性路径。 | 规则选义, 首义兜底 |
| **词元难度过滤表** (Lemma-POS Difficulty List) | 第 0 层难度表 (`engine_language`) | 按「词元 + 词性」标注客观等级（A1–C2）的独立过滤表，用于跳过低于用户等级的常见已知词；不写入义项自身客观难度（义项级缺失仍为未知）。 | 义项级 CEFR, 个人熟悉度 |
| **有效字幕快照** (Effective Subtitle Snapshot) | `SubtitleSnapshotPort` (`engine_subtitle`) | 经非破坏性字幕补丁、时间轴映射、轨道偏移、双轨对齐与带回指分段后，供普通播放、全屏、单句精学、剪辑与听写共用的唯一字幕与时间视图。 | 原始字幕缓存, 各自拼装字幕 |
| **音频通道仲裁** (Audio Focus Coordinator) | `AudioFocusCoordinator` (`engine_audio_shadow` / `engine_playback`) | 协调主播放、CAS 回放、跟读录音、听写音效与离线词典发音五条通道互斥、后台/切页停止、失败回滚与中断响应的纯规则层。 | 各页面各自停播, 假音频会话 |
| **库内资产引用账本** (Per-Library Asset Reference Ledger) | `asset_blob_refs` (`core_database`) | 各学习语库内按实体显式登记派生资产引用的账本，用于单事务智能删除与零误删清理，取代手工整型计数。 | 全局 CAS 计数, 手工 ref_count |
| **个人熟悉度** (Personal Familiarity) | `PersonalFamiliarity` (`engine_language`) | 单个学习语库内记录用户对词元的掌握状态（未接触 / 在学 / 已掌握），仅由学习行为驱动，优先级高于词元难度过滤表，绝不以客观难度自动写入已掌握。 | 客观等级, CEFR 等级 |
| **字幕语境快照** (Cue Gloss Snapshot) | `CueGlossSnapshot` (`core_foundation` / `engine_language`) | 绑定不可变字幕修订指纹的单句语境分析结果，按词元在句中的精确位置记录粗粒度义项与盲听语境短释，供普通播放、全屏播放与单句精学共用。 | 临时查词缓存, 页面自查结果 |
| **语义资源包** (Semantic Resource Pack) | `LanguageResourcePack` (`engine_language`) | 按语言独立按需下载、附校验清单与授权声明的离线词库与可选模型包；存放于独立可重建目录，卸载不影响任何学习语库或学习记录。 | 内嵌模型, 旧词典文件 |
