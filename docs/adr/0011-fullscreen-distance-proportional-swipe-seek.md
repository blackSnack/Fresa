# ADR-0011: 全屏距离式横向滑动快进/快退（Accepted）

- **Status**: Accepted (2027-01-02) — **视觉与交互方案已获产品/设计评审通过（可按 Issue 排期实施，不计入当前 F2 验收门）**
- **Tracking Issue**: [#354](https://github.com/blackSnack/Fresa/issues/354)
- **Design Spec & Prototype**: [fullscreen-gestures-and-episodes-design.md](../design/fullscreen-gestures-and-episodes-design.md) · [fullscreen-gestures-and-episodes-prototype.html](../design/fullscreen-gestures-and-episodes-prototype.html)
- **Related ADRs**: [ADR-0005](0005-device-identity-and-platform-capability-boundary.md)、[ADR-0007](0007-layer-ports-and-composition-root.md)、[ADR-0013](0013-mobile-fullscreen-volume-brightness-and-tiered-speed-gestures.md)
- **Index Coordination**: 已核对当前未合入 PR `#348`（`chore/issue318-adr-renumber-and-guard`，占用 `ADR-0001`–`ADR-0010` 并引入 `docs/adr/INDEX.md`）。本 ADR 采用无冲突编号 `ADR-0011`，暂不创建或修改 `docs/adr/INDEX.md`；待 `#348` 合入后统一补录。

## Context

- **用户需求（[#354](https://github.com/blackSnack/Fresa/issues/354)）**：播放器在**全屏模式**下支持横向滑动手势——向右滑快进、向左滑快退，且快进/快退秒数随滑动距离动态变化（而非固定步长秒数）。
- **现有约束与不变量**：
  - 播放控制、字幕时间轴与进度条均通过四层端口边界（[ADR-0007](0007-layer-ports-and-composition-root.md)）编排：`feature_player/lib/src/ui/` 仅与自身 `application/`、`core_foundation`、`core_style` 交互，严禁直接触碰 `media_kit` 或 `adapter_media`。
  - 全屏界面已存在点击单词弹窗、字幕长按 `0.7×` 临时慢速、底部进度条拖拽、全屏控制栏显隐切换、以及 [ADR-0013](0013-mobile-fullscreen-volume-brightness-and-tiered-speed-gestures.md) 定义的音量/亮度与长按分级倍速手势。
  - 设备形态与输入能力判断必须遵守 [ADR-0005](0005-device-identity-and-platform-capability-boundary.md)，不得用窗口宽度冒充设备身份或硬编码平台分支。
  - 当前阶段优先保障 Stage 2 / F2 既有缺陷收口，本需求独立排期实施，不阻塞或扩张 F2 验收范围。

## Decisions（已通过评审并冻结的设计决策）

1. **距离-秒数映射曲线（纯 Dart 确定性算法）**：
   - 起手死区 `slop = 16pt`（`|dx| <= 16pt` 偏移为 `0`），有效行程归一化 `effTrack = clamp(stageWidth * 0.72, 220, 640)`。
   - **分段精细 + 二次平滑加速**：
     - **精细区（`eff <= 80pt`）**：固定斜率 `0.25 s/pt`（前 `80pt` 精准覆盖 `±20s`，满足外语精听短句回听）。
     - **加速区（`eff > 80pt`）**：按幂次 `t^1.8` 平滑递增至时长自适应上限 `maxSwipeSpanSec = clamp(durationSec * 0.25, 30s, 300s)`（当 `durationSec <= 30s` 时上限为 `durationSec`）。
   - 目标时间严格裁剪到 `[0, duration]`；松手时实际偏移 `< 1000ms` 视为无操作，不触发 `seek`。
2. **起手判定、边缘保护区与上滑取消**：
   - 越过 `16pt` 死区且满足横纵比 `|dx| / max(|dy|, 0.01) >= 1.5` 才锁定为横向快进/快退（若在 `350ms` 内已进入位移锁定，立即取消长按倍速计时器，见 [ADR-0013](0013-mobile-fullscreen-volume-brightness-and-tiered-speed-gestures.md)）。
   - **系统边缘保护**：左右边缘排除 `max(24pt, safePadding.left/right + 16pt)`，避让 iOS/iPadOS 返回手势与灵动岛；顶栏（`safeTop + 48pt`）与底栏/Scrubber 区域独立排除。
   - **上滑取消**：横向滑动激活后，垂直上移 `Δy < -56pt` 进入危险色取消区，松手零 `seek` 回滚。
3. **固定宽度零抖动视觉反馈 HUD（仅使用 `EchoStyleTokens`）**：
   - 居中悬浮于画面中上方（横屏/PC `top: 18%`、iPhone 竖屏 `top: 24%`）。
   - **严格固定宽度**：横屏/PC 锁定 **`280px`**，iPhone 竖屏锁定 **`252px`**；下方内存字幕句预览锁定固定单行高度截断（`maxLines: 1, ellipsis`），确保拖拽过程中字幕变化**绝不引起反馈卡片左右伸缩或上下抖动**。
   - 内容包含：方向双箭头 + 等宽 `±偏移`、迷你进度条（含起手锚点刻度与目标点）、`目标时间 / 总时长`，以及仅在非盲听、非隐藏字幕态下展示的内存字幕句预览（零视频解帧成本；V1 不做帧缩略图）。
   - 底栏可见时同步预览进度条高亮段；底栏隐藏时不强行闪现控制栏。
4. **提交时机、取消与状态保护**：
   - **松手单次提交（Commit-on-Release）**：拖动全程 `0` 次底层 `seek` 调用（保护 SMB/WebDAV 串流代理与盲听预分析窗口）；松手经既有 `controller.seekToPosition` 节流、防抖、`CancelToken` 与进度持久化管线提交一次跳转。
   - 严格维持滑动前的播放/暂停态（主动暂停下跳转不触发自动播放）。
   - 媒体未就绪（`duration <= 0`）、切后台、来电中断、切换分集或退出全屏时立即取消进行中手势并递增代次，杜绝晚写。
5. **手势冲突仲裁与输入设备策略**：
   - 遵守 [ADR-0005](0005-device-identity-and-platform-capability-boundary.md)：由指针能力 **`PointerDeviceKind.touch`** 驱动启用（iPhone / iPad / 触屏 Windows 自动生效；桌面鼠标点击保持既有单击播停，不误触拖拽）。
   - 跟读录音中（`shadowingState.isRecording`）、L3 点词弹窗或 L4 浮层（倍速/字幕设置/选集/快捷键）打开时硬禁用。
   - `fullscreen_subtitle_box` 字幕热区独立隔离，保障点词与长按 `0.7×` 临时慢速零回归。

## Architectural Impact

- `packages/feature_player/lib/src/application/`：新增纯 Dart `SwipeSeekCalculator` 与手势状态协调逻辑（无 Flutter/SDK 依赖）。
- `packages/feature_player/lib/src/ui/fullscreen_player_overlay.dart`：接入热区识别、定宽 `core_style` HUD 与底栏进度预览联动。
- 不修改 `core_database`、`adapter_storage` 或后台服务契约；零硬编码色值。

## Acceptance Constraints

- **纯逻辑 TDD 门**：`SwipeSeekCalculator` 的死区、精细区、加速区、短视频/长视频上限、片头/片尾裁剪、上滑取消与代次防晚写须先写红测再实现。
- **回归与架构门**：通过 `dart run tool/check_architecture.dart` 零豁免守卫；覆盖点词、长按 `0.7×`、底部进度条、系统边缘返回、录音锁、主动暂停保持及字幕同步自动化测试。
- **真机验收门**：须在实体 iPhone / iPad 实测手势跟手度、定宽 HUD 零抖动及边缘防误触（不以单测代替真机验收，PR 须使用 `Ref #354`）。
