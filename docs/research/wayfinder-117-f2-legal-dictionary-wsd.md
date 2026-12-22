# F2 — 合法离线词典、中文短释来源与本地语境消歧候选摸底

- **Ticket:** Wayfinder research #117 — “Research: F2 合法离线词典与中文短释来源及本地语境消歧候选摸底”
- **Spec anchors:** `Fresa-Stage-2.95-Requirements.md` §3（F2／盲听语境释义与词典）、§4（非范围与验收）
- **Method:** 对 `alex/stage-2.95-integration` 分支只读复核 + 外部一手许可／规范来源检索。全文只读，未修改任何文件、分支或数据。
- **Date:** 2026-12-22

> 证据等级约定：**[仓库实证]** = 直接来自 `alex/stage-2.95-integration` 文档/代码/清单（可复现）；**[外部一手]** = 官方许可页/规范/论文（含检索摘要，部分需实施时复核原文）；**[外部未核实]** = 未能取得一手确认、仅按常识列出的点，需在实施阶段复核。

---

## 0. 结论速览（TL;DR）

- **能合法再分发、且覆盖“英语义项 + 英文短定义”的核心库存只有 Princeton WordNet 3.0**（PWN 3.0）。Open English WordNet（OEWN）是结构等价的替代库存（CC BY 4.0 + Princeton 条款）。两者都**不含**中文短释，也**不含**义项级难度。
- **简体中文侧**：Chinese Open WordNet（COW）提供 synset→汉语**候选写法/译词**（79,797 条 / 42,300 个 synset），但**不是**经审定的每义项中文短释；Wiktionary/Kaikki、CC-CEDICT、ECDICT 都能合法使用，但本质是**词/义项级译词或整词翻译**，不是可直接上屏的“语境短释”，且需要大量抽取、对齐与人工审校。
- **真正可直接使用的简体中文“短义项释义”目前极少**：第一方原创 147 条，覆盖 206,941 个英文义项的 **约 0.071%**。这是当前“显示 中文短释”能力的硬瓶颈。
- **义项级客观难度**：没有任何开放可再分发来源提供逐义项 CEFR。CEFR-J / Octanove 只到 lemma/POS 级且带复用限制；EVP/Oxford 为商业资源。**缺失必须记为“未知”**，不能用旧 CEFR 或词频顶替（与规格 §3 一致）。
- **本地非生成式消歧／选义**：已实测的 DistilBERT 词义消歧（WSD）路线在 **Windows 为 No-Go**（准确率、覆盖、资源三项均不达标，F2-06）。跨编码器重排（cross-encoder，如 Ettin/MiniLM）体积更小、许可更干净，但**尚未在 Fresa 上证伪/证实**；“词形/短语/搭配规则 + 人工审定短释库”是当前唯一可辩护的显示路径，且**无授权短释必须拒显**。
- **Alex 分支产物的可复用性**：`pwn30-v1` 离线词包、`open_wordnet_dictionary.dart` 只读适配器、`tool/qa/stage295_wsd` 评测框架、`tool/fixtures/stage295_blind_gold` 盲标金样**大体可复用**（作为库存/适配器/评测方法/QA 金样），但它们**都不能**闭合“中文短释覆盖”缺口；且 F2-06 已把 Windows WSD 记为 No-Go。

---

## 1. 合法可再分发词典 / 中文短释来源（逐源评估）

### 1.1 总表

| 来源 | 实际提供什么 | 许可证 / 再分发义务 | 简体中文“短义项释义”现状 | 结论 |
|---|---|---|---|---|
| **Princeton WordNet 3.0** (`pwn-3.0`) | 英文 lemma/POS/sense key、英文 gloss（释义）、有证据的例句、变形例外；117,659 synset / 206,978 word-sense pairs / 155,287 词 | Princeton WordNet License：允许研究/商业/修改/再分发；**所有副本（含修改版）保留 Princeton 版权声明＋完整免责**；不得暗示 Princeton 背书 | **无**。本身只有英文释义，无中文短释、无 CEFR | ✅ 核心已获准；英文义项可用，中文须另配 |
| **Open English WordNet 2024** (`oewn-2024`) | 与 PWN 结构等价的现代维护版英文词义库存（更活跃的义项/例句修订） | 底层 Princeton 许可 + 新增部分 **CC BY 4.0**；须署名 Princeton 与 OEWN、保留声明/链接/改动记录 | **无** 中文短释、无 CEFR；且义项 ID 与 PWN offset 不能混用，换库存须先建稳定 ID 映射 | 🟡 有条件备选，须先做 ID 映射 |
| **Chinese Open WordNet / COW** (`cow-omw-cmn`) | PWN 3.0 synset→简体中文**候选写法/译词**（79,797 条 / 42,300 synset / 3,677 satellite synset） | 该固定快照（commit `406bf83`）的数据专属 LICENSE 为 **WordNet 式许可**（允许使用/复制/修改/分发，保留 Bond & Wang 版权与免责）——已抓取原文确认 [外部一手+仓库实证] | **是“候选词/译词”，不是审定短释**。同 synset 多个近义写法；未审、无母语语境、不能直接当“本句正确短义”上屏 | 🟡 仅作候选词来源；不可当短释库 |
| **Wiktionary / Kaikki 抽取** | 英文词条含**逐义项 translations（含中文译词）**；`zh.wiktionary` 含英文词的**中文释义**；Kaikki 提供机器可读 JSONL | Wiktionary 文本 **CC BY-SA**（+ GFDL）；Kaikki 抽取派生自 Wiktionary，须署名＋**ShareAlike** [外部一手] | **可有中文**：既有“译词”（English Wiktionary translations），也有“中文定义”（zh.wiktionary）。但需 Wiktextract 抽取＋义项对齐＋人工审校；质量/覆盖不均，含大量俚语/口语/专名 | 🟡 潜在短释来源，但工程与审校成本高、SA 传染 |
| **CC-CEDICT** | **中文词头→英文释义**的汉英词典（`cedict_ts.u8`，含拼音） | **CC BY-SA 4.0**（允许含商业使用，须署名＋相同方式共享）[外部一手] | **方向相反**：它是“中文→英文”，不是“英文→中文短释”。反向索引可得到英文→中文候选，但会丢失义项边界、混入多词头，非义项级 | 🟡 仅可作反向候选词来源，非短释 |
| **ECDICT** (`skywind3000/ECDICT`) | ~77 万条英汉词库（word/phonetic/英文定义/中文翻译/pos/tag/bnc·frq 词频/exchange 变形），CSV/SQLite/StarDict | 仓库 **MIT**；但 README 自述数据源自 StarDict/Wiktionary 等多个上游，**部分源词典带各自许可**，逐字段来源与授权链不清 [外部一手+仓库实证：现有 App 词库即疑似此系] | **词/整词级中文翻译**，非义项级短释；含旧 CEFR/tag（不可信、不可作难度依据） | ❌ 不可作为发行兜底；仅历史参考 |
| **BabelNet** | 多语语义网络（synset→多语译词，含中文） | **CC BY-NC-SA 4.0**（非商业研究免费；**任何商业用途需另购商业许可**）[外部一手] | 多语译词/候选，非审定短释；商业受限 | ❌（非商业外）不可用于商业离线发行 |

> 关键区分（规格 §3 要求）：**“候选译词/词对” ≠ “可用的短义项释义”**。上表中只有 PWN/OEWN 是“义项 + 英文短定义”的干净库存；COW/CC-CEDICT/ECDICT/Wiktionary 绝大多数只到“译词/整词翻译”，需要额外的义项对齐与母语审校才能变成“本句正确的中文短释”。规格明确**禁止“猜或拼接成机器翻译”**，因此这些候选不能自动合成为短释。

### 1.2 各来源细节与一手依据

**Princeton WordNet 3.0** — 发布包 `WordNet-3.0.tar.gz`（11,537,239 B，SHA-256 `640db279…d3a52`）。统计口径（官方）：117,659 synset、206,978 word-sense pairs、155,287 词 [外部一手：princeton wnstats/文档]。Fresa 构建按白名单只纳入 `LICENSE`、`data.*`、`index.sense`、`*.exc`，保留原始字节 offset 与 satellite-adjective POS；产出 **206,941 个英文义项 / 117,659 synset / 155,287 规范化词元·词性 / 68,082 个短语义项 / 46,881 条源例句**（85,388 synset 无已分离例句）[仓库实证：`docs/qa/stage-295-open-dictionary.md`、`sources.lock.json`]。许可义务见 [wordnet.princeton.edu/license-and-commercial-use](https://wordnet.princeton.edu/license-and-commercial-use) [外部一手]。**不提供中文短释或 CEFR。**

**Open English WordNet 2024** — 由 Global WordNet Association 维护，派生自 PWN 3.0，新增内容 CC BY 4.0，底层保留 Princeton 许可 [外部一手：github.com/globalwordnet/english-wordnet]。作为“替代英语词义库存”，可与 COW（同样对齐 PWN 3.0）搭配；但**不能与 PWN 的 offset/sense key 混用**，切换前必须验证稳定义项 ID 映射（Fresa 文档明确“缺映射不猜”）[仓库实证：`stage-295-dictionary-sources.md`]。

**COW / OMW** — OMW（Open Multilingual WordNet）聚合多语 wordnet，**每个 wordnet 许可不同**。COW 在旧 `omw-1.4/cow` 树标 **CC BY 3.0**；而在 Fresa 采用的 `wns/cow` 固定快照（commit `406bf83`）其 `LICENSE` 为 **WordNet 式许可**（已抓取原文：Copyright 2013,2014 Francis Bond, Shan Wang；允许 use/copy/modify/distribute，保留版权与免责）。两者都允许商业再分发，但**须按实际所取快照的 LICENSE 履行义务**——这是易踩坑点。COW 的 `wn-data-cmn.tab`（2,547,318 B，SHA-256 `379fd2e4…51122`）是 synset→简体中文候选写法，**非审定义项释义** [仓库实证：`stage-295-open-dictionary.md` `sources.lock.json`；外部一手：omwn/omw-data]。质量：覆盖 42,300 synset，但同 synset 多近义写法、语气词/短语/多义词常缺或不精，需抽检并进入原创审校或“不提示”。

**Wiktionary / Kaikki** — Kaikki.org 提供 Wiktextract 生成的机器可读 JSONL，派生于 Wiktionary，**CC BY-SA**（含 ShareAlike 传染）[外部一手：kaikki.org/dictionary、Wiktionary:Copyrights]。`zh.wiktionary` 为英文词条提供**中文定义**（比 translations 更接近“短释”），可用 Wikimedia dumps 或 Wiktextract 批量抽取 [外部一手：dumps.wikimedia.org/zhwiktionary、wiktextract]。**隐患**：需自建抽取管线、义项对齐与母语审校；覆盖与质量参差；SA 条款会约束派生数据的再分发方式。适合作为“未来可审的短释候选池”，不适合直接上屏。

**CC-CEDICT** — MDBG 维护，**CC BY-SA 4.0**（可商业，须署名＋SA）[外部一手：mdbg.net CC-CEDICT]。结构是“简体/繁体 词头 + 拼音 + 英文释义”，**方向为汉→英**；要得到“英文→中文短释”，只能反向索引，会丢失义项边界，属“候选译词”而非“义项短释”。

**ECDICT** — 仓库 MIT，但 README 自述来源含 StarDict、Wiktionary 等；Fresa 现有内嵌 `en_core_dict.sqlite` 很可能即此类（28,488 行 lemma 主键、cefr 必填），**无法重建到具体上游版本、无逐字段来源链**，故 Fresa 将 ECDICT 明确“排除在新包之外，不直接继承旧释义/等级/音标” [仓库实证：`stage-295-dictionary-sources.md` §1、§2；外部一手：github.com/skywind3000/ECDICT]。**含义**：ECDICT 的“整词中文翻译 + 旧 CEFR”看似方便，但授权链不清且非义项级，不能作发行兜底。

**BabelNet** — CC BY-NC-SA 4.0，商业需另购 [外部一手：babelnet.org/license]。多语 synset 译词丰富，但许可阻断商业离线发行，且仍是译词非审定短释。

### 1.3 对“学习者相关义项真实覆盖”的提醒

- PWN/COW 覆盖面偏“词典通用义项”，**口语/语气词/习语/缩写/专名**等盲听高频场景并非其强项：Fresa 已实测需专门区分 `Hmm`（语气词）与 `HMM`（真缩写），多词表达（短语）要等专门短语库存 [仓库实证：`stage-295-lexical-candidates.md`、`stage295_lexical_coverage.dart`]。因此“义项库存大”不等于“盲听场景够用”。
- **可核证质量**：PWN 由 Princeton 词法学家编纂、结构稳定、可复算 hash；COW 有学术论文与固定 commit；Wiktionary/CC-CEDICT/ECDICT 众包、质量方差大、需人工审校与抽检。
- **结论**：本轮“合法且可验证”的确定性来源集合 = {PWN 3.0（英文义项/定义/例句）, COW（中文候选词）, 第一方原创短释（fresa-editorial）}；OEWN 为可替代库存；其余仅候选、不能作发行兜底 [仓库实证：`stage-295-dictionary-sources.md` §4 冻结准入表]。

---

## 2. 可核证的客观难度来源（义项级 vs 词元级）

**总原则（规格 §3 + ADR-0005 §5）**：实际义项、客观等级、个人熟悉度三者独立；难度须有“可核证依据”，**缺失就记未知（`null`）**；不能把一个词所有义项算同一级，也不能拿词频/常见度换算成 CEFR，更不能把等级当“已掌握”证据。来源条目须带 `scheme / scope（词元·词性 vs 义项）/ kind（授权来源 vs 本项目评估）/ evidence / nullableLevel` [仓库实证：`stage-295-dictionary-sources.md` §3–4、`stage-295-dictionary-contract.md`]。

| 来源 | 粒度 | 开放/可再分发 | 许可/限制 | 对 Fresa 的用法 |
|---|---|---|---|---|
| **Council of Europe CEFR** | 框架（跨语言、描述性） | 规范公开，但**非词表** | 官方明言具体语言参考级别由各团队另编；不得复制官方描述段落 [外部一手] | 只作“框架参照”，不产出逐词/逐义等级 |
| **CEFR-J Wordlist v1.6** | **lemma/POS 级**（A1–B2） | 半开放 | 研究/教学免费；**商用须另行许可/协商**；须引用 Tono & CEFR-J [外部一手：cefr-j.org] | 仅可作 lemma 级参考；**非逐义项** |
| **Octanove C1/C2 v1.0** | **lemma 级**（C1/C2） | 开放 | **CC BY-SA 4.0**（可商用/改编，须署名、链接、标明修改、SA）[外部一手：openlanguageprofiles/olp-en-cefrj] | lemma 级补充；非义项级；打包/分发条款单独确认 |
| **EFLLex (UCLouvain)** | lemma 级（A1–C1 教材词频） | 开放但**非商业** | **CC BY-NC-SA 4.0**，须引用 Dürlich & François [外部一手] | ❌ 不用于商业产品 |
| **English Vocabulary Profile (EVP/Cambridge)** | 词/短语级（较细） | 受限 | 个人非商业研究/教学；不提供商业数据授权 [外部一手：englishprofile.org] | ❌ 不可用于商业发行 |
| **Oxford 3000/5000** | 词表 | 受限 | 系统复制/商业使用受限；离线许可需书面 [外部一手：oxfordlearnersdictionaries.com] | ❌ 未获书面许可不用 |
| **词频（COCA/BNC/ECDICT bnc·frq）** | 语料频率 | 视来源 | 各异 | 仅辅助发现可疑数据/排序，**不能换算为 CEFR** |

**关键结论**：**开放可再分发来源里没有一个提供“义项级 CEFR”**。所有开放词表（CEFR-J、Octanove、EFLLex）都是 lemma/POS 级；且 CEFR-J 商用受限、EFLLex 非商业。因此对“盲听语境里这个具体义项”的难度，现实策略是：**默认 `null`（未知）**，只有在有授权且经审的义项级证据时才填，绝不从词元级映射硬推、也不拿旧 ECDICT 的逐 lemma CEFR 顶替（旧库 `hmm=B2`、`hiding=C1` 而 `hide=A2` 即典型反例）[仓库实证：`stage-295-dictionary-sources.md` §1]。**“缺失=未知”是强制要求，不是优化项。**

---

## 3. 本地、非生成式的语境消歧 / 选义 / 短释组合候选

规格硬约束：Windows+iOS 全本地、**不依赖云端或生成式 LLM**、**不从零训练**、**不重造整本词典**；不确定/无可靠短释就**不自动显示错误答案**，也不许旧词典/规则选义自动兜底（§3、§4）。

### 3.1 已实测：DistilBERT CLS 点积 WSD（SayedShaun 权重）— Windows No-Go

Fresa 用同一份题面对四条路线做了封存式盲评（先锁题面/算法/阈值/字典/tokenizer，再开参考）[仓库实证：`docs/qa/stage-295-wsd-model-evidence.md`、`tool/qa/stage295_wsd/`]：

- **模型**：单共享 CLS 编码器 **66,364,416 参数**，MIT 权重（SHA-256 `862c7945…05853`），底座 DistilBERT-base（Apache-2.0）；实现为**未 L2 归一的 CLS 点积**，上下文与定义分开编码、定义向量缓存（≤2,048）[仓库实证]。
- **MASC 英语逐项 micro-F1（274 处）**：规则 2.28% / FP32 **55.11%** / INT8 **53.65%** / 混合 53.28%（真实字幕入口，走 Fresa 实际分词查词）；给标准 lemma/POS 时 FP32 65.69%。全候选召回：给词元时 270/274，仅原文时 250/274。
- **Fresa 144 处“用户真正看到中文提示”**：规则/FP32/INT8/混合分别只显示 1/2/1/1 条；132 个应显示项命中覆盖 1/132–2/132。四法合计只涉及两个不同位置——**不能称“准确率 95%”**。
- **硬瓶颈是词典**：206,941 义项里只有 **147 条**授权短释；144 处中 18 无候选、120 有候选但无任何候选带授权短释，仅 **6/144（4.17%）** 在某候选上有短释（上限，非“答对 6 个”）。
- **性能（Ryzen 5 3600, ORT 1.21.1 CPU）**：INT8 每处 P50 68.75ms / P95 267ms；工作集 189/220 MiB；**INT8 图 63.65 MiB，展开下界 116.44 MiB（绝对值 122,099,327 B），ZIP 57 MiB；相对旧 3.96MB 库净增下界约 112.67 MiB**；冷启约 0.99s。
- **结论**：三项门（≥95% 正确 / ≥70% 覆盖 / INT8 相对 FP32 ≤1pp）均不达标 → **Windows No-Go**（提交 `ca0d273`）；iOS 未实测（ORT 对当前动态形状 CoreML MLProgram 静态检查不推荐，非“iPhone 跑不了”，但无真机证据）[仓库实证]。

> 外部对齐：这符合 WSD 领域规律——强监督模型在 SemEval-2007/2013/2015 也只到 F1 ~76–82（GlossBERT 80.4/79.8、BEM/EWISER ~78–82）；Fresa 用通用 DistilBERT 点积在“仅原文”入口只有 ~55% 属合理量级。**WSD 本身是难题，不是选型没调好** [外部一手：GlossBERT EMNLP2019、BEM ACL2021、EWISER]。

### 3.2 未实测：更小/更干净许可的 cross-encoder 重排器（候选，需证伪）

- **Ettin 系列 cross-encoder**：17M / 68M / 400M 三档（fp32 约 35/135/800 MB），Apache-2.0（须逐版确认 model card license，训练对可能带额外署名）[外部一手：HF Ettin]。作为“上下文—候选定义”二分类重排，比 66M CLS 点积更贴近 GlossBERT/BEM 范式，**可能**提升区分度并降低体积；但**尚未在 Fresa 的 144/274 题面复跑，无任何 Fresa 证据**，不能假设达标。
- **all-MiniLM-L6-v2**：22.7M 参数、384 维、6 层、约 90MB，Apache-2.0 [外部一手：HF/ sbert]。句子相似度模型，**不是** WSD 准确率模型；可作“上下文句向量 vs 义项短语”的轻量召回/粗排，但不能直接当作“选对义项”的证据。
- **评估提示**：任何替代候选必须按 F2-06 的口径，用**与本轮留出完全不重合**的新盲测，分开报告“候选召回 / 全样本英文 WSD / 显示数 / 已显示短释正确率 / 应显示项覆盖 / 误导率”，并保留独立评估者与人工高风险抽检；不得放宽 ≥95%/≥70%/≤1pp 门 [仓库实证：`stage-295-wsd-model-evidence.md` §4]。

### 3.3 非模型路线：词形/短语/搭配/课程 + 双语义项对齐

- **词形/短语候选**：Fresa 已有 `StudyLexicalCandidateProvider`（形态学给假设与 POS 提示，不做义项裁决；同形多义全保留；`I saw a saw` 名词动词都保留）[仓库实证：`stage-295-lexical-candidates.md`]。覆盖率（非 WSD）：项目自建开发集 **261/288** 精确单token、**36/36** 屈折、**9/9** 缩写；MASC round1 **500/500** 精确出现、**498/500** 期望词头入候选。多词短语需独立短语库存（尚未随包）。
- **搭配/课程线索**：可用“同义/上下位/搭配/介词框架”做**候选剪枝与排序先验**（可解释、可审计、零模型），但规格禁止“规则选义自动兜底”，故这类规则只能**帮助排序或触发拒显**，不能单独决定“这就是本句的义项并上屏”。
- **双语义项对齐（bilingual sense alignment）**：用 OMW/COW 的 synset↔中文候选词做词级对齐，可把“英文义项→中文候选词”串起来，但仍**停留在候选译词**；要得到“中文短释”仍需人工写成一句，或从 zh.wiktionary/CC-CEDICT 取对应中文定义并审校。BabelNet 有更丰富跨语对齐，但 CC BY-NC-SA 阻断商业。
- **短释组合（必须非生成式）**：可组合的合法原料 = {PWN 英文定义，作语义锚点} + {COW/CC-CEDICT 中文候选词} + {第一方原创短释}。**禁止**把候选词机翻拼接成短释——这既是规格禁令也是质量红线。

**本节综合判断**：在“非生成、从零不训练、不重造词典”的硬约束下，**唯一当前可辩护的上屏路径**是：受许可词典产出候选义项 + 人工/编辑审定的中文短释库（当前 147 条，需大幅扩量）+ 一个**能拒显**的排序/消歧（模型或规则，需重新达标）。任何“覆盖率不够就自动兜底显示”都不被允许。

---

## 4. Alex 分支产物：可复用 vs 不可复用

| 产物 | 是什么 | 可复用性 | 理由 / 证据 |
|---|---|---|---|
| **`pwn30-v1` 词包**（`packages/engine_language/dictionaries/pwn30-v1/`，`dictionary.zip` 12,806,532 B，展开两库约 38 MiB） | PWN 3.0 英文义项库 + COW 候选中文库 + 147 条原创短释 + 完整 NOTICE | ✅ **高度可复用（作为库存与来源纪律样板）** | 来源全部获准并锁定 hash；两次全新构建逐字节等价；含完整性/来源/许可拒绝测试。**但**：中文短释仅 147/206,941；不能当 WSD/短释方案，只是候选库存 [仓库实证：`stage-295-open-dictionary.md`、`release.lock.json`] |
| **`open_wordnet_dictionary.dart` 适配器** | 只读、校验冻结 SHA 的 `OpenWordNetDictionary.open(english, zhHans)`；经 F2-03 契约暴露多候选 + 独立 `translationProposals` 查询 | ✅ **可复用（作为词典查询适配器/契约实现）** | 与 F2-03 `DictionaryProvider` 契约对齐、可取消、缺短释/等级/历史映射保持未知、绝不按拼写反推；尚未接入运行时 [仓库实证：代码头注释、`stage-295-dictionary-contract.md`] |
| **`tool/qa/stage295_wsd/` 评测框架** | fetch/export/quantize/rank/score/seal 全套离线评测 + `evidence.json` 封存 | 🟡 **方法论可复用；具体模型路径 No-Go** | 该框架（预注册→封存→独立评分、候选序列一致性校验、资源账单）是**可复用的评测规范**；但其结论是 Windows WSD No-Go，且 SayedShaun 权重上游无另列 NOTICE、需产品级打包审核；INT8 净增 ~112 MiB [仓库实证：`stage295_wsd/README.md`、`evidence.json`] |
| **`tool/fixtures/stage295_blind_gold/` 盲标金样** | 432 处出现（train 180 / tune 108 / heldout 144），36 个原创虚构场景；双代理 + 裁决协议、评分/映射脚本 | 🟡 **框架可复用；当前 heldout 已“用掉”** | 属项目原创合成数据（无第三方/用户数据，许可干净），协议与脚本可复用于未来验收；**但它是非人工金标（双代理一致度，不是真人正确率）**，且本轮已用于评测，未来须建**全新且不重合**的留出集；不能拿它报发布精度 [仓库实证：`stage-295-blind-gold.md`、`manifest.json`、`stage-295-reference-evidence.md`] |
| **F2-06 “Windows WSD No-Go” 记录** | `ca0d273` 提交，判定当前模型/词库勿接正式盲听提示 | ✅ **作为已冻结结论复用** | 准确率（~55% raw）、覆盖（4.17%）、资源（~112 MiB 净增）三项不达标已封存；**避免重复踩坑**，是后续选型的基线 [仓库实证] |

**为什么“不重造整本词典”可行但“不训练 WSD”未必不可行**：规格禁止“从零训练模型或重造整本词典”，但**允许使用现成预训练小模型**（如 MIT/Apache 的 DistilBERT、Ettin、MiniLM）。问题不在“能不能用预训练模型”，而在**实测精度+覆盖达不到门**。因此 Alex 的 WSD 评测是合规的探索，只是结论为 No-Go。真正未解决的是**中文短释库存覆盖**，这需要“有授权来源 + 人工审校”扩量，而非换模型。

---

## 5. 综合建议与证据缺口（给 Wayfinder/后续票）

1. **锁定库存层**：以 PWN 3.0 为英文义项主库存（OEWN 为可选替代，须做 ID 映射）；COW 作中文候选词（不作短释）。这套来源纪律已被 Fresa 冻结，可照搬。
2. **优先攻“中文短释覆盖”而非“换 WSD 模型”**：当前 4.17% 的显示上限是词库问题。应评估三条扩量路线并给出可核证证据：
   - (a) 有授权来源（如 zh.wiktionary CC BY-SA 的中文定义、CC-CEDICT 反向）经**义项对齐 + 母语审校**生成短释——须解决 SA 传染与质量抽检；
   - (b) 第一方/众包人工编写审定短释（可扩展的编辑流水线）；
   - (c) 与 COW 候选词结合的“受控、可审”短释组合（严禁机翻拼接）。
3. **难度**：义项级默认 `unknown`；如需 lemma 级参考，CEFR-J（商用受限）与 Octanove（CC BY-SA）仅作**辅助**、须单列 scope，绝不映射成“义项级”。
4. **消歧选型**：把 WSD 视为“**可拒显的排序器**”，而非“必答器”。可在**同一封存题面**上对比 (i) 规则/搭配先验、(ii) DistilBERT CLS、(iii) Ettin/MiniLM cross-encoder，用**全新不重合留出**复跑，报告召回/显示/正确率/误导率/资源——任何一项不达标即拒显，不得兜底上屏。
5. **iOS 前置**：规格要求“优先验证 Apple 官方支持的下载/编译模型流程、签名与发版路径”。当前所有性能/模型证据仅 Windows，iOS 未测；任何模型路线须**先**证 iOS 可发布，再谈精度。

**明确的外部证据缺口（需实施阶段复核一手原文）**：
- Kaikki/Wiktionary 的**英文→中文义项级中文定义**实际抽取出可用的比例、质量与词表规模——无量化证据（[外部未核实]）。
- Ettin/MiniLM 在 **Fresa 盲听题面上的 WSD 精度/延迟**——无 Fresa 证据（[外部未核实]）。
- OEWN↔PWN 的**稳定义项 ID 映射**成熟度与覆盖——文档提醒“缺映射不猜”，未做映射验证（[外部未核实]）。
- COW 各快照（omw-1.4 vs wns/cow）许可差异的具体生效文本——已确认两快照许可不同，发行时须锁定其一并复核原文（部分 [外部一手]）。
- 任何开放来源的**义项级 CEFR**——检索未见，基本判定为空缺（[外部未核实]）。

---

## 6. 引用与依据清单

**仓库实证（`alex/stage-2.95-integration`，均只读获取）：**
- `docs/qa/stage-295-dictionary-sources.md`（F2-01 来源准入/权利门）
- `docs/qa/stage-295-open-dictionary.md`（F2-04 可追源离线词库、产物 hash、覆盖数字）
- `docs/qa/stage-295-dictionary-contract.md`（F2-03 查询契约）
- `docs/qa/stage-295-lexical-candidates.md`（F2-05 词形/短语候选与覆盖）
- `docs/qa/stage-295-wsd-model-evidence.md`（F2-06 Windows WSD No-Go 与性能/资源）
- `docs/qa/stage-295-blind-gold.md`、`docs/qa/stage-295-reference-evidence.md`（F2-02 盲标与参考证据）
- `docs/adr/0005-stage-2.95-study-workspaces-and-capability-boundaries.md`（能力边界、难度/掌握独立）
- `packages/engine_language/tool/open_dictionary/{README.md,sources.lock.json,editorial/provenance.json,editorial/review.md}`
- `packages/engine_language/dictionaries/pwn30-v1/release.lock.json`
- `packages/engine_language/lib/src/open_wordnet_dictionary.dart`
- `tool/qa/stage295_wsd/{README.md,evidence.json,sources.lock.json}`
- `tool/fixtures/stage295_blind_gold/manifest.json`
- 关键提交：`ca0d273 qa(F2-06): freeze offline WSD comparison and record Windows no-go`、`cbcd5fe Preserve the existing offline dictionary across study workspaces`

**外部一手（许可/规范/论文/模型卡）：**
- Princeton WordNet 3.0 许可与统计：https://wordnet.princeton.edu/license-and-commercial-use ；https://wordnet.princeton.edu/wordnet/man/wnstats.7WN.html
- Open English WordNet（CC BY 4.0 + Princeton）：https://github.com/globalwordnet/english-wordnet
- Open Multilingual WordNet / COW：https://omwn.org/ ；https://github.com/omwn/omw-data （COW `wns/cow/LICENSE` 固定快照抓取：WordNet 式许可，© Francis Bond & Shan Wang）
- Wiktionary / Kaikki：https://kaikki.org/dictionary/ ；https://en.wiktionary.org/wiki/Wiktionary:Copyrights ；https://zh.wiktionary.org/ ；https://github.com/tatuylonen/wiktextract ；https://dumps.wikimedia.org/zhwiktionary/
- CC-CEDICT（CC BY-SA 4.0）：https://www.mdbg.net/chinese/dictionary?page=cc-cedict
- ECDICT（MIT，数据源混杂）：https://github.com/skywind3000/ECDICT
- BabelNet（CC BY-NC-SA 4.0 / 商用另购）：https://babelnet.org/license
- CEFR（Council of Europe）：https://www.coe.int/en/web/common-european-framework-reference-languages/reference-level-descriptions
- CEFR-J Wordlist v1.6：https://www.cefr-j.org/download_eng
- Octanove CEFR-J C1/C2（CC BY-SA 4.0）：https://github.com/openlanguageprofiles/olp-en-cefrj
- EFLLex（CC BY-NC-SA 4.0）：https://cental.uclouvain.be/cefrlex/efllex/download/
- EVP（Cambridge）：https://englishprofile.org/?menu=evp-terms-of-use ；Oxford：https://www.oxfordlearnersdictionaries.com/terms-and-conditions.html
- WSD 基线：GlossBERT（EMNLP 2019, aclanthology D19-1355）；BEM（ACL 2021, 2021.acl-long.79）；EWISER（2021）
- Ettin cross-encoder 家族：Hugging Face（17M/68M/400M，Apache-2.0，逐版确认）
- all-MiniLM-L6-v2（Apache-2.0, 22.7M, 384-d）：https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2
- DistilBERT-base-uncased（Apache-2.0）：https://huggingface.co/distilbert/distilbert-base-uncased

> 备注：外部检索为摘要级佐证；标注 **[外部一手]** 的许可/统计请在实际发行前对官方原文再次核对；标注 **[外部未核实]** 的为待实施阶段补齐的证据缺口。本文件不代表律师意见，也不构成任何发行签署。
