# Spec: Echo Speak Stage 2.95 F1 — 四层解耦架构、多学习语物理库、设备身份与跨端验收闭环

- **规划地图**: [Wayfinder: Echo Speak Stage 2.95 规划与架构路线图](https://github.com/blackSnack/Fresa/issues/116)
- **唯一代码基线**: `master` (`9de13ef`, 当前规划工作树 `0939fb9`)
- **适用 ADR 与设计裁定**: ADR-0001–ADR-0004、ADR-0005（设备身份与平台能力边界）、ADR-0005（学习语库归属）、ADR-0007（四层端口与组合根）、ADR-0008（分库存储生命周期与资产账本）、`#120` 逐页 UI 裁定、`#121` 多语言工作区收口、`#123` 四层端口、`#124` 解耦与行为保留边界、`#126` 验收与交付门禁
- **交付层级**: Feature Spec（本 Issue 贴 `spec`，**不贴 `ready-for-agent`**；具体实施由直挂本 Spec 的平铺 Tickets 推进）

---

## Problem Statement

在 `master` 基线上，Echo Speak 已具备单机英语精听、切片、听写、FSRS 闪卡与多来源导入的完整闭环，但在进入多语种长期演进和跨端（Windows + iOS/iPadOS）并行迭代前，存在五类结构性瓶颈：

1. **业务层与具体实现紧耦合**：多个 `feature_*` 直接依赖数据库和媒体 SDK，大多数 `engine_*` 直接读写 Drift 表，11 张数据表被非归属模块写入，现有架构守卫仅 4 条正则规则无法拦住越权依赖，替换播放器内核、抽帧器、磁吸策略、供应商或语言包都会牵动 UI 与业务代码。
2. **多学习语隔离不闭环**：单库结构难以把不同学习语的媒体、分组、播放进度、字幕绑定、派生资产和学习档案物理隔离；同一部影片用不同配音分别在两个学习语中学习会产生冲突；跨语言后台任务写回缺少严格的归属与陈旧性保护。
3. **窗口宽度被当成设备身份**：29 处平台判断散落各层，导航骨架、弹层形态与播放器全屏外观依赖窗口宽度断点。Windows 窄窗会错误变形为手机底部标签与贴底 Sheet，iPad 分屏也会失真，且在 Windows 上无法可靠预览和验证手机/平板真实布局骨架。
4. **资产引用计数、音频会话与供应商链路存在隐式兜底和假成功**：`asset_blobs.ref_count` 易误删剧集封面或泄漏孤儿文件，删除整部剧集拆分多事务并在主线程同步删文件；SQLite 运行在主线程且无 WAL；音频会话在异常时静默回退假实现并吞错；字幕对齐、智能翻译、在线搜索与连通检测存在旧网关兜底、原文回填与假成功；Windows 切片解码对 MKV/Opus/FLAC 易失败；iOS 安全书签缺少成对释放。
5. **部分既有 UI 语义与 Stage 2.95 需求冲突**：包括假 ASR 模型展示可下载动作、母语联动 UI locale、语言切换体验与等级徽章可编辑范围不一致、刮削器与字幕页布局分散，以及缺少统一的跨端留痕验收门禁。

---

## Solution

以 `master` 为唯一代码基线，彻底落地四层端口架构与零豁免 AST 守卫、按学习语分库存储与库内显式资产账本、集中设备身份与跨端独立布局、以及全链路零隐式兜底/零假成功治理，同时完整保留所有已冻结的既有交互与功能：

1. **四层端口 + 唯一组合根**：业务界面层（`feature_*/ui/`）仅依赖本模块应用用例层（`feature_*/application/`，无 Flutter）与共享契约/设计令牌；用例层只调用领域端口（`engine_*` 仅依赖 `core_foundation` 且互不依赖）；具体数据库、媒体内核、远程来源、外部供应商与系统胶水全部收口至适配层（`adapter_storage`、`adapter_media`、`adapter_sources`、`adapter_providers` 与 app 平台胶水），并由 `apps/echo_app` 作为唯一组合根装配；以 `package:analyzer` AST 零豁免守卫（16 条生产规则 + 2 条测试守卫）加 9 维双实现测试与两项 Windows 真实替换演练实证可替换性。
2. **多学习语独立物理库与后台 Isolate 存储**：建立 `global.sqlite`（全局偏好、当前语指针、五语等级镜像、全局来源配置与凭据、共享下载引用）与按学习语按需创建的 `study_<lang>.sqlite`（不做旧 v4 单库迁移），全面切换为后台 Isolate + WAL + 连接复用，以库内显式 `asset_blob_refs` 账本与单事务硬删 `media_items` + UUIDv4 闭环智能删除与 D24 防串写；冷启动非阻塞延后清扫；切库严格先验后切失败回滚。
3. **集中设备身份与跨端独立布局**：引入纯 Dart `DeviceClass`（真实 OS + 设备形态 + 朝向）作为唯一设备身份源，彻底解耦窗口宽度与设备身份；Windows 设置最小窗宽 `640×480` 且提供 `设置 → 诊断` 4 组逻辑视口预设及 `--dart-define` 调试预览；iPad 分屏不降级底部标签且零溢出。
4. **五语基础闭环、轨道管理与全链路零假成功**：交付五语基础包与单次确认切库、`我的 → 任务中心`、统一「轨道管理」（含音轨延迟 `±10s/50ms`、增益 `±20dB/1dB` 与防削波）、播放器「更多 → 跳过片头片尾」居中弹层与剧集批量应用、唯一 `SubtitleSnapshotPort` 覆盖 5 处消费方、`AudioFocusCoordinator` 五通道仲裁、Windows `libmpv → MF` 切片解码、SSRF 与 iOS 安全书签成对释放、RSS 订阅与单集分离、以及彻底清零对齐/翻译/搜索/检测/音频会话五类隐式兜底与假成功。
5. **双阶段诚实验收**：在 Windows 完成三层留痕证据包（自动化硬门 + 回环 E2E + Release 6 域逐页截图 + 4 组设备身份预览 + 外部实连如实标 `ENV_BLOCKED`）与 CI 未签名 iOS 构建，推进至「Windows 已验收 / 待 iOS 真机统一验收」，最终由用户在物理 iPhone + iPad 完成 6 项真机独占硬门禁后关闭阶段。

---

## User Stories

1. As a language learner, I want each study language (`en`/`es`/`ja`/`zh`/`ko`) to have its own isolated Study Library (media items, virtual series, custom groups, playback progress, subtitles, clips, flashcards, dictation records, and language profile), so that studying the same video with different audio tracks in two languages never mixes my progress or learning assets.
2. As a language learner, I want the Unified Media Library to display all imported videos and audios in my active Study Library without hiding them by audio track or subtitle language, so that I always see everything I explicitly imported.
3. As a language learner, I want tapping an inactive language row in Settings to show a single confirmation dialog without an extra level-selection step, and keep me on Settings after switching while refreshing the library and displaying that language's saved level (or starting level `A1`/`A1`/`N5`/`HSK1`/`TOPIK 1` on first use), so that switching languages is fast and predictable.
4. As a language learner, I want only the currently active study language's Level Badge in Settings to be editable (showing its own scale label like `N5`, `HSK1`, `TOPIK 1`, `A1`), while inactive language badges remain read-only, so that I never accidentally edit or create an empty database for an inactive language.
5. As a language learner, I want switching study languages to save my current playback progress and verify opening the target database in the background before stopping playback and closing the mini-player, and to roll back cleanly with zero state loss if cancelled or failed, so that a failed switch never disrupts my session.
6. As a language learner, I want my global Source Configurations (SMB, WebDAV, RSS Podcast, Online Stream URL, and Service Providers) to be shared across all study languages while imported entries belong strictly to the active Study Library, so that I do not have to re-enter server credentials after switching languages.
7. As a language learner, I want long-running background tasks (such as imports or translations) to continue uninterrupted when I switch study languages, be inspectable and controllable (pause/resume/retry/cancel) in `我的 → 任务中心`, and write back exclusively to their originating Study Library (or discard as stale if the target item was deleted or replaced), so that switching languages never causes cross-library corruption.
8. As a language learner, I want deleting a global remote connection to warn me that all study languages may be affected, leave already-downloaded media playable, and show `来源不可用` with a re-link option for undownloaded remote entries instead of silently falling back to unauthenticated requests, so that credential removal is safe and transparent.
9. As a language learner, I want RSS imports to distinguish between subscribing as a podcast container (which supports incremental refresh and hides manual `+ 添加分集`) and importing selected individual episodes, while letting me manage saved RSS sources directly inside the RSS import flow, so that podcasts and manually curated series stay clean.
10. As a language learner, I want Smart Delete (both single-item and full-series) to never delete my original local files on disk, default to `仅移除原资源，保留学习记录` keeping stripped ~80KB CAS audio playable offline, and never accidentally delete a shared series cover or another library's shared download, so that my learning records and disk files are always safe.
11. As a language learner, I want deleting an item and re-importing the same file path later to assign a brand-new never-reused media identifier, so that late background jobs from the deleted item can never overwrite the newly imported item.
12. As a language learner, I want to manage subtitle tracks and audio tracks from a unified `轨道管理` entry with two tabs, switch audio tracks immediately from the first level without clutter, and adjust per-track audio delay (`±10s`, `50ms` step) and gain (`±20dB`, `1dB` step) with independent resets on the second level, so that out-of-sync or quiet dubs are easy to fix.
13. As a language learner, I want my selected audio track, delay, and anti-clipped gain to apply live during playback and be baked into newly created clips, flashcards, and dictation items without double-applying compensation on later review playback or altering existing clips, so that study audio always matches what I heard.
14. As a language learner, I want a `更多 → 跳过片头片尾` centered modal in the player titlebar where I can type `MM:SS`, use the current playback position, and optionally apply my audio track or intro/outro settings to the whole series with explicit confirmation (skipping unmatched episodes), so that binge-studying a series is effortless.
15. As a language learner, I want automatic intro/outro skipping and next-episode advance to trigger only during normal continuous playback (never during single-sentence loop, AB loop, shadowing, clip preview, or when manually seeking into the skip zone), so that intensive study is never interrupted unexpectedly.
16. As a language learner, I want normal playback, fullscreen playback, single-sentence study, the Magnetic Clipper, and Zen Mode dictation to all read from one consistent Effective Subtitle Snapshot (including secondary-only cues, non-destructive patches, and track offsets), so that subtitles never disappear or drift between views.
17. As a language learner, I want importing unsubtitled media or mismatched-language subtitles to behave honestly: unmatched primary tracks stay empty with the 3-action guide (`本地外挂字幕` / `在线检索字幕` / `AI 生成字幕` showing honest unavailable status), and explicit primary-subtitle language mismatch shows a notice that keeps playback/subtitles/AB-loop working while pausing vocabulary analysis, card creation, and dictation until fixed.
18. As a language learner, I want cutting clips on Windows from MKV/Opus/FLAC videos and WebDAV-authenticated streams to succeed atomically (cleaning up partial files if saving rolls back), so that clipping works reliably across formats and remote sources.
19. As a language learner, I want audio channels (main playback, CAS review playback, shadowing mic capture, dictation SFX, and offline TTS) to be centrally arbitrated so switching tabs or backgrounding stops playback and cleanly aborts recording, device/mic failures report real errors instead of fake success, and my chosen Windows output device routes both main playback and CAS playback.
20. As a language learner, I want Chinese/Japanese IME composition during Zen Mode dictation to never trigger premature word checking, Enter looping, or sound effects, and non-English languages to use safe basic tokenization without crashing, so that multi-language dictation is stable.
21. As a language learner, I want Settings to clearly reflect real capabilities and semantics: `母语（释义语言）` never changes UI locale, fake ASR model rows show static `未安装 / 本阶段不提供` without fake download buttons, `通用字幕偏好` sits above the subtitle tabs, new Service Providers default to OFF, saving an API key never auto-enables a provider, manual health checks never return fake success, and cover scraping follows the ordered `首选刮削源` of enabled providers.
22. As a language learner, I want subtitle search to show provider warnings instead of silent empty results, and Smart Translation to strictly use my selected enabled provider (retrying the same provider at most once per batch before aborting cleanly with zero source-text backfill and zero hidden gateway fallback), so that I never get corrupted translations or mystery failures.
23. As a desktop user on Windows, I want narrowing my app window (down to `640×480`) to keep the desktop left sidebar (collapsing to an icon rail), centered dialogs, and desktop fullscreen player appearance instead of morphing into mobile bottom tabs or bottom sheets, so that desktop multitasking feels native.
24. As an iPad user, I want portrait mode to use the bottom 5-tab bar, landscape mode to use the left fixed sidebar, dialogs to stay centered, and Split View / Slide Over to preserve my device skeleton with zero layout overflow, so that iPad layouts stay coherent in every orientation and multitasking width.
25. As an iPhone user, I want portrait mode to preserve the bottom 5-tab bar (`资料库 | 听写 | 闪卡 | 导入 | 我的`), bottom rounded sheets, and mobile portrait fullscreen player appearance, with proper Security-Scoped Bookmark cleanup and real `AVAudioSession` interruption/anti-HFP handling, so that mobile intensive listening is reliable.
26. As an engineer maintaining Echo Speak, I want a zero-waiver AST architecture guard (`tool/check_architecture.dart`) covering all 16 production rules and 2 test-isolation rules, plus dual-implementation substitutability proofs across all 9 dimensions (and two real Windows substitution drills), so that swapping media engines, frame extractors, clip strategies, providers, schedulers, or adding a 6th language requires zero edits to UI or core business logic.
27. As an engineer validating cross-platform layouts on Windows, I want a `kDebugMode`-only preview switcher under `设置 → 诊断` with 4 logical viewport presets (`390×844`, `768×1024`, `1024×768`, `375×1024`) plus `--dart-define=ECHO_DEBUG_FORM_FACTOR=...`, so that I can verify all 4 device skeletons via 100% real layout paths before physical iOS sign-off.
28. As a release owner, I want a commit-bound Windows 3-layer acceptance report (`docs/qa/stage-295-windows-acceptance.md`) that honestly marks missing external LAN/API environments as `ENV_BLOCKED` instead of fake PASS, pairs with an unsigned CI iOS build, and hands off a clear 6-gate checklist for unified physical iPhone/iPad acceptance, so that no unverified build is ever handed off.

---

## 改什么（What to Change）

1. **四层端口与包结构（ADR-0007）**：新增 `engine_library`、`engine_playback`、`adapter_storage`、`adapter_media`、`adapter_sources`、`adapter_providers` 6 个 Melos 包；在 `core_foundation` 沉淀跨端口纯 Dart 领域模型与共享词汇；将所有 `feature_*` 按 `ui/` 与无 Flutter `application/` 分层；`engine_*` 剥离所有 Drift/`core_database`/SDK/跨 engine 依赖；`apps/echo_app` 成为唯一组合根，端口占位未覆盖一律抛错；同步收紧 `AGENTS.md` §2 并校验 `engine_sync` 未来接缝签名（本轮不实现）。
2. **AST 零豁免架构守卫（#123、#126 §5）**：将 `tool/check_architecture.dart` 升级为 `package:analyzer` AST 检查，实现全部 16 条生产规则 + 2 条 `feature_*/test/` 防走后门规则，每条配正负双向夹具（`tool/arch_guard_test.dart`），零 waiver/零 baseline/零注释豁免，按规则随清零 PR 棘轮转严并删除旧正则守卫。
3. **设备身份与跨端独立布局（ADR-0005、#122、#126 §2）**：集中 `DeviceClass` 信号源，迁移导航骨架/弹层/播放器全屏外观至设备身份，清零散落 `Platform.is*` 与宽度冒充身份（含 `engine_vfs` SMB UNC 构造注入），锁 Windows 最小窗宽 `640×480` 与 iPad 分屏零溢出，新增 `设置 → 诊断` `kDebugMode` 4 组逻辑视口预设与 `--dart-define` 注入。
4. **分库存储、资产账本与非阻塞宿主（ADR-0005 归属、ADR-0008、#121、#124 §6）**：新建 `global.sqlite` + 每学习语 `study_<lang>.sqlite` Schema（不做旧 v4 迁移），以 `asset_blob_refs` 替代整型 `ref_count`，字幕载荷迁出 `app_settings`，取消假 `dictation-anchor-<lang>` 闪卡行；`adapter_storage` 全面使用后台 Isolate + WAL + `busy_timeout=5000` + 连接复用；单事务 Smart Delete 硬删 `media_items` + UUIDv4 + 提交后异步 `File.delete()`；`main.dart` 正式接线、冷启动延后清扫、先验后切失败回滚。
5. **五语工作区、UI 裁定与任务中心（#120、#121、V7 清单）**：五语基础包（`en`/`es`/`ja`/`zh`/`ko` 与起始级 `A1`/`A1`/`N5`/`HSK1`/`TOPIK 1`）、切库单次确认、仅当前语徽章可改级与自身标签、阶梯初始语种修复、母语改释义语言不联动 UI locale、假 ASR 静态未安装、字幕页通用偏好上移、资料库/导入页头与按类型重名拦截、新增 `我的 → 任务中心` 与 D22–D24 跨切库后台写回。
6. **来源、供应商、媒体内核、音频仲裁、字幕与学习解耦（#124）**：
   - `adapter_sources`：SSRF 校验、iOS 安全书签成对释放（全路径含 OSDB 哈希）、RSS 全局源管理与订阅/单集分离（播客隐藏 `+ 添加分集`）、删除全局连接静态全语提示与读时「来源不可用」+ 重关联；
   - `adapter_providers`：清零旧网关、`Wyzie`、假 `HealthCheckable`；`_selectedAiProviderId` 生效、单批同源最多重试 1 次禁原文回填、透出搜索 `warnings`、默认关闭与存 Key 不自动启用、封面刮削改按 `service_provider_instances` 与全局「首选刮削源」排序并释放旧引用；
   - `adapter_media` + `engine_playback`：拆 4 端口、迁出 `MediaKitEngineAdapter`、透传 `MediaSourceHandle` 鉴权头至抽帧/提取池、补齐 Windows `libmpv → MF` AAC M4A 切片解码；
   - `AudioFocusCoordinator`：5 通道仲裁、删假会话与 iOS 空 `catch`、切页/切后台停播停录、中断/拔插/WASAPI 断开中止、Windows 主播放+CAS 输出设备路由；
   - 统一「轨道管理」（音轨延迟 `±10s/50ms`、增益 `±20dB/1dB` 分别重置并作用于播放与新切片）+ 播放器「更多 → 跳过片头片尾」居中弹层与剧集批量应用；
   - 唯一 `SubtitleSnapshotPort` 统一 5 处消费方 + 清零 Silero VAD→250Hz 与副轨音频对齐兜底 + 字幕语种不一致提示条与受限态；
   - `ClipUseCase` 单事务原子写回滚、听写 IME 组词保护与语言包分词、`ReviewSchedulerPort` 隔离 `fsrsStability`。

---

## 不改什么（Do Not Change）

1. **不做旧数据库迁移**：不实现旧 v4 单库到分库的迁移、备份/回退/rehearsal 或未确认语种历史归类（结构变化直接替换新库，留待第三阶段后再评估）。
2. **不直接继承 `alex/stage-2.95-*` 生产代码**：仅作审计证据与守卫访问器思路参考，不整体合并其 39k 行改动。
3. **不改已冻结的 UI 骨架与交互**：
   - iPhone / iPad 竖屏底部 5 标签顺序与桌面 / iPad 横屏左侧固定侧栏不变；
   - 导入本地/远程文案（`导入视频`/`导入音频`/`导入剧集` 无语种角标；`SMB` 严禁写 `NAS`、`WebDAV`、`RSS 播客`、`在线视频链接`）、非递归扫描、自然排序、本地大文件零拷贝不变；
   - 普通/全屏播放交互、快捷键、三态字幕循环 + 独立隐藏、磁吸剪辑（1x–8x、`±150ms`）、合成参考波形不变（不新增真实波形渲染，不新增单句字幕编辑 UI）；
   - 听写入口页（仅当前语言+等级与呼吸圆形「开始」）、Zen 模式、6 组音效不变；
   - 闪卡按 `master` 现状保持 3 键底部栏 + 右上角 `...` 及 5 个未接线开关默认关闭不变；单句精学两处既有坏桩单列于 [#137](https://github.com/blackSnack/Fresa/issues/137)，本阶段不顺手改动；
   - 轨道管理一级不显延迟，音轨二级不展示编码/声道/采样率，不做 AI 音轨语种检测，剧集详情不加播放设置入口；
   - 保留 Orca 风格 Relay 配对 UI，不实现 Stage 3 同步/Relay/LAN/ASR/音频分离/AI 导师/新 FSRS 算法/运行时热替换。
4. **不交付非英语四语的完整语义能力**：西/日/中/韩本轮只闭环 UI/切库/独立物理库/基础分词与匹配规则，不交付完整词典/客观难度/语境释义。
5. **绝不删除用户本地原文件**，也不让 WinMM SFX / SAPI5 TTS 接管输出设备切换。

---

## Implementation Decisions

- **四层依赖规则与包边界（ADR-0007）**：
  - 界面层（`feature_*/ui/`）仅依赖同包 `application/`、`core_foundation`、`core_style`；严禁 import `engine_*`、`adapter_*`、`core_database`、Drift 或任何 SDK。
  - 用例层（`feature_*/application/`）为纯 Dart，严禁 `package:flutter/`、`dart:ui`、Drift、`adapter_*` 或兄弟 `feature_*`。
  - 端口层（`engine_*`）仅依赖 `core_foundation`、`package:riverpod`（Dart-only 占位声明）与纯 Dart 工具库；严禁 `core_database`、Drift、媒体/网络 SDK 或互相 import（跨领域值对象统一落 `core_foundation`）。相对现行 `AGENTS.md` §2 第 1 条收紧并同步更新该文件。
  - 适配层（`adapter_storage`、`adapter_media`、`adapter_sources`、`adapter_providers` 与 app 内平台胶水）实现端口；只有 `adapter_storage` 拥有表写所有权；所有存储端口方法显式携带 `libraryId`，不读全局当前库。
  - 端口占位 `Provider` 默认抛错，仅在 `apps/echo_app` 唯一组合根覆盖，配启动自检。
- **AST 守卫棘轮策略（#123、#126 §5）**：
  - 采用 `package:analyzer` 语法树访问器，覆盖 14 条依赖/边界规则 + 2 条设备身份规则 + 2 条 `feature_*/test/` 测试防走后门规则。
  - 仓库不设 waiver 文件、baseline 或豁免注释；每条规则与清零其违规的实施票在同一 PR 转严，附正/负双向夹具，确保每一步合并 CI 恒绿；全量清零后删除旧正则守卫。
- **设备身份与呈现细化（ADR-0005）**：
  - `DeviceClass`（真 OS + `DeviceFormFactor` 桌面/平板/手机 + 朝向）置 `core_foundation`，由组合根单一信号源提供；平台能力支持性由各自端口以 `Result<T, EchoError>` 表达，不集中到设备身份。
  - 导航骨架由形态+朝向决定，弹层由形态决定（手机贴底 Sheet、平板/桌面居中对话框），全屏播放器外观由「手机+竖屏」决定；窗口宽度仅作呈现细化分档（侧栏全栏/图标栏、列数、面板夹紧）。
  - Windows 设最小窗宽 `640×480`；调试预览通过 `设置 → 诊断`（`kDebugMode` 零 Release 编译）与 `--dart-define` 共用同一覆盖点，提供 4 组逻辑视口预设（`390×844` / `768×1024` / `1024×768` / `375×1024`）。
- **分库存储与资产账本（ADR-0008）**：
  - `global.sqlite` 存放全局配置、当前学习语指针、五语等级镜像、全局 `remote_connections`（含 `rss`）、`service_provider_instances`、`service_secrets` 与共享完整下载引用；每学习语 `study_<lang>.sqlite` 独立存放业务表、派生字幕载荷、`asset_blob_refs(blob_sha256, owner_kind, owner_id)` 与学习记录。
  - 全部数据库统一 `NativeDatabase.createInBackground` + `WAL` + `synchronous = NORMAL` + `busy_timeout = 5000` + `foreign_keys = ON`；前台库常驻，非当前库按引用计数复用并空闲释放。
  - 单资源与整部剧集智能删除均单事务完成并硬删 `media_items`（配合永不复用 UUIDv4 闭环 D24）；事务提交后异步 `File.delete()` 清理本库归零物理文件，配首帧后孤儿清扫。
- **媒体、音频、字幕与学习解耦（#124）**：
  - 媒体拆为 `PlaybackTransportPort`（+不透明 `VideoRenderSurface`）、`FrameThumbnailPort`、`AudioExtractionPort`（Windows 补齐 `libmpv → MF` AAC M4A 编码）与 `ClipTimelineStrategy`；所有调用透传带 `httpHeaders` 的 `MediaSourceHandle`。
  - `AudioFocusCoordinator` 纯 Dart 编排 5 通道，移除 `FakeAudioSessionBridge` 与 iOS 空 `catch`，补齐中断/拔插/WASAPI 断开监听；Windows 设备路由覆主播放+CAS。
  - `SubtitleSnapshotPort` 固定 5 步变换管线服务 5 处消费方；非破坏性补丁契约绑定原始句号与偏移前原始时间；清零 4 类隐式兜底与假成功（翻译单批最多同源重试 1 次、禁原文补漏）。
  - 切库后后台任务不中断，通过全局任务中心观测并携带 `(libraryId, mediaId, sourceIdentity)` 事务校验写回；删除全局连接走读时判定「来源不可用」。
  - `ReviewSchedulerPort` 隔离 `fsrsStability`，新库 `review_logs` 取消假锚点闪卡行。

---

## Testing Decisions

好测试只验证外部可观测行为与端口契约，不绑定私有实现或数据库表细节；测试集中落在以下 **3 条高层接缝**：

1. **组合根端口契约与假设备身份接缝（`ProviderScope` overrides + 假 `DeviceClass`）**：
   - 每个端口维护共享契约套件（含占位默认抛错校验 + 9 维「真实适配器 vs 内存/假实现」同套用例验证：语言包、字幕搜索、字幕翻译、封面刮削、播放传输/渲染、抽帧、音频提取、磁吸采样、复习调度）。
   - 所有 `feature_*/test/` 严禁 import `core_database`/Drift/`adapter_*`，骨架测试强制注入假 `DeviceClass` 并配真实信号源适配器单测（复用既有 `echo_shell_test`、`settings_view_test`、`library_views_test`、`intensive_player_test` 模式）。
2. **本机真实存储 / 回环协议 / 媒体夹具接缝**：
   - **存储子套件**：真实临时目录 `adapter_storage`（SQLite/WAL 后台 Isolate 并发写回、先验后切失败回滚、单事务 Smart Delete 与 `asset_blob_refs` 归零清理、D24 迟到写与 UUIDv4 重导防护、10–12 实体往返映射），延续 `echo_database_test`、`smart_delete_test`。
   - **回环协议子套件**：本机真实 `HttpServer`（带账密 WebDAV 401/Range、RSS 增量去重、直链 Range/404、SSRF 拦截），延续 `live_webdav_e2e_test`、`live_rss_and_stream_e2e_test`。
   - **媒体与夹具子套件**：`tool/fixtures` Case A–E 及真实本地音视频（含 MKV/Opus/FLAC 与带鉴权头回环），验证 Windows `libmpv → MF` 切片与抽帧，延续 `stage255_real_audio_test`、`scenario_fixtures_subtitle_test`。
   - **一次性真实替换演练（非 CI 自动化）**：Windows 上执行 `ffmpeg` 抽帧 + 第二套磁吸策略实机演练，以及不合入主干的播放内核一次性 Spike 分支验证，以 SHA/diff/截图归档。
3. **全仓统一 AST 零豁免架构守卫接缝**：
   - `tool/check_architecture.dart` + `tool/arch_guard_test.dart` 对全部 16 条生产规则 + 2 条测试规则（及 F2 后续并入的双通道规则）执行正例通过、负例精确定位规则 ID 的双向校验。

---

## 验收门禁（Acceptance Gates）

1. **自动化硬门（100% 必绿）**：CI `verify`（`pub get`、`gen-l10n`、`check_architecture.dart`、`arch_guard_test.dart`、`melos run analyze`、`melos run test:unit`）、CI `verify-backend`、全部本机回环 E2E 与 9 维双实现可替换性测试全绿。
2. **两项 Windows 真实替换演练留档**：`ffmpeg` 抽帧 + 第二套磁吸策略实机验证，以及播放内核一次性 Spike 验证分支记录 SHA、零业务层 diff 清单与实机截图。
3. **Windows 三层留痕证据包（`docs/qa/stage-295-windows-acceptance.md`）**：绑定精确 commit SHA，包含自动化硬门结果、Windows Release `echo_app.exe` 6 大功能域逐页截图、4 组设备身份视口预览矩阵截图、外部实连如实标注 `ENV_BLOCKED`（严禁假绿），以及 CI `flutter build ios --release --no-codesign` 绿灯。达成后进入状态 **`Windows 已验收 / 待 iOS 真机统一验收`**。
4. **iOS / iPadOS 物理真机统一验收（6 项不可替代硬门，人类执行）**：物理 iPhone + iPad 实测真实设备形态与分屏骨架、Security-Scoped Bookmark 生命周期、`AVAudioSession` 真实路由/抗 HFP/中断、`AVAssetReader` 多轨延迟增益防削波、真实局域网 SMB/WebDAV 与删连接重关联（以及条件性 Core ML 路径），全部留证后关闭阶段。

---

## Out of Scope

- F2 盲听语境释义管线与三视图快照（归属独立 F2 Spec）；
- F3 免费单词短释调研、词库审校与端侧多义排序器盲测（归属独立 F3 Spec）；
- 旧 v4 单库迁移、迁移演练与历史未确认语种归类；
- 非英语四语完整词典、客观难度与语境释义能力；
- 单句精学面板既有两处功能坏桩（独立跟踪于 [#137](https://github.com/blackSnack/Fresa/issues/137)）；
- Stage 3 能力（Relay 真实同步与配对服务、LAN 直连传输、AI ASR 字幕生成、人声分离、AI 导师、新 FSRS 算法、新聚合下载器、运行时热替换）。

---

## Further Notes

- 关联并列 Spec：F2（盲听语境释义管线）与 F3（免费单词短释调研与实测）。F1 完成后即可独立交付核心架构与跨端能力，不被 F3 实测进度阻塞。
- 所有可见文案与代码标识符须严格遵循 `GLOSSARY.md`（例如使用 `设备身份`、`学习语库`、`来源配置`、`轨道管理`、`SMB`、`AI 生成字幕`、`智能翻译`、`母语（释义语言）`、`首选刮削源`）。
