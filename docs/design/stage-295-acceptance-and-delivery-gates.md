# Stage 2.95 · 验收矩阵、移动端布局预览、iOS 真机统一门禁与交付格式（决策记录）

2026-12-25 · [总规划地图](https://github.com/blackSnack/Fresa/issues/116) · [决策票](https://github.com/blackSnack/Fresa/issues/126) · 前序裁定：[逐页 UI 裁定](stage-295-ui-rulings.md)、[多语言工作区决策收口](stage-295-workspace-decisions.md)、[ADR-0005 设备身份](../adr/0005-device-identity-and-platform-capability-boundary.md)、[四层端口决策记录](stage-295-layer-port-decisions.md)、[解耦与行为保留边界决策记录](stage-295-decoupling-and-behavior-boundaries.md)、[F3 免费单词短释调研与实测](https://github.com/blackSnack/Fresa/issues/136)

准绳：`Fresa-Stage-2.95-Requirements.md` §1–§4（结合后续逐票裁定修订）。基线：`master` (`9de13ef` / 工作树 `0939fb9`)。

> 本票仅冻结最终验收口径、证据门禁与下游 `to-spec` / `to-tickets` 产出规范，**不产出业务代码**。

---

## 1. Windows 主验收：三层留痕证据包与外部环境分级（Q1）

目标：保证「实施方完成对照与验证，不把未验收版本交用户找问题」。最终交付必须产出一份绑定精确 commit SHA 的验收报告 `docs/qa/stage-295-windows-acceptance.md`，包含以下三层证据：

### 1.1 第一层：自动化硬门（100% 必绿）

- CI `verify`（`flutter pub get`、`flutter gen-l10n`、`dart run tool/check_architecture.dart`、`dart test tool/arch_guard_test.dart`、`dart run melos run analyze`、`dart run melos run test:unit`）全绿。
- CI `verify-backend`（`npm run typecheck`、`npm test`）全绿。
- 本机真实回环 E2E 全绿：
  - 带账密 WebDAV（401 鉴权拦截、目录列举、Range 字节校验、`.en.srt` 自动匹配）；
  - RSS 播客订阅增量去重、在线直链 Range 探测与 404 报错；
  - `tool/fixtures` 场景夹具 Case A–E（双语外挂、无字幕三入口、多格式与 GBK/Shift-JIS 编码、剧集非递归自然排序、音频智能删除）；
  - 多学习语库后台 Isolate + WAL 并发写回、先验后切失败回滚、单事务智能删除与 `asset_blob_refs` 归零清理回归、D24 迟到任务防串写与 UUIDv4 重导防护回归。

### 1.2 第二层：Windows Release 实机逐页对照（必跑留痕）

使用真实 `flutter build windows --release` 构建的 `echo_app.exe` 与本地真实测试素材（`H:\video-test` 与 `tool/fixtures`），按 `master` 原状态逐页走通全部 6 大功能域并附关键截图留痕：

| 功能域 | 必查主线与原状态保持项 | 仅允许出现的已批准差异 |
|---|---|---|
| **资料库 / 剧集 / 智能删除** | 统一影音资料库不按音轨/字幕隐藏；剧集非递归扫描、自然排序、重名阻止；单资源/剧集两种智能删除（绝不删用户原文件、保留模式 ~80KB 音频离线可播、不误删剧集封面与共享下载） | 跨学习语库完全独立（换语后旧库条目不可见）；删除全局连接后未下载远程条目读时显示「来源不可用」 |
| **导入中心** | `导入视频` / `导入音频` / `导入剧集`（无语种角标）；`SMB`（严禁写 `NAS`）/ `WebDAV` / `RSS 播客` / `在线视频链接`；大文件零拷贝；单文件重复路径阻止 | RSS 区分「订阅为音频剧集」（隐藏 `+ 添加分集`）与「导入选中单集」，入口内可管理全局已保存源 |
| **播放器 / 字幕 / 剪辑 / 跟读 / 单句** | 普通播放、全屏、快捷键、三态字幕循环 + 独立隐藏、轨道管理、磁吸切片（1x–8x、`±150ms`）、跟读录音/对比/静音波形、手动点词弹窗与制卡；Windows MKV/Opus/FLAC 切片经 `libmpv → MF` 成功 | 桌面窄窗全屏维持桌面外观；标题栏新增「更多 → 跳过片头片尾」；音轨独立延迟/增益与「应用到整个剧集」；无字幕与「AI 生成字幕」诚实显示未安装/不可用；盲听三视图统一走有效字幕快照与 F2 门禁（未达标严格留白）；单句精学两处既有坏桩单列于 [#137](https://github.com/blackSnack/Fresa/issues/137)，不作本阶段回归阻塞 |
| **听写** | 入口仅显示当前语言+等级与呼吸圆形「开始」；Zen 全屏、逐词即时/整句盲打、Enter 错词循环、空格校验、宽松判分、6 组音效 | 中日文 IME 组词期不误提交；五语基础分词不崩溃 |
| **闪卡** | 三类卡、FSRS 调度、`忘记 → 听写错题池`、`postponeCard` 不计分；按 `master` 现状维持 3 键底部操作栏 + 右上角 `...` 及 `autoAddToFlashcards` / 4 项未接线开关默认关闭 | 底层隔离 `fsrsStability` 且无假锚点闪卡行 |
| **设置 / 新手引导** | 全部既有分组、控件位置、Key 管理、麦克风/扬声器实测、缓存、诊断、皮肤、引导回放、Orca 风格 Relay 配对 | 语言切换单次确认不插选级、仅当前语徽章可改级、各语起始级（`A1`/`N5`/`HSK1`/`TOPIK 1`）、仅显示自身等级标签；「母语（释义语言）」不改 UI locale；刮削器「供应商 + 首选刮削源」；字幕页「通用字幕偏好」上移；供应商默认关闭、连通检测零假成功、无旧网关兜底 |

### 1.3 第三层：外部环境项分级（严禁假绿）

- 若实施环境缺少真实局域网 NAS（例如非管理员 Windows Shell 无法创建 `net share`）或无真实第三方 API Key（TMDB / 在线搜字幕 / 智能翻译），对应**外部实连**条目必须如实标注 `ENV_BLOCKED（需局域网 NAS / 外部 API Key）`，**严禁标为 PASS**。
- 即使外部实连为 `ENV_BLOCKED`，对应的**协议层回环测试、受控 Mock 供应商测试、错误态/警告透出、删连接「来源不可用」以及零假成功/零隐式兜底验证**仍为 100% 必绿硬门。

---

## 2. 移动端布局预览、四套骨架矩阵与极窄视口兜底（Q2 / Q2-R2）

> 遵循 [ADR-0005](../adr/0005-device-identity-and-platform-capability-boundary.md)：生产环境统一以**设备身份**（`DeviceClass` = 真实 OS + **设备形态** + 朝向）驱动布局骨架、弹层形态与播放器全屏外观，窗口宽度永不冒充设备身份。

### 2.1 Windows 调试预览入口与预设视口

- **双入口共用同一注入源**：
  1. `kDebugMode` 运行时切换器：仅置于 `设置 → 诊断` 内的 Debug 专属区块（不加全局悬浮条或常驻角标，Release 构建经 `kDebugMode` 零编译）；
  2. 启动参数 `--dart-define=ECHO_DEBUG_FORM_FACTOR=...`（用于脚本化自动化检查与一键拉起）。
- **四组一键逻辑视口预设（仅 Debug 外层框体/窗口尺寸约束，走 100% 真实布局代码，不新增任何生产布局分支）**：
  - `iPhone（竖）`：`390×844`
  - `iPad（竖）`：`768×1024`
  - `iPad（横）`：`1024×768`
  - `iPad Slide Over（窄分屏）`：`375×1024`

### 2.2 Windows 端四骨架核验矩阵

实施方需在 Windows 上依次注入以下 4 套**设备身份**，遍历 5 个顶层导航页、关键弹层与播放器全屏，截图归档至验收证据包：

| 注入身份 | 预期导航骨架 | 预期弹层形态 | 预期播放器全屏外观 | 重点核验项 |
|---|---|---|---|---|
| `iPhone（竖）` (`390×844`) | 底部 5 标签 | 贴底圆角 Sheet | 手机竖屏全屏 | 零溢出、原 5 标签顺序与交互一致 |
| `iPad（竖）` (`768×1024`) | 底部 5 标签 | 居中对话框 | 桌面/横幅全屏 | 弹层不贴底、面板宽度夹紧正常 |
| `iPad（横）` (`1024×768`) | 左侧固定侧栏 | 居中对话框 | 桌面全屏 | 侧栏完整展开、双栏比例正常 |
| `桌面`（常规 `1280×800` + 窄窗 `~760px` / 最小 `640×480`） | 左侧栏（窄窗收窄为图标栏） | **居中对话框**（批准变更） | **桌面外观**（批准变更） | 窄窗绝不切回底部 5 标签、零溢出 |

### 2.3 极窄视口兜底口径（收口原地图雾区）

- **Windows 桌面**：设置最小窗口尺寸保护（**`≥ 640×480`**）。窗口收窄时左侧栏切换为图标栏变体，弹层与播放器面板按 `min(固定宽, 可用宽 - 安全边距)` 夹紧，永不降级为底部 5 标签。
- **iPad Split View / Slide Over（~320–400pt）**：严格保持**设备身份**与朝向决定的骨架，不因可用宽度变窄而掉成底部标签；通过单列流式排布、弹窗/面板宽度夹紧与可滚动容错确保零 `RenderFlex overflow`。

---

## 3. iOS / iPadOS 真机统一验收门禁（Q3）

### 3.1 平台限制事实与双阶段状态

- Windows 本地不存在可运行真实 iOS 应用与原生框架（UIKit / AVFoundation / Core ML / Security-Scoped Bookmarks）的虚拟手机；macOS 上的官方 iOS Simulator 也无法替代真机音频硬件路由、蓝牙/AirPods 抗 HFP、锁屏中断与 Core ML 真实内存/发热。
- 因此明确区分两道状态门：
  1. **`Windows 已验收 / 待 iOS 真机统一验收`**（实施方交付门槛）：Windows 三层证据包全过 + CI `flutter build ios --release --no-codesign`（产出未签名 IPA）全绿 + 假**设备身份**测试全绿 + Swift 原生插件审查通过。此时全部 iOS 真机项必须如实标记为 **`NOT_RUN（待用户 iOS 真机统一验收）`**，**严禁用 Windows 或 iOS 模拟器结果替代真机通过**。
  2. **Stage 2.95 最终验收关闭**：由用户在全部能力完成后使用物理 iPhone + iPad 统一实测以下 6 项真机独占硬门禁并归档真机证据后，方可视为整阶段关闭。

### 3.2 iOS 真机独占硬门禁（6 项不可替代）

1. **真实设备形态与分屏骨架**：物理 iPhone（`UIUserInterfaceIdiom.phone`）底部 5 标签 + 贴底 Sheet + 手机竖屏全屏；物理 iPad（`UIUserInterfaceIdiom.pad`）竖屏底部 5 标签、横屏左侧栏，且 **Split View / Slide Over 下骨架不因窗口变窄掉成底部标签**。
2. **Security-Scoped Bookmark 生命周期**：跨 App 重启持久化恢复正常；播放关闭、存在性校验、抽帧、切片提取与 OSDB 哈希结束后必调 `stopAccessingSecurityScopedResource`，无句柄泄漏。
3. **`AVAudioSession` 真实路由与中断**：抗 HFP 保护生效；来电、闹钟、拔插 AirPods 等真实中断可正确暂停播放或干净中止跟读录音；锁屏/后台播控符合设置开关；麦克风权限拒绝时显式报错回滚至播放态，零假成功。
4. **`AVAssetReader` 真实音轨提取**：真机实测多音轨选轨、延迟边界（`±10s`）、增益（`±20dB`）与防削波切片输出，复习回放不重复补偿。
5. **真实局域网远程来源**：真机 SMB / WebDAV 鉴权流播与随机拖动正常；删除全局连接后未下载条目显示「来源不可用」且可重新关联，不退回无鉴权裸请求。
6. **（条件项，仅当 F3 Phase C 过线启用 Tier-2 时）Apple 官方端侧模型路径**：Core ML MLProgram（静态形状）+ Background Assets / ODR 下载、签名发版、按需卸载与学习数据隔离，以及真机预分析不卡播、无 jetsam 闪退与异常发热。

---

## 4. 可替换性证明矩阵（Q4）

基于 [四层端口决策记录](stage-295-layer-port-decisions.md) §6，覆盖全部 **9 个可替换维度**，分「自动化常跑基线」与「两项 Windows 真实替换演练」两层举证：

| # | 替换维度 | 端口归属 | 自动化双实现基线（常跑入库） | 替换 Diff 硬约束（守卫 + 审查） | Windows 真实替换演练 |
|---|---|---|---|---|---|
| 1 | **新增语言包** | `engine_language` | 合成第 6 语言包（如最小 `fr` 包）跑通注册、语言行切换、起始级、基础分词与缺失能力明确不可用态 | 仅改语言包实现与 `apps/echo_app` 注册；播放器/听写/闪卡/UI 核心零改动 | — |
| 2 | **字幕搜索供应商** | `core_foundation` / `engine_subtitle` | 第二套内存/假搜索实现跑通并发检索、warnings 透出与手动连通检测 | 仅改 `adapter_providers` 与装配 | — |
| 3 | **字幕翻译供应商** | `core_foundation` / `engine_subtitle` | 第二套翻译实现跑通显式选择、单批失败重试 1 次、整次失败零落库 | 仅改 `adapter_providers` 与装配 | — |
| 4 | **封面刮削供应商** | `core_foundation` / `engine_library` | 第二套刮削实现跑通「首选刮削源」排序命中与替换释放旧引用 | 仅改 `adapter_providers` 与装配 | — |
| 5 | **播放传输与视频渲染** | `engine_playback` | 第二套内存/假播放传输 + 不透明渲染面跑通播放/倍速/AB 循环/音轨/切库停播 | 仅改 `adapter_media` 与装配；`feature_player` 零改动 | **一次性 Spike 验证分支（不合入主干）**：接入轻量真实替代内核（如 Windows Media Foundation / `video_player_win`）跑通单条 MP4 起播/暂停/Seek/画面挂载，验收报告登记分支 SHA、diff 路径清单与实机截图后封存 |
| 6 | **缩略图抽帧器** | `engine_playback` | 第二套抽帧实现跑通时间线抽帧与鉴权头透传 | 仅改 `adapter_media` 与装配 | **真实替换演练**：用独立 `ffmpeg` 进程抽帧适配器替换默认 `libmpv` 无头抽帧，在 Windows 实机跑通剪辑时间线预览，核验零业务层 diff 并留档 |
| 7 | **音频提取器** | `engine_playback` | 第二套提取实现跑通切片 M4A / 16kHz PCM 与音轨延迟/增益透传 | 仅改 `adapter_media` 与装配 | — |
| 8 | **磁吸与采样策略** | `engine_media` | 第二套策略实现跑通时间线采样与 In/Out 吸附 | 仅改策略实现与装配；剪辑器 UI 零改动 | **真实替换演练**：接入第二套真实可配置阈值/无吸附策略，在 Windows 实机跑通剪辑器交互并留档 |
| 9 | **复习调度器** | `engine_srs` | 第二套调度实现（替代 FSRS）跑通闪卡评分、错题池与延期 | 仅改调度实现与装配；`feature_flashcards`/`feature_dictation` 零改动 | — |

---

## 5. 架构守卫零豁免门禁（Q5）

- **严格零豁免**：`tool/check_architecture.dart` 升级为 `package:analyzer` 语法树扫描，覆盖全部 **16 条生产规则**（[四层端口决策记录](stage-295-layer-port-decisions.md) 的 14 条 + [ADR-0005](../adr/0005-device-identity-and-platform-capability-boundary.md) 的 2 条）。**完全不提供** `--allow-waivers`、baseline 文件或 `// arch-ignore` 豁免注释机制；出现任意 ≥1 条 violation 即非零退出。
- **双向夹具门禁**：`tool/arch_guard_test.dart` 为全部规则提供正例（必须通过）+ 负例（必须精确报出规则 ID）双向夹具，且在 CI 中 100% 全绿。
- **扫描范围（含测试目录防走后门）**：
  - `packages/*/lib/`、`apps/*/lib/`、`tool/`：全量执行生产规则；
  - `packages/feature_*/test/` 追加两条测试守卫：
    1. 禁止直接 import `core_database`、`drift` 或 `adapter_*`（强制 feature 测试经由端口与用例层断言，仅 `apps/echo_app/test/` 与 `adapter_*/test/` 可装配真实适配器）；
    2. 禁止新增仅凭 `setSurfaceSize` 冒充手机/平板身份的骨架测试（骨架测试必须注入假**设备身份** `DeviceClass`，`setSurfaceSize` 仅允许用于呈现细化分档测试）。

---

## 6. F2 盲听语境释义两段式证据门禁（Q6）

衔接 [Grilling: F2 盲听语境释义管线、词典契约与跨视图一致性设计](https://github.com/blackSnack/Fresa/issues/125)（路线 1：管线契约与资源解耦）与 [Grilling: F3 免费单词短释调研与实测](https://github.com/blackSnack/Fresa/issues/136)（独立 Stage-Gate 调研 Feature），F2 验收分为两道独立门禁（后续 `#125` 定稿的内部端口细节直接填入以下两门，不重开本票）：

### 6.1 门禁 A：F2 管线契约与明确不可用终态（Stage 2.95 必过）

- **受控合成夹具验证（自动化全绿）**：使用测试专用合成词库夹具，验证预分析与播放头前续算、跳转/换轨/字幕修订时不可变修订号 + `CancelToken` 立即废弃旧结果、普通播放/全屏/单句三视图短释文本一致、不卡播放器、以及与既有手动点词/原词典弹窗完全分离。
- **真实安装包退化终态验证（Windows 实机 + iOS 构建/真机）**：在未挂载经 F3 认证的离线资源包时，自动盲听提示严格保持 **Tier-3 留白 + 明确不可用态**（「盲听显示极简释义」开关禁用并说明原因，绝不回退旧 `en_core_dict.sqlite`、规则选义、云端 API 或生成式 LLM，手动点词与基础听写/闪卡不受影响）。

### 6.2 门禁 B：真实自动短释上线启用门（挂靠 F3 `#136`，条件触发）

仅当 F3 阶段实测达标且同时满足以下**双端实证要求**，才允许在对应端开启真实自动盲听短释：

- **量化质量与体积红线（继承 `#136`）**：
  - 公共底线：全新不重合 ≥300 处黄金集上，已展示短释精确率 **≥95%**、严重跨义误导率（如 `Hmm`）**≤1%**；
  - Tier-1 独立上线门：有效覆盖率 **≥40%**、展开体积 **≤25 MiB**；
  - Tier-2 模型准入门：总有效覆盖率 **≥70%** 且较 Tier-1 净增 **≥15 pp**、真实量化相对 FP32 降幅 **≤1.0 pp**、单语展开体积 **≤100 MiB**、Windows 纯 CPU P95 **≤100 ms** 且增量工作集 **≤150 MiB**。
- **合规与隔离证据**：完整版权/许可来源署名（零付费商业词典、零 CC BY-SA 混入短释库、零云端/LLM）、首包零内置、按需安装/卸载与学习数据隔离。
- **双端各自举证（禁止互相替代）**：Windows 与 iOS 各自具备实机覆盖率/准确率/不可用态/三视图一致/不卡播证据；任一端未达标则该端保持明确不可用并如实标注。

---

## 7. `to-spec` 与 `to-tickets` 产出格式：两层结构（Q7 / Q7-R2）

> **口径修订（2026-12-25 用户裁定）**：取代 `Fresa-Stage-2.95-Requirements.md` §1 与总规划地图原四层（`Epic → Feature → Task → Ticket`）表述，最终产出**严格简化为两层（`Spec → Tickets`），不建 Epic 与 Task 中间层级**。

### 7.1 Spec 层（`to-spec`）

- 按 3 个独立交付面产出 **3 份并列 Feature Spec**（各 1 个 GitHub Issue，并同步归档至 `docs/specs/`）：
  1. **F1 Spec**（`docs/specs/stage-2.95-f1-architecture-and-cross-platform.md`）：架构解耦、四层端口、多语物理库、设备身份、行为保留与跨端技术债；
  2. **F2 Spec**（`docs/specs/stage-2.95-f2-blind-gloss-pipeline.md`）：盲听语境释义四层管线契约、预分析取消、词典隔离与跨视图一致性；
  3. **F3 Spec**（`docs/specs/stage-2.95-f3-free-gloss-research-and-eval.md`）：免费单词短释调研、词库抽检、Stage-Gate 评测与端侧排序器盲测（独立不阻塞 F1/F2）。
- 模板沿用 `to-spec` 标准结构，并在每份 Spec 中显式包含「**改什么** / **不改什么** / **验收门禁**」三节。
- **标签规则**：Spec Issue **不贴 `ready-for-agent`**，防止自动代理直接抢单整包硬改。

### 7.2 Tickets 层（`to-tickets`）

- 每份 Spec 下**直接平铺挂接一层 Ticket**（作为该 Spec Issue 的 GitHub 原生 sub-issue，不再嵌套 Task 层）。
- 切分原则：以可独立验证的垂直切片（tracer bullet）为主；广域机械重构例外按 `expand → migrate → contract` 拆批，每张 Ticket 控制在单个 AI 会话可闭环的粒度。
- **每张 Ticket 强制包含 4 块必填结构**：
  1. **改什么（What to build）**：端到端可观测行为、端口契约或守卫规则落地结果；
  2. **不改什么（Do not change）**：明确防扩 scope 与 UI/交互冻结红线；
  3. **依赖（Dependencies）**：通过 GitHub 原生 `blocked_by` 边声明前后置关系；
  4. **验收标准（Acceptance criteria）**：明确可执行的自动化命令/测试断言，以及对应的实机/截图/证据留痕要求。
- **标签规则**：AI 可直接执行的 Ticket 贴 **`ready-for-agent`**；需人类真机实测、外部环境接入或最终签核的 Ticket 贴 **`ready-for-human`**。

### 7.3 产出时机

待 [Grilling: F2 盲听语境释义管线、词典契约与跨视图一致性设计](https://github.com/blackSnack/Fresa/issues/125) 与本票均关闭、总规划地图全部决策清零后，统一依次执行 `to-spec` → `to-tickets` 并经用户审阅确认。
