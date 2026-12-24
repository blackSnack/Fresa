# Spec: Echo Speak Stage 2.95 F3 — 免费单词短释调研、词库抽检与端侧排序器盲测（独立 Stage-Gate）

- **规划地图**: [Wayfinder: Echo Speak Stage 2.95 规划与架构路线图](https://github.com/blackSnack/Fresa/issues/116)
- **唯一代码基线**: `master` (`9de13ef`, 当前规划工作树 `0939fb9`)
- **适用 ADR 与设计裁定**: `#117` 词典与 WSD 摸底、`#118` 双端本地运行可行性、`#136` F3 免费单词短释调研与实测拍板、ADR-0007（四层端口）、ADR-0009（F2 盲听管线与双通道隔离）、`#126` F2 门禁 B 双端实证要求
- **交付层级**: Feature Spec（本 Issue 贴 `spec`，**不贴 `ready-for-agent`**；具体实施由直挂本 Spec 的三段 Stage-Gate 平铺 Tickets 推进，**完全不阻塞 F1/F2 主线交付**）

---

## Problem Statement

在前期审计（`#117`、`#118`）中发现，现有自动盲听语境释义存在两个不可回避的硬瓶颈：

1. **合法中文短释覆盖严重缺口**：付费商业词典（Oxford / Lexicala / Collins 等）已被明确排除；历史词库 ECDICT 版权链不清且数据老化；旧方案仅产出 147 / 206,941（0.071%）条授权中文短释，在 144 题评测中实际仅可展示 1–2 项，远不足以支撑可用体验。
2. **端侧模型在细粒度 WordNet 义项上未过线且超体积预算**：此前实测 66.4M DistilBERT WSD 在完整候选（最多 45 个细粒度 synset）下 MASC 原文仅 FP32 55.11% / INT8 53.65%（量化降幅 1.46 pp 超过 1.0 pp 门禁），展开磁盘增量 112.67 MiB 超出 100 MiB 预算，且 iOS Core ML 动态图分区极差、真机未测。

在不确定免费合规词库与粗粒度义项归并能否跨过 ≥95% 精确率与有效覆盖率红线之前，绝不能将未验证的数据或模型直接耦合进 F1/F2 主线代码。

---

## Solution

将「免费单词短释调研、词库审校与端侧排序器盲测」独立为三段串联硬门禁（**Stage-Gate**）Feature，严格遵循零付费、零 CC BY-SA 污染短释库、零云端/生成式 LLM 的合规红线，前段不达标即止损退出并封存证据，绝不反向侵入 F1/F2 核心架构：

1. **Phase A（零模型可行性探针）**：锁定免费合规上游源（PWN 3.0 + COW v1.1 + CEFR-J A1–B2 + Octanove C1–C2 独立 CC BY-SA 文件）并固化许可证/隔离自动审计；构建与既往评测零交集的 30k–50k 词次真实公开字幕语料；完成 50 词 B1/B2 高频盲听抽检（COW v1.1 对照离线 Kaikki，检验 ≥70% 过门线）及 A2/B1/B2/C1 四档 Tier-1（严格单义 + 粗粒度诸义同释）真实词次覆盖率实测。
2. **Phase B（免费底座扩量、人工审校与 Tier-1 数据包交付）**：仅在 Phase A 过线后启动。构建并 SHA-256 封存全新不重合 ≥300 处真实盲听黄金集（与旧 144 题及 Phase A 语料零交集）；固化粗粒度义项归并规则；完成帕累托高频 3,000–5,000 粗粒度义项预筛、人工审校签核与 200 条随机盲抽复核（错率 ≤1%）；封装版本化英语第 0 层 + Tier-1 离线语义资源包（展开 ≤25 MiB），在封存黄金集验证 Tier-1 独立上线门（精确率 ≥95%、严重误导 ≤1%、有效覆盖 ≥40%）。
3. **Phase C（可选：Tier-2 端侧多义排序器盲测与双端官方路径验收）**：仅在 Phase B 就绪且需要补足多义覆盖时启动。在粗粒度完整候选（不截断）+ 封存 ≥300 处黄金集上盲测轻量 Apache-2.0 候选模型（`all-MiniLM-L6-v2`、`Ettin-17M` / `Ettin-68M` + 独立调优集确定的 Top1−Top2 拒识门，并以旧 DistilBERT 归并重跑作量化对照）；质量门（精确率 ≥95%、总覆盖 ≥70%、净增 ≥15pp、量化降幅 ≤1.0pp）过线后，交付符合 AST 守卫的 Windows `adapter_wsd_ort`（单语展开 ≤100 MiB、纯 CPU P95 ≤100ms、增量工作集 ≤150 MiB）与 iOS Core ML MLProgram（静态形状）+ Background Assets / ODR + `NLContextualEmbedding` 对比测试工程，最终在物理 iOS 真机完成不卡播/无 jetsam/无异常发热实测与双端 Go/No-Go 裁决。

---

## User Stories

1. As a product owner, I want F3 to run as an independent Stage-Gate research and evaluation stream that never blocks F1 or F2 Gate A delivery, so that core cross-platform decoupling ships on schedule regardless of NLP/lexicon outcomes.
2. As a product owner, I want every upstream lexicon and wordlist strictly restricted to verified free, commercially permissible sources (`PWN 3.0`, `COW v1.1`, `CEFR-J`, and isolated `Octanove C1/C2` CC BY-SA file) with automated license/contamination auditing, so that Echo Speak has zero paid-dictionary cost and zero CC BY-SA contamination in the shipping Chinese gloss database.
3. As a language learner, I want Layer 0 difficulty filtering to cover the complete A1–C2 scale (`CEFR-J` A1–B2 + isolated `Octanove` C1–C2) using `lemma + POS` without writing fake sense-level objective difficulty, so that common words at or below my level stay out of my way while avoiding wrong hints.
4. As a researcher, I want Phase A to test 50 real high-frequency B1/B2 blind-listening words (comparing COW v1.1 against offline Kaikki only as a quality reference) and measure actual A2/B1/B2/C1 Tier-1 token coverage on an independent 30k–50k-token subtitle corpus before investing in manual review, so that we stop early if the free base is insufficient.
5. As a researcher, I want a brand-new, SHA-256-frozen ≥300-occurrence blind-listening gold set that is provably disjoint from the legacy 144-item set and Phase A corpus (covering regular, inflected, polysemous, homograph, and mandatory-reject negative cases like `Hmm`/fillers/proper nouns/acronyms), so that every precision and coverage number is honest and leak-free.
6. As a lexicon reviewer, I want coarse-grained sense merge rules (`CoarseSense`) to collapse learner-indistinguishable fine WordNet synsets while preserving clear cross-sense splits (`bank` 银行 vs 河岸, `run` 跑步 vs 经营), and want automated pre-screening to generate clean review packets for the Pareto top 3,000–5,000 coarse senses, so that manual audit focuses on the highest-impact 80%+ token mass.
7. As a quality lead, I want human sign-off on Pareto gloss review plus an independent 200-item random blind audit (error rate ≤1%) and high-risk gold-set verification before any gloss pack can be certified, so that unreviewed raw dictionary strings never reach learners' screens.
8. As a language learner, I want a zero-model Tier-1 offline pack (≤25 MiB unpacked) to ship independently via F2's port as soon as it passes ≥95% displayed precision, ≤1% severe cross-sense misleading rate, and ≥40% real unknown-token coverage, so that I get accurate blind-listening hints quickly with minimal disk footprint.
9. As a researcher evaluating optional Phase C Tier-2 models, I want `all-MiniLM-L6-v2` and `Ettin-17M`/`68M` (with Top1−Top2 confidence-margin abstention tuned only on an isolated dev set) evaluated over full unpruned coarse candidates alongside a coarse-merged DistilBERT control baseline, so that we never repeat optimistic candidate-truncation bias.
10. As a desktop user on Windows, I want any promoted Tier-2 `adapter_wsd_ort` to stay within ≤100 MiB total unpacked disk delta per language, ≤100 ms P95 CPU latency per target, and ≤150 MiB incremental working set, so that background pre-analysis never slows down my PC.
11. As an iOS/iPadOS user, I want any promoted Tier-2 path to follow Apple's official Core ML MLProgram (static shape) + Background Assets / ODR delivery (and compare against iOS 17+ `NLContextualEmbedding` + prototype 1-NN as an accuracy/latency reference) verified on physical hardware with zero playback stutter, zero jetsam crashes, and no abnormal thermal throttling.
12. As an architect, I want all F3 deliverables (versioned offline data packs and optional platform WSD adapters) to live strictly behind `engine_language` stable ports and pass the repo's zero-waiver AST guard, so that plugging them into F2 or staying permanently on Tier-3 blank / Tier-1-only requires zero core code changes.

---

## 改什么（What to Change）

1. **合规源锁定与离线评测 Harness（Phase A）**：建立独立可复现的离线调研与评测工具链（固定依赖与运行环境），锁定 PWN 3.0、COW v1.1（commit + SHA-256 + Bond & Wang 版权与免责）、CEFR-J（`© Tono Laboratory, TUFS`）、Octanove（独立 CC BY-SA 4.0 文件与署名）并产出 `NOTICE` 与自动化许可证/隔离审计脚本；构建独立 30k–50k 词次公开字幕语料（美剧/播客/科普，校验与 `stage295_blind_gold` 零交集）；执行 50 词高频抽检与 A2–C1 Tier-1 覆盖实测并产出 Phase A 决策报告。
2. **封存黄金集、归并规则、人工审校与 Tier-1 资源包（Phase B）**：构建并 SHA-256 封存全新 ≥300 处盲测黄金集（自动化验证与旧 144 题及 Phase A 语料零交集）；固化 `CoarseSense` 归并规则并生成帕累托 3k–5k 待审包；由人工完成合规核验、帕累托短释审校签核、200 条盲抽复核（错率 ≤1%）及黄金集高风险项复核；打包版本化英语第 0 层 + Tier-1 离线语义资源包（含 `manifest.json`、SHA-256、`NOTICE`、独立 Octanove 文件，展开 ≤25 MiB）并在封存黄金集输出结构化 JSON 门禁结果与 Phase C 启动建议。
3. **可选端侧多义排序器盲测与双端适配（Phase C）**：在粗粒度完整候选（不截断）+ ≥300 处封存黄金集上盲测 `all-MiniLM-L6-v2`、`Ettin-17M`/`68M`（+ 独立调优集 Top1−Top2 拒识门）及旧 DistilBERT 归并对照；质量过线后交付符合 AST 守卫的 Windows `adapter_wsd_ort` 与自动化性能基准，以及 iOS `adapter_wsd_coreml`（Core ML MLProgram 静态形状 + Background Assets/ODR + `NLContextualEmbedding` 参照）真机测试工程，并由物理 iOS 真机完成最终 Go/No-Go 签核。

---

## 不改什么（Do Not Change）

1. **绝不修改 F1 或 F2 的核心管线、端口定义与三视图 UI**：F3 一切数据包与可选适配器严格位于 `engine_language` 稳定端口之后；未过线时 F2 维持长期严格留白或纯 Tier-1 形态。
2. **绝不引入任何禁止来源**：严禁采购 Oxford / Lexicala / Collins 等付费商业词典；严禁使用 EVP、CEFR-Annotated-WordNet、ECDICT 或 CC-CEDICT 反向建表；严禁将 Kaikki / Wiktionary / CC-CEDICT 等 CC BY-SA 文本混入发行中文短释库；严禁引入运行期云端 API 或生成式 LLM。
3. **绝不把 Octanove CC BY-SA 文件与中文短释库合表或混编进源码**，也绝不把第 0 层 `lemma+POS` CEFR 写入义项级 `objectiveLevel`。
4. **绝不复用 F2-06 已消费的 144 题留出集**，绝不使用「截断 5 候选」的乐观评测口径，绝不用 ZIP 压缩体积替代真实展开字节。
5. **绝不把任何模型或大体积语义资源打入 App 基础安装包**（首包增量恒为 0）。

---

## Implementation Decisions

- **三段串联硬门禁（#136 §1）**：
  - Phase A → Phase B → Phase C 严格顺序推进；任一阶段未过门即止损退出并归档证据。
  - Phase C 为显式可选增强阶段：Tier-1 独立过线（精确率 ≥95%、误导 ≤1%、有效覆盖 ≥40%、展开 ≤25 MiB）即可独立经 F2 门禁 B 上线，无需苦等 Phase C。
- **许可隔离与合法底座（#136 §2）**：
  - 发行中文短释库仅允许来源于「COW v1.1（允许其上游构建期受检 LLM 清洗产物）审定选用 + 第一方原创撰写」配 PWN 3.0 英文义项骨架。
  - Kaikki 仅限 Phase A 50 词离线抽检参照，严禁进入发行产物构建流水线。
  - Octanove C1–C2 以独立 CC BY-SA 4.0 数据文件附署名随包分发，与 App 源码及独立中文短释库物理隔离，由自动化合规审计脚本验证。
- **粗粒度归并与评测严谨性（#136 §3–§4）**：
  - 同 `lemma + POS` 下核心短释相同或学习者无感知差异的细粒度 synset 归并为 1 个 `CoarseSense`，明显跨义分支保留拆分。
  - 黄金集 ≥300 处与开发/调优集及历史 144 题源级隔离，先封存 SHA-256 哈希再盲跑；Top1−Top2 拒识阈值仅在独立调优集确定。
  - 体积红线冻结为单语按需离线资源包在设备本地**解压展开后的真实磁盘增量**：纯词典+Tier-1 目标 ≤25 MiB；含 Tier-2 模型+词表+平台增量运行时 ≤100 MiB。
- **双端平台路径与零侵入衔接（#136 §4–§5）**：
  - Windows：`adapter_wsd_ort` 纯 CPU ORT，P95 ≤100ms，运行期增量工作集 ≤150 MiB，纳入 Melos 与 AST 零豁免守卫。
  - iOS：`adapter_wsd_coreml` 走 Apple 官方 Core ML MLProgram（静态形状）+ Background Assets / ODR；`NLContextualEmbedding` + 例句原型 1-NN 仅作 iOS 专项精度/延迟参照，只有独立达标且不造成双端割裂时再评估单独适配。

---

## Testing Decisions

好测试必须保证评测结果可复现、数据零泄漏、许可零污染、硬件指标在目标平台实测。聚焦 **2 条高层评测接缝**：

1. **可复现离线评测与合规审计 Harness**：
   - 在锁定版本/依赖的 clean checkout 环境下可一键复跑，输入 SHA-256 封存语料与 ≥300 处黄金集，输出结构化 JSON 门禁报告（精确率、严重误导率、A2–C1 有效覆盖率、FP32 vs 量化降幅、真实展开字节）。
   - 内置两项前置自动化门禁检查：① **数据零交集校验**（黄金集与旧 144 题、Phase A 语料及调优集零重合）；② **许可证与隔离扫描**（核验 `manifest.json`、SHA-256、`NOTICE`、零付费/零 CC BY-SA 混入短释库、Octanove 独立文件隔离）。
2. **双端端侧运行时基准接缝**：
   - **Windows 自动化基准接缝**：对 `adapter_wsd_ort` 在纯 CPU 环境下自动采集展开磁盘字节、单处 P95 延迟与运行期增量工作集，同时通过全仓 `tool/check_architecture.dart` 零豁免检查。
   - **iOS 真机验收工程接缝**：由 Agent 搭建包含 Core ML MLProgram（静态形状）、Background Assets/ODR 下载卸载及 `NLContextualEmbedding` 对比基准的可编译测试工程，由用户在物理 iPhone/iPad 真机运行并留存延迟、内存/jetsam 与发热证据。

---

## 验收门禁（Acceptance Gates）

1. **Phase A 过门线**：合规源与许可证隔离自动审计全绿；独立 30k–50k 词次语料零交集校验通过；50 词真实高频抽检中 COW v1.1 直接选用或轻润即可得准确自然短释比例 **≥70%** 且无系统性错译/古义污染；A2–C1 Tier-1 覆盖率数据完整产出并经合规清单确认。
2. **Phase B（Tier-1 独立上线门）**：全新 ≥300 处封存黄金集零交集与高风险项复核通过；帕累托 3k–5k 审校签核且 200 条随机盲抽错率 **≤1%**；版本化资源包通过许可证扫描且展开体积 **≤25 MiB**；封存黄金集上已展示精确率 **≥95%**、严重跨义误导率 **≤1%**、真实盲听生词词次有效覆盖率 **≥40%**。
3. **Phase C（可选 Tier-2 准入门）**：粗粒度完整候选（不截断）+ 封存黄金集上总精确率 **≥95%**、总有效覆盖率 **≥70%** 且相对 Tier-1 净提升 **≥15 pp**、真实量化相对 FP32 降幅 **≤1.0 pp**；单语真实展开增量 **≤100 MiB**；Windows 纯 CPU P95 **≤100 ms** 且增量工作集 **≤150 MiB**；iOS 物理真机通过 Core ML MLProgram + Background Assets/ODR 路径验证（不卡播、无 jetsam 闪退、无异常发热）。

---

## Out of Scope

- F1 架构重构、分库存储与跨端布局（归属 F1 Spec）；
- F2 盲听管线契约、三视图渲染与门禁 A 交付（归属 F2 Spec）；
- 付费商业词典授权（Oxford / Lexicala / Collins 等）、禁商用词表（EVP）与未核权词库（ECDICT）；
- 云端 WSD 服务、生成式 LLM 实时释义或新增端侧模型选择 UI；
- 非英语四语（西/日/中/韩）词库审校与端侧模型评测。

---

## Further Notes

- 长期退化承诺：若 Phase A/B 未过线，F2 保持长期严格留白与明确不可用态；若 Tier-1 过线而 Phase C 未过线，正式版长期运行「第 0 层 + Tier-1 快路径 + 其余严格留白」，未来更优免费开源模型仍可经同一 `engine_language` 端口无痛接入。
- 术语遵循 `GLOSSARY.md`（`粗粒度义项`、`零模型单义快路径`、`词元难度过滤表`、`语义资源包`）。
