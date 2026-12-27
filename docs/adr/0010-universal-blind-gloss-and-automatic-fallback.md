# ADR-0010: 语言无关通用短释管线、自动能力探测与基础首义降级

- **Status**: Accepted (2026-12-27)
- **Amends**: [ADR-0009](0009-f2-blind-gloss-pipeline-and-dual-channel-isolation.md) §1、§2、§3、§5
- **Context**: Stage 2.95 规划地图（[#116](https://github.com/blackSnack/Fresa/issues/116)）与新需求 Grilling 票 [#251](https://github.com/blackSnack/Fresa/issues/251)（基于 `origin/master` `1a1c3178`）。ADR-0009 原设计将 `ContextGlossPort` 硬性绑定至 F3 增强语义资源包并禁止任何词典首义回退，导致在独立基础英语 A1–C2 词库（[#174](https://github.com/blackSnack/Fresa/issues/174)）已独立推进、高级语境短释质量审校（[#232](https://github.com/blackSnack/Fresa/issues/232)）与可选端侧模型（[#165](https://github.com/blackSnack/Fresa/issues/165)–[#167](https://github.com/blackSnack/Fresa/issues/167)）持续迭代期间，基础盲听短释长期停摆，且组合根存在 `enableCandidateSemanticPack` 策略开关残留与 `feature_player` legacy `cefrAnalyzerProvider` 英语回退。
- **Decision**: 在完全保留四层端口边界（[ADR-0007](0007-layer-ports-and-composition-root.md)）、三视图唯一快照与分库隔离（[ADR-0008](0008-per-library-storage-lifecycle-and-asset-ledger.md)）的前提下，将盲听短释升级为**语言无关、零策略开关、自动探测增强/基础能力、单条与整包均可按基础首义安全回退且严格守住 CEFR 门禁**的通用短释模块。

## Decisions

1. **自动能力探测与零策略开关（替代原 `enableCandidateSemanticPack` 闸门）**：
   - 界面层与设置页只调用既有短释抽象与既有「盲听显示极简释义」显示偏好（`blindShowGloss`），**不增加任何模式说明、角标、副标题、选项或策略切换**。
   - 通用短释模块由 `GlossCapabilityResolver` 按当前学习语与释义语言自动识别可用能力：`enhanced`（增强语义包/模型就绪且校验兼容）→ `basic`（无增强或增强故障但基础词库就绪）→ `unavailable`（该语言无基础词库且无增强包，如当前西/日/中/韩；严禁默认回退英语）。
2. **增强单条回退基础首义 + 整包故障自动降级 + 真实来源隔离**：
   - **增强就绪但单条无法确定词义**（`ContextSenseResolverPort` 返回 `Ok(null)` / 低置信 / Tier-3）：该词自动经窄只读端口 `BasicLexiconGlossPort` 回退读取基础词库目标语言首义。
   - **增强整包/模型故障**（未安装、已卸载、SHA-256/`NOTICE` 校验失败、模型加载异常或 `glossLanguage` 不兼容）：自动触发健康复检并整轨降级至 `basic` 模式，绝不阻断播放或手动点词。
   - **真实来源严格保留**：`CoarseSense` 与 `CueGlossTokenSnapshot` 显式携带 `GlossResolutionSource`（`enhancedTier1` / `enhancedTier2` / `basicFirstSense`）与 `isContextVerified`（增强为 `true`，基础首义恒为 `false`）；绝不将基础首义伪装为已验证语境义，也绝不把基础词库直连泄漏进增强解析器。
3. **严格 CEFR 等级门禁与零猜猜留白**：
   - **无明确 CEFR 等级或未命中词库的词不自动显示**（手动点词通道 `DictionaryPort` 不受影响）。
   - 自动盲听短释仅展示同时满足以下条件的词：① 通过公共层 + 语言适配器安全过滤（排除非实词、语气词、口语缩写、明显大小写缩写错配如 `Hmm`→`HMM`、明确不应展示项）；② 通过个人熟悉度与客观等级筛选（`mastered` 必挖空；`learning` 需有明确等级与有效目标语释义；`unknown` 须有明确等级且高于当前学习等级）；③ 存在非空且匹配当前 `glossLanguage` 的有效释义（缺中文首义时不得用英文释义充数）。
4. **窄化而非废除 `F2-01` 双通道隔离守卫**：
   - 增强实现（`ContextSenseResolverPort`、`SemanticPack*`）**继续严禁**引用 `DictionaryPort`、`BasicLexiconGlossPort` 及旧词典；
   - `DictionaryPort` 实现**继续严禁**反向依赖短释通道；
   - `engine_language` 与短释核心**继续严禁**引用 `CoreEnDictionary`、`CefrAnalyzer`、`DictEntry`、`core_database`、`drift`、`sqlite3`；
   - 仅允许组合根独立适配器 `DictionaryBasicGlossAdapter` 单向将 `DictionaryPort` 桥接为窄只读接口 `BasicLexiconGlossPort`，供 `BlindGlossPipeline` 在基础模式或单条回退时读取。
5. **通用算法只写一次、五语仅插适配器与即时取消/复合指纹缓存**：
   - 分词、词形还原、基础安全过滤（语气词/缩写/全大写专有缩写保护/跨模式必拒）与首义清洗封装在各语言 `LanguageBlindAdapter` 中；公共层零英语硬编码，新增或完善西/日/中/韩只需注册对应词库与语言适配器，不重写核心算法。
   - `SubtitleRevision` 第 6 字段升级为规范化复合指纹（纳入 `mode`、基础词库版本、增强包/模型版本、语言适配器版本、`userLevel` 与 `familiarityRevision`）。任何资源、词库、增强包、学习等级、个人熟悉度或语言变化均立即递增代次、取消旧 `CancelToken`、隔离缓存并自动重算。
6. **双门禁独立演进（不阻塞 Stage 3）**：
   - **Stage 2.95 放行门**：`#174` 英语 A1–C2 基础词库 + 通用短释基础模式（`#253`–`#256`）+ 稳定主线缺陷修复 → `#257` 统一 Windows 实机与未签名 iOS/iPad 验收达标即放行 Stage 3。
   - **独立增强验收门**：`#232` 高级短释质量盲审与 `#163`–`#167`/`#172`–`#173` 语义包及可选端侧模型独立迭代，达标后即插即用，不阻塞 2.95 与 Stage 3。

## Consequences

- `BlindGlossPipeline`、`BlindGlossPreAnalyzer` 与三视图（普通播放/全屏/单句精学）在基础与增强模式下走完全同一套预分析、取消、缓存与渲染管线，彻底消除 `playerCueAnalysisProvider` 中的 legacy `cefrAnalyzerProvider` 英语回退。
- 基础词库（如 `#174`）与增强语义包/模型均可独立替换，替换 diff 严格收敛于对应适配器与组合根。
- `tool/ast_arch_guard.dart` 规则 `F2-01` 同步更新为单向窄桥接守卫，并随 `#256` 将 `F2-01C` 收紧至整个 `feature_player/lib/`。
