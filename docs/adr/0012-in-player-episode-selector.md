# ADR-0012: 播放器内剧集选集能力（Accepted）

- **Status**: Accepted (2027-01-02) — **视觉与交互方案已获产品/设计评审通过（可按 Issue 排期实施，不计入当前 F2 验收门）**
- **Tracking Issue**: [#354](https://github.com/blackSnack/Fresa/issues/354)
- **Design Spec & Prototype**: [fullscreen-gestures-and-episodes-design.md](../design/fullscreen-gestures-and-episodes-design.md) · [fullscreen-gestures-and-episodes-prototype.html](../design/fullscreen-gestures-and-episodes-prototype.html)
- **Related ADRs**: [ADR-0005](0005-device-identity-and-platform-capability-boundary.md)、`ADR-0006`（学习语库归属，PR `#348` 将 `0005-study-library-ownership.md` 重编号为 `0006-study-library-ownership.md`）、[ADR-0007](0007-layer-ports-and-composition-root.md)、[ADR-0008](0008-per-library-storage-lifecycle-and-asset-ledger.md)
- **Index Coordination**: 已核对当前未合入 PR `#348`（`chore/issue318-adr-renumber-and-guard`，占用 `ADR-0001`–`ADR-0010` 并引入 `docs/adr/INDEX.md`）。本 ADR 采用无冲突编号 `ADR-0012`，暂不创建或修改 `docs/adr/INDEX.md`；待 `#348` 合入后统一补录。

## Context

- **用户需求（[#354](https://github.com/blackSnack/Fresa/issues/354)）**：当用户正在播放剧集（Series）中的某一分集时，能够在**播放器内**直接浏览并切换到同一剧集下的其他分集，而无需先退出播放器返回剧集详情页。
- **现有约束与不变量**：
  - 媒体库与剧集分集由 `ContainerAndGroupPort` / `SeriesDetail` 及统一资料库管理；词汇、闪卡与听写严格按 `StudyLibraryId` / `language_code` 隔离，媒体库不按语言隐藏条目。
  - 四层架构（[ADR-0007](0007-layer-ports-and-composition-root.md)）禁止 `feature_player` 直接依赖 `feature_library`、`adapter_storage`、`core_database` 或具体媒体/网络协议实现；跨模块协调必须经窄契约或组合根（`apps/echo_app`）注入回调。
  - 各分集拥有独立的外挂/内封字幕绑定、独立播放进度（`last_position_ms`）、独立音轨偏好与独立媒体来源（本地 / iOS Security-Scoped Bookmark / SMB / WebDAV 等）。

## Decisions（已通过评审并冻结的设计决策）

1. **入口位置与可见性**：
   - **仅有效剧集且可切换分集数 `≥ 2` 时显示**（`containerId != null && seriesEpisodes.length >= 2`）；非剧集单条目彻底隐藏入口。
   - **普通播放页（`IntensivePlayerView`）**：置于 `_PlayerHeader` 顶栏右侧，紧邻 `PlayerMoreMenuButton`（`···`）左侧，呈现 `选集` + 等宽集数（如 `3/10`），不挤占底部 6 键 dock。
   - **全屏播放页（`FullscreenPlayerOverlay`）**：PC 桌面、iPad 横屏、iPhone 横屏置于底栏右侧 L4 面板触发组（`选集 · CC · 1.0x`）；iPhone 竖屏置于全屏顶栏右侧紧邻 `···`。
   - 仅在 `core_style` 新增 1 枚线性图标 `EchoV6IconKind.episodes`。
2. **面板形态：全端纯覆盖叠加，严禁推挤原播放器布局**：
   - 严格依据 [ADR-0005](0005-device-identity-and-platform-capability-boundary.md) `DeviceClass` 适配：
     - **全屏播放器（新增互斥 L4 枚举 `FullscreenOverlayPanel.episodes`）**：PC 桌面、iPad 横屏、iPhone 横屏**一律采用右侧纯覆盖浮层抽屉**（`332px` / `max-width: 48%` + 轻暗遮罩），**禁止推挤或挤压原视频画面与字幕布局**；iPhone 竖屏采用贴底圆角 Sheet（`66%` 高，`sheetRadius: 24`，带顶部拖柄）。
     - **普通播放器**：复用 `showEchoModal`（桌面/iPad 居中覆盖弹层；iPhone 贴底圆角 Sheet）。
   - 打开面板时**不强制暂停当前播放**，自动滚动定位当前分集；纳入统一 `Esc` / 背景轻点退栈并冻结 3 秒控制栏自动隐藏（跟读录音中禁止打开）。
3. **列表排序、极简展示字段与非目标边界**：
   - 严格沿用剧集导入**自然序**（如 `Ep2` 在 `Ep10` 之前）。
   - 每行**仅展示**：左侧集号（当前集为动态声波指示）、标题、时长、来源标签（`本地` / `SMB` / `WebDAV` / `RSS`）、右侧进度（`播放中` / `已播完` / `XX%` / `未播`）及进行中分集的底边细进度条。
   - **严格移除冗余文字**：列表内**不显示**「双语 / 单语 / 仅主轨 / 无字幕」等字幕类型词，**不显示**「SMB 不可达」「源文件已移除」「仅留记录」等长说明文案。
   - **SMB 离线表达**：仅通过 **红框红字的 `SMB` 来源标签** + 右侧**红色「离线」** 标识表达（全部绑定 `tokens.danger` / `tokens.dangerSoft`）。
   - **明确排除的非目标**：本阶段不包含自动连播下一集开关、正/倒序切换、全库搜索或增删分集操作。
4. **切集原子时序、播放行为与数据保护不变量**：
   - 点击当前分集仅关闭面板，不重载。
   - 切至其他可用分集时，在组合根 `EchoShell` 执行原子切换：
     1. 落盘旧分集 `last_position_ms`；
     2. 递增 `_openGeneration`，取消旧异步任务（字幕加载、盲听预分析、旧代理/书签句柄），防快速连切晚写串台；
     3. 解析目标分集独立媒体源、主/副字幕快照、盲听窗口与音轨偏好；
     4. 目标已播进度 `≥ 95%` 时从 `00:00` 重新开始，否则恢复其独立 `last_position_ms`；
     5. 原地更新 `_activePlayerRequest`（显式切集默认自动开始播放），依靠既有稳定 `ValueKey('active_intensive_player_view')` 在全屏内原地无闪烁切换。
   - **异常回退策略（事务性留在原集）**：目标分集离线或源校验失败时，弹出清晰错误 Toast 并**保持当前分集继续播放**，绝不卸载当前会话。
   - **绝不误清学习数据**：切集全程零修改/零删除任何切片、闪卡、生词熟悉度、听写记录或分库账本（[ADR-0008](0008-per-library-storage-lifecycle-and-asset-ledger.md)），并严格维护 Smart Delete 既有不变量。

## Architectural Impact

- `packages/core_foundation`：新增纯 Dart 不可变只读值对象 `SeriesEpisodeSummary`（无外部依赖）。
- `packages/core_style`：新增 `EchoV6IconKind.episodes`。
- `packages/feature_player`：仅接收注入的只读 `seriesEpisodes` 与 `onSelectEpisode(mediaId)` 回调，呈现入口与纯覆盖选集面板。
- `apps/echo_app`（组合根 / `EchoShell`）：从 `ContainerAndGroupPort` 装配当前剧集分集清单，并执行权威切集管线。
- 不引入新数据库表，不改变写表归属（仅 `adapter_storage` 写表）。

## Acceptance Constraints

- **架构与状态机回归**：通过 `dart run tool/check_architecture.dart` 零豁免守卫；覆盖单条目隐藏、全端纯覆盖无布局推挤、普通态与全屏态连续快切取消旧代次、切前进度落盘、已播完分集从头续播、独立字幕/音轨无串台、离线回退留在原集以及既有闪卡/切片/学习记录 100% 保留的自动化测试。
- **跨端真机验收门**：须在 Windows 实机及实体 iPhone / iPad 独立验证全屏覆盖选集与切集同步（不以单测代替真机验收，PR 须使用 `Ref #354`）。
