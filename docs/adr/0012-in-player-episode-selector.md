# ADR-0012: 播放器内剧集选集能力（Proposed）

- **Status**: Proposed (2027-01-01) — **待产品与设计评审，未批准具体实现，不计入当前 F2 验收门**
- **Tracking Issue**: [#354](https://github.com/blackSnack/Fresa/issues/354)
- **Related ADRs**: [ADR-0005](0005-device-identity-and-platform-capability-boundary.md)、`ADR-0006`（学习语库归属，PR `#348` 将 `0005-study-library-ownership.md` 重编号为 `0006-study-library-ownership.md`）、[ADR-0007](0007-layer-ports-and-composition-root.md)、[ADR-0008](0008-per-library-storage-lifecycle-and-asset-ledger.md)
- **Index Coordination**: 已核对当前未合入 PR `#348`（`chore/issue318-adr-renumber-and-guard`，占用 `ADR-0001`–`ADR-0010` 并引入 `docs/adr/INDEX.md`）。本提案采用无冲突编号 `ADR-0012`，暂不创建或修改 `docs/adr/INDEX.md`；待 `#348` 合入后统一在 `INDEX.md` 补录。

## Context

- **用户需求（[#354](https://github.com/blackSnack/Fresa/issues/354)）**：当用户正在播放剧集（Series）中的某一分集时，能够在**播放器内**直接浏览并切换到同一剧集下的其他分集，而无需先退出播放器返回剧集详情页。
- **现有约束与不变量**：
  - 媒体库与剧集分集由 `ContainerAndGroupPort` / `SeriesDetail` 及统一资料库管理；不同学习语言的词汇、闪卡与听写严格按 `StudyLibraryId` / `language_code` 隔离，且媒体库不按语言隐藏条目。
  - 四层架构（[ADR-0007](0007-layer-ports-and-composition-root.md)）禁止 `feature_player` 直接依赖 `feature_library`、`adapter_storage`、`core_database` 或具体媒体/网络协议实现；跨模块协调必须经窄领域端口或组合根（`apps/echo_app`）注入的意图回调。
  - 剧集内各分集可能拥有独立的外挂/内封字幕绑定、独立播放进度（`last_position_ms`）、独立音轨选择与独立来源（本地/SMB/WebDAV 等）。
  - 本提案仅记录需求、架构边界与待决设计项，不代表已批准具体实现，不增加当前 F2 验收门，不触碰 Stage 3 / F3。

## Proposed Direction（建议方向与不可妥协边界）

1. **基于当前逻辑剧集集合的只读展示与窄端口边界**：
   - 仅当当前播放条目归属于有效逻辑剧集（`seriesId != null` 且分集数满足条件）时，向播放器注入只读分集列表元数据（分集 ID、顺序/标题、当前正在播放标识、必要状态摘要）。
   - 非剧集单条目播放时，不展示无意义的选集入口，也不擅自扩展成全库搜索或播放列表管理器。
   - 选集切换动作通过应用层/组合根既有媒体切换路径（统一走 `EchoShell` 的权威切集与会话代次管理）执行，严格维护 `feature_player` 不直连 `adapter_*` / `feature_library` 的零豁免守卫。
2. **切集状态完整性与数据保护不变量**：
   - **切集前先落盘当前分集进度**：离开旧分集前必须触发当前分集 `last_position_ms` 持久化并递增会话代次，取消旧分集未完成的异步加载/字幕预分析任务（防晚写串台）。
   - **切集后严格加载目标分集的独立状态**：正确解析目标分集媒体源（本地路径 / iOS Security-Scoped Bookmark / SMB 代理 / WebDAV 鉴权头等），加载目标分集独立的主/副字幕快照与盲听预分析、恢复目标分集独立播放进度及独立音轨偏好，彻底清除旧分集字幕与错误横幅状态。
   - **绝不误清学习数据**：切集过程严禁删除或覆盖任何已有切片（clips）、闪卡、生词熟悉度、听写记录或剧集资产账本，并严格保持分库隔离（[ADR-0008](0008-per-library-storage-lifecycle-and-asset-ledger.md)）。
3. **与全屏及生命周期状态同步兼容**：
   - 无论在普通播放器还是全屏播放器触发切集，全屏叠加层、底栏播放/暂停图标、字幕时间轴与底层 `libmpv` 播放状态必须原地保持同步，不得遗留孤儿全屏路由或停滞字幕。

## Open Design Decisions（待评审细节 — 严禁在评审前冻结）

以下产品与交互细节在评审通过前均保持 **Open（未冻结）**，不得在代码或文档中擅自拍板或扩写功能：

1. **入口位置与可见性**：
   - 仅在普通播放页提供入口、仅在全屏控制栏提供入口，还是两者均提供？入口按钮图标/文案与放置位置（顶栏 / 底栏 / 更多菜单）待定。
2. **面板形态与跨端适配**：
   - iPhone 竖屏/横屏、iPad 竖屏/横屏与 Windows 桌面端分别采用底部弹窗（BottomSheet）、侧边抽屉（Drawer）还是浮层列表（Popover）？打开选集面板时是否自动暂停当前播放？
3. **列表排序、展示字段与未批准功能边界**：
   - 是否严格沿用剧集导入自然序（如 `Ep2` 在 `Ep10` 之前），展示哪些字段（集号、标题、时长、已播进度、字幕就绪态）？
   - **自动连播下一集（Auto-play next episode）**、顺序/倒序切换、跳过片头片尾联动等均属于未决定扩展能力，**不得在未评审前默认加入**。
4. **切集后的初始播放行为与跨源/异常边界**：
   - 切集后是默认自动播放还是保持切集前播放/暂停态？切到已播完分集时是从头播放还是停在末尾？
   - 当目标分集媒体源失效（如本地文件丢失、SMB/WebDAV 暂不可达、或原资源已智能删除脱离 `is_source_detached = 1`）时，错误提示与回退策略（停留在原分集还是切入错误态）待评审；不得破坏既有 Smart Delete 不变量。

## Architectural Impact

- **受影响范围（预期，未实施）**：
  - `packages/core_foundation`：如需定义不可变的播放器分集摘要值对象（纯 Dart，零外部依赖）；
  - `packages/feature_player`：仅接收注入的只读分集列表与 `onSelectEpisode(mediaId)` 回调，呈现选集入口与面板；
  - `apps/echo_app`（组合根 / `EchoShell`）：负责从 `ContainerAndGroupPort` 装配当前剧集分集清单，并在用户切集时执行权威进度落盘、会话代次切换、来源解析、字幕与音轨切换；
  - 不需要引入新数据库表，也不改变现有存储写归属（仅 `adapter_storage` 写表）。

## Acceptance Constraints（未来进入实施前的前置验收约束）

- **前置门**：上述 4 项 Open Design Decisions 完成人工评审并把本 ADR 状态更新为 `Accepted` 后，方可排期实施。
- **架构与状态机回归**：
  - 通过 `tool/check_architecture.dart` 零豁免守卫（`feature_player` 无反向/跨层依赖）；
  - 覆盖普通态与全屏态连续切集（含快速连切取消旧请求）、切集前进度保存与切回原集恢复、独立字幕/音轨切换无串台、以及切集后既有闪卡/切片/学习记录 100% 保留的自动化测试；
  - 覆盖目标分集缺失/网络失败/脱离原源等异常路径的安全降级测试；
  - 跨端布局与真机切集体验需在 Windows 实机及实体 iPhone / iPad 独立验证（不以单测代替真机验收）。
