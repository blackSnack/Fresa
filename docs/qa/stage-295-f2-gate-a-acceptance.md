# Stage 2.95 F2-04 — 门禁 A 完整验收证据报告

- **Issue**: [#171](https://github.com/blackSnack/Fresa/issues/171)（`F2-04: 三视图统一 CueGlossSnapshot 渲染器与 F2 门禁 A 完整验收`）
- **Parent Spec**: [#139](https://github.com/blackSnack/Fresa/issues/139)（`docs/specs/stage-2.95-f2-blind-gloss-pipeline.md`，设计裁定 [#125](https://github.com/blackSnack/Fresa/issues/125) / [#126 §6.1](https://github.com/blackSnack/Fresa/issues/126) / [ADR-0009](../adr/0009-f2-blind-gloss-pipeline-and-dual-channel-isolation.md)）
- **Base Commit (`origin/master`)**: `715a8d3c6f520b94b0f01272af3a3100fc7207de`
- **Tested Code Commit SHA**: `04757fa37b903e9c0b83b15c34f86194005f6a26`
- **Completed Dependencies**: [#168](https://github.com/blackSnack/Fresa/issues/168) (CLOSED), [#169](https://github.com/blackSnack/Fresa/issues/169) (CLOSED), [#170](https://github.com/blackSnack/Fresa/issues/170) (CLOSED), [#157](https://github.com/blackSnack/Fresa/issues/157) (CLOSED)
- **Uncertified Dictionary / Model Status**: **零接入** — 基础安装包与真实 Windows Release 均未挂载任何未经 F3 认证的词库或端侧模型，严格保持 Tier-3 留白与明确不可用终态。
- **Test Environment**:
  - OS: Microsoft Windows 11 (`windows-x64`, `zh-CN`)
  - Flutter / Dart: `3.50.3` stable / Dart `3.14.3`
  - Build Path Note: 工作树绝对路径触发已知 260 字符 `MAX_PATH`（MSVC `C1083` on `media_kit_libs_windows_video_plugin_c_api.h`，与 `#156` 记录一致），使用临时盘符映射 `subst W:` 完成干净构建并在取证后立即解除映射。
  - Isolation & `#158` Coordination: `#158` 已在独立工作树完成取证并提交 Draft [PR #201](https://github.com/blackSnack/Fresa/pull/201)（零运行中 `echo_app.exe`、零文件重叠）。本轮实机启动前已确认无其他 `echo_app.exe` 进程，并通过进程级 `APPDATA`/`LOCALAPPDATA` 指向独立临时目录，零读写用户 `%APPDATA%` 或共享测试库。

---

## Summary Verdict

| 门禁维度 | 结论 | 证据摘要 |
| :--- | :---: | :--- |
| **旧分裂逻辑清理 & 三视图统一组件** | **PASS** | `_compactBlindGloss` 全仓 grep `0` 命中；全屏 `analyzer.lookup(tok.surface)?.meaningZh` 已删除；普通播放、全屏播放与单句精学共用 `BlindGlossHint`（`maxLines: 1`, `TextOverflow.ellipsis`）并只读同一 `CueGlossSnapshot` |
| **受控合成夹具端到端（自动化）** | **PASS** | 逐字一致、同句多义 `book`（`cs:book:n:1` 书 / `cs:book:v:2` 预订）分列且同义合并、空义项退回按 `lemma`、Tier-3 留白零兜底、Seek 取消旧 `CancelToken` 与修订变更立即留白 |
| **双通道物理隔离（AST + 运行时 Spy）** | **PASS** | `tool/check_architecture.dart` 26/26 零豁免规则 `0 violations`（352 Dart 文件 / 23 pubspec）；`tool/arch_guard_test.dart` 全绿；运行时 `DictionaryPort` Spy 在自动盲听全程 `lookupCount == 0`，手动查词期间 `ContextSenseResolverPort.resolveCount` 增量 `0` |
| **真实 SQLite 卸载零损伤** | **PASS** | `apps/echo_app/test/cue_gloss_root_gate_a_test.dart` 使用真实 `study_en.sqlite` + `SemanticResourcePackManager`：卸载资源包清空 `cue_gloss_cache`，`personal_familiarity` 与 `language_profiles` 字节级保留 |
| **真实 Windows Release 实机（未装 F3）** | **PASS** | `echo_app.exe`（`297,984 B`, SHA-256 `d90a75b9...`）：设置页与全屏抽屉「盲听显示极简释义」开关禁用并说明原因；普通与全屏盲听严格留白；手动点词/UK+US 发音/制卡/单句精学/听写入口/闪卡零退化（8 张 PNG 实机截图） |
| **iOS 真机 / F2 门禁 B（挂靠 F3 #136）** | **NOT_RUN / OUT_OF_SCOPE** | 真实安装包未装 F3 认证资源包；iOS 物理真机仍归人工验收范围（CI `build-ios` 未签名构建由 PR CI 验证） |

---

## 1. Key Code Changes (`715a8d3c..04757fa3`)

- **唯一修订指纹与匹配视图模型**（纯 Dart，可单测）：
  - `packages/feature_player/lib/src/application/player_models.dart`：`PlayerLaunchRequest` 新增可选 `primaryTrackBindingId` 与 `effectiveSubtitleDigest`（纳入 `==` 与 `hashCode`）。
  - `packages/feature_player/lib/src/application/player_subtitle_ops.dart`：新增 `computePlayerEffectiveSubtitleDigest(EffectiveSubtitleSnapshot)` 隔离 `ui/` 对 `engine_subtitle` 的直接依赖。
  - `packages/feature_player/lib/src/application/blind_gloss_view_model.dart`：提供 `formatBlindGlossCueId`、`resolvePlayerSubtitleRevision`、`matchCueGlossEntriesForChunks`（按 UTF-16 span 严格对齐，短语 span 仅挂接首词元防重复）、`buildSentenceStudyWordRows`（调用 `CueGlossSnapshot.deduplicatedStudyEntries()` 按 `(lemma, coarseSenseId)` 去重并保留被遮罩词的手动词表行）。
- **共享渲染组件与三视图统一接入**：
  - `packages/feature_player/lib/src/ui/blind_gloss_hint.dart`：唯一短释渲染组件 `BlindGlossHint`（只读 `CueGlossTokenSnapshot?`，一行 `TextOverflow.ellipsis`，内部吸收 `topGap`，零正则表达式截断与零旧词典兜底）。
  - `packages/feature_player/lib/src/ui/intensive_player_view.dart`：彻底删除 `_compactBlindGloss` 与 `analyzer.lookup(tok.normalized)` 自动短释分支；改读 `playerSubtitleRevisionProvider` + `playerCueGlossSnapshotProvider` + `BlindGlossHint`，同时补齐 `appearancePrefs.blindShowGloss` 判断；`_applyAlignedTrack` 同步回填修订指纹字段。
  - `packages/feature_player/lib/src/ui/fullscreen_player_overlay.dart`：彻底删除 `analyzer.lookup(tok.surface)?.meaningZh`；与普通播放共享同一套快照读取、`matchCueGlossEntriesForChunks` 与 `BlindGlossHint`；`_applyAlignedTrack` 同步回填修订指纹字段。
  - `packages/feature_player/lib/src/ui/sentence_study_sheet.dart`：仅通过必填 `subtitleRevision` 严格匹配读取 `playerCueGlossSnapshotProvider`；有就绪快照时调用 `buildSentenceStudyWordRows` 分列同句多义、合并同义/空义项并用 `BlindGlossHint` 展示语境短释（不绑定盲听模式的 `blindShowGloss` 开关，绝不把 `analyzer.lookup` 用作短释兜底）；无快照时保留原手动词表与明文句卡；未触碰 [#137](https://github.com/blackSnack/Fresa/issues/137) 的两处既有坏桩。
- **预分析生命周期与组合根装配**：
  - `packages/feature_player/lib/src/application/player_providers.dart`：新增 fail-closed `playerBlindGlossGlossLanguageProvider`（默认 `null`）、`playerSubtitleRevisionProvider`、`playerBlindGlossPreAnalyzerProvider`、`playerCueGlossSnapshotTickProvider`、`playerCueGlossSnapshotProvider`；`IntensivePlayerController` 在初始化、`updateCues` 与语库/释义语言/资源包状态变化时同步 `BlindGlossPreAnalyzer`（无硬编码 `ObjectiveCefrLevel.b1` 回退），在 `jumpToCue` / `seekToPosition` 调用 `prioritizeSeek` 立即抢占取消旧 `CancelToken`，并用 `scheduleMicrotask` 合并 UI 刷新避免 Riverpod 构建期修改异常。
  - `apps/echo_app/lib/src/echo_shell.dart`：`_openMediaInPlayer` 将 `snap.primaryBindingId` 与 `computePlayerEffectiveSubtitleDigest(snap)` 写入 `PlayerLaunchRequest`。
  - `apps/echo_app/lib/src/providers.dart`：在 `buildRootProviderOverrides` 中接入 `playerBlindGlossGlossLanguageProvider`（`LanguageTag.parse(settingsNativeLanguageProvider).valueOrNull`）与 `playerBlindGlossPreAnalyzerProvider`。

### 残留引用核查

```text
git grep -n "_compactBlindGloss" packages apps
# 0 matches

git grep -n "analyzer\.lookup" packages/feature_player/lib
packages/feature_player/lib/src/ui/fullscreen_player_overlay.dart:1899  # 手动点词浮层
packages/feature_player/lib/src/ui/intensive_player_view.dart:2384      # 手动点词卡片（桌面）
packages/feature_player/lib/src/ui/intensive_player_view.dart:3257      # 手动点词卡片（手机）
packages/feature_player/lib/src/ui/sentence_study_sheet.dart:338        # 仅服务手动 UK/US/+闪卡 动作与无快照手动行
```

---

## 2. Automated Hard Gates & Synthetic Controlled Fixtures

### 2.1 AST 架构守卫与双通道隔离

- `dart run tool/check_architecture.dart`：**`AST architecture guard passed: 0 violations (26 enabled rules, 0 pending ratchet rules, 352 Dart files, 23 pubspecs scanned).`**
- `dart test tool/arch_guard_test.dart`：**PASS**（含 `f2-dual-channel-isolation` 正负双向夹具、零豁免 CLI 参数拒绝、ADR-0005 与测试目录防后门规则）。

### 2.2 静态分析与全量单元测试（23 包，772/772 通过）

- `dart run melos run analyze`（`flutter analyze --fatal-infos`）：**23/23 包 0 issues**（首轮仅新增测试 `cue_gloss_root_gate_a_test.dart` 含 1 处未用 `dart:async` 导入，移除后重跑 `echo_app` 与 `feature_player` 均为 `No issues found!`）。
- `dart run melos run test:unit`（修改前全量基线）：**23/23 包通过，总计 772 项测试 0 失败**：
  - `adapter_media` 7 · `adapter_providers` 16 · `adapter_sources` 39 · `adapter_storage` 101
  - `core_database` 8 · `core_foundation` 64 · `core_style` 13 · `echo_app` 103
  - `engine_audio_shadow` 23 · `engine_language` 49 · `engine_library` 10 · `engine_media` 21 · `engine_playback` 11 · `engine_srs` 13 · `engine_subtitle` 48 · `engine_sync` 14 · `engine_vfs` 8
  - `feature_dictation` 37 · `feature_flashcards` 10 · `feature_import` 19 · `feature_library` 19 · `feature_player` 125 · `feature_settings` 22
- 代码审查收敛后复跑受影响套件（`04757fa3`）：
  - `feature_player`：`blind_gloss_view_model_test.dart`、`cue_gloss_three_views_test.dart`、`language_lookup_test.dart`、`fullscreen_overlay_v4_test.dart` — **18/18 PASS**
  - `echo_app`：`cue_gloss_root_gate_a_test.dart` — **2/2 PASS**

### 2.3 新增 F2-04 合成受控测试覆盖

1. `packages/feature_player/test/blind_gloss_view_model_test.dart`（6 项）：`formatBlindGlossCueId`、`resolvePlayerSubtitleRevision` 全前提 fail-closed、`matchCueGlossEntriesForChunks` 同形词与跨词短语 UTF-16 对齐、`buildSentenceStudyWordRows` 多义分列/同义合并/空义项合并/语气词跳过/遮罩词手动保留。
2. `packages/feature_player/test/cue_gloss_three_views_test.dart`（3 项）：
   - 普通播放、单句精学、全屏播放逐字输出 `['书', '预订', '书', null]`（单句精学按 `(lemma, senseId)` 合并为 `['书', '预订', null]` 且 `book` 分列 2 行）；`Hmm` 与 `cartographers` 严格零兜底（无「隐马尔可夫」与「地图制图师」泄露）；手动点击 `cartographers.` 仍正常查词；
   - `jumpToCue(2)` 立即取消旧 `cue-0` `CancelToken` 并以 `highPriority: true` 抢占 `cue-2`，迟到结果丢弃，摘要从 `digest-v1` 切到 `digest-v2` 时旧释义立即留白；
   - 资源包不可用时三视图零 `BlindGlossHint`，全屏抽屉开关禁用并附理由，手动查词发音 100% 正常。
3. `apps/echo_app/test/cue_gloss_root_gate_a_test.dart`（2 项）：
   - **真实 SQLite (`study_en.sqlite`) + `SemanticResourcePackManager`**：安装合成包 → 预分析写入 `cue_gloss_cache` → 自动路径 `DictionaryPort` Spy 调用 `0` 次 → 手动 `lookupWord` 期间 `ContextSenseResolverPort` 增量 `0` → 卸载资源包清空 `cue_gloss_cache` 且 `personal_familiarity` 与 `language_profiles` 完整保留；
   - **组合根三视图 Widget**：通过 `buildRootProviderOverrides` 验证普通/单句/全屏逐字一致、同句多义分列、卸载后立即留白并禁用开关。

---

## 3. Dual-Axis Code Review & Refinements

在提交 `04757fa3` 前完成原生 `code-review` 双轴并行审查（`Standards` + `Spec`）及第三方并发盲评（`deepseek-group` + `architect`），已落盘 6 项收敛修复：

1. 移除未调用且绕过修订校验的 `SentenceStudySheet.cueGlossSnapshot` 冗余参数，强制通过 `playerCueGlossSnapshotProvider` 严格校验非空 `subtitleRevision`。
2. 取消 `SentenceStudySheet` 中对盲听开关 `appearancePrefs.blindShowGloss` 的误绑定（该开关仅作用于盲听模式字幕）。
3. 为 `BlindGlossHint` 增加 `topGap` 属性，消除三处调用点重复的 `if (readGlossText != null) const SizedBox(height: 2)`。
4. 提取共享 `playerSubtitleRevisionProvider` family，消除 5 处重复的 `resolvePlayerSubtitleRevision(...)` 调用。
5. 将 `playerBlindGlossGlossLanguageProvider` 默认值从 `LanguageTag('zh-CN')` 收敛为 fail-closed `null`。
6. 移除 `player_providers.dart` 中硬编码的 `ObjectiveCefrLevel.b1` 回退。

---

## 4. Real Windows Release Evidence (`04757fa3`, Clean Install / No F3 Pack)

- **可执行文件**: `apps/echo_app/build/windows/x64/runner/Release/echo_app.exe`（通过 `subst W:` 干净构建，耗时 `61.4s`）
- **Size / SHA-256**: `297,984 B` / `d90a75b99645d7257a28c7d05cfde6f9c8bf9d875c46e6dcd1a007a491095352`
- **隔离配置**: 独立临时目录 `APPDATA` / `LOCALAPPDATA`，使用本地副本 `demo_sprite_fright.mp4` + `demo_sprite_fright.en.srt` + `demo_sprite_fright.zh.srt`

### 4.1 关键实机截图

**设置页：「盲听显示极简释义」禁用且说明原因**（`自动添加生词并生成闪卡` 默认关闭）：

![Settings blind gloss disabled](assets/stage-295-f2-gate-a/gate_a_01_settings_blind_gloss_disabled.png)

**普通播放盲听模式：生词 `board` / `matter` / `cartographer.` 下方严格留白**：

![Normal player blind mode strict blank](assets/stage-295-f2-gate-a/gate_a_02_normal_blind_strict_blank.png)

**手动点词弹窗零退化（`cartographer` · `C2` · `UK`/`US` · `n. 地图制图师` · `+ 收入闪卡`），盲听字幕下方仍严格留白**：

![Manual lookup while blind mode stays blank](assets/stage-295-f2-gate-a/gate_a_03_manual_lookup_and_flashcard.png)

**单句精学面板：明文句卡与手动词表保持原状，点击制图师成功加入闪卡（底部 Toast `已收入单词闪卡：cartographer`）**：

![Single sentence study intact](assets/stage-295-f2-gate-a/gate_a_04_single_sentence_study.png)

**全屏盲听模式（`1920×1080`）：字幕下方严格留白，手动浮层含 IPA/UK/US/释义/移出闪卡正常**：

![Fullscreen blind mode strict blank](assets/stage-295-f2-gate-a/gate_a_05_fullscreen_blind_strict_blank.png)

**全屏字幕设置抽屉：「盲听显示极简释义」开关禁用并显示原因**：

![Fullscreen drawer toggle disabled](assets/stage-295-f2-gate-a/gate_a_06_fullscreen_switch_disabled.png)

**听写入口（`英语 · A1 入门` + 居中呼吸圆形 `开始`）零退化**：

![Dictation entry intact](assets/stage-295-f2-gate-a/gate_a_07_dictation_entry.png)

**闪卡页（已保存 `cartographer` 单词卡 + `master` 基线 `简单 / 翻转 / 忘记` 操作栏）零退化**：

![Flashcards saved card intact](assets/stage-295-f2-gate-a/gate_a_08_flashcards_saved_card.png)

### 4.2 归档截图校验清单

| 文件 | 字节数 | SHA-256 |
| :--- | ---: | :--- |
| `docs/qa/assets/stage-295-f2-gate-a/gate_a_01_settings_blind_gloss_disabled.png` | `40,796` | `a820824ba6ea4be0352d810fc62e17ec0b7192a0da0915ad6b91e61ad2b3a357` |
| `docs/qa/assets/stage-295-f2-gate-a/gate_a_02_normal_blind_strict_blank.png` | `45,221` | `b2a44b37622a8308bb313d33f4e464f7835cd8beb143bb93440e714866901df5` |
| `docs/qa/assets/stage-295-f2-gate-a/gate_a_03_manual_lookup_and_flashcard.png` | `47,482` | `55a4c0f51711cd8d57e30c0149d2253482973242d1b291e6c73fda6f2d2bd0e8` |
| `docs/qa/assets/stage-295-f2-gate-a/gate_a_04_single_sentence_study.png` | `72,017` | `cb2bf5342854fd0b88921ada92a1e56fadc865ce610bc6c7bc54c3d5c36ee09a` |
| `docs/qa/assets/stage-295-f2-gate-a/gate_a_05_fullscreen_blind_strict_blank.png` | `31,592` | `e301913df1dfda3155d17086c554719493a88532dae46220aa2c8fb22d2fe1d0` |
| `docs/qa/assets/stage-295-f2-gate-a/gate_a_06_fullscreen_switch_disabled.png` | `50,933` | `2e9397f73102458d1e1b74e3705973f53a4cff01d1f3721c6555d7224a0a5e09` |
| `docs/qa/assets/stage-295-f2-gate-a/gate_a_07_dictation_entry.png` | `26,929` | `af793483c3e7455cecfa03b13df55377744c7fb8ee78b5d78f3e72ab5e701afd` |
| `docs/qa/assets/stage-295-f2-gate-a/gate_a_08_flashcards_saved_card.png` | `35,803` | `e4e869de9d2dd5140935aeb5e711da4ba46d8a5db07ddce51c2f49193ac70056` |

---

## 5. Honest Limitations & Out-of-Scope Notes

1. **既有 `#137` 坏桩未触碰**：按 `#171`「不改什么」，单句精学播放按钮未触发播放与「添加到闪卡」假 Toast 保持原状。
2. **引用 `#158` Draft PR #201 既有 P0**：`715a8d3c` 基线上 `main.dart:34` 未传入 `transitionalDatabase`，`composition_root.dart:825` 回退到内存 `EchoDatabase.inMemory()` 导致重启丢库。该问题属 `F1-18` 基线既有缺陷，不在 `#171` 改动范围内。
3. **非阻塞演进项（留待 F2 门禁 B / F3 `#136` 启用前收敛）**：
   - `activeCefrLevelProvider` 在播放中动态变更时，6 元组 `SubtitleRevision` 故意不含 `userLevel`，故已缓存的旧等级判定快照需按门禁 B 策略显式失效重算；
   - `resolvePlayerSubtitleRevision` 严格执行 `manifest.glossLanguage == glossLanguage`（如 `'zh-Hans'` 与 `'zh-CN'` 不做静默等价映射），避免未声明别名误装配；
   - `matchCueGlossEntriesForChunks` 基于 `CefrAnalyzer` 的空白切分 chunk 对齐，`[laughter]book` 或 `book/page` 等无空格粘连词元仅挂接首个匹配 entry；
   - 未装 F3 资源包时，普通/全屏盲听中无快照的视觉遮罩与 CEFR 角标仍沿用既有 `CefrAnalyzer`（但自动盲听短释文本严格留白，零旧词典泄露）；
   - iOS 物理真机与 F2 门禁 B（真实 F3 认证词库/模型双端实证）均为 `NOT_RUN` / 条件挂起项。

---

## 6. Acceptance Criteria Checklist (#171)

- [x] 组合根 Widget 测试验证：注入受控合成资源包时，普通播放、全屏播放、单句精学三处展示的短释逐字一致，同句多义词（`book` 两义）在单句精学分别列出，重复同义与空义项正确合并；旧 `_compactBlindGloss` 与全屏分裂查词路径已彻底删除。
- [x] 注入无资源状态（及真实 Windows Release 未装 F3 包）时，三处严格留白、「盲听显示极简释义」开关禁用并附说明、手动点词发音制卡与听写/闪卡 100% 正常。
- [x] `docs/qa/stage-295-f2-gate-a-acceptance.md` 归档精确绑定 SHA `04757fa3` 的 Windows Release 实机严留白截图、合成夹具测试日志与双通道 AST 守卫绿灯结果，**F2 门禁 A 全部 PASS**。
