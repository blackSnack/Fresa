# ADR-0009: F2 盲听语境管线双通道隔离、三维度分离与不可变修订预分析

- **Status**: Amended by [ADR-0010](0010-universal-blind-gloss-and-automatic-fallback.md) (2026-12-27; original Accepted 2026-12-25)
- **Context**: Stage 2.95 规划地图（[#116](https://github.com/blackSnack/Fresa/issues/116)）决策票 [#125](https://github.com/blackSnack/Fresa/issues/125)，衔接 [ADR-0007](0007-layer-ports-and-composition-root.md)（四层端口与组合根）、[ADR-0008](0008-per-library-storage-lifecycle-and-asset-ledger.md)（分库存储生命周期）与 F3 决策 [#136](https://github.com/blackSnack/Fresa/issues/136)。`master` 基线中普通播放、全屏播放与单句精学各自直接查旧词典并拼装盲听提示，导致三处结果不一致、`Hmm` 误释为隐马尔可夫模型、屈折词难度失真、单句列表吞掉同句多义，且无法在无合规模型/词库时保持干净的不可用终态。
- **Decision**: 在 `engine_language` 与组合根实施「手动点词与自动盲听双通道物理隔离」「义项/客观等级/个人熟悉度三分离」「基于不可变字幕修订指纹的两级后台预分析」与「按需语义资源包独立目录卸载隔离」。详见 [F2 盲听语境管线决策记录](../design/stage-295-f2-blind-gloss-pipeline.md)。

## Decisions

1. **双通道物理隔离与零兜底红线**：将手动查词（`DictionaryPort`）与自动盲听语境管线（`ContextGlossPort`）拆为两条物理隔离的端口与装配通道。在新合规词库正式接替前，既有离线词典仅服务 `DictionaryPort` 以保住原手动点词体验；`ContextGlossPort` 永远只接 F3 合规数据包/模型并严格禁掉旧词典或手动查词回退（静态架构守卫 + 契约测试强校验）。新词库正式接替手动点词后，彻底移除旧词典实现与数据文件。
2. **三维度分离与个人熟悉度最高优先级**：实际粗粒度义项（`CoarseSense`）、义项级客观难度（无可靠逐义项来源严格为 `null`；第 0 层 CEFR-J + Octanove 仅作 `lemma + POS` 过滤且不回写义项难度）与每学习语库独立的个人熟悉度（`PersonalFamiliarity`：`unknown` / `learning` / `mastered`，仅由学习行为驱动）严格分离。盲听露词按「非实词跳过 → 个人已掌握必挖空 → 个人在学必露出 → 未接触走词形还原后的第 0 层过滤」判定。
3. **跨视图唯一快照与数据化语气词过滤**：普通播放、全屏播放、单句精学三处只读同一份按 `(subtitleRevision, cueId, occurrenceIndex, utf16Span)` 索引的不可变 `CueGlossSnapshot` 并共用渲染器；单句精学按 `(lemma, coarseSenseId)` 去重保留同句异义。语气词与缩写过滤名单置于各语言资源包数据内（不硬编码于公共代码），并配合全大写专业缩写形态校验防止误释。
4. **不可变修订指纹与两级后台预分析**：预分析绑定 6 元组 `SubtitleRevision`；导入/绑定主轨后后台 Isolate 整轨预分析，播放/Seek 时取消旧 `CancelToken` 并优先计算播放头前向 20 句窗口；派生缓存按学习语库隔离存储，修订不匹配或未就绪严格留白，不阻塞播放、不展示猜测。
5. **按需资源包与学习数据物理隔离**：语义资源包按语言按需下载、带 `manifest.json` + SHA-256 + `NOTICE` 校验，存放于独立可重建资源目录；卸载仅删资源与预分析缓存，零触碰学习语库与 CAS 资产；缺失或非英语四语返回明确不可用终态，不阻断既有学习与设置流程。

## Considered Options

- **让自动盲听在无结果时回退到手动查词词典或词典首义**：否决。会重新引入 `Hmm → 隐马尔可夫模型` 等跨义误导并违背规格 §3「严禁旧词典/规则选义自动兜底」红线。
- **在公共代码中硬编码英语语气词/缩写黑名单**：否决。破坏五语语言包扩展边界，新增语言或补充词汇需改公共核心代码。
- **将第 0 层 `lemma + POS` CEFR 写入义项难度或据此写入个人已掌握**：否决。混淆词头级参考过滤、义项级客观等级与用户个人掌握证据，导致换等级或熟词僻义语义错乱。
- **把语义资源包存放在业务数据库或随基础安装包内置全语种**：否决。膨胀基础安装包并导致卸载资源包时难以与学习记录安全隔离。

## Consequences

- F2 架构与门禁 A 可独立于 F3 实测进度先行落地并验收（无合规资源时稳定处于严格留白的明确不可用终态）。
- F3 任意阶段过线（仅第 0 层 + Tier-1，或升级至 Tier-2 双端模型）只需经组合根注入对应适配器和数据包，F1/F2 核心业务与三处播放器 UI 零改动。
- 实施阶段需在 `core_database` 每学习语库中增加个人熟悉度表与预分析派生缓存表（均归 `adapter_storage` 独占写权），并在架构守卫中固化双通道隔离规则。
