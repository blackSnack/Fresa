# Stage 2.95 · 四层端口、可替换性与零豁免守卫（决策记录）

2026-12-24 · 总规划 [#116](https://github.com/blackSnack/Fresa/issues/116) · 决策票 [#123](https://github.com/blackSnack/Fresa/issues/123) · 依赖证据 [#119](https://github.com/blackSnack/Fresa/issues/119) · 后续 [#124](https://github.com/blackSnack/Fresa/issues/124)

准绳：`Fresa-Stage-2.95-Requirements.md` §2/§2.3/§4。基线：`master` (`9de13ef`)。

## 0. 本票的范围

- **决定**：分层与端口归属、依赖方向硬规则、供应商与替换语义、未来接缝边界、守卫方案与落地节奏、可替换性证明方式。
- **不决定**：设备身份与平台策略内部（[#122](https://github.com/blackSnack/Fresa/issues/122)，ADR-0005）、逐页可见状态与默认值（[#120](https://github.com/blackSnack/Fresa/issues/120)）、学习语库归属与切库闭环（[#121](https://github.com/blackSnack/Fresa/issues/121)，ADR-0005）、F2 词典与运行形态（[#117](https://github.com/blackSnack/Fresa/issues/117)/[#118](https://github.com/blackSnack/Fresa/issues/118)/[#125](https://github.com/blackSnack/Fresa/issues/125)）。
- 本票**不产出业务代码**。

## 1. 模块与分层

```mermaid
flowchart TB
  subgraph UI["① 界面层"]
    U["资料库 · 导入 · 播放器 · 听写 · 闪卡 · 设置"]
  end
  subgraph UC["② 用例层 · feature 内 application/"]
    C["资料库/导入 · 播放/字幕/剪辑 · 查词/盲听/听写/复习"]
  end
  subgraph RS["③ RS 端口"]
    R["engine_vfs · engine_library · engine_media"]
  end
  subgraph MS["③ MS 端口"]
    M["engine_playback · engine_subtitle · engine_audio_shadow"]
  end
  subgraph LS["③ LS 端口"]
    L["engine_language · engine_srs"]
  end
  subgraph PS["③ PS 端口"]
    P["core_foundation"]
  end
  subgraph ADP["④ 适配层"]
    A["adapter_storage · adapter_media · adapter_sources · adapter_providers · 平台胶水"]
  end
  ROOT["⑥ apps/echo_app · 唯一装配点"]

  UI --> UC
  UC --> RS
  UC --> MS
  UC --> LS
  UC --> PS
  A -.实现.-> RS
  A -.实现.-> MS
  A -.实现.-> LS
  A -.实现.-> PS
  ROOT -.装配.-> ADP
  ROOT -.装配.-> RS
```

### 1.1 模块角色

| 组 | 模块 | 角色 | 相对 `master` |
|---|---|---|---|
| 界面 | 6 个 `feature_*` 的 `ui/` | 页面、控件、动效；不碰数据库、SDK、适配器 | 保留，按目录分层 |
| 用例 | 6 个 `feature_*` 的 `application/` | 动作编排：确认、顺序、取消、回滚、迟到写；无 Flutter | 保留，从 widget 与 Drift 调用中析出 |
| RS | `engine_vfs` | 来源寻址与打开（本地/SMB/WebDAV/直链/RSS）、连接配置契约 | 保留；移出 `smb_connect` |
| RS | `engine_library` | 资料库条目、剧集容器、分组、资产引用与计数、删除语义 | **新增**；今天在 `feature_library` 内 |
| RS | `engine_media` | 切片、时间线磁吸、抽帧采样策略的纯逻辑 | 保留；移出表访问与 http |
| MS | `engine_playback` | 播放传输、渲染面、抽帧、PCM/包络、音轨选择 | **新增**；今天在 `feature_player` 内（619 行适配器） |
| MS | `engine_subtitle` | 同一套有效字幕与时间信息、解析（SRT/ASS/VTT/编码）、人工修订、快照一致性 | 保留；移出供应商客户端与数据库 |
| MS | `engine_audio_shadow` | 音效与录音的规则 | 保留 |
| LS | `engine_language` | 语言包目录、词典、语境释义、分词、难度、短释 | 保留；移出库文件与档案服务 |
| LS | `engine_srs` | 学习证据、复习调度（FSRS 在实现内，可替换） | 保留；移出表访问 |
| PS | `core_foundation` | 结果契约、取消令牌、任务进度、供应商注册与选择契约、凭据引用、设备身份、跨端口领域模型 | 保留；只装纯契约与纯模型 |
| 适配 | `adapter_storage` | 数据库读写、事务、共享字节计数与清理 | **新增** |
| 适配 | `adapter_media` | 播放内核、渲染、抽帧、原生音视频 | **新增** |
| 适配 | `adapter_sources` | SMB/WebDAV/RSS/直链客户端与鉴权 | **新增** |
| 适配 | `adapter_providers` | 字幕来源、翻译、封面等供应商实现 | **新增** |
| 适配 | 平台胶水（`apps/echo_app/lib/src/adapters/`） | 文件挑选、安全书签、音频会话、发音、录音、设备身份信号源 | 保留原位（ADR-0005） |
| 基础 | `core_database` | 表定义、事务、迁移 | 不变；只被适配层依赖 |
| 基础 | `core_style` | 设计令牌（四维 `EchoStyleTokens`） | 不变 |
| 接缝 | `engine_sync` | 未来同步与远端调用，只做边界设计 | 保留，本轮不实现 |
| 装配 | `apps/echo_app` | 构造实现、注入端口、启动、唯一 `ProviderScope` | 加强为唯一装配点 |

### 1.2 端口归属（RS / MS / LS / PS 的落点）

| 组 | 端口 | 所在模块 |
|---|---|---|
| RS | 来源寻址与打开、连接配置 | `engine_vfs` |
| RS | 资料库查询、剧集与分组、资产引用计数、删除 | `engine_library` |
| RS | 切片、磁吸、采样策略 | `engine_media` |
| MS | 播放传输、渲染面、抽帧、PCM/包络 | `engine_playback` |
| MS | 有效字幕快照、解析、修订 | `engine_subtitle` |
| MS | 音效与录音 | `engine_audio_shadow` |
| LS | 语言包目录、词典、语境释义、分词、难度 | `engine_language` |
| LS | 学习证据、复习调度 | `engine_srs` |
| PS | 供应商注册/选择、凭据引用、设备身份、结果与取消契约 | `core_foundation` |

### 1.3 共享领域词汇的归属

界面层不得依赖端口层，因此**所有跨端口出现的类型必须落在 `core_foundation`**，否则两条规则会互相要求。本票固定以下归属：

| 类型 | 归属 | 依据 |
|---|---|---|
| 筛选与排序（`MediaFilter`、`LibrarySort`） | `core_foundation` | 今天在 `feature_library/lib/src/library_models.dart`，端口签名需要它 |
| 字幕显示模式、主副轨槽位、语种标识 | `core_foundation` | 播放与字幕端口共用 |
| 分词结果、词形与词性、CEFR 等级与难度 | `core_foundation` | 端口层之间不得互相 import，跨领域值只能经此处 |
| 学习库标识、资产引用、删除模式（保留记录 / 连记录一起删） | `core_foundation` | 存储端口与资料库端口共用 |
| 设备身份（`DeviceClass`） | `core_foundation` | 见 ADR-0005 |
| 页面状态、控件属性、布局参数 | 各自 `feature_*` | 不是领域词汇，不进契约包 |

### 1.4 存储端口的库标识

每个存储端口方法**显式携带学习库标识**，不读全局“当前库”。`adapter_storage` 按标识打开对应物理库，用完释放临时连接；这使切库中途或迟到的任务不会写到新库（与 ADR-0005 的归属规则一致）。具体连接池与装配顺序留给 [#124](https://github.com/blackSnack/Fresa/issues/124) 与实施票。

## 2. 依赖方向硬规则

| # | 规则 | 允许 | 禁止 |
|---|---|---|---|
| 1 | 界面层依赖 | `application/`、`core_foundation`、`core_style` | `engine_*`、`adapter_*`、`core_database`、Drift、任何 SDK |
| 2 | 用例层依赖 | 端口、`core_foundation` 领域模型、`Result`/`CancelToken` | `package:flutter/`、`dart:ui`、Drift、`adapter_*`、兄弟 feature |
| 3 | 端口层依赖 | `core_foundation`、`package:riverpod`（Dart-only，用于端口占位）、纯 Dart 工具库 | `core_database`、Drift、`sqlite3`、`media_kit*`、`smb_connect`、原生插件、Flutter UI、`core_style` |
| 4 | 端口层之间 | 不互相 import | `engine_a` → `engine_b`（跨领域只能经 `core_foundation` 契约） |
| 5 | 适配层依赖 | 端口、`core_foundation`、`core_database`、具体 SDK | 其它适配层、`feature_*`、`apps/echo_app` |
| 6 | 表写所有权 | 只有 `adapter_storage` 可写表 | 任何其它位置出现 `insert`/`update`/`delete`/`into`/raw SQL |
| 7 | 跨包返回 | `Result<T, EchoError>` | 跨包抛出未捕获异常 |
| 8 | 长任务 | `CancelToken` + `Stream<TaskProgress>` | 无取消的长时间操作 |
| 9 | 具体实现位置 | `adapter_*`、`apps/echo_app/lib/src/adapters/`、装配文件 | 其它任何位置出现 `EchoDatabase`、`MediaKit*`、`Smb*Adapter`、`Platform*` 实现类 |
| 10 | 平台身份 | `Platform.is*`/`defaultTargetPlatform` 只在平台适配器与设备身份信号源（ADR-0005） | 用例、端口、页面里的平台判断；窗口宽度充当设备身份 |
| 11 | 端口占位 | 端口 `Provider` 默认实现必须抛错 | 任何"能用就行"的默认实现或兜底 |
| 12 | 呈现令牌 | `EchoStyleTokens` | 硬编码色值、`styleId` 分支（沿用现有两条） |
| 13 | 契约包自守 | `core_foundation` 依赖 `meta` 与纯 Dart 库 | `core_foundation` 出现 Flutter、Drift、SDK 或反向依赖任何 `engine_*`/`feature_*` |
| 14 | 跨领域值禁止旁路 | 跨 engine 共享的值对象定义在 `core_foundation` | `engine_a` 的公开类型出现在 `engine_b` 的签名里；或经第三个 engine 中转 |

补充：`feature_*` 不得互相 import（现有规则保留）；事件总线只用于通知，不用于代替命令调用；不引入全局 service locator。

## 3. 供应商与替换语义

1. 配置、凭据、选择三件事分开存放；凭据只存引用，不存明文。
2. 注册层负责描述与构建实现，业务服务负责执行。
3. 同时存在多个实现时，只按用户显式配置或选择启用；未启用即不可用。
4. 不做运行时热替换，不隐式换另一家，不保留旧网关/旧实现的自动兜底，不制造假成功。
5. 替换实现不删除已保存的结果与历史；新实现读得到旧数据。
6. 正常错误、取消、用户主动操作不算兜底。
7. 供应商覆盖面扩大不属于本阶段（见 §4 非范围）。

## 4. 未来接缝（只设计边界，本轮不实现）

| 接缝 | 与谁分开 | 本阶段交付 |
|---|---|---|
| 本机 / 局域网 / 异地调用 | 媒体流与文件传输通道 | 端口与方法签名 |
| 持久同步面 | 临时 RPC 面 | 两个面不混在同一接口 |
| 媒体传输 | 媒体来源 | 传输不是来源的一种 |
| AI 学习帮助 / 进度分析 | 字幕翻译 | 只读学习证据，不写成绩与计划 |
| 复习算法 | 学习流程 | 调度可替换，闪卡与听写流程不变 |

## 5. 守卫：载体与零豁免推进

- **载体**：`package:analyzer` 语法树版，复用 Alex 分支的访问器骨架，规则集按 §2 重写。现有正则版只作过渡，最终删除。
- **零豁免**：仓库不留 waiver 文件，不设 baseline，不设"本项目例外"清单。
- **推进方式**：每条规则与"清零它的修复"同一 PR 落地，合入即硬失败。不做"先全开、长期红"。
- **负例门禁**：每条规则一组夹具——违规文件必须被报出，合规文件必须通过；由 `tool/arch_guard_test.dart` 遍历断言。
- **CI**：`verify` 任务已在跑该守卫；扩展它对 `apps/` 与 `tool/` 的覆盖。
- **规则边界**：`engine` 不再允许依赖 `core_database`（相对 `AGENTS.md` 现行第 1 条收紧）；`engine` 之间不互相 import。

## 6. 可替换性怎么算证明

1. **双实现替换测试**（基线）：每个端口除真实适配器外提供第二个实现（内存版或假实现）；同一套用例跑两个实现，行为一致。
2. **替换 diff 约束**：替换某实现时，改动只允许落在对应 `adapter_*` 与 `apps/echo_app` 装配；守卫与 PR 审查双重检查。
3. **Windows 真实替换演练**（仅两块）：音视频内核、抽帧/磁吸各做一次真实替换，按原版逐页对照。
4. **不做**：全量真实替换、跨端替换演练、iOS 真机替换（iOS 由用户在全部能力完成后统一验收）。

## 7. 后果与需要同步修订的文档

| 对象 | 变化 |
|---|---|
| `AGENTS.md` §2 第 1 条 | `engine_*` 只允许 `core_foundation`；新增 `adapter_*` 层与"表写入只准 `adapter_storage`" |
| `AGENTS.md` §2 新增 | 界面层/用例层目录与依赖限制；端口占位 provider 规则 |
| 新增包 | `engine_library`、`engine_playback`、`adapter_storage`、`adapter_media`、`adapter_sources`、`adapter_providers` |
| `ADR-0007` | 记录本决策与取舍 |
| `GLOSSARY.md` | 端口、适配器、组合根、应用用例、领域模型、端口占位 |
| 研究证据 | 借 Alex 分支的 `architecture_boundaries.dart` 骨架，但规则语义、白名单与 waiver 机制一律不沿用 |

## 8. 已知风险（由实施票验收）

1. 10–12 个实体的"表行 ↔ 领域模型"映射是机械工作量，漏字段会静默丢数据 → 每个映射配往返测试。
2. Smart Delete 搬入适配层后，事务边界从两段收成一段；必须证明跨学习库引用不被误删、用户原文件不动。
3. 端口占位 provider 忘覆盖会在运行时抛错（有意如此）；用启动自检与负例测试兜住，不允许改成隐式兜底。
4. 守卫规则的精度：`Platform.is*` 与宽度判定属于容易误报的两条，必须有负例与正例双向夹具，否则会诱发豁免冲动。

## 9. 本票不覆盖、留给后续票

- `main.dart` 的主机装配细节（全局库 + 每学习语物理库 + 共享字节）→ [#124](https://github.com/blackSnack/Fresa/issues/124) 之后的拆解。
- 端口**方法签名**与命名细则 → 本票只定归属、职责与数据归属；签名由 [#124](https://github.com/blackSnack/Fresa/issues/124) 与实施票定稿。
- 平台策略内部判定与调试预览 → [#122](https://github.com/blackSnack/Fresa/issues/122)。
- 验收矩阵与 iOS 统一验收门 → [#126](https://github.com/blackSnack/Fresa/issues/126)。