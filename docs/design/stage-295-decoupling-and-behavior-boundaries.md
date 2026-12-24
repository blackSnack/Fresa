# Stage 2.95 · 供应商、字幕、音视频、剪辑与既有学习功能解耦及行为保留边界（决策记录）

2026-12-25 · [总规划地图](https://github.com/blackSnack/Fresa/issues/116) · [决策票](https://github.com/blackSnack/Fresa/issues/124) · 依赖证据：[耦合盘点与复用清单](https://github.com/blackSnack/Fresa/issues/119)、[四层端口决策记录](stage-295-layer-port-decisions.md) · 前序裁定：[逐页 UI 裁定](stage-295-ui-rulings.md)、[多语言工作区决策收口](stage-295-workspace-decisions.md)、[ADR-0005 设备身份](../adr/0005-device-identity-and-platform-capability-boundary.md)、[ADR-0007 四层端口](../adr/0007-layer-ports-and-composition-root.md)

准绳：`Fresa-Stage-2.95-Requirements.md` §1/§2.1–§2.3/§4。基线：`master` (`9de13ef` / 工作树 `0939fb9`)。

> 本票仅做架构解耦与行为保留裁定，**不产出业务代码**。

---

## 1. 播放与媒体内核边界（Q1）

### 1.1 四端口拆分

将当前耦合在 `feature_player`（`MediaKitEngineAdapter`）与 `apps/echo_app`（`PlatformAudioExtractor`）中的媒体能力拆为 4 个独立可替换端口：

| 端口 | 归属模块 | 职责边界 | 必须透传的上下文 |
|---|---|---|---|
| `PlaybackTransportPort` + 不透明 `VideoRenderSurface` 句柄 | `engine_playback` | 播放传输控制、倍速/临时慢放、AB 循环、音轨列举与切换、音轨延迟/增益与防削波、输出设备选择；`feature_player` 仅挂载不透明渲染面，不再接触 `media_kit` / `VideoController` / `VideoState` | 含解析后路径/书签/代理 URL 与 `httpHeaders` 的 `MediaSourceHandle` |
| `FrameThumbnailPort` | `engine_playback` | 时间线缩略图抽帧与封面/元数据探测，完全独立于前台播放实例 | `MediaSourceHandle`（修复当前无头抽帧池丢失 WebDAV 鉴权头的问题） |
| `AudioExtractionPort` | `engine_playback` | 切片 M4A 剥离（~80KB）与 16kHz PCM 提取，统一服务切片与字幕对齐 | `MediaSourceHandle`、`audioTrackId`、`delayMs`、`gainDb`（含防削波） |
| `ClipTimelineStrategy` | `engine_media` | 纯 Dart 磁吸计算（`±150ms`、最小跨度 `300ms`）与缩略图采样策略 | 媒体时长、缩放进度与有效字幕时间点 |

### 1.2 平台提取补齐与范围冻结

- **Windows 切片解码补齐**：`adapter_media` 在 Windows 上的切片音频剥离由「仅 Media Foundation」补齐为 **`libmpv` 解码 → Media Foundation 编码 AAC M4A**（与既有 PCM 提取链路一致），解决 MKV / Opus / FLAC 切片失败，并承载多音轨与增益/延迟需求。
- **不扩 scope**：现有 `WaveformExtractor` 与跟读参考波形（合成正弦波）维持原样，本阶段不新增真实波形提取/渲染功能。

---

## 2. 音频通道仲裁与零假成功会话（Q2）

### 2.1 五通道统一仲裁

在端口层引入纯 Dart **音频通道仲裁**（`AudioFocusCoordinator`），统一协调 5 条音频通道：主播放、CAS 片段/复习/跟读回放、跟读麦克风采集、听写按键与错误 SFX、离线词典 TTS。

- **生命周期与切换规则**：切换顶层导航页，或应用进入后台且未开启后台播放时，统一暂停主播放、停止 CAS 回放 / TTS / SFX，并**中止进行中的跟读录音**（清理采集态，杜绝静默空轮询）。
- **会话失败回滚**：开启跟读前切换抗 HFP 会话或请求麦克风权限失败时，返回显式 `Err` 并回滚至原播放会话，禁止伪报成功。
- **中断与拔插响应**：iOS 端补齐 `AVAudioSession` 中断与路由变化监听（暂停播放 / 干净中止录音）；Windows 端在 WASAPI 录音端点断开时立即中止采集并上报错误，不再持续轮询空字节。

### 2.2 零假成功与 Windows 输出设备路由

- **彻底删除假会话与吞错**：移除 `MethodChannelAudioSessionBridge` 异常时静默回退 `FakeAudioSessionBridge` 的逻辑（禁止伪造设备列表与权限通过）；移除 iOS `AudioSessionPlugin` 中的空 `do {} catch {}`，原生错误必须沿 `Result<T, EchoError>` 向上透出。
- **Windows 输出设备路由边界**：用户选定的输出设备统一作用于 **主播放 + CAS 回放**（补齐设备 ID 与名称匹配，目标设备失效时显式报错或明确提示回落系统默认，禁止静默无操作）；听写 WinMM SFX 与 SAPI5 离线 TTS 明确跟随系统默认输出，不纳入设备切换范围。

---

## 3. 有效字幕快照、对齐与供应商零兜底（Q3、Q4、Q12）

### 3.1 唯一有效字幕快照（`SubtitleSnapshotPort`）

普通播放、全屏播放、单句精学、**磁吸切片剪辑器**与**全屏专注听写** 5 个消费方一律通过 `SubtitleSnapshotPort.loadEffectiveSnapshot(libraryId, mediaId)` 读取同一份**有效字幕快照**：

- 删除 `LibraryRepository._loadOrderedCues` 重复实现（修复重开媒体时丢弃仅副轨字幕的分歧）与 `DictationScheduler._appendBoundLibraryCues` 直读 `subtitle.blob` 的旁路。
- 补齐全屏面板的 `onTrackUpdated` 同步与 `PlayerLaunchRequest` 副轨标签/偏移透传，保证全屏与普通播放一致。
- **固定变换管线顺序**：
  1. 读取原始字幕载荷（移出 `app_settings`，迁入各学习语库独立存储与资产账本，删除时不留孤儿键）；
  2. 按原始字幕句索引应用**非破坏性字幕补丁**；
  3. 应用时间轴映射（`SubtitleTimelineMap`）与轨道 `offsetMs`；
  4. 执行双轨对齐（`DualTrackAligner`，保留仅副轨字幕）；
  5. 执行显示层分段（`SubtitleSegmenter`），每条输出分段携带 `sourceCueIndices` 回指原始句索引。
- **补丁底层契约（Q12-1）**：Stage 2.95 **不新增**单句字幕编辑界面；底层 `saveCuePatch` 端口统一约定补丁只绑定原始字幕句号与扣除整轨 `offsetMs` 之前的原始时间戳，确保后续微调轨道延迟或切换语言等级重分段时补丁不错位。

### 3.2 对齐、智能翻译、在线搜索与连通检测零隐式兜底

| 能力 | 允许保留的适配器内部细节 | 必须彻底移除的隐式兜底与假成功 |
|---|---|---|
| **字幕对齐** | `adapter_media` 内部音频解码链（Windows `libmpv`/MF、iOS `AVAssetReader`） | 移除 Silero VAD 异常静默降级至 250Hz 能量包络；移除副轨音频对齐失败静默降级至双轨估算；对齐失败直接报错不改库。「按主轨时间估算副轨偏移」若保留仅作显式独立操作（并修正 `timeline_map` 清理）。 |
| **智能翻译** | 单批漏句或 JSON 损坏时，最多对**同一个**选定供应商自动重试 1 次（Q12-2） | 移除旧 `HttpSubtitleGatewayClient` 兜底；修复 `_selectedAiProviderId` 下拉选择被忽略的缺陷，严格调用用户显式选中的已启用供应商；单批重试仍失败时整次中止并报错，**严禁拿未翻译原文回填漏句**，不写副轨、不写缓存。 |
| **在线搜索** | 多已启用供应商并发查询与渐进展示 | 彻底移除旧网关兜底与死代码 `Wyzie`；搜索界面展示供应商返回的 `warnings`（如未匹配 IMDb ID），不得静默显示 0 结果。 |
| **连通检测** | 仅针对已启用且已配置实例，由用户手动触发 | 彻底移除对未实现 `HealthCheckable` 供应商默认返回 `Ok(true)` 的假成功；每个内置供应商补齐真实轻量探测，确实无探测接口的明确返回「不支持连通检测」。 |

---

## 4. 封面刮削、来源、RSS 与安全边界（Q5、Q11）

- **封面刮削**：`CoverScraperService` 彻底改由 `service_provider_instances` 驱动，严格按全局**首选刮削源**（已启用供应商的排序）执行，删除硬编码 `[tmdb, tvmaze, itunes]` 顺序与 `app_settings` 影子键；自动刮削按序命中首个即停，全空时维持现有本地视频首帧截屏兜底；替换封面时释放旧封面资产引用；TMDB 维持现有剧集查询范围不扩 scope。
- **RSS 订阅与单集分离**：已保存 RSS 源归全局**来源配置**（`remote_connections`，`protocol = 'rss'`），在现有 RSS 导入入口内提供已保存源列表与移除操作，不新增顶层导航；导入到当前**学习语库**时严格区分两类动作：
  1. `订阅为音频剧集`：建立 `kind = 'podcast'` 容器并关联 `rss_conn_id`，支持增量刷新新单集，**隐藏**允许混入本地/SMB 文件的手动 `+ 添加分集` 入口；
  2. `导入选中单集`：生成独立音频 `media_items`，不建订阅容器。
- **来源安全与书签生命周期**：`StreamUrlValidator` 与 `RssPodcastService` 统一接入 `OutboundUrlPolicy`（SSRF 校验）；iOS 安全书签改为带释放语义的受控访问句柄，播放关闭、存在性校验、抽帧/切片提取、OSDB 哈希结束后必须调用 `stopAccessing`（补齐当前 0 调用点泄漏，并让 OSDB 哈希支持解析后的书签路径）；Windows SMB 的 `SmbConnectTransport` + UNC 保留在 `adapter_sources` 内部作为同协议传输策略，不跨供应商兜底。
- **删除全局连接与「来源不可用」（Q11）**：`remote_connections` 位于 `global.sqlite`，各**学习语库**位于独立物理库。删除连接前展示静态全语影响提示，确认后仅删除全局连接与对应凭据，不扫描未打开的其他学习语库；任意库加载/播放/刷新远程媒体时，若 `source_conn_id` / `rss_conn_id` 已不存在于全局表，一律在读时判定为 **`来源不可用`**（禁止 Windows 退回无鉴权裸 UNC 或 WebDAV 丢鉴权裸请求），并允许用户在当前库重新关联到已有或新建连接。

---

## 5. 剪辑、单句精学、听写与闪卡边界（Q6、Q7、Q13-2）

- **剪辑单所有权原子保存**：`ClipUseCase` 先提取切片音频（携带发起 `libraryId`、选中音轨、延迟/增益与鉴权头，修复当前硬编码 `'en'` 与丢失 WebDAV 鉴权头问题），再由 `adapter_storage` 在**单次事务**内原子落库（写 `asset_blobs`、各实体引用行与 `clips` / `flashcards` / `dictation_items`）；若事务回滚，立即清理本次新落盘文件，杜绝孤儿字节。
- **听写 IME 防误提交与语言包分词**：当 `TextEditingValue.composing` 有效且未折叠时，屏蔽空格校验、回车错词循环与按键音效，满足中日文输入法组词不误提交；分词与**宽松判分**经 `StudyLanguagePack` 端口执行（英语保留原宽松规则，其余四语提供安全基础分词，不崩溃）。
- **学习证据与调度解耦**：新库 schema 取消 `DictationScheduler.recordAttempt` 写入假 `dictation-anchor-<lang>` 闪卡行的绕道方案（`review_logs` 显式支持听写目标或可空 `card_id`）；抽离 `ReviewSchedulerPort` 与调度无关的展示状态对象，让 `FlashcardsView` 不再直接读取 `fsrsStability`，同时保持现有 FSRS 算法、`忘记 → 听写错题池` 与 `postponeCard` 不计分语义不变。
- **`master` 既有缺口与冻结口径（Q7、Q13-2）**：
  - **单句精学两处纯功能坏桩**：播放按钮仅 `seek` 未 `play`、右上角 `...`「添加到闪卡」为假 Toast——**不借 Stage 2.95 解耦顺手修改**，已单独立项跟踪：[Bug: 单句精学面板播放按钮未触发播放且「添加到闪卡」为假 Toast](https://github.com/blackSnack/Fresa/issues/137)。
  - **闪卡底部操作栏**：`master` 实际渲染为 3 键栏（`简单`、`翻转`、`忘记`）+ 右上角 `...`（`onJumpToSource` 未接 UI）。Stage 2.95 **按 `master` 现状保持布局不动**，不借架构重构改画 UI；后续若恢复 5 键操作栏，须先经 V7 原型确认再单独排期。
  - **未接线偏好开关冻结**：`master` 中 `autoAddToFlashcards`（默认关闭）与 `FlashcardSettingsSheet` 4 个侧边栏开关目前仅持久化未消费，本阶段维持原 UI 与默认关闭不动，不扩 scope。

---

## 6. 库内资产账本、智能删除与宿主防卡顿装配（Q8、Q9、Q10、Q13-1）

详见 [ADR-0008: 分库存储生命周期、库内资产账本与后台隔离执行](../adr/0008-per-library-storage-lifecycle-and-asset-ledger.md)。核心决策摘要：

- **库内资产引用账本（`asset_blob_refs`）**：每个 `study_<lang>.sqlite` 内以显式 `(blob_sha256, owner_kind, owner_id)` 引用行取代手工加减的整型 `asset_blobs.ref_count`（`container` / `media` / `clip` / `flashcard` / `dictation` / `subtitle_binding` / `subtitle_candidate` 独立登记），彻底根治剧集/首集封面共用单引用、独立闪卡漏释放与切片三表共占单引用问题。
- **单事务智能删除 + 硬删 `media_items`**：单资源删除与整部剧集删除均在**单次事务**内完成；两种模式均直接硬删除 `media_items` 行（消除无限堆积的 `is_deleted = 1` 幽灵行，配合永不复用的 UUIDv4 `media_id` 闭环 D24 同路径重导防串写）；保留学习记录模式释放媒体/封面/字幕引用行并保留切片/闪卡/听写引用行，连记录一起删模式一次清空全部关联行与引用行；事务提交后异步 `File.delete()` 清理本库归零物理文件，绝不碰用户原文件或全局共享下载。
- **宿主启动、切库回滚与零主线程 SQLite**：
  - `global.sqlite` 与所有 `study_<lang>.sqlite` 统一使用 `NativeDatabase.createInBackground(file)` + `WAL` + `busy_timeout = 5000` + `foreign_keys = ON`；`adapter_storage` 按 `libraryId` 复用后台连接并按引用计数回收非当前库临时连接。
  - 冷启动只做最小集（打开全局库 + 当前库 + 读首屏偏好），旧 demo 清理、等级镜像补齐与孤儿文件清扫全部**延后至首帧之后**异步执行。
  - 切库（`A → B`）严格「先验后切」：保存 `A` 进度 → 后台 Isolate 打开并校验 `study_B.sqlite`（确认按钮展示轻量加载态）→ 仅校验通过后才停 `A` 播放、关迷你播放器并切换前台指针；打开失败原地回滚，原工作区与播放态零变化。
  - 后台任务写回携带 `(libraryId, mediaId, sourceIdentity)`，事务内校验目标存在且源一致，否则丢弃并标记「结果已过期」。

---

## 7. 改什么 / 不改什么（供 `to-spec` 与 `to-tickets` 直接引用）

| 领域 | Stage 2.95 要改什么 | 明确不改什么 |
|---|---|---|
| 播放与媒体 | 拆 4 端口；迁出 `media_kit`；补齐 Windows `libmpv → MF` 切片解码与音轨延迟/增益/鉴权头透传 | 不改普通/全屏播放交互与快捷键；不新增真实波形渲染 |
| 音频与会话 | 新增 `AudioFocusCoordinator`；删假会话与空 `catch`；补切后台/切页停录、中断与拔插监听；统一主播放+CAS 设备路由 | 不接管 WinMM SFX / SAPI5 TTS 输出设备切换；不做锁屏控制扩展 |
| 字幕与供应商 | 5 处统一走 `SubtitleSnapshotPort`；载荷迁出 `app_settings`；清零对齐/翻译/搜索/检测 4 类隐式兜底与假成功 | 不新增单句字幕编辑 UI；不改在线检索与轨道管理既有视觉骨架 |
| 封面与来源 | 刮削改按 `service_provider_instances` 优先序；RSS 播客隐藏 `+ 添加分集` 并提供已保存源管理；补齐 SSRF、iOS 书签释放与读时「来源不可用」 | 不改 TMDB 剧集搜索范围；不实现全媒体离线下载器；不改本地零拷贝策略 |
| 剪辑与学习 | 剪辑单事务原子写；补听写 IME 防误提交与语言包分词端口；清假锚点闪卡并隔离 `fsrsStability` | 不在本阶段修单句精学坏桩（见 #137）；不改闪卡 `master` 3 键视觉布局；不接线 5 个闲置偏好开关 |
| 存储与宿主 | `asset_blob_refs` 账本；单事务 Smart Delete + 硬删 `media_items`；`main.dart` 接入多库 + 后台 Isolate WAL + 先验后切 + 延后清扫 | 不做旧 v4 单库迁移；不删除用户本地原文件；不实现 Stage 3 同步/Relay |
