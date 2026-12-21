# Echo Speak — V7 全站三端 UI 设计规范（非全屏 + 全屏联动版）

> **状态**：V7 Design Baseline (2026-12-22)  
> **全站三端交互原型**：[echo-speak-v7.html](file:///d:/orca-workspace/Fresa/docs/design/echo-speak-v7.html)  
> **全屏播放器专项原型**：[fullscreen-player-prototype.html](file:///d:/orca-workspace/Fresa/docs/design/fullscreen-player-prototype.html) · [fullscreen-player-design.md](file:///d:/orca-workspace/Fresa/docs/design/fullscreen-player-design.md)  
> **冻结约束基线**：[AGENTS.md](file:///d:/orca-workspace/Fresa/AGENTS.md) · [ADR-0001](../adr/0001-product-decisions-dec-01-to-14.md)

---

## 1. 设计升级要点（V6 → V7）

V7 延续 V6 已验证的产品事实与 `EchoStyleTokens` 4 维设计令牌体系，不推翻信息架构，而是将全站所有非全屏页面统一提升至与全屏播放器一致的**精密、克制、高信噪比瑞士工作台水准**：

1. **统一导航骨架与三端断点（DEC-01）**
   - **PC 桌面端 / iPad 横屏（`> 1024px`）**：固定左侧 `208px` 侧边栏（顶部 Echo Speak 品牌波纹标识、5 主入口、底部紧凑 `当前语种 · 等级` 指示），右侧宽幅内容工作区。
   - **iPad 竖屏（`600–1024px`）**：底部固定 **5-Tab**（`资料库 | 听写 | 闪卡 | 导入 | 我的`），主内容采用舒适双栏网格 / 详情分栏（播放器下双栏词典+字幕流，闪卡居中宽卡）。
   - **iPhone 竖屏（`< 600px`）**：底部固定 **5-Tab** + 安全区避让，单手可达热区（`≥44dp`），卡片单列/双列紧凑排布。
   - **听写 Zen Mode**：彻底隐藏左侧栏与底部 5-Tab，全端进入纯粹打字机专注态。
2. **统一表面层次与字体规则**
   - 卡片采用**单层边框**（`1px solid borderSubtle`）+ 极轻投影（博朗声学为 `0` 阴影 + `6px` 工业倒角；钴蓝 `16px`；京都 `14px`），严禁无意义的“卡片套卡片”。
   - 所有时间码、配对码、进度百分比、延迟值、CEFR 微标均使用 `monoFontFamily` + `tabular-nums`，防止动态更新抖动。
   - 所有图标采用统一 `1.8px` 描边矢量图标（`EchoV6Icon` 语义），禁止混用 Emoji 或多风格图标。
3. **色彩与三套皮肤严格同源**
   - **纸墨钴蓝（`cobalt` · 默认）**：温润纸白 / 深夜石板蓝，钴蓝主色 + 声学青色 + **下划线词标**。
   - **京都纸墨（`kyoto` · 护眼）**：和纸米灰 / 深竹暗绿，抹茶绿主色 + 陶红警示 + **抹茶笔刷词标**。
   - **博朗声学（`braun` · 工业）**：精密铝灰 / 仪器炭黑，高反差黑/白主色 + 信号橙强调 + **方括号 `[word]` 词标**。

---

## 2. 六大站点三端布局与代码映射

| 站点 / 页面 | PC 桌面端（`>1024px`） | iPad 竖屏（`600–1024px`） | iPhone 竖屏（`<600px`） | 对应源码模块 |
| :--- | :--- | :--- | :--- | :--- |
| **资料库首页** | 左栏 + 顶栏搜索/筛选 + 3–4 列卡片网格或清单 | 底部 5-Tab + 2–3 列卡片网格 | 底部 5-Tab + 2 列紧凑卡片 | `feature_library/library_home_view.dart` |
| **单资源详情** | 对齐 `media_detail_view.dart`：居中顶栏（`← 标题 删除`）+ 居中 `max 680px` `80×96` 封面与类型标签 + 全宽 3-Tab（`字幕/单词/切片`）+ 卡片清单 + 底部固定 `继续学习` | 同左 | 同左 | `feature_library/media_detail_view.dart` |
| **剧集详情** | 对齐 `series_detail_view.dart`：居中顶栏（`← 标题 删除`）+ 居中 `max 680px` `80×96` 封面、`+ 添加分集 / 刮削封面` + 全宽 3-Tab（`分集/单词/切片`）+ 编号方块进度徽标卡片 + 底部固定 `继续学习` | 同左 | 同左 | `feature_library/series_detail_view.dart` |
| **智能删除弹窗** | 居中对话框（默认推荐保留学习记录） | 居中对话框 | 贴底圆角确认 Sheet | `feature_library/smart_delete_dialog.dart` |
| **精听播放器（非全屏）** | 聚焦视频窗口 + `1px` 分割线 + 收窄右侧栏（`264px` 词典精析 + 同步字幕流）+ 实心书签收藏态 + 倍速弹出菜单 | 上 16:9 画面 + 字幕控坞 + 下双栏词典与字幕流 + 右缘竖排 `字幕流` 悬浮标签 | 16:9 画面 + 字幕卡气泡查词 + 同行 `字幕流` 胶囊 | `feature_player/intensive_player_view.dart` |
| **字幕轨道管理弹层** | 统一采用「导入剧集」弹窗容器（PC/iPad 居中弹窗、iPhone 贴底 Sheet）：两级切换（`主轨 / 副轨` 概览 → 单轨详情），支持候选开关与移除、**主/副轨独立延迟（`±0.1s`）与 `自动对齐`**、本地/在线/内嵌、`AI 生成字幕` 与副轨 `智能翻译` | 同左 | 贴底圆角弹窗 | `feature_player/subtitle_track_manager_sheet.dart` |
| **单句精学弹层** | 统一采用「导入剧集」弹窗容器（PC/iPad 居中弹窗、iPhone 贴底 Sheet）：3-Tab（`单词 / 跟读 / 语法`）+ 句卡右侧播放圆钮；单词行含 `UK / US / + 闪卡`；语法 tab 为 `AI 句法与地道表达解析` | 同左 | 贴底圆角弹窗 | `feature_player/sentence_study_sheet.dart` |
| **磁吸切片剪辑器** | 保持现有 `magnetic_clipper_panel.dart` 布局，强化毫秒刻度尺、视频帧+波形叠轨、可拖拽 `In/Out` 手柄/平移选区与磁吸辅助线 | 同左，宽度自适应 | 播放器底部原地展开（保留上方画面） | `feature_player/magnetic_clipper_panel.dart` |
| **听写入口页** | 保持现有 UI：`112px` 实心圆 `开始` + 双层雷达呼吸圈（`177px`）+ `英语 · B1 中级` | 同左 | 同左 | `feature_dictation/dictation_view.dart` |
| **听写 Zen Mode** | 保持现有 UI，隐藏侧栏；左上角 **`×` 退出/放弃听写时弹出结算页** | 隐藏 5-Tab，左上角 `×` 进结算页 | 隐藏 5-Tab + 键盘吸附条（`重播/0.8x/提示/跳过`） | `feature_dictation/dictation_view.dart` |
| **听写结算页** | 点击左上角 `×` 退出/放弃听写时显示：完成句数、一次拼对率、用时、错词一键收闪卡与 `重练错句` | 同左 | 纵向紧凑指标 + 底部主按钮 | `feature_dictation/dictation_view.dart` |
| **闪卡复习台** | 居中单卡舞台，**不显示后台复习队列**；底部极简 **3 控件**：`简单` / 圆形`翻转`图标 / `忘记`（无左菜单与原资源跳转） | 同左 | 沉浸单卡 / 列表切换 + 极简 3 控件 | `feature_flashcards/flashcards_view.dart` |
| **导入中心（7卡）** | 3 列本地 + 4 列远程纹理瓷砖（无语种角标） | 3 列本地 + 2×2 远程瓷砖 | 2 列紧凑瓷砖 + 清晰分区标题 | `feature_import/import_center_view.dart` |
| **剧集导入流程（两步）** | 第 1 步弹窗选择 **`选择文件夹`（非递归）/ `多选文件`** → 第 2 步「剧集导入向导」顶部切换 **`创建新剧集`（重名红字拦截）｜`添加到已有剧集`（自动去重跳过）** | 同左 | 贴底选择 Sheet → 单列导入向导 | `feature_import/import_center_view.dart` · `new_series_confirm_view.dart` · `add_episodes_sheet.dart` |
| **多 SMB / WebDAV 管理与浏览** | L1 连接管理支持 **多个 SMB / WebDAV 连接**（协议切换、在线延迟、`浏览目录 / 测试 / 编辑 / 删除`、`+ 添加` 弹窗）；L2 目录浏览器顶栏内置**连接下拉快速切换** | 双列连接卡片 + 浏览视图 | 单列连接卡片 + 浏览视图 | `feature_import/remote_connections_view.dart` · `remote_browser_view.dart` |
| **我的主页** | 居中限宽卡片流（身份/Relay 配对/设置/支持） | 居中限宽单列 | 贴边留白单列 + 5-Tab | `feature_settings/profile_home_view.dart` |
| **设置中心（根页）** | 分组列表（语言与外观 / 生词识别 / 学习模块与存储）：`母语` 使用**原生下拉框**选择；`本地缓存清理` 点击弹出**二次确认提示窗** | 同左 | 同左 | `feature_settings/settings_view.dart` |
| **学习语种与等级（二级页）** | 左选语种（`英语/西班牙语/日语/中文/韩语`）+ 右嵌入式 **CEFR 等级阶梯卡**（含 `N5–N1+`、`TOPIK 1–6`、`HSK1–9` 映射与生词阈值预览） | 上下堆叠 | 上下堆叠 | `feature_settings/settings_view.dart` |
| **外观与皮肤（二级页）** | **`跟随系统`（默认） / `浅色` / `深色`** 三段切换 + 3 套皮肤色板卡 + 实时字幕高亮预览 | 同左 | 同左 | `feature_settings/settings_view.dart` |
| **听写配置与题库（二级页）** | 单轮题量（`5/10/20/无限`）+ 默认模式与宽松判分说明 + 3 类题库来源开关 + **听写音效入口** + 按资料纳入/排除复选列表 | 同左 | 同左 | `feature_settings/settings_view.dart` |
| **听写音效配置（三级页）** | 内嵌 **6 套真实 WAV（48 kHz 单声道）**：`01 轻柔 / 02 木质 / 03 电子 / 04 纸感 / 05 软胶 / 06 机械`；总开关 + 音量滑块 + `试听当前组合` + 卡片直选与独立**按键/错误试听** + **自由混搭下拉**（含静音） | 2 列音效卡网格 | 2 列音效卡网格 | `docs/design/assets/sfx/` |
| **字幕 · 翻译 · AI 字幕（二级页）** | 3 栏切换：`字幕供应商`（Wyzie/OpenSubtitles/ASSRT/SubDL 连通检测与 Key）/ `智能翻译`（Echo 网关与 OpenAI 兼容接口 + 目标语下拉）/ `AI 字幕模型`（240 MB 英语 / 460 MB 多语种端侧模型）+ 通用字幕开关 | 同左 | 同左 | `feature_settings/settings_view.dart` · `subtitle_providers_settings_page.dart` |
| **跟读与音频（二级页）** | 播放与退出策略 + 影子跟读配置（连读次数/回声暂停/跳过静音/自动对比）+ 输入输出设备下拉、蓝牙防降质（Anti-HFP）警告与实时**麦克风/扬声器测试** | 同左 | 同左 | `feature_settings/settings_view.dart` |
| **刮削器（二级页）** | 封面刮削总开关 + 导入自动刮削 + 首选源（`自动推荐/TVmaze/iTunes/TMDB`）+ TMDB API Key 脱敏输入与测试 | 同左 | 同左 | `feature_settings/settings_view.dart` |
| **本地缓存清理弹窗** | 居中对话框，展示待清理 MB 与孤儿文件数，明确承诺 **100% 保留 ~80KB 音频切片、闪卡与原文件** | 居中对话框 | 贴底圆角 Sheet | `feature_settings/settings_view.dart` |
| **Relay 跨端配对** | 居中双栏（QR + 6 位码倒计时 / 已配对设备） | 居中弹窗 | 贴底 Sheet / 单列切换发起与加入 | `feature_settings/profile_home_view.dart` |
| **3 步首次安装引导** | 居中卡片流 + 右上角 `跳过` + 母语下拉 + **CEFR 等级阶梯卡** + 字幕实时预览 | 同左 | 全屏紧凑向导 + 底部进度点 | `feature_settings/onboarding_flow_view.dart` |

---

## 3. 冻结产品红线核对清单（V7 全量坚守）

- [x] **导航骨架**：iPhone 与 iPad 竖屏使用底部 5-Tab；PC 与 iPad 横屏使用固定左侧栏；听写 Zen Mode 隐藏全部导航。
- [x] **统一资料库**：资料库从不按语种隐藏资源，主字幕自动识别学习语种，生词/闪卡/听写按 `language_code` 严格隔离。
- [x] **导入中心**：本地 `导入视频 / 导入音频 / 导入剧集`（无语种标签）；远程 `SMB`（严禁写 NAS）/ `WebDAV / RSS 播客 / 在线视频链接`；剧集重名红字拦截且自然序 `Ep2` 在 `Ep10` 前。
- [x] **智能删除 & 缓存清理**：绝不删除用户磁盘原文件；智能删除默认保留学习记录；缓存清理带二次确认弹窗并承诺保留 ~80KB 切片音频。
- [x] **字幕文案与模式**：播放快切仅 `双语 ↔ 仅学习语 ↔ 盲听` + 独立隐藏键；UI 文案必用 `AI 生成字幕`（禁用 Whisper）与 `智能翻译`。
- [x] **外观默认与设置分层**：明暗模式默认 **`跟随系统`**；母语采用下拉框；学习语种与等级阶梯、外观、听写配置、字幕/翻译/AI 字幕、跟读与音频、刮削器全部独立为清晰二级页。
- [x] **听写体验**：入口页仅保留语言+等级与呼吸圆环 `开始` 按钮；逐词下划线即时反馈（默认）与整句盲打 Diff 双模式；宽松判分（`dont == don't`）；点击 `×` 退出/放弃听写时弹出结算页。
- [x] **闪卡底栏（V7 实装对齐）**：按用户最新评审与 `flashcards_view.dart` 实装，移除右侧后台复习队列、左侧菜单与原资源缩略图，仅保留极简 3 控件（`简单` / 圆形`翻转`图标 / `忘记`）；`自动添加生词到闪卡` 默认关闭。
- [x] **Relay 配对**：Orca 极简二维码 + 6 位配对码，零数据库表结构术语。
- [x] **全屏联动**：非全屏播放器视频舞台右上/右下保留全屏入口，与 [fullscreen-player-prototype.html](file:///d:/orca-workspace/Fresa/docs/design/fullscreen-player-prototype.html) 共享完全一致的皮肤令牌与交互契约。
