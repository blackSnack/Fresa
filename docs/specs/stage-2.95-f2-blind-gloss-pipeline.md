# Spec: Echo Speak Stage 2.95 F2 — 盲听语境释义四层管线、双通道物理隔离与跨视图一致性

> **2026-12-27 修订增补（[#251](https://github.com/blackSnack/Fresa/issues/251) / [ADR-0010](../adr/0010-universal-blind-gloss-and-automatic-fallback.md)）**：
> - **自动能力探测与基础首义回退**：通用短释管线取消策略开关（移除 `enableCandidateSemanticPack` 门控），自动识别当前语言增强包/模型与基础词库能力；未接入增强或增强整包故障时自动降级基础模式，增强就绪但单条无法确定词义时该词回退基础词典首义（通过 `BasicLexiconGlossPort` 窄端口，内部严格保留 `basicFirstSense` / `isContextVerified = false` 来源，绝不冒充已验证语境义）。
> - **严格 CEFR 门禁与零猜猜**：没有明确 CEFR 等级或未命中词库的词不自动显示；仅展示有明确等级、有有效目标语言释义且符合等级与熟悉度筛选的词；语气词、明显大小写缩写错配（`Hmm`→`HMM`）与明确不应展示项严格留白；手动查词不受影响。
> - **极简 UI 冻结**：界面与设置不新增模式说明、角标、副标题、选项或策略切换，保持既有极简 UI 与 `blindShowGloss` 显示偏好。
> - **即时取消与复合指纹缓存**：资源、词库、增强包、学习等级与熟悉度变更时立即取消旧任务、隔离复合指纹缓存并自动重算。
> - **双门禁独立放行**：Stage 2.95 放行门 = `#174` 基础英语 A1–C2 词库 + `#253`–`#256` 通用短释基础模式 + 稳定主线缺陷修复 → `#257` 统一 Windows 及未签名 iOS/iPad 验收达标即进入 Stage 3；`#232` 高级短释质量与 `#163`–`#167`/`#172`–`#173` 独立并行不阻塞。

- **规划地图**: [Wayfinder: Echo Speak Stage 2.95 规划与架构路线图](https://github.com/blackSnack/Fresa/issues/116)
- **唯一代码基线**: `master` (`9de13ef`, 当前规划工作树 `0939fb9`)
- **适用 ADR 与设计裁定**: ADR-0007（四层端口与组合根）、ADR-0008（分库存储生命周期）、ADR-0009（F2 盲听语境管线与双通道隔离）、`#120` 逐页 UI 裁定、`#125` F2 盲听语境释义设计、`#126` 门禁 A/B 验收规范、`#136` F3 端口衔接边界
- **交付层级**: Feature Spec（本 Issue 贴 `spec`，**不贴 `ready-for-agent`**；具体实施由直挂本 Spec 的平铺 Tickets 推进）

---

## Problem Statement

在 `master` 基线上，盲听模式的生词提示存在四项根因缺陷：

1. **三视图分裂导致同一句同一词释义不一致**：普通播放、全屏播放与单句精学各自调用不同的查词与截断逻辑，没有共享快照与共享渲染器，且单句词汇列表会吞掉同一句内同拼写词的不同语境义项。
2. **跨义误导与隐式回退旧词典**：自动盲听提示直接复用未核权旧词典或词典首义，会把口语语气词 `Hmm` 误释为专业缩写「隐马尔可夫模型」，屈折变形词也会因未正确还原词形而虚抬难度。
3. **语义、难度与个人掌握三维度混杂**：没有将「当前句粗粒度义项」「客观等级」与「个人熟悉度」独立建模，容易把客观低级词误当成用户已掌握，或在缺少可靠逐义项难度来源时伪造义项等级。
4. **缺少与离线资源/模型解耦的干净终态**：在尚未拿到免费合规短释库或通过双端实测的端侧模型前，系统缺少「严格留白且明确不可用、绝不回退旧词典、绝不阻塞播放、且未来零侵入接通 F3 产物」的四层管线契约与独立按需资源包存储机制。

---

## Solution

采用架构与资源彻底解耦的路线（路线 1），在 `engine_language` 与组合根建立稳定端口契约、四层漏斗管线与双通道物理隔离，使 F2 架构可独立于 F3 实测进度先行落地并通过 **门禁 A**；待未来 F3 任意阶段（Tier-1 或 Tier-2）过线后，仅经组合根装配即可零改动启用（**门禁 B**）：

1. **手动点词与自动盲听双通道物理隔离**：`DictionaryPort`（手动点词）与 `ContextGlossPort`（自动盲听）在端口与组合根物理分离。新合规词库正式接替前，原手动点词体验零退化；自动盲听永远只接 F3 合规语义资源包/模型，以 AST 守卫与运行时 Spy 测试强制零引用旧词典、零调用 `DictionaryPort` 兜底、零规则选义或云端/生成式 LLM。
2. **三维度彻底分离与 4 步盲听露词**：分离 `CoarseSense`（当前句粗粒度义项）、客观等级（第 0 层 `lemma+POS` 词元难度过滤表不回写义项级 `null`）与每学习语库独立的 `PersonalFamiliarity`（仅学习行为驱动，优先级最高），按固定 4 步优先级决定遮罩与露词；语气词与缩写过滤名单下沉至各语言资源包数据并加全大写专有缩写形态防线（防 `Hmm` → `HMM`）。
3. **不可变修订指纹与后台两级预分析**：以 6 元组 `SubtitleRevision` 驱动后台 Isolate 整轨低优先级预分析 + 播放/Seek 时立即取消旧 `CancelToken` 的当前句与前向 20 句优先窗口，将不可变 `CueGlossSnapshot` 缓存至当前学习语库；未就绪或修订不匹配严格留白，绝不阻塞播放，绝不先展示猜测值。
4. **三视图唯一快照与按需资源包隔离**：普通播放、全屏播放、单句精学统一只读同一份按 `(subtitleRevision, cueId, occurrenceIndex, utf16Span)` 索引的 `CueGlossSnapshot` 并共用渲染器（单句按 `(lemma, coarseSenseId)` 去重）；按需语义资源包存放于独立可重建目录，强制 `manifest.json` + SHA-256 + `NOTICE` 校验，卸载零伤任何学习数据，缺失或处于非英语四语时返回明确不可用终态。

---

## User Stories

1. As a language learner in Blind Mode, I want normal playback, fullscreen playback, and single-sentence study to always show the exact same short in-context gloss for the same word occurrence in a cue, so that switching views never contradicts what I just read.
2. As a language learner, I want a word that appears twice in the same sentence with two different meanings (for example `book` as a noun and as a verb) to preserve each occurrence's distinct sense and list both coarse senses separately in single-sentence study, so that polysemous words are learned accurately.
3. As a language learner, I want Blind Mode to stay cleanly blank whenever no reliable in-context gloss exists or no verified resource pack is installed—never showing wrong dictionary first-senses like `Hmm → 隐马尔可夫模型`—so that I am never misled by wrong hints.
4. As a language learner, I want manual word lookup (tapping a word for full definitions, phonetics, examples, pronunciation, and adding to FSRS flashcards) to keep working normally even when automatic Blind Mode glosses are unavailable, so that my core study workflow never regresses.
5. As a language learner, I want words I have explicitly marked as mastered or learned through study actions to be respected above objective CEFR wordlists (force-masking `mastered` and force-revealing `learning`), without the app ever falsely marking low-level words as `mastered` automatically, so that my personal vocabulary state stays true to my real study history.
6. As a language learner, I want my `PersonalFamiliarity` records to be strictly isolated per Study Library, so that learning progress in one language never leaks into another.
7. As a language learner, I want inflected forms (such as `hiding` or `problems`) to be lemmatized before checking Layer 0 difficulty, so that familiar base words do not falsely pop up as hard vocabulary just because of inflection.
8. As a language learner, I want filler interjections, sound cues (`[laughter]`), punctuation, numbers, and colloquial words to be skipped cleanly in Blind Mode, with strict case distinction preventing lowercase/sentence-initial words from colliding with ALL-CAPS technical acronyms, so that Blind Mode remains noise-free.
9. As a language learner, I want subtitle gloss pre-analysis to run in a background Isolate after importing or binding a primary subtitle track and prioritize the current cue plus the next 20 cues whenever I play or seek—cancelling stale work immediately—so that playback and scrubbing never stutter.
10. As a language learner, I want switching subtitle tracks, applying non-destructive subtitle patches, changing `母语（释义语言）`, switching Study Libraries, or updating/uninstalling a semantic resource pack to immediately invalidate stale gloss snapshots, so that outdated hints never flash on screen.
11. As a language learner, I want semantic resource packs to be optional on-demand downloads (zero bloat in the base installer) verified by SHA-256 and accompanied by license notices, so that corrupted or unverified packs are rejected before use.
12. As a language learner, I want uninstalling a language's semantic resource pack to remove only the resource pack and derived pre-analysis cache while leaving all my media entries, subtitles, clips, FSRS flashcards, dictation history, personal familiarity, and language profiles completely untouched, so that freeing storage is 100% safe.
13. As a language learner studying Spanish, Japanese, Chinese, or Korean (or English without an installed semantic pack), I want the `盲听显示极简释义` toggle to honestly appear disabled with a clear explanation instead of silently pretending to work, while keeping playback, basic dictation, flashcards, settings, and onboarding fully usable.
14. As an engineer, I want static AST guard checks and runtime spy tests proving that `ContextGlossPort` can never import or call `DictionaryPort` or the legacy dictionary adapter, so that no future contributor can accidentally reintroduce silent fallback.
15. As an engineer, I want F3's certified offline packs (Layer 0 + Tier-1) and optional Tier-2 platform adapters to plug in exclusively at the `apps/echo_app` Composition Root with zero changes to the F2 core pipeline or player views, and to cleanly delete the legacy dictionary once the replacement passes full manual-lookup acceptance.

---

## 改什么（What to Change）

1. **领域契约与三维度分离（ADR-0009）**：在 `core_foundation` 与 `engine_language` 新增 `CoarseSense`、`PersonalFamiliarity`（`unknown`/`learning`/`mastered`）、`LemmaDifficultyPort`（第 0 层 `lemma+POS` 过滤且义项级 `objectiveLevel` 严格保持 `null`）、`CueGlossSnapshot`（按 `(subtitleRevision, cueId, occurrenceIndex, utf16Span)` 索引，预留跨词元 span）、6 元组 `SubtitleRevision`、`ContextGlossPort`、`DictionaryPort` 与 `LanguageResourcePackPort`。
2. **每库独立存储表**：在 `core_database` 每学习语库新增 `personal_familiarity`（仅由学习行为写入）与 `cue_gloss_cache`（派生快照缓存）两张表，由 `adapter_storage` 独占写权并纳入库生命周期与 D24 校验。
3. **4 步盲听露词与两层数据化过滤**：实现「非实词跳过 → 个人 `mastered` 必挖空 → 个人 `learning` 必露出 → `unknown` 词形还原后查第 0 层」4 步规则；公共层仅过滤纯标点/数字/Emoji/音效标签，语言专属语气词与缩写名单下沉各语言资源包数据并加全大写专有缩写形态校验。
4. **双通道隔离守卫与运行时校验**：在 `tool/check_architecture.dart` 追加双通道物理隔离规则与正负夹具，并补运行时 Spy 测试确保 `ContextGlossPort` 与 `DictionaryPort` 互零调用。
5. **后台两级预分析编排**：基于 `SubtitleSnapshotPort` 与 6 元组 `SubtitleRevision` 实现后台 Isolate 全轨低优先级预分析 + 播放/Seek 时立即取消旧 `CancelToken` 的当前句+前向 20 句优先窗口；未就绪/已取消/修订不匹配直接丢弃严格留白。
6. **三视图统一只读与按需资源包管理**：改造普通播放、全屏播放、单句精学三处统一只读 `CueGlossSnapshot` 并共用盲听短释渲染器（单句按 `(lemma, coarseSenseId)` 去重），彻底删除旧 `_compactBlindGloss` 与全屏 `analyzer.lookup` 分裂逻辑；实现独立可重建语义资源包目录、`manifest.json` + SHA-256 + `NOTICE` 校验、零损伤卸载及缺包/非英语四语 `ResourceUnavailable` 终态（禁用「盲听显示极简释义」开关并说明原因）。
7. **条件触发门禁 B 接入与旧词典退场**：待 F3 Phase B（或 Phase C）过线后，经组合根装配认证语义包与可选 Tier-2 适配器；待双端实证且新词库满足手动点词正式接替标准并签核后，切换 `DictionaryPort` 并彻底移除旧 `en_core_dict.sqlite` 与旧适配器。

---

## 不改什么（Do Not Change）

1. **不把 F3 的词库调研/审校/模型选型塞进 F2**：F2 只做管线契约、调度、三视图一致性、资源包机制与门禁 A/B 接线；不采购任何付费商业词典，不在本 Spec 内引入未过线的 WSD 模型。
2. **不削弱既有手动点词体验**：在新合规词库通过完整覆盖/音标/释义/制卡验收并签核接替前，维持 `DictionaryPort` 绑定既有离线词典适配器不动。
3. **不改变单句精学既有明文句卡与手动词表位置**，不借机修改单句精学坏桩（[#137](https://github.com/blackSnack/Fresa/issues/137)），也不新增未经批准的模型选择界面。
4. **不在公共代码中硬编码英语语气词/缩写黑名单**；不将第 0 层 `lemma+POS` CEFR 写入义项级 `objectiveLevel`，也不将其自动写入 `PersonalFamiliarity.mastered`。
5. **绝不回退旧词典首义、规则选义、云端 API 或生成式 LLM**，也不把语义资源包打包进基础安装包。

---

## Implementation Decisions

- **三维度与 4 步判定（ADR-0009 §2）**：
  - 优先级：① 非实词/语气词/缩写/音效标签/标点数字 → 跳过；② `PersonalFamiliarity == mastered` → 强制挖空；③ `PersonalFamiliarity == learning` → 强制露出并进 Tier-1/Tier-2（无可靠短释留白）；④ `PersonalFamiliarity == unknown` → 先词形还原再查第 0 层词元难度过滤表（≤ 当前等级挖空，高于当前等级或未收录且非过滤类则露出并进 Tier-1/Tier-2，无可靠短释留白）。
- **不可变 `SubtitleRevision` 6 元组与两级调度**：
  - `SubtitleRevision = (studyLanguage, mediaId, primaryTrackBindingId, effectiveSubtitleDigest, glossLanguage, activeResourcePackVersion)`。
  - 任何成员变化即视为新修订，旧 `CancelToken` 立即取消、旧缓存立即失效、渲染层只读精确匹配当前修订的就绪快照。
  - 后台 Isolate 低优先级预分析全轨（`CancelToken` + `Stream<TaskProgress>`）；进入播放或 Seek 时抢占优先算「当前句 + 前方 20 句」，再续算剩余句子。
- **`CueGlossSnapshot` 索引与三视图一致性**：
  - 按 `(subtitleRevision, cueId, occurrenceIndex, utf16Span)` 精确索引每个词元出现位置，不按拼写强行合并，预留短语跨词元 span。
  - 普通播放、全屏播放、单句精学共用同一盲听短释渲染组件（一行、超长省略）；单句精学列表按 `(lemma, coarseSenseId)` 去重，无义项退回按 `lemma` 展示。
- **双通道隔离与资源包目录**：
  - `DictionaryPort` 与 `ContextGlossPort` 在 `engine_language` 分离、在组合根独立装配，由 AST 守卫强拦交叉依赖。
  - 语义资源包存于独立可重建目录，与 `study_<lang>.sqlite` 及 CAS 物理隔离；校验失败拒用不降级；卸载仅清资源目录与 `cue_gloss_cache`。
  - 未来 Tier-2 启用须经组合根按平台与资源就绪态装配，iOS 走官方 Core ML MLProgram（静态形状）+ Background Assets / ODR 路径。

---

## Testing Decisions

好测试只断言外部可见的遮罩/露词、快照一致性、取消/失效与双通道隔离行为，不绑定内部数据结构。复用 F1 的 AST 守卫并新增 **2 条高层运行时接缝**：

1. **纯 Dart / 分库存储接缝**：
   - 使用测试专用合成语义资源包夹具与真实临时目录 `adapter_storage`（复用 F1 存储接缝）：验证 4 步露词规则（含屈折词、同句多义、全大写缩写 vs `Hmm` 语气词）、`PersonalFamiliarity` 仅学习行为驱动且按学习语库隔离、第 0 层不回写义项 `null`、6 元组 `SubtitleRevision` 变更与 Seek 取消旧 `CancelToken`、派生缓存防迟到写、资源包损坏/SHA-256 不符拒用、卸载后学习数据零变化、非英语四语（`es`/`ja`/`zh`/`ko`）参数化返回 `ResourceUnavailable`。
   - **运行时双通道隔离 Spy 测试**：同时挂载 `DictionaryPort` 与 `ContextGlossPort` 的 Spy，断言自动盲听路径对 `DictionaryPort` 调用次数恒为 0、手动点词对 `ContextGlossPort` 调用次数恒为 0。
2. **组合根三视图与终态 Widget 接缝**：
   - 在 `ProviderScope` 下分别注入「受控合成资源包」与「无资源包（`ResourceUnavailable`）」，驱动普通播放、全屏播放与单句精学三处 Widget（延续既有 `intensive_player_test`、`fullscreen_overlay_v4_test`、`language_lookup_test` 范式），断言三处渲染文本逐字一致、单句同句异义不合并、以及无资源时严格留白与开关禁用说明。
3. **共享 AST 架构守卫接缝**：
   - 将双通道物理隔离规则并入 `tool/check_architecture.dart` 与 `tool/arch_guard_test.dart` 正负双向夹具，不另起第二套静态扫描工具。

---

## 验收门禁（Acceptance Gates）

1. **F2 门禁 A（Stage 2.95 必过，不依赖 F3）**：
   - 受控合成夹具自动化测试全绿（三视图一致、4 步露词、预分析取消、修订失效、卸载零伤、双通道静态+运行时隔离）；
   - Windows Release 真实安装包实机验证：未装 F3 认证资源包时自动盲听严格留白、「盲听显示极简释义」开关禁用并说明原因、绝不回退旧词典/规则/云端/LLM、手动点词与听写/闪卡零退化（复用 F1 Windows 证据流程归档）。
2. **F2 门禁 B（条件触发，挂靠 F3 `#136`）**：
   - 仅当 F3 Phase B（或 Phase C）通过全部量化/合规/体积红线后触发装配；
   - Windows 与 iOS 各自出具实机覆盖率/准确率/不可用态/三视图一致/不卡播证据（禁止互相替代；任一端未达标则该端保持明确不可用）；
   - 仅当新合规词库通过手动点词正式接替签核后，才切换 `DictionaryPort` 并彻底移除旧 `en_core_dict.sqlite`。

---

## Out of Scope

- 免费词库底座挑选、50 词抽检、帕累托 3k–5k 人工审校、黄金集构建与端侧排序器盲测（全部归属独立 F3 Spec）；
- 付费商业词典（Oxford / Lexicala / Collins 等）、云端 API 或生成式 LLM 语境释义；
- 非英语四语（西/日/中/韩）的真实语义资源包制作与评测；
- 新增模型选择设置页或运行时热替换模型。

---

## Further Notes

- 依赖关系：F2 核心管线与门禁 A 依赖 F1 的 AST 守卫框架、分库存储与 `SubtitleSnapshotPort`，可与 F1 后半程并行推进；F2 门禁 B 严格条件挂靠 F3 过线结果，绝不阻塞 F1 与 F2 门禁 A 交付。
- 所有术语与 UI 文案严格遵循 `GLOSSARY.md`（`盲听语境短释`、`粗粒度义项`、`词元难度过滤表`、`个人熟悉度`、`字幕语境快照`、`语义资源包`）。
