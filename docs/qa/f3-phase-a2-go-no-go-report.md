# F3-02 (Phase A-2) 50 词高频盲听抽检、A2–C1 覆盖实测与 Go/No-Go 决策报告

- **Issue**: [#161](https://github.com/blackSnack/Fresa/issues/161)（`F3-02: Phase A-2 — 50 词高频盲听抽检与 A2–C1 Tier-1 单义/同释覆盖实测（Go/No-Go 报告）`）
- **Parent Spec**: [#140](https://github.com/blackSnack/Fresa/issues/140)（决策来源 [#136](https://github.com/blackSnack/Fresa/issues/136) §1、§3；前置底座 [#160](https://github.com/blackSnack/Fresa/issues/160) / PR #175 `d559719d`）
- **基线提交**: `origin/master` (`f4abdb6f5d1f77cd28c21feebb6fbef792ade8d4`，包含 #160/PR #175)
- **结构化指标 JSON**: [f3-phase-a2-metrics.json](f3-phase-a2-metrics.json)（零 Kaikki 文本、零拼音、零义项级客观难度）
- **运行环境**: Python `3.12.10`（`Windows-11-10.0.26300-SP0`，纯标准库，零第三方依赖）
- **范围边界**: 仅完成 F3 Phase A-2。零修改 `apps/`、`packages/` 及任何 F1/F2 生产代码；零复用 `alex/*` 旧分支；Kaikki 仅于 gitignored `build/f3_eval/offline_kaikki_ref/` 作离线 50 词质量对照，**未写入任何短释库、运行时数据或 Git 仓库**。
- **签核状态**: **`PRE_ASSESSMENT_PENDING_F3_04_HUMAN_SIGN_OFF`**（本报告不代替 [F3-04 #163](https://github.com/blackSnack/Fresa/issues/163) 人工复核签核）

---

## 1. Go/No-Go 执行摘要

| 门禁维度 | 门槛 | 实测结果 | 状态 |
| :--- | :--- | :--- | :--- |
| **Phase A 50 词高频抽检质量门**（#136 §3 / #161） | COW v1.1 直接选用或轻润达标率 **≥70%**，无系统性错译/古义污染 | **分层等权**：主裁决 **44/50 = 88.0%**（单义 15/15、可归并 15/15、多义 14/20）；盲评 A **88.0%**、盲评 B **90.0%**；最严苛 synset 精确对齐下界 **39/50 = 78.0%**。<br>**词次加权警示**（揭示高频多义偏斜）：50 词样本加权 **641/876 = 73.2%**（严苛 **537/876 = 61.3%**）；B1/B2 池词次加权估计 **73.4%**（严苛 **55.5%**）。<br>未见全局系统性错译；局部副义项错译/古义/语域瑕疵须经 Phase B 人工审校 | **技术预审过线（待 F3-04 人工签核）** |
| **Phase A-2 A2–C1 覆盖率数据完整度** | 实测 A2/B1/B2/C1「严格单义」与「严格单义 + 粗粒度同释」真实词次覆盖率 | 四档完整产出（`quarantine_clean`、`cross_pos_safe` 主口径）：<br>A2 `9.36% / 12.44%`、B1 `11.11% / 14.85%`、B2 `12.77% / 15.17%`、C1 `13.30% / 15.78%`（最严 `all_pos` 分母 A2 为 `7.95%`） | **已完成** |
| **Phase B 上线参考预警**（#140 Tier-1 ≥40% 目标） | Phase B 独立上线门需有效覆盖 **≥40%**（当前票**不**考核此门） | 当前纯未改版 COW v1.1 + 严苛 fail-closed 规则仅达 **12.44%–15.78%**（Oracle-POS 仅 **12.24%–18.18%**，`all_pos` 最严分母 A2 **7.95%**），**低 24–28 pp** | **高风险预警（不得误判 Phase B 稳过）** |
| **上游合规与物理隔离** | 零付费词典、零 CC BY-SA 混入短释库、82,506 条拼音全剥离、Octanove 隔离 | `pronunciations_stripped = 82,506`、`retained = 0`；`sample_50` 命中待隔离 `add` 行 `0/50`；`license_audit` 与 `notice_gen --check` 全绿 | **PASS** |

> **决策建议：`CONDITIONAL GO（待 F3-04 人工签核，不直接跨门启动 Phase B）`**  
> 1. **关于 Phase A 过门线（≥70%）**：分层等权四组独立口径（78.0% / 88.0% / 88.0% / 90.0%）全部越过 ≥70% 过门线，单义与粗粒度可归并词达 **93.3%–100%** 可用率；但**必须透明披露词次加权落差**——由于未过滤高频 B1/B2 词中多义词占主导，50 词加权后为 **73.2%**（最严苛 synset 精确对齐加权 **61.3% < 70%**），池加权估计 **73.4% / 55.5%**。  
> 2. **关于 Phase B 覆盖率红线（≥40%）**：实测暴露出**显著结构性缺口**——未改版 COW v1.1 只覆盖 `44,131 / 117,659`（隔离待审 `add` 后 `43,831`）个 PWN 3.0 synset，大量高频多义词（如 `mission`、`beam`、`signal`、`theory`、`capability`、`surface`）缺少主核心义项，`data`（44 次）与 `working`（18 次）甚至 `0` 覆盖。因此 **Phase B 若仅靠未扩充的 COW v1.1 严苛单义/同释快路径，无法达到 ≥40% 有效覆盖**；进入 Phase B 前决策人须明确：① 是否投入第一方补写/帕累托高频义项扩量与古/僻义人工剪枝，及 ② 若纯 Tier-1 仍低于 40%，需同步规划 Phase C 端侧多义排序器或接受 F2 长期保持严格留白/部分 Tier-1 形态。

---

## 2. 上游词库与语料口径核验（零模型、零泄漏）

### 2.1 第 0 层难度表（CEFR-J v1.5 + 独立 Octanove C1/C2 v1.0）

- 原始行数：CEFR-J `7,799`（A1 `1,164` / A2 `1,411` / B1 `2,446` / B2 `2,778`）+ 独立隔离 Octanove `2,136`（C1 `1,111` / C2 `1,025`）。
- 规范化策略：拆分 `/` 拼写变体（新增 `221` 个变体条目，如 `analyze/analyse`、`harbor/harbour`）；`func` 词性保留参与 `lemma + POS` 已知判定（修复初版忽略 `func` 导致 `more`/`through`/`while`/`last` 误入 B1/B2 的缺陷）；同 `(lemma, pos)` 重复/跨表重叠（CEFR-J 内部 `63`、Octanove 内部 `59`、跨表 `104`）一律取**最低 CEFR 等级**；最终规范化 `(lemma, pos)` 共 `9,929` 条（`8,845` 个唯一词元）：A1 `1,168` / A2 `1,428` / B1 `2,469` / B2 `2,846` / C1 `1,063` / C2 `955`。
- 透明披露的 Octanove 原始脏数据（2 条）：`('batter', '')`（空 POS，已跳过）；`('remonstrate', 'vern')`（拼写错误，规范化为 `'verb'`）。
- **硬不变量**：`lemma + POS` 等级**从未写入**任何 PWN/COW 义项的 `objective_level`（恒为 `null`）。

### 2.2 PWN 3.0 + COW v1.1（解析期即剥离 CC-CEDICT 拼音）

- PWN 3.0：`117,659` 个 synset、`155,287` 个 `(lemma, pos)` 词条、`147,306` 个唯一词元（卫星形容词 `s` 映射回 `a` 对齐）。
- COW v1.1：`46,189` 个 synset（`44,156` 个命中 PWN 3.0 偏移、`2,033` 个为中文特有/非 PWN 偏移如 `70100000+` 与 `x` 词性）；`105,175` 个 Sense；中文 `<Definition>` `6,501` 条、非 CJK `1,357` 条（注：A-1 报告统计为 `6,534 / 1,324`，差异来自是否以 CJK 汉字正则判定）；**`82,506` 个 `<Pronunciation>` 元素在解析期即时丢弃，内存与产物零保留**。
- COW 覆盖的 PWN 3.0 synset：`as_released` `44,131 / 117,659`（37.51%）；`quarantine_clean`（排除 `corrections_senses.tsv` 全部 `1,078` 条 `action=='add'` 拯救条目后）`43,831 / 117,659`（37.25%）。

### 2.3 Phase A 语料清洗与词元分母守恒

- 输入字幕：`3,811` 条（`39,032` 原始词次，三类题材：`drama_dialogue` / `podcast_interview` / `science_talk`）。
- 显式剔除非英语/非对白字幕 `7` 条：
  - 上游 MacRoman 法语乱码 `6` 条：`charade_1963:0005`、`0110`、`0336`、`0337`、`0339`、`0341`；
  - 制作署名尾行 `1` 条：`hubblecast_109:0020`（`"Transcribed by ESO; Translated by —"`）。
  - 注：`charade_1963:1178`（`"Jardin des Champs Elysees."`）为纯 ASCII 法语短语，未作自动剔除，已如实保留于限制披露中。
- 剩余 `38,977` 英文原始词次 → 展开缩略词 `1,336` 处（其中 `3` 处为单词形 `ma'am → madam`，净增 `+1,333` 词元，合计 `40,310` 展开词元）→ 跳过填充感叹词 `299`、基础虚词/粘着词/单字母 `21,690`、专有名词候选 `1,077`（句中大写占比 ≥80% 且不在 Layer 0，已修复多句字幕内句号/问号/感叹号后首词误判）→ 实际进入评估的实词词次：**`17,244`**（`299 + 21,690 + 1,077 + 17,244 = 40,310`）。

---

## 3. A2 / B1 / B2 / C1 四档 Tier-1 真实词次覆盖实测

**粗粒度同释归并规则（严苛 fail-closed，零模型）**：
- 若某词在待检 PWN synset 集合中存在**任意 1 个无 COW 中文释义的 synset**，直接判定**未全覆盖、拒绝归并**（防止未覆盖 synset 隐藏完全不同的主语义）。
- 仅去除长度为 ≥2 的词尾 `的/地/了` 并屏蔽通用单字虚动词/量词（如 `打/搞/弄/做/有/上/下`），避免跨义误并。
- 同时汇报两条规则：`+full`（`full_intersection`：所有 synset 交集非空，零传递漂移）与 `+exact`（`exact_shared`：共享精确核心短释构成单连通分量）。

### 3.1 主口径：`quarantine_clean`（剔除 1,078 条待隔离 `add`）

| 用户等级 | 已知（任一POS / 全POS） | 未知总词次（Layer-0 追踪 / OOV） | `cross_pos_safe` 严格单义 | `cross_pos_safe` +全交集(`+full`) | `cross_pos_safe` +连通(`+exact`) | 仅 Layer-0 词表分母 `+full` | Oracle-POS 上界 `+full` | 严格全POS分母(`all_pos`) `+full` | [诊断警示] 忽略缺覆盖 synset |
| :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **A2** | `12,180 / 8,966` | **`5,064`** (`3,717 / 1,347`) | **9.36%** (`474`) | **12.44%** (`630`) | **12.56%** (`636`) | 11.27% (`419/3,717`) | 14.23% (`529/3,717`) | 7.95% (`658/8,278`) | _33.73%_ |
| **B1** | `14,597 / 12,777` | **`2,647`** (`1,300 / 1,347`) | **11.11%** (`294`) | **14.85%** (`393`) | **15.04%** (`398`) | 14.00% (`182/1,300`) | 17.00% (`221/1,300`) | 8.91% (`398/4,467`) | _34.79%_ |
| **B2** | `15,701 / 15,543` | **`1,543`** (`196 / 1,347`) | **12.77%** (`197`) | **15.17%** (`234`) | **15.49%** (`239`) | 11.73% (`23/196`) | 12.24% (`24/196`) | 13.76% (`234/1,701`) | _32.02%_ |
| **C1** | `15,831 / 15,823` | **`1,413`** (`66 / 1,347`) | **13.30%** (`188`) | **15.78%** (`223`) | **16.07%** (`227`) | 18.18% (`12/66`) | 18.18% (`12/66`) | 15.69% (`223/1,421`) | _32.34%_ |

> **`as_released`（未排除 `1,078` 条 `add`）对照**：A2 `9.48% / 12.56% / 12.68%`（仅差 +0.12 pp）、B1 `11.30% / 15.04% / 15.22%`（+0.19 pp）、B2 `12.96% / 15.36% / 15.68%`（+0.19 pp）、C1 `13.52% / 15.99% / 16.28%`（+0.21 pp）。说明 1,078 条待隔离拯救义项对 Tier-1 覆盖率影响极小（≤0.22 pp），**Phase B 可无痛先行隔离**。  
> **警惕诊断列 `[diag]`**：若天真地只看「COW 有词条的 synset」而忽略未覆盖的 PWN synset，覆盖率会虚高至 **32.02%–34.79%**（约 **+17–21 pp** 幻觉），这正是 `mission`（1/5 只剩 `代表团`）等严重误导的根源。

### 3.2 分题材差异（`quarantine_clean`、`cross_pos_safe`）

| 等级 | `drama_dialogue`（严格单义 / +full / +exact） | `podcast_interview` | `science_talk` |
| :---: | :---: | :---: | :---: |
| **A2** | `7.02% / 8.80% / 8.92%` (`n=841`) | `9.55% / 11.98% / 12.11%` (`n=1,602`) | `10.00% / 13.89% / 14.00%` (`n=2,621`) |
| **B1** | `7.29% / 8.60% / 8.79%` (`n=535`) | `12.18% / 15.56% / 15.80%` (`n=829`) | `12.00% / 16.99% / 17.15%` (`n=1,283`) |
| **B2** | `8.87% / 9.95% / 10.22%` (`n=372`) | `16.20% / 18.31% / 18.78%` (`n=426`) | `12.75% / 15.97% / 16.24%` (`n=745`) |
| **C1** | `9.27% / 10.39% / 10.67%` (`n=356`) | `16.80% / 18.86% / 19.38%` (`n=387`) | `13.43% / 16.87% / 17.01%` (`n=670`) |

观察：**戏剧日常对话（`drama_dialogue`）覆盖率系统性最低**（9.1%–11.8%），显著低于播客与科普演讲（12.0%–19.4%），符合日常对话多用高频短多义词的语言规律。A2 高频同释归并成功样例包括：`environment`（2→1，`环境`，24 次）、`feedback`（2→1，`反馈`，15 次）、`climate`（2→1，`气候`，14 次）、`accelerate`（2→1，`加快/加速`，12 次）、`infrastructure`（2→1，`基础设施`，8 次）、`reliable`（3→1，`可靠/可信赖`，6 次）、`emerge`（5→1，`出现`，5 次）、`donation`（2→1，`捐赠/捐助`，4 次）。

---

## 4. 50 词高频 B1/B2 盲听抽检明细与三方对照

- **抽样规则（100% 确定性无挑词）**：从语料内所有最低 Layer-0 等级（含 `func`）严格为 `B1` 或 `B2` 的 `1,050` 个唯一词元（`3,521` 词次；`strict_monosemy=101`、`coarse_mergeable=34`、`polysemous=915`）中，按词频降序、词形字典序破平局，分层抽取 **`15 strict_monosemy + 15 coarse_mergeable + 20 polysemous = 50` 词**。完整纯频次 Top 50 诊断榜单已同步存入 [f3-phase-a2-metrics.json](f3-phase-a2-metrics.json)。
- **离线 Kaikki 对照合规声明**：50/50 个英文词条的 Kaikki JSONL 仅下载至 gitignored `build/f3_eval/offline_kaikki_ref/` 作人工/模型质量对照，**未向本报告或 JSON 写入任何 Kaikki 原文释义或翻译字符串**；JSON 仅记录词性义项数与古义标记计数等元数据。
- **待隔离 `add` 命中数**：`0 / 50`（全部 50 词在 `as_released` 与 `quarantine_clean` 下覆盖数完全一致）。

### 4.1 四组独立统计汇总（对比 ≥70% 过门线）

| 评测口径 | `direct_ok` | `minor_polish` | `fail` | **分层等权达标** | **50 词词次加权** (`n=876`) | **B1/B2 池词次加权估计** | `strict_monosemy` (/15) | `coarse_mergeable` (/15) | `polysemous` (/20) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **三方裁决（主口径，例句语境 + Kaikki 对照）** | 28 | 16 | 6 | **44/50 = 88.0%** | **641/876 = 73.2%** | **73.4%** | **15/15 (100.0%)** | **15/15 (100.0%)** | **14/20 (70.0%)** |
| **第三方盲评 A（`group/deepseek-group`）** | 38 | 6 | 6 | **44/50 = 88.0%** | **641/876 = 73.2%** | **73.4%** | 15/15 (100.0%) | 15/15 (100.0%) | 14/20 (70.0%) |
| **第三方盲评 B（`group/architect`）** | 31 | 14 | 5 | **45/50 = 90.0%** | **704/876 = 80.4%** | **82.0%** | 15/15 (100.0%) | 14/15 (93.3%) | 16/20 (80.0%) |
| **最严苛 synset 对齐下界**（`diverse` 及缺主 synset 的 `signal`/`capability`/`surface`/`theory` 均计 `fail`） | 28 | 11 | 11 | **39/50 = 78.0%** | **537/876 = 61.3%** | **55.5%** | 15/15 (100.0%) | 14/15 (93.3%) | 10/20 (50.0%) |

> **频率偏斜说明**：因分层抽样将 `coarse_mergeable` 拉低至 `freq=2`（而纯频次 Top 50 中 `44/50` 为多义词），按词次加权后达标率明显低于等权口径；严苛 synset 对齐加权值（`61.3%` / 池估计 `55.5%`）低于 70%，直观印证了高频多义词核心义项缺失是 Phase B 必须直面的核心风险。

### 4.2 50 词逐词明细表（COW v1.1 候选词来自宽松许可数据源）

| # | 词元 | 分桶 | 等级 | 频次 | COW/PWN | 归并/共享核心词 | COW 候选短释样例（≤3 义项） | 主裁决 | 盲评A / 盲评B | 严格口径 | 异常标记 | 评注 |
|---:|---|---|---|---:|:---:|---|---|---|---|---|---|---|
| 1 | `electron` | 单义 | B1 | 33 | 1/1 | `strict_monosemy` | 电子 | `direct_ok` | ok / ok | ok | — | 电子精确对应负电荷粒子；Kaikki 亦以粒子为核心义（含 1 古义）。 |
| 2 | `interact` | 单义 | B1 | 13 | 1/1 | `strict_monosemy` | 交互作用, 互相影响 | `minor_polish` | pol / pol | pol | `grammar_awkward` | 交互作用/互相影响准确但偏书面；语境宜精炼为互动。 |
| 3 | `complexity` | 单义 | B2 | 11 | 1/1 | `strict_monosemy` | 复杂度, 繁琐 | `minor_polish` | pol / pol | pol | `archaic_or_register` | 复杂度可用，但含贬义繁琐，且 complexity science 宜作复杂性。 |
| 4 | `solar` | 单义 | B2 | 11 | 1/1 | `strict_monosemy` | 太阳的, 太阳 | `direct_ok` | ok / pol | ok | — | 太阳的精确对应 solar system；须选带「的」形容词形式。 |
| 5 | `microscope` | 单义 | B2 | 10 | 1/1 | `strict_monosemy` | 显微镜 | `direct_ok` | ok / ok | ok | — | 显微镜精确匹配（Kaikki 含罕用动词义）。 |
| 6 | `concept` | 单义 | B1 | 8 | 1/1 | `strict_monosemy` | 概念, 观念, 设想 | `direct_ok` | ok / ok | ok | — | 概念精确自然，覆盖 concept art 语境。 |
| 7 | `ant` | 单义 | B1 | 7 | 1/1 | `strict_monosemy` | 蚂蚁 | `direct_ok` | ok / ok | ok | — | 蚂蚁精确自然。 |
| 8 | `incredible` | 单义 | B1 | 6 | 1/1 | `strict_monosemy` | 难以置信, 不可思议 | `direct_ok` | ok / pol | ok | — | 难以置信/不可思议覆盖核心义；口语赞叹可补惊人/了不起。 |
| 9 | `obviously` | 单义 | B1 | 6 | 1/1 | `strict_monosemy` | 清楚, 明明, 显然, 明显 | `direct_ok` | ok / ok | ok | — | 显然/明显自然准确。 |
| 10 | `specifically` | 单义 | B2 | 6 | 1/1 | `strict_monosemy` | 专门, 专 | `minor_polish` | pol / ok | pol | `grammar_awkward` | 专门/专偏窄；例句语篇副词宜润色为具体来说/特别是。 |
| 11 | `artist` | 单义 | B1 | 5 | 1/1 | `strict_monosemy` | 艺术家, 画家, 美术家, 工艺师 | `direct_ok` | ok / ok | ok | — | 艺术家精确自然。 |
| 12 | `awesome` | 单义 | B1 | 5 | 1/1 | `strict_monosemy` | 敬畏, 令人惊异, 惊艳 | `minor_polish` | ok / pol | pol | `archaic_or_register` | 惊艳/令人惊异可用，但并列词敬畏偏古旧，口语宜作超棒/了不起。 |
| 13 | `consumer` | 单义 | B1 | 5 | 1/1 | `strict_monosemy` | 消费者 | `direct_ok` | ok / ok | ok | — | 消费者精确自然。 |
| 14 | `huge` | 单义 | B1 | 5 | 1/1 | `strict_monosemy` | 极大, 巨大, 庞大, 极广大 | `direct_ok` | ok / ok | ok | `archaic_or_register` | 巨大精确；次要词极广大略陈旧，Phase B 择主词时剥离。 |
| 15 | `inspirational` | 单义 | B2 | 5 | 1/1 | `strict_monosemy` | 带有灵感的, 给予灵感的 | `minor_polish` | pol / pol | pol | `grammar_awkward` | 偏翻译腔；自然短释宜润色为鼓舞人心的。 |
| 16 | `environment` | 同释 | B2 | 24 | 2/2 | `环境` | 环境 / 环境, 四周, 周围 | `direct_ok` | ok / ok | ok | — | 2 synset 均归并至环境，精确自然。 |
| 17 | `feedback` | 同释 | B2 | 15 | 2/2 | `反馈` | 回授, 反馈 / 反应, 回复, 反馈 | `direct_ok` | ok / ok | ok | `specialist_noise` | 2 synset 归并至反馈；次要词回授属控制论术语，可剔除。 |
| 18 | `climate` | 同释 | B1 | 14 | 2/2 | `气候` | 风土, 气候 / 气候 | `direct_ok` | ok / ok | ok | `archaic_or_register` | 2 synset 归并至气候；次要词风土偏旧，择主词气候精确。 |
| 19 | `technological` | 同释 | B1 | 8 | 2/2 | `技术上` | 技术, 技术的, 技术上 / 科技, 科技的 | `minor_polish` | ok / pol | pol | `grammar_awkward` | 共享交集词为副词状技术上；须择用技术的/科技的。 |
| 20 | `reliable` | 同释 | B1 | 6 | 3/3 | `可信赖/可靠` | 可靠, 可信赖, 可信 | `direct_ok` | ok / ok | ok | — | 3 synset 均归并至可靠/可信赖，精确自然。 |
| 21 | `colleague` | 同释 | B2 | 5 | 2/2 | `同行` | 同僚, 同事, 同行 / 同行 | `minor_polish` | ok / pol | pol | `pos_or_lemma_collision` | 共享交集词同行，例句宜选同事（仅存在于 09936215-n）。 |
| 22 | `emerge` | 同释 | B1 | 5 | 5/5 | `出现` | 浮现, 显现, 出现 | `direct_ok` | ok / ok | ok | — | 5 synset 均归并至出现，覆盖 emerging paradigm。 |
| 23 | `donation` | 同释 | B2 | 4 | 2/2 | `捐赠/捐助/捐献/贡献` | 捐赠, 捐助, 捐献, 贡献 | `direct_ok` | ok / ok | ok | — | 2 synset 均归并至捐赠/捐助，精确自然。 |
| 24 | `constantly` | 同释 | B1 | 3 | 2/2 | `无时无刻` | 无不, 无时无刻 / 陆续, 无时无刻 | `minor_polish` | pol / pol | pol | `grammar_awkward, archaic_or_register` | **语法陷阱**：无时无刻单用不合语法（需配「不」），须润色为不断/一直。 |
| 25 | `diverse` | 同释 | B1 | 3 | 2/2 | `不一样` | 各种各样, 各式各样 / 不同, 不一样 | `minor_polish` | ok / fail | **fail** | `grammar_awkward` | 词条含各种各样可用，但共享交集词不一样失焦（严苛口径计 fail）。 |
| 26 | `agenda` | 同释 | B1 | 2 | 2/2 | `议程` | 议程, 时间表 / 议程, 应办事项 | `direct_ok` | ok / ok | ok | — | 2 synset 均归并至议程，精确自然。 |
| 27 | `crucial` | 同释 | B2 | 2 | 3/3 | `至关重要` | 至关重要 / 决定性的 | `direct_ok` | ok / ok | ok | — | 3 synset 均归并至至关重要，精确自然。 |
| 28 | `dozen` | 同释 | B1 | 2 | 2/2 | `十二` | 十二 / 十二, 打 | `minor_polish` | ok / pol | pol | `pos_or_lemma_collision` | 共享交集词十二；例句 a dozen men 宜润色为一打/十几个。 |
| 29 | `environmental` | 同释 | B1 | 2 | 2/2 | `环境/有关环境` | 环境的, 周围, 环境 | `direct_ok` | ok / ok | ok | — | 2 synset 均归并至环境/环境的，精确自然。 |
| 30 | `evolution` | 同释 | B2 | 2 | 2/2 | `演变/进化` | 发展, 进化, 演变 | `direct_ok` | ok / ok | ok | — | 2 synset 均归并至演变/进化，精确覆盖网络演变。 |
| 31 | `network` | 多义 | B1 | 71 | 2/6 | — | 网络 / 广播网 | `direct_ok` | ok / ok | ok | `missing_core_sense` | 网络精确覆盖通信网络例句；另 4 个 synset 缺失。 |
| 32 | `mission` | 多义 | B1 | 70 | 1/5 | — | 代表团, 代理人, 代表 | **`fail`** | **fail / fail** | **fail** | `missing_core_sense` | **严重缺失**：仅余代表团；Artemis 核心义任务/使命缺失。 |
| 33 | `data` | 多义 | B2 | 44 | **0/1** | — | （空） | **`fail`** | **fail / fail** | **fail** | `missing_all` | data 与 datum 均 0 覆盖，须第一方补写。 |
| 34 | `scan` | 多义 | B1,B2 | 44 | 3/9 | — | 扫描 / 略读 / 放眼 | **`fail`** | **fail / ok** | **fail** | `pos_or_lemma_collision, missing_core_sense` | 例句 SCaN 为 NASA 缩写且缺名词扫描图；动词扫描本身准确。 |
| 35 | `beam` | 多义 | B2 | 37 | 6/13 | — | 横梁 / 光束, 射线 / 平衡木 | **`fail`** | **fail / fail** | **fail** | `missing_core_sense` | 11428379-n 电磁/电子束缺失（6/13 覆盖）。 |
| 36 | `element` | 多义 | B1 | 34 | 5/7 | — | 元素 / 部件, 元件 / 化学元素 | `direct_ok` | ok / ok | ok | `archaic_or_register, specialist_noise` | 主义精确；次要义项含古义**四行**及偏门词**形状的母线**。 |
| 37 | `interaction` | 多义 | B1 | 30 | 1/2 | — | 相互作用 | `minor_polish` | pol / ok | pol | `grammar_awkward` | 相互作用准确，人际交流宜作互动；物理义 11516113-n 缺失。 |
| 38 | `signal` | 多义 | B1,C1 | 30 | 1/6 | — | 信号 | `minor_polish` | ok / pol | **fail** | `missing_core_sense` | 电子/GPS 信号 11447319-n 缺失，仅覆手势义项（中文同形可用）。 |
| 39 | `able` | 多义 | B1 | 29 | 4/4 | — | 有能力的, 能 / 有技能的 / 能够 | `direct_ok` | ok / ok | ok | — | 4/4 全覆盖，精确自然。 |
| 40 | `project` | 多义 | B2 | 29 | 6/14 | — | 项目, 方案 / 伸出 / 投影 | `minor_polish` | ok / ok | pol | `mistranslation` | 名词项目精确；但次要动词 `01632897-v` **误译为弹射**、`01638368-v` 译算。 |
| 41 | `complex` | 多义 | B1 | 28 | 3/5 | — | 复杂的 / 配位化合物 / 建筑群 | `direct_ok` | ok / ok | ok | — | 复杂的精确覆盖例句（缺心理情结义项）。 |
| 42 | `term` | 多义 | B1 | 28 | 5/8 | — | 词, 术语 / 期限 / 条款, 条件 | `direct_ok` | ok / ok | ok | `specialist_noise` | 术语/词精确；次要义足月偏窄，缺学期义项。 |
| 43 | `capability` | 多义 | B2 | 27 | 1/3 | — | 本领, 容量, 能力, 性能 | `minor_polish` | ok / pol | **fail** | `missing_core_sense` | 两个通用能力 synset 缺失，仅覆 14530836-n。 |
| 44 | `surface` | 多义 | B1 | 25 | 6/10 | — | 表面的 / 皮 / 面, 表面 | `minor_polish` | ok / pol | **fail** | `missing_core_sense, grammar_awkward` | 地表/海面义 09451517-n 缺失，04362025-n 仅译皮。 |
| 45 | `means` | 多义 | B2 | 22 | 3/3 | — | 方法, 手段 / 大量的资产 | **`fail`** | **fail / ok** | **fail** | `pos_or_lemma_collision, missing_core_sense` | 例句为动词 `mean` 三单（意味着）；名词手段/方法 3/3 本身准确。 |
| 46 | `organization` | 多义 | B1 | 21 | 4/7 | — | 组织, 团体, 机构 / 组织 | `direct_ok` | ok / ok | ok | — | 组织/机构精确覆盖例句（次要义立项偏狭）。 |
| 47 | `current` | 多义 | B1 | 19 | 2/4 | — | 当前的, 最近的 / 电流 | `direct_ok` | ok / ok | ok | `missing_core_sense` | 当前的精确；缺水流/气流与潮流义项。 |
| 48 | `theory` | 多义 | B1 | 19 | 1/3 | — | 理论, 假说, 论 | `minor_polish` | ok / pol | **fail** | `missing_core_sense` | 科学实证理论 05989479-n 缺失，仅覆假说义 05888929-n。 |
| 49 | `sort` | 多义 | B1,B2 | 18 | 3/6 | — | 类, 种类, 类型 / 排序 | `direct_ok` | ok / ok | ok | `missing_core_sense` | 种类/类精确；缺动词分类义项。 |
| 50 | `working` | 多义 | B1 | 18 | **0/6** | — | （空） | **`fail`** | **fail / fail** | **fail** | `missing_all, pos_or_lemma_collision` | COW 0/6 全缺，且例句实为 A1 动词 `work` 的 `-ing` 形式。 |

### 4.3 异常污染核查结论（标记计数）

- `missing_core_sense`：**11** 次、`missing_all`：**2** 次（`data`、`working`）——**多义词核心义项缺失是首要风险**。
- `grammar_awkward`：**8** 次（以 `constantly` 单用 `无时无刻`、`inspirational` 翻译腔、`diverse` 弱共享词 `不一样` 为代表）。
- `archaic_or_register`：**6** 次（主要位于**次要并列词/义项**：`awesome` `敬畏`、`huge` `极广大`、`climate` `风土`、`element` `四行`、`constantly` `无不/陆续`、`complexity` `繁琐`）。
- `pos_or_lemma_collision`：**5** 次（`SCaN` 缩写、`means` 动名同形、`working` 分词碰撞、`colleague` `同行/同事`、`dozen` `十二/一打`）。
- `specialist_noise`：**3** 次（`feedback` `回授`、`element` `形状的母线`、`term` `足月`）。
- `mistranslation`：**1** 次（仅在 `project` 的次要动词 synset `01632897-v` 发现明确误译 `弹射`，`01638368-v` 译 `算` 偏生硬）。
- **结论**：未发现全局系统性错译或大面积古义淹没主义项；但**绝不可绕过 Phase B 人工审校直接将原始 COW 词条上屏**（尤其必须处理 `无时无刻`、`弹射`、`不一样` 等瑕疵及高频核心义缺口）。

---

## 5. 上游许可证 / 署名 / 隔离核对清单（供 F3-04 人工签核）

| 上游源 / 证据文件 | 版本 / 哈希（本检出） | 许可证 / 隔离要求 | 状态 |
| :--- | :--- | :--- | :---: |
| `pwn-3.0` (`WNdb-3.0.tar.gz`) | `3.0` / SHA-256 `658b1ba1...46dc8` | Princeton WordNet 3.0 License（宽松商用，保留完整免责与标题声明，不得用于宣传背书） | `[x]` 已核 |
| `cow-1.1` (`cow-1.1.tar.xz`) | `v1.1` (`75d76e52`) / `93e9357d...f241e` | WordNet 宽松许可（Bond & Wang 版权与免责）；接受构建期受检 LLM 清洗；**`82,506` 条 CC-CEDICT `<Pronunciation>` 解析期全剥离**；**`1,078` 条 `corrections/senses.tsv` `action=='add'` 拯救条目待 F3-04 隔离复核** | `[x]` 自动核 / `[ ]` F3-04 复核 1,078 条 |
| `cefrj-vocabulary-profile-1.5` | `1.5` (`d4e45b75`) / `b0dd3c63...ae498` | 免费商用需署名 `© Tono Laboratory, TUFS`；仅第 0 层 `lemma + POS`，严禁写入义项 `objective_level` | `[x]` 已核 |
| `octanove-vocabulary-profile-c1c2-1.0` | `1.0` (`d4e45b75`) / `18c33a40...7b380` | `CC-BY-SA-4.0`；**物理隔离于 `isolated_cc_by_sa/octanove/` 独立数据文件**，不入短释库与源码 | `[x]` 已核 |
| Kaikki 离线对照 (`build/f3_eval/offline_kaikki_ref/`) | 50 词临时拉取（gitignored） | 仅本次离线 50 词对照；**零原文写入 Git、短释库或运行期** | `[x]` 已核 |
| `tool/f3_eval/NOTICE` | SHA-256 `8ff31c9f...3563` | `notice_gen --check` 零漂移 | `[x]` 已核 |
| `tool/f3_eval/corpus/CORPUS_NOTICE.md` | SHA-256 `71537385...02e3` | 25 个 PD / CC BY 3.0 / CC BY 4.0 语料署名完整 | `[x]` 已核 |
| `tool/f3_eval/config/upstream_sources.json` | SHA-256 `75c40ad2...9152` | 四源白名单锁定（注：Windows CRLF 检出哈希，内容与 A-1 锁定一致） | `[x]` 已核 |
| `tool/f3_eval/config/compliance_policy.json` | SHA-256 `dd16410a...a576` | 禁源策略 + 旧 `en_core_dict.sqlite` 基线哈希钉死 | `[x]` 已核 |
| `tool/f3_eval/corpus/phase_a_corpus.jsonl` | SHA-256 `44d42117...dd4` | 与 `stage295_blind_gold` 零交集（硬碰撞 `0` / 5-gram `0`） | `[x]` 已核 |
| `tool/f3_eval/config/phase_a2_adjudication.json` | SHA-256 `5053e7f8...7911` | 50 词预审裁决配置文件（零 Kaikki 原文，支持 `phase_a2 report` 一键复现） | `[x]` 已核 |

### F3-04 人工签核待确认项（本票不代签）

- [ ] 人工复核并签核 50 词表中的边界项（重点：`constantly`、`diverse`、`awesome`、`inspirational`、`mission`、`beam`、`signal`、`project`、`data`、`working`）。
- [ ] 确认接受 Phase A ≥70% 质量门结论，并决定 Phase B 是否按「第一方补写高频缺口 + 人工剪枝古/僻 synset」路径冲刺 ≥40% Tier-1 覆盖率，或直接评估 Phase C / 保留留白形态。
- [ ] 核准 `corrections/senses.tsv` 中 `1,078` 条拯救 `add` 义项的处理口径（默认全部排除或逐条合规复核）。
- [ ] 复核全部 4 源许可声明与 Octanove 独立 CC BY-SA 4.0 隔离边界。

---

## 6. 一键复跑命令与已知限制

```powershell
$env:PYTHONPATH = "tool/f3_eval"

# 1. 运行全部 Phase A-1 + A-2 单元测试（含真实上游压缩包端到端校验）
py -3.12 -m unittest discover -s tool/f3_eval/tests -v

# 2. 一键复跑 Phase A-2 原始覆盖率与 50 词确定性抽样，或复现完整裁决 metrics JSON
py -3.12 -m f3_eval.phase_a2 run --output build/f3_eval/phase_a2_report.json
py -3.12 -m f3_eval.phase_a2 report --output docs/qa/f3-phase-a2-metrics.json
# （可选：附带仅统计计数的本地 gitignored 离线参考目录元数据）
# py -3.12 -m f3_eval.phase_a2 report --offline-ref-dir build/f3_eval/offline_kaikki_ref --output docs/qa/f3-phase-a2-metrics.json

# 3. 复跑 Phase A-1 合规/隔离/零交集审计与 NOTICE 校验
py -3.12 -m f3_eval.harness run --require-upstream-files --blind-gold-git-ref 69582ea --output build/f3_eval/phase_a1_report.json
py -3.12 -m f3_eval.notice_gen --check

# 4. 全仓四层架构 AST 守卫
dart run tool/check_architecture.dart
```

**已知评测方法限制（透明披露）**：
1. 零模型 Phase A 不使用神经网络 POS 标注器或 NER；同形异词性（如 `means` 动词/名词、`working` 分词/形容词）及专有缩写（`SCaN`）会同时产生小幅覆盖低估与抽检碰撞；为此报告同步提供 `cross_pos_safe` 下界与 `unknown_layer0_pos_oracle` 上界。
2. 语料继承 A-1 已知特征：`drama_dialogue` 以经典 PD 影片 *Charade* (1963) 为主（现代美剧受版权限制），`nasa_hwhap_ep425` 占 ~21.6% 词次（科技/航天术语偏高，导致 `electron`/`microscope`/`beam`/`mission` 频次偏高），`charade_1963:1178` 含 ASCII 法语短语。
3. 50 词抽检中「第三方盲评」为两个互补独立大模型在无锚点提示词下的交叉盲评，用于预审佐证；最终定案须以 **F3-04 人工签核**为准。
