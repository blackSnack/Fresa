# ADR-0013: 移动端全屏音量/亮度热区与长按分级倍速（方案 C 统一逻辑）（Accepted）

- **Status**: Accepted (2027-01-02) — **视觉与交互方案已获产品/设计评审通过（可按 Issue 排期实施，不计入当前 F2 验收门）**
- **Tracking Issue**: [#366](https://github.com/blackSnack/Fresa/issues/366)
- **Design Spec & Prototype**: [fullscreen-gestures-and-episodes-design.md](../design/fullscreen-gestures-and-episodes-design.md) · [fullscreen-gestures-and-episodes-prototype.html](../design/fullscreen-gestures-and-episodes-prototype.html)
- **Related ADRs**: [ADR-0005](0005-device-identity-and-platform-capability-boundary.md)、[ADR-0007](0007-layer-ports-and-composition-root.md)、[ADR-0011](0011-fullscreen-distance-proportional-swipe-seek.md)
- **Index Coordination**: 已核对当前未合入 PR `#348`（`chore/issue318-adr-renumber-and-guard`，占用 `ADR-0001`–`ADR-0010` 并引入 `docs/adr/INDEX.md`）。本 ADR 采用无冲突编号 `ADR-0013`，暂不创建或修改 `docs/adr/INDEX.md`；待 `#348` 合入后统一补录。

## Context

- **用户需求（[#366](https://github.com/blackSnack/Fresa/issues/366)）**：
  1. 移动端全屏播放器支持三类基础滑动热区：横向滑动快进/快退（见 [ADR-0011](0011-fullscreen-distance-proportional-swipe-seek.md)）、**左侧区域上下滑调节音量**、**右侧区域上下滑调节亮度**。
  2. 支持**长按分级临时倍速与锁定**，经调研 YouTube、Infuse 8、哔哩哔哩、爱奇艺/腾讯视频、夸克/百度网盘及 VidHub/SenPlayer 的真实交互后，评审选定并定稿**方案 C（统一长按选档 + 上滑确认锁定逻辑）**。
- **现有约束与不变量**：
  - 全屏字幕框（`fullscreen_subtitle_box`）已具备单击查词与长按 `0.7×` 临时慢速，必须保持零冲突。
  - 系统音量与屏幕亮度调节属于平台能力，必须通过 [ADR-0005](0005-device-identity-and-platform-capability-boundary.md) 与 [ADR-0007](0007-layer-ports-and-composition-root.md) 窄端口注入（返回 `Result<T, EchoError>`），严禁在 `feature_player` 内硬编码 `Platform.is*` 或直接引入原生系统插件。
  - 所有临时 HUD 与状态微标必须完全基于 `EchoStyleTokens`，严禁硬编码色值或样式分支。

## Decisions（已通过评审并冻结的设计决策）

1. **移动端全屏热区划分与防误触隔离**：
   - **安全保护带（永不捕获）**：左右屏幕边缘 `max(24pt, safePadding.left/right + 16pt)` 让位系统返回与灵动岛；顶栏（`safeTop + 48pt`）、底栏/进度条与 `fullscreen_subtitle_box` 字幕框独立隔离。
   - **三区垂直热区（35% / 30% / 35%）**：
     - 有效画布**左侧 35%** 上下滑 → **调节音量（0%–100%）**；
     - 有效画布**中央 30%** → **垂直防误触缓冲带**（不响应音量/亮度垂直滑动，避免中央微斜横滑快进时误调音量/亮度）；
     - 有效画布**右侧 35%** 上下滑 → **调节亮度（10%–100%）**；
     - 有效画布**全宽**横向滑动 → 距离式快进/快退（[ADR-0011](0011-fullscreen-distance-proportional-swipe-seek.md)）。
   - **音量/亮度反馈 HUD**：中上方紧凑固定宽胶囊（`196px`），展示动态音量/静音或太阳图标 + 水平填充条 + 等宽百分比，松手自动淡出。
2. **点击 / 滑动 / 长按统一仲裁时序**：
   - 落指启动 `350ms` 长按计时器：
     - 若 `350ms` 内位移 `≥ 16pt`，立即取消长按计时并按横纵比 `≥ 1.5` 锁定方向滑动（横向快进 / 左音 / 右亮）；
     - 若保持静止（位移 `< 12pt`）满 `350ms`，轻震进入**方案 C 长按倍速模式**，锁定期间屏蔽快进与音量/亮度；
     - 未满 `350ms` 且位移 `< 16pt` 松手，按既有逻辑触发单击显隐控制栏 / 双击播停。
   - 跟读录音中（`shadowingState.isRecording`）、L3 点词弹窗或 L4 浮层打开时，硬禁用所有画布滑动与长按倍速。
   - 字幕框内继续独占点词与长按 `0.7×` 临时慢速，不与画布长按快倍速冲突。
3. **长按分级倍速（方案 C 统一交互与零位移视觉）**：
   - **贴顶恒定固定网格长条（不遮挡主体画面、全状态 0px 布局变动）**：
     - 锚定于**顶部安全区**（横屏/PC `top: 12px`、iPhone 竖屏灵动岛下 `top: 42px`），激活时自动隐退全屏顶栏避免重叠；
     - 采用轻盈半透磨砂底板（`40%` 暗透 + `blur`），固定尺寸 **`300×32px`**（竖屏 `278×30px`），固定网格 **`[ 1× | 1.5× | 2× | 3× | 固定 62px「锁定」]`**；
     - 右侧锁位文案**永久固定为「锁定」**（严禁切换「回常速」「松手锁」「上滑锁」等动态换字），仅通过锁形图标开合与高亮色块反映状态，确保任何状态切换下总宽与每格坐标 **0px 位移**。
   - **统一交互闭环（全部倍速含 `1×` 同一逻辑）**：
     - 长按 `350ms` 进入调速（未锁定时起手 `2×`，已锁定时回显当前锁定倍速与锁定态）；左右滑每 `44pt` 轻震在 `1× / 1.5× / 2× / 3×` 间切换；
     - **直接松手（未上滑）**：临时倍速结束，保持/回到长按前的稳定播放速率；
     - **上滑 `48pt` 后松手（对所有倍速含 `1×` 完全一致）**：确认并锁定当前选中的倍速：
       - 选中 `1.5× / 2× / 3×` → 持续以该倍速播放；
       - 选中 **`1×`** → 恢复默认常速播放，并退出顶部锁定提示（**不额外显示 `1×` 状态**）。
   - **极弱锁定状态提示（移除「点击恢复」）**：
     - 仅在非 `1×` 倍速锁定且控制栏隐藏时，于顶部安全区展示一枚 `22px` 极轻半透被动微标（`10%` 轻透底 + `0.5px` 细边 + `62%` 柔白 `🔒 2×`），**不可点击（`pointer-events: none`）**，无深色不透明底块，不遮挡视频主体；
     - 恢复常速不通过点击顶部微标，而是**再次长按画面 → 切到 `1×` → 同样上滑确认**（同时底部控制栏原有倍速面板仍保持同步显示与可调）。

## Architectural Impact

- `packages/engine_playback`（或窄设备能力端口包）：如尚无平台音量/亮度抽象端口，定义纯 Dart 窄能力端口（返回 `Result<double, EchoError>`，无默认假实现，遵循 ADR-0005 / ADR-0007）。
- `packages/feature_player/lib/src/application/`：新增纯 Dart `FullscreenGestureStateMachine`（热区判定 + 方案 C 状态转移），先写红测 TDD。
- `packages/feature_player/lib/src/ui/fullscreen_player_overlay.dart`：接入移动端三区手势、定宽 `300×32px` 贴顶半透倍速长条与 `22px` 极弱锁定微标。
- `apps/echo_app`：组合根注入真实 iOS/iPadOS 音量与亮度能力适配器；不支持该能力的平台按 ADR-0005 声明不支持并安全降级。

## Acceptance Constraints

- **纯逻辑 TDD 门**：`FullscreenGestureStateMachine` 须先写红测覆盖：三区热区边界（35%/30%/35% + 左右边缘保护）、`350ms` 长按 vs `16pt` 滑动分流、方案 C 全部四态转换（直接松手回原态、上滑锁定 `1.5×/2×/3×`、锁定后再长按滑至 `1×` 不上滑仍保持原锁速、上滑确认 `1×` 恢复常速并清除锁标）、切后台/来电/换片安全取消。
- **架构与零回归门**：通过 `dart run tool/check_architecture.dart` 零豁免守卫；验证与 [ADR-0011](0011-fullscreen-distance-proportional-swipe-seek.md) 横滑快进、字幕点词、字幕长按 `0.7×` 慢速、跟读录音锁及 L3/L4 浮层零冲突。
- **真机硬件验收门**：音量/亮度系统硬件交互、触觉反馈、iOS 边缘手势避让、亮/暗场景下极弱锁标可读性及方案 C 完整闭环须在实体 iPhone / iPad 实测验收（不以单测代替真机验收，PR 须使用 `Ref #366`）。
