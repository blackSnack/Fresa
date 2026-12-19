# Echo Speak — 任务划分、原子 Feature Tasks 拆分与 10 周排期

本文件整合了全部 **10 个 Epic、60 项客户端原子 Feature Tasks**、经深度工程 Review 补齐的 **8 项服务端/基建/测试任务**，以及面向 **「完全 AI 开发 + Cloudflare 全家桶」** 优化的 **10 周冲刺执行路线**。（同步提供配套 Excel 文件 `02_Echo_Speak_Tasks_and_Roadmap.xlsx` 供直接导入项目管理工具）。

---

## 一、深度 Review 后的排期与范围修正摘要

1. **真实工时校准**：60 项客户端任务账面 95 人日，修正底层原生/FFI 隐性工时并补齐 8 项后端/基建/测试任务（+22 人日）与裁剪 5 项低 ROI 复杂度（-20 人日）后，全量研发纯工时约 **123 人日**（含 25% 缓冲约 **154 人日**）。
2. **关键路径重排**：以**垂直切片（Vertical Slice）**取代水平分层——前 4 周集中打通「本地导入 → 精听 → 磁吸切片 → 智能删除 → 听写 → FSRS 闪卡」英语单机可用闭环，第 5–7 周接入 Cloudflare 字幕网关与 WebDAV/RSS/SMB 流式，第 8–10 周收口 Relay 加密同步、端侧 AI 与 LGPL 合规上架。
3. **5 项范围裁剪（降风险增效）**：
   - V1 统一用 `media_kit (libmpv)` 现成预编译库跑通 MVP，将 LGPL 定制重编译移至 Stage 3 发版前，砍掉 V1 iOS 双内核路由（AVPlayer+libmpv）。
   - 砍掉局域网 mDNS 传大视频与手写 CRDT，统一走 Cloudflare Durable Objects + `libsodium` 增量日志。
   - 多语种动态包下载、横屏单句毫秒级校对器与短语 Trie 匹配在库表预留字段，功能延后至 V1.1 增量发布。

---

## 二、60 项客户端原子 Feature Tasks 清单（按 Epic 划分）

### Epic 01：工程基座、本地库与解耦皮肤引擎（6 Tasks）
- **T-01.1 · Monorepo 脚手架与依赖守卫 (`echo_speak/`)**：初始化 Melos 多包结构与 CI 依赖守卫（禁止 `engine_*` 引用 UI 或 `feature_*`）。DoD：双端 `melos bootstrap` 一次通过，违规依赖 CI 自动报错。
- **T-01.2 · 基础契约、事件总线与日志 (`core_foundation`)**：定义 `Result<T, EchoError>`、`CancelToken`、`TaskProgress`、`DomainEventBus` 及 10MB 滚动脱敏日志导出器。DoD：单元测试全绿，支持导出日志压缩包。
- **T-01.3 · Drift SQLite 建库与 FTS5 索引 (`core_database`)**：实现 9 张核心表与字幕 FTS5 全文索引及迁移测试。DoD：建库与迁移测试通过，1 万条字幕检索 `<50ms`。
- **T-01.4 · 4 维纯 Token 皮肤引擎与默认皮肤 (`core_style`)**：实现 `EchoStyleTokens`（色板、圆角描边、字幕字体、生词高亮）与默认「纸墨钴蓝」浅/深色。DoD：切换浅/深无闪烁、无布局尺寸变化，对比度 ≥ 4.5:1。
- **T-01.5 · 三端响应式壳层与 5-Tab 导航 (`apps/echo_app`)**：实现 iPhone/iPad 竖屏底部 5-Tab、桌面/iPad 横屏左侧栏及 Windows 自定义无边框标题栏与 HiDPI 适配。DoD：Windows 125%–200% 缩放清晰无锯齿，切换 Tab 状态不丢失。
- **T-01.6 · 扩展风格包热切换验证 (`core_style`)**：仅通过配置文件注册「京都纸墨」与「博朗声学」两套皮肤。DoD：设置页实时切换 3 套皮肤生效，不改一行业务组件代码。

### Epic 02：跨端原生媒体内核与音频剥离（5 Tasks）
- **T-02.1 · LGPL `libmpv` 跨端编译流水线 (`native_libs`)**：Stage 3 编写脚本剔除 GPL 编码器，产出 Windows DLL 与 iOS xcframework。DoD：符号扫描无 GPL 残留，双端正常加载。
- **T-02.2 · `IMediaEngine` 契约与 Windows 实现 (`engine_media`)**：接入 `media_kit (libmpv)`、D3D11VA 硬解、HDR Tone-Mapping、0.6x–1.6x 变速不变调与多音轨切换。DoD：4K MKV/MP4/FLAC 播放流畅，进度流 30ms 节流推送。
- **T-02.3 · iOS 媒体播放与锁屏后台播控 (`engine_media` + `ios/`)**：iOS 接入 `media_kit` 与 `MPNowPlayingInfoCenter` 锁屏控制及后台音频保活。DoD：iPhone 锁屏切后台音频持续播放不断流。
- **T-02.4 · 毫秒级 A-B 循环与画面抽帧 (`engine_media`)**：实现精度 `≤50ms` 的单句 A-B 循环及 `captureCurrentFrame(maxWidth)` 扩展钩子。DoD：单句循环 20 次无漂移，抽帧 `<200ms` 返回 JPEG。
- **T-02.5 · 轻量音频剥离与 CAS 资产写入 (`engine_media` + `core_database`)**：抽取指定区间音轨转码为 Opus/AAC 64kbps 按 `sha256` 存入 `PersistentAssets/` 并登记 `asset_blobs` 引用计数。DoD：10 秒切片耗时 `<1.5s`、体积 `≤100KB`，相同哈希自动去重。

### Epic 03：多语种 CEFR、离线词典与首次引导（6 Tasks）
- **T-03.1 · 英语 CEFR 词表与词形还原引擎 (`engine_language`)**：集成分级词表与词形还原，按当前语种等级标记超纲生词。DoD：变形词准确还原匹配，单句分析 `<5ms`。
- **T-03.2 · 高频短语 Trie 匹配器 (`engine_language`)**：V1.1 实现 Aho-Corasick 短语优先匹配，合并常见动词短语为单一高亮查词单元。DoD：命中短语不再误拆为 A1 单词。
- **T-03.3 · 本地离线词典与双口音发音 (`engine_language`)**：集成 ECDICT SQLite 与 UK/US 独立发音（TTS + 音频缓存兜底）。DoD：离线查词 `<30ms` 出释义，双口音独立发声。
- **T-03.4 · 多语种独立配置与语言包管理 (`engine_language`)**：实现 `language_profiles` 独立等级读写与按需下载/卸载词典分词包（预留日语 Ruby 假名渲染）。DoD：切换语种学习数据完全隔离，卸载包释放磁盘空间。
- **T-03.5 · CEFR 六级手风琴选择组件 (`feature_settings`)**：实现 A1–C2 六色单选手风琴组件，点击展开能力描述并自动收起其他项。DoD：60/120fps 流畅动画，复用至引导与设置页。
- **T-03.6 · 3 步首次启动引导流 (`feature_settings`)**：实现母语+学习语种与手风琴、生词识别 3 开关实时字幕预览、3 张能力速览卡（全程支持跳过）。DoD：仅首装触发，开关联动预览区即时变化。

### Epic 04：本地导入、虚拟剧集与统一影音资料库（7 Tasks）
- **T-04.1 · 跨端文件引用与失效定位适配器 (`engine_vfs` + `ios/`)**：Windows 保存路径与全局拖拽；iOS 保存 Security-Scoped Bookmark；提供失效检测与重新定位。DoD：iOS 重启后仍可读外部大视频，原文件移走返回 `FILE_MOVED` 并可重绑定。
- **T-04.2 · 本地单文件导入（视频 / 音频） (`feature_import`)**：实现 `导入视频`（手机弹出文件/相册二选一，iOS 支持视频+字幕配对多选）与 `导入音频`；同路径重复导入拦截。DoD：不拷贝大文件进沙盒，重复导入拦截提示。
- **T-04.3 · 本地剧集导入与重名校验闭环 (`feature_import`)**：实现 `导入剧集`（文件夹仅扫当前层 / 多选）→ 新建剧集确认页（自然序、拖拽调序、剧集名实时重名校验拦截）。DoD：重名红字提示且确认键置灰。
- **T-04.4 · 统一影音资料库首页与演示视频 (`feature_library`)**：顶部搜索/视图排序、类型筛选 + 自定义合集分组；首次启动预置 1 个 90s 双语演示短片。DoD：不按语种隐藏资源，演示片可随时移除。
- **T-04.5 · 单资源详情页与异常态展示 (`feature_library`)**：单视频/音频详情页含 `字幕 / 单词 / 切片` 三栏与底部播放键；文件缺失/离线顶部提示条且不阻断查看单词与切片。DoD：点字幕句直达播放器时间点。
- **T-04.6 · 虚拟剧集详情与「+ 添加分集」 (`feature_library`)**：支持本地+SMB+WebDAV 混合来源分集、`+ 添加分集` 多来源选择与去重追加。DoD：同一剧集混排本地与远程分集正常播放。
- **T-04.7 · 智能删除状态机 (`feature_library`)**：删除前检测关联资产；有资产弹出二选一（默认 `仅移除原资源，保留学习记录` 置 `is_source_detached=1` / `同时删除关联记录`）。DoD：绝不删设备原文件，保留后切片音频依然秒播。

### Epic 05：双轨字幕引擎、精听播放器与防降质跟读（8 Tasks）
- **T-05.1 · 字幕编码探测与多格式解析器 (`engine_subtitle`)**：探测 UTF-8/GBK/Big5/Shift-JIS/EUC-KR；解析 SRT/ASS/SSA/VTT/LRC/SMI 并清洗特效代码；识别双语混排与图片字幕轨；生成 `content_fingerprint`。DoD：乱码与特效测试集 100% 通过。
- **T-05.2 · 双轨时间对齐与非破坏性补丁层 (`engine_subtitle`)**：学习语主轨驱动母语副轨时间映射 + 独立 `±0.1s` 偏移 + `subtitle_patches` 增量覆盖。DoD：异源字幕准确对齐，修订不改原文件。
- **T-05.3 · 播放器三端防塌陷主骨架 (`feature_player`)**：Windows/iPad 横屏锁定三栏 Grid、iPad 竖屏双栏、iPhone 单句/列表切换；移动端 4 大手势与桌面全快捷键。DoD：操作时视频高度 0 抖动。
- **T-05.4 · 极简字幕 3 态、点词查义与无字幕空态 (`feature_player`)**：`双语 ↔ 仅学习语 ↔ 盲听` + 独立全隐藏；点词浮层/侧栏联动；无字幕新片内联 3 入口引导卡。DoD：绑定主字幕自动切语种与 CEFR 过滤。
- **T-05.5 · 字幕轨道管理面板 (`feature_player`)**：双槽位现状、副轨延迟微调、内嵌轨列表与本地外挂列表 + `+ 导入本地字幕文件`（双语自动拆分确认）。DoD：播放中随时热切换内外挂字幕。
- **T-05.6 · 单句精学 `(i)` 与毫秒级字幕校对器 (`feature_player`)**：单句独立试播、`单词 / 跟读 / 语法(AI预留)` 三栏、`...` 菜单及 V1.1 横屏时间轴/文本编辑器。DoD：修改后写补丁表并即时刷新。
- **T-05.7 · 跨端音频路由防蓝牙降质 (`engine_audio_shadow` + 原生插件)**：Windows WASAPI 独立麦选择；iOS `AVAudioSession` 录音强制切内置麦采集，耳机保持 A2DP 立体声。DoD：真机连 AirPods 跟读无 8kHz 通话音质降级。
- **T-05.8 · 回声影子跟读、DSP 波形与参数面板 (`feature_player`)**：大圆麦克风录音与 PCM 波形、原声/自录对比、回声自动暂停、单句重复 `N` 次与跳过空白、低频参数收纳。DoD：权限校验正常，连读与跳过空白准确执行。

### Epic 06：专业级可缩放磁吸切片剪辑器（4 Tasks）
- **T-06.1 · 音频波形峰值与时间轴关键帧提取 (`engine_media`)**：异步抽样波形峰值数组与视频时间轴缩略图条存入 `TempCache/`。DoD：10 分钟视频 `<800ms` 呈现可视轨道。
- **T-06.2 · `CustomPainter` 双轨可缩放时间轴 (`feature_player`)**：自绘视频帧+波形上轨与字幕块下轨及毫秒刻度尺，支持 `1x–8x` 平滑缩放。DoD：缩放与滑动稳定 60/120fps。
- **T-06.3 · 磁吸手柄交互、平移与区间试听 (`feature_player`)**：移动端底部原地展开；In/Out 手柄靠近字幕边界 `±150ms` 自动磁吸，长按选区平移，独立游标区间循环试听。DoD：手柄拖拽不与播放器切句手势冲突。
- **T-06.4 · 切片命名保存与全端资产联动 (`feature_player`)**：保存剥离 80KB 音频与缩略图、固化双语快照写入 `clips` 并广播 `ClipCreatedEvent`。DoD：1 秒内同步出现在详情页、闪卡与听写题库中。

### Epic 07：远程存储挂载与在线字幕（6 Tasks）
- **T-07.1 · `libsmb2` 跨端 FFI 与 SMB 连接管理 (`engine_vfs` + `feature_import`)**：SMB 服务器配置、测试连接与系统安全库加密存储凭据。DoD：成功连接 NAS/Windows 共享并列出目录。
- **T-07.2 · WebDAV 适配器与进程内流式桥接 (`engine_vfs`)**：WebDAV 目录列举与 Range 读取；通过 `libmpv` `stream_cb` 进程内回调 + 环形缓存打通流式播放。DoD：1GB 远程视频拖动 `<2s` 起播，iOS 锁屏不断流。
- **T-07.3 · 统一远程文件浏览器 (`feature_import`)**：SMB 与 WebDAV 复用面包屑浏览器，支持单文件直导、文件夹/多选建剧集及记忆 `last_browse_dir`。DoD：两类协议 100% 复用同一浏览组件。
- **T-07.4 · RSS 播客解析与音频剧集订阅 (`engine_vfs` + `feature_import`)**：解析 RSS 音频单集，支持整频道订阅为音频剧集或勾选单集导入，详情页下拉增量刷新。DoD：`<3s` 解析频道并增量拉取新集。
- **T-07.5 · 在线视频直链导入 (`feature_import`)**：校验 `.m3u8`/`.mp4` 直链可播性并拉取标题时长入库。DoD：无效链清晰报错，有效 HLS 流直接播放挂载字幕。
- **T-07.6 · 在线多源字幕检索与一键绑定 (`engine_subtitle` + `feature_player`)**：对接 Cloudflare 聚合网关，提供可自由编辑搜索框，一键下载绑定主/副槽位。DoD：搜索、下载、上屏一气呵成。

### Epic 08：专注听写打字机与 FSRS 闪卡系统（7 Tasks）
- **T-08.1 · 听写极简入口页与空态兜底 (`feature_dictation`)**：全屏仅保留语种等级 + 呼吸大圆 `开始` 按钮；可用题为 0 时仅显一行淡提示直达资料库或配置。DoD：入口无任何杂乱列表。
- **T-08.2 · 三源听写题库调度器与设置页配置 (`feature_dictation` + `feature_settings`)**：按语种隔离调度切片、精听句与错句；设置页支持改题量与勾选资料来源（默认全选）。DoD：取消勾选某资料立即停止出题。
- **T-08.3 · 专注打字机 Zen Mode：逐词即时模式 (`feature_dictation`)**：全屏隐藏外部导航；下划线词槽 + 宽松判分（`dont == don't`）+ 空格跳词 + `Ctrl+H` 提示 + 手机键盘顶条。DoD：桌面纯键盘通关，手机键盘贴合无遮挡。
- **T-08.4 · 专注打字机：整句盲打 Diff 与结算页 (`feature_dictation`)**：右上角切换整句盲打回车红绿 Diff；结算页展示正确率与错词一键入闪卡及重练错句。DoD：错句自动回流错句池。
- **T-08.5 · FSRS 间隔重复调度算法与筛选 (`feature_flashcards`)**：实现 `stability / difficulty / due_at` 计算与来源/状态筛选。DoD：点「简单」拉长间隔，点「忘记」1–3 分钟内重学。
- **T-08.6 · 闪卡三分类视图与一致性 5 键操作栏 (`feature_flashcards`)**：`单词 / 字幕 / 片段` 三分类 + 移动端双视图 / 桌面分栏 + 冻结 5 键栏（`... / 简单 / 翻转 / 忘记 / 原片缩略图`）+ 队列清空完成态。DoD：离线/删片仍秒播剥离音频。
- **T-08.7 · 闪卡设置与快捷边栏配置 (`feature_flashcards`)**：显示模式、4 项边栏快捷开关、自动发音、英语 UK/US 口音与倍速调节。DoD：非英语语种自动隐藏口音行。

### Epic 09：端侧 AI 字幕、智能翻译与「我的 / 设置」（5 Tasks）
- **T-09.1 · `whisper.cpp` 跨端集成与模型管理 (`engine_ai` + `feature_settings`)**：Windows Vulkan/DirectML 与 iOS Metal 加速，按设备内存锁定模型档位，设置页管理下载/校验/删除。DoD：断点续传 + SHA256 校验，低内存设备防 OOM。
- **T-09.2 · 「AI 生成字幕」全链路任务管线 (`engine_ai` + `feature_player`)**：统一命名为 `AI 生成字幕`，远程视频仅抽 16kHz PCM 音频；iOS 前台防息屏 + 每 30 秒断点续转。DoD：10 分钟音频稳定生成并自动绑定。
- **T-09.3 · 副字幕「智能翻译」能力 (`engine_ai` + `feature_player`)**：对接后端批量翻译主轨字幕并本地落库缓存，自动绑定副轨开启双语。DoD：重开视频零重复请求。
- **T-09.4 · 「我的」与「设置」全量收口 (`feature_settings`)**：实现「我的」主页（身份/Relay 简明卡片、设置、联系/分享/反馈/应用标识复制/发送日志）及全部二级设置页与静默 `FeatureFlags`。DoD：发送日志可附带脱敏压缩包。
- **T-09.5 · 存储治理与孤儿资产 GC (`core_database` + `feature_settings`)**：隔离 `PersistentAssets/` 与 `TempCache/`（500MB LRU 上限），引用计数归零自动清理孤儿文件。DoD：清理缓存 100% 保护切片音频。

### Epic 10：Orca 风格 Relay 同步、备份导出与双端发布（6 Tasks）
- **T-10.1 · 设备身份密钥与 `libsodium` 加密信封 (`engine_sync`)**：首次启动生成 Ed25519 密钥，XChaCha20-Poly1305 封装同步载荷，远程连接密码二次加密。DoD：抓包全链路为密文。
- **T-10.2 · Orca 风格 Relay 配对 UI 与握手 (`feature_settings` + `engine_sync`)**：发起端二维码 + 180s 倒计时 6 位码 + 设备管理；加入端扫码/输码握手。DoD：`<3s` 建立信任，界面零同步术语。
- **T-10.3 · 增量日志与 80KB CAS 切片音频同步 (`engine_sync`)**：消费 `sync_ops` 同步配置、进度、字幕补丁、闪卡与复习日志，通过 R2 预签名直传按需同步缺失 80KB 音频，按 `content_fingerprint` 关联跨端同片。DoD：桌面切完片 5 秒内手机 5G 后台同步完成并可听写。
- **T-10.4 · 局域网 mDNS 可选加速通道 (`engine_sync`)**：V1.1 可选实现 `_echospeak._tcp` 局部同步加速，超时 `>800ms` 自动回退 Relay。DoD：切网零报错弹窗。
- **T-10.5 · 全量加密备份与 Anki / Markdown 导出 (`core_database` + `feature_settings`)**：导出/恢复 `.echobackup`（SQLite + 剥离音频）、生成 12 词恢复码及 Anki/Markdown 导出。DoD：重装后 100% 恢复全量学习资产。
- **T-10.6 · 双端构建签名与上架合规模检 (`apps/echo_app`)**：Windows Inno Setup/MSIX 签名安装包 + iOS Archive 与隐私清单及全端回归测试。DoD：干净 Win11 一键安装运行，iOS TestFlight 过审无 GPL 告警。

---

## 三、补齐的 8 项后端、工程基建与 QA 任务

| 任务 ID | 任务名称 | 归属 | 核心交付点 | 预估 |
| :--- | :--- | :--- | :--- | :---: |
| **B-01** | Cloudflare Relay 轻量中继后端 | `apps/echo_backend` | KV 180s 配对码、Durable Objects (WebSocket Hibernation) 密文队列、R2 预签名直传与 30 天清理 | 3.5d |
| **B-02** | 在线字幕聚合与智能翻译网关 | `apps/echo_backend` | 聚合 OpenSubtitles (OSDB 哈希) + SubDL + Assrt + KV 24h 代理缓存 + 批量智能翻译代理 | 2.5d |
| **B-03** | 模型与语言包分发清单服务 | `apps/echo_backend` | R2 公开桶托管 Whisper 量化模型与词典包 + `/v1/manifests` 版本与 SHA256 接口 | 1d |
| **I-01** | 双端 CI/CD 自动化流水线 | DevOps | GitHub Actions 配置 Windows + macOS/iOS 构建签名与缓存 | 2d |
| **I-02** | 国际化（i18n / ARB）多语言框架 | `core_foundation` | 首日落地多母语界面文案提取与动态切换规范 | 1d |
| **I-03** | 内置双语演示短片合规制作 | 资源/内容 | 压制 90s CC-BY 开源短片（如 *Sprite Fright*）+ 校对双语字幕打入安装包 | 1d |
| **Q-01** | 弱网 / 断网 / 异常文件混沌测试 | QA | 验证 SMB 断网、iOS 锁屏 30 分钟续播、乱码 ASS、低内存转写恢复 | 2d |
| **Q-02** | 双端真机性能与多屏/分屏调优 | 全端 | Windows 多屏异 DPI 拖拽、iPad Split View 分屏适配与长时间播放内存排查 | 2d |

---

## 四、10 周 AI 驱动冲刺甘特排期

- **Week 1（基座与壳层）**：`T-01.1` ~ `T-01.5` + `I-02` + `I-03`（Windows 与 iPhone 同时冷启动，9 张表与演示短片就绪）。
- **Week 2（播放与精听）**：`T-02.2` ~ `T-02.4` + `T-03.1` + `T-03.3` + `T-05.1` ~ `T-05.5`（演示片全功能精听、盲听、点词双口音与双轨字幕跑通）。
- **Week 3（导入与切片）**：`T-02.5` + `T-04.1` ~ `T-04.7` + `T-06.1` ~ `T-06.4`（本地单文件/剧集导入、混合容器、磁吸切片与智能删除跑通）。
- **Week 4（听写与闪卡 · Stage 1 里程碑）**：`T-08.1` ~ `T-08.7`（呼吸听写入口、Zen 打字机双模式、5 键 FSRS 闪卡跑通，发布首个单机可用内测版）。
- **Week 5（CF 字幕网关与翻译）**：`B-02` + `T-07.6` + `T-09.3`（Cloudflare 字幕聚合搜索与副字幕「智能翻译」全链路打通）。
- **Week 6（远程存储与混合剧集）**：`T-07.1` ~ `T-07.5`（先 WebDAV/RSS 后 SMB，打通进程内 `stream_cb` 流式播放与剧集混合追加）。
- **Week 7（声学、皮肤与收口 · Stage 2 里程碑）**：`T-01.6` + `T-03.5` + `T-03.6` + `T-05.7` + `T-05.8` + `T-09.4` + `T-09.5`（AirPods 防降质录音、3 套皮肤热切换、首次引导与存储 GC）。
- **Week 8（CF Relay 加密同步）**：`B-01` + `T-10.1` ~ `T-10.3`（Orca 风格扫码/6 位码配对与 E2EE 增量日志及 80KB 切片音频跨端同步）。
- **Week 9（端侧 AI 与加密备份）**：`B-03` + `T-09.1` + `T-09.2` + `T-10.5`（`whisper.cpp` 端侧 AI 生成字幕、`.echobackup` 全量加密备份与 Anki 导出）。
- **Week 10（LGPL 合规与上架 · Stage 3 里程碑）**：`T-02.1` + `T-10.6` + `I-01` + `Q-01` + `Q-02`（LGPL 定制重编译替换、CI/CD 签名、混沌测试与双端正式发布）。
