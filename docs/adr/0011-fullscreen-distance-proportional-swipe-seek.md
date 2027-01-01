# ADR-0011: 全屏距离式横向滑动快进/快退（Proposed）

- **Status**: Proposed (2027-01-01) — **待产品与设计评审，未批准具体实现，不计入当前 F2 验收门**
- **Tracking Issue**: [#354](https://github.com/blackSnack/Fresa/issues/354)
- **Related ADRs**: [ADR-0005](0005-device-identity-and-platform-capability-boundary.md)、[ADR-0007](0007-layer-ports-and-composition-root.md)
- **Index Coordination**: 已核对当前未合入 PR `#348`（`chore/issue318-adr-renumber-and-guard`，占用 `ADR-0001`–`ADR-0010` 并引入 `docs/adr/INDEX.md`）。本提案采用无冲突编号 `ADR-0011`，暂不创建或修改 `docs/adr/INDEX.md`；待 `#348` 合入后统一在 `INDEX.md` 补录。

## Context

- **用户需求（[#354](https://github.com/blackSnack/Fresa/issues/354)）**：播放器在**全屏模式**下支持横向滑动手势——向右滑快进、向左滑快退，且快进/快退秒数随滑动距离动态变化（而非固定步长秒数）。
- **现有约束与不变量**：
  - 播放控制、字幕时间轴与进度条均通过四层端口边界（[ADR-0007](0007-layer-ports-and-composition-root.md)）编排：`feature_player/lib/src/ui/` 仅与自身 `application/`、`core_foundation`、`core_style` 交互，严禁直接触碰 `media_kit` 或 `adapter_media`。
  - 全屏界面已存在点击单词弹窗、底部进度条拖拽、全屏控制栏显隐切换、字幕区交互以及 iOS/iPadOS 系统边缘返回手势。
  - 设备形态判断必须遵守 [ADR-0005](0005-device-identity-and-platform-capability-boundary.md)，不得用窗口宽度冒充设备身份或硬编码平台分支。
  - 当前阶段优先保障 Stage 2 / F2 既有缺陷收口，本需求属于后续独立规划，不得阻塞或扩张 F2 验收范围，亦不涉及 Stage 3 / F3 实现。

## Proposed Direction（建议方向与不可妥协边界）

1. **纯逻辑与 UI 分离**：
   - 将「水平位移 → 目标偏移/目标时间戳」的映射算法（如纯函数模型与边界裁剪）收敛于纯 Dart 逻辑层（应用层或领域纯逻辑模块），确保遵循 TDD 门禁，可独立做确定性单元测试与边界回归。
   - 手势识别仅作用于全屏视频舞台（`FullscreenPlayerOverlay`），不改变非全屏模式既有交互，不改变后台播放/字幕显隐等既有产品不变量。
2. **复用既有 Seek、节流、字幕同步与取消契约**：
   - 手势最终触发的跳转必须走既有播放器控制器的 `seek` 通道与既有节流/防抖、异步取消（`CancelToken` / 代次保护）与进度持久化机制；不得绕过控制器直接调用底层播放器。
   - 跳转完成后，视频播放位置、主/副字幕时间轴、盲听短释预分析窗口、以及全屏底栏播放/暂停与进度状态必须保持一致，且不破坏主动暂停状态或前后台生命周期同步。
3. **安全边界与容错**：
   - 目标时间必须严格裁剪到 `[0, duration]`；媒体未就绪（`duration <= 0`）、媒体切换中或全屏关闭时，进行中的手势必须安全取消而不产生延迟晚写。
   - 仅使用 `core_style` 设计 token 呈现任何临时 HUD 反馈，禁止在 `feature_player` 硬编码色值或样式分支。

## Open Design Decisions（待评审细节 — 严禁在评审前冻结）

以下交互细节在评审通过前均保持 **Open（未冻结）**，不得在代码或文档中擅自拍板：

1. **距离-秒数映射曲线**：线性还是分段非线性加速？是否按视频总时长归一化，还是采用像素/逻辑点固定比例（例如每 N pt 对应 X 秒）？单次滑动的最大/最小偏移上限是多少？
2. **起手阈值、灵敏度与边缘保护区**：横向启动死区（slop）阈值、横纵比判定角，以及避让 iOS/iPadOS 左/右系统返回手势和顶/底安全区的边缘排除宽度。
3. **视觉反馈样式（HUD）**：滑动中展示「目标时间 / 总时长 + `±Xs` 偏移」浮层、缩略图预览还是仅文本提示？是否同步更新进度条高亮？
4. **提交时机（Commit Semantics）**：仅在松手（`onHorizontalDragEnd`）提交一次 `seek`，还是拖动中按节流频率实时预览 `seek`？手势被取消（如来电、切后台、向上拖回取消区）时如何回滚？
5. **手势冲突仲裁矩阵**：
   - 与全屏字幕点词（tap）、字幕滚动/选择、底部进度条（`fullscreen_scrubber_slider`）拖拽、全屏控制栏显隐点击之间的优先级与热区隔离规则；
   - 桌面端触控板/鼠标拖拽是否启用，还是仅限触摸屏（iPhone / iPad）？

## Architectural Impact

- **受影响范围（预期，未实施）**：
  - `packages/feature_player/lib/src/application/`：新增纯 Dart 手势偏移计算与受控 seek 协调逻辑；
  - `packages/feature_player/lib/src/ui/fullscreen_player_overlay.dart`：在评审通过的热区接入横向手势与 `core_style` HUD 展示；
  - 无需修改 `core_database`、`adapter_storage`、或后台服务契约；如需新增最小样式 token，仅经 `core_style` 扩展。

## Acceptance Constraints（未来进入实施前的前置验收约束）

- **前置门**：上述 5 项 Open Design Decisions 完成人工评审并把本 ADR 状态更新为 `Accepted` 后，方可排期实施。
- **纯逻辑 TDD 门**：距离映射、边界裁剪（0 / 总时长 / 短视频 / 超长视频）、手势取消不落盘、代次防晚写须先写红测再实现。
- **跨端与不变量回归**：
  - 验证全屏点词、底部进度条拖拽、系统边缘返回、控制栏显隐与全屏生命周期同步均无回归；
  - 验证快进/快退后主/副字幕与底栏状态同步，主动暂停下滑动跳转不意外触发自动播放；
  - 真机手势流畅度与边缘冲突需在实体 iPhone / iPad 实测验收（不以单元测试冒充真机手感）。
