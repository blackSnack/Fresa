# F3-03 (Phase B-1) 黄金集封存、粗粒度归并规则与帕累托 4,600 待审预筛报告

- **Issue**: [#162](https://github.com/blackSnack/Fresa/issues/162)（`F3-03: Phase B-1 — 全新不重合 ≥300 处黄金集封存、粗粒度归并规则与帕累托 3k–5k 预筛`）
- **Parent Spec**: [#140](https://github.com/blackSnack/Fresa/issues/140)（决策来源 [#136](https://github.com/blackSnack/Fresa/issues/136) §3）
- **基线提交**: `origin/master` (`ed4e967b650ac6cb10a2dc4f08b737b72b1f00aa`，包含 `#160`/PR #175 与 `#161`/PR #178)
- **状态**: **`PREPARATION_COMPLETE_PENDING_F3_04_HUMAN_SIGN_OFF`**（本票仅交付防泄漏准备产物与工具链，**未**修改 `apps/`、`packages/` 或任何 F1/F2 生产代码，**未**发布词库，**不**代替 [#163](https://github.com/blackSnack/Fresa/issues/163) 人工签核，**不**启动 `#164`/`#165` 后续票据）

---

## 1. Stage-Gate 门控核定与保留的 Phase A-2 全部风险

### 1.1 门控核定依据
- `#162` 原票明确依赖为 `blocked_by: #161`（已合并关闭，`ed4e967`）；Stage-Gate 条款为「仅在 F3-02 Phase A 达标（≥70% 且无系统性污染）后启动」。
- 在 GitHub 原生依赖图中，`#163`（人工审校与签核）**反过来** `blocked_by: #162`，`#164` `blocked_by: #163`。因此完成 `#162` 准备工作是进入 `#163` 人工签核的前置输入，不构成越权签核。
- `#161`（[f3-phase-a2-go-no-go-report.md](f3-phase-a2-go-no-go-report.md)）报告主裁决分层等权 **44/50 = 88.0%**（盲评 A 88.0%、盲评 B 90.0%、严苛 synset 对齐下界 **78.0%**），无全局系统性错译或古义淹没主义项，合规/隔离/82,506 拼音剥离全绿。

### 1.2 如实保留的 Phase A-2 风险（严禁淡化或跳过）

| 风险项 | Phase A-2 实测值 | Phase B-1 处置方式 |
| :--- | :--- | :--- |
| **严格词次加权落差** | 50 词裁决词次加权 **641/876 = 73.2%**；严苛 synset 对齐加权 **537/876 = 61.3% < 70%**；B1/B2 池词次加权估计 **73.4% / 55.5%** | 原样保留；所有待审条目均强制标记 `UNREVIEWED_PRESCREEN_DO_NOT_SHIP`，禁止未审直出 |
| **Tier-1 覆盖率结构缺口** | 纯未改版 COW v1.1 + 严苛 fail-closed 仅 **12.44%–15.78%**（`all_pos` 最严分母 A2 **7.95%**），低于 Phase B **≥40%** 目标 **24–28 pp** | 帕累托预筛包显式暴露 **2,231** 条 `uncovered_needs_authoring` 缺口与有短释子集覆盖率（`70.73%` PWN 可索引 / `66.98%` 含 OOV），供 `#163` 人工决策补写/剪枝路径 |
| **COW `corrections/senses.tsv` 拯救条目** | `1,078` 条 `action == "add"`（源自 BOW/SEW/Wiktionary） | Phase B-1 全链路强制 `quarantine_clean = true` 排除（预筛包内排除影响 **30** 条并打标 `rescued_add_excluded`），留待 `#163` 裁定 |
| **CC-CEDICT 拼音剥离** | `82,506` 条 `<Pronunciation>` | 解析期全部剥离（`retained = 0`），硬断言拦截任何 `pinyin`/`pronunciation` 键；同形异音词改标 `known_homograph_high_risk` |
| **局部错译/古义/语域瑕疵** | 如 `project` 误译 `弹射`、`constantly` `无时无刻`、`diverse` `不一样` | 所有多义项与高风险项均标 `high_risk_review`，不代替人工审校 |

---

## 2. 交付产物与 SHA-256 封存清单

| 交付物 | 路径 | SHA-256 | 关键指标 / 状态 |
| :--- | :--- | :--- | :--- |
| **全新封存黄金集** | [`tool/f3_eval/corpus/phase_b_golden_set.jsonl`](../../tool/f3_eval/corpus/phase_b_golden_set.jsonl) | `a59f09a10076bf571d6ff3062fb72401c444b8b8ab5cfa1de444d40803c93efc` | **360 处**真实盲听出现位置（≥300），`PENDING_F3_04_HUMAN_REVIEW` |
| **黄金集封存清单** | [`tool/f3_eval/config/phase_b_golden_seal.json`](../../tool/f3_eval/config/phase_b_golden_seal.json) | 见 `git` 提交哈希 | 锁定黄金集、源表、调优集、Phase A、`stage295` 排重集与归并规则 SHA-256 |
| **黄金集源与署名** | [`phase_b_golden_sources.json`](../../tool/f3_eval/config/phase_b_golden_sources.json) / [`PHASE_B_GOLDEN_NOTICE.md`](../../tool/f3_eval/corpus/PHASE_B_GOLDEN_NOTICE.md) | — | **8 个** PD / CC BY 3.0 源（原始池 7,929 cues / 63,740 tokens） |
| **独立调优集** | [`phase_b_tuning_corpus.jsonl`](../../tool/f3_eval/corpus/phase_b_tuning_corpus.jsonl) / [`PHASE_B_TUNING_NOTICE.md`](../../tool/f3_eval/corpus/PHASE_B_TUNING_NOTICE.md) | — | **7 个** PD / CC BY 3.0 源（2,460 cues / 20,953 tokens），供帕累托排序及未来 Phase C 阈值调优 |
| **`CoarseSense` 规则规范** | [`f3-coarse-sense-rules.md`](f3-coarse-sense-rules.md) / [`coarse_sense_rules.json`](../../tool/f3_eval/config/coarse_sense_rules.json) | `7ab15b6ad9e3f4d2af8395e5ca664f4d6b77bbf4d6ad0379426699a28e7e8bf6` | `cs-v1`，含 POS 感知规范化、`lex_filenum` 域保护、禁止传递链、14 对真实防误并回归断言 |
| **帕累托 4,600 待审包** | [`tool/f3_eval/artifacts/pareto_candidates.jsonl`](../../tool/f3_eval/artifacts/pareto_candidates.jsonl) | `87d47328763b6d520d853d84d3065d7ac20e43dc4d259704831f08914937de22` | **4,600 条**（3k–5k 区间，`4,845,829` B），`1,214` 唯一词元，完整覆盖头部 80%（PWN 可索引口径 **82.59%**），`UNREVIEWED_PRESCREEN_DO_NOT_SHIP` |
| **帕累托清单** | [`tool/f3_eval/artifacts/pareto_manifest.json`](../../tool/f3_eval/artifacts/pareto_manifest.json) | — | `golden_set_touched = false`，`shipping_approved = false` |
| **200 条盲抽工作表** | [`tool/f3_eval/artifacts/blind_audit_200_sheet.jsonl`](../../tool/f3_eval/artifacts/blind_audit_200_sheet.jsonl) | `8de21dbd4a2b601ba9249d9525c14801c40c322dee5e779b4785601e86bf4248` | `seed = 20261225`，从 `2,369` 条有中文初稿条目中抽样（**200/200 非空**），剥离全部提示字段 |
| **200 条盲抽封存密钥** | [`tool/f3_eval/artifacts/blind_audit_200_key.json`](../../tool/f3_eval/artifacts/blind_audit_200_key.json) | — | `human_review_completed = false`，含二项分布置信上界披露 |

---

## 3. 黄金集分布与三向零交集证明

### 3.1 分类与题材分布（360 处，跨 8 源 / 3 题材）

| 类别 | 数量 | `expected_action` | 标为高风险人工复核 |
| :--- | ---: | :--- | :---: |
| `regular` | 60 | `show_gloss` | 否 |
| `inflected`（保留解析后的原形词元 `lemma_hint`） | 55 | `show_gloss` | 否 |
| `polysemous` | 75 | `show_gloss` | **是** |
| `homograph` | 65 | `show_gloss` | **是** |
| `must_reject_filler`（含 `hmm`/`uh`/`um`/`eh`/`huh`/`mm`） | 35 | `must_reject` | **是** |
| `must_reject_proper_noun` | 40 | `must_reject` | **是** |
| `must_reject_abbreviation`（严格大写缩略或带点称谓） | 30 | `must_reject` | **是** |
| **合计** | **360** | — | **245 处待 `#163` 高风险复核** |

- **题材覆盖**：`drama_dialogue` `141`、`podcast_interview` `114`、`science_talk` `105`（`His Girl Friday 1940` 82、`Computing Responsibly PQC` 62、`Leahy Vietnam Forum` 54、`NIST PQC Leap` 43、`WH Press Briefing 2010` 43、`Sherlock Holmes 1943` 30、`The Stranger 1946` 29、`Obama-Attenborough Interview` 17）。
- **质量加固**：已拦截全部全大写说话人标签（如 `POTTER:`）与未出现在 Layer 0 的首字母大写专有名词（如 `Python`、`Earl`、`Bruce`、`Butch`、`Mara`），并确保 `inflected` 词元解析回基础原形（如 `discovered` → `discover`、`needs` → `need`、`creates` → `create`、`depending` → `depend`）。
- **已排除 CC BY-SA 陷阱源**：`Cosmos Laundromat`（CC BY-SA 3.0）、`AbelRamirezInterview`（CC BY-SA 4.0）、`Trond Helge Torsvik-VPRO`（CC BY-SA 3.0 nl）、`Free software for freedom`（CC BY-SA 3.0）在许可校验阶段已拒绝。
- **发布方血缘透明披露**：`nist_pqc_leap` 与 `computing_responsibly_pqc` 来自 IBM Research 后量子密码演讲（与 Phase A 的 `quantum_utility` 为不同视频、不同主题与不同 TimedText revid，经自动校验零文本/URL/ID 重合）。

### 3.2 自动化零重合校验（`golden_isolation verify --blind-gold-git-ref 69582ea`）

| 对照集 | `source_id` / `source_url` 重合 | `source_text` | `exact_cue` | `normalized_cue` | `normalized_8gram`（含跨 cue 流） | 结论 |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **F2-06 旧 144 题（含 `train`/`tune`/`heldout` 3 切分 + 在线 `69582ea` 交叉）** | N/A | **0** | **0** | **0** | **0** | **PASS** |
| **Phase A 语料（25 源 / 3,811 cues）** | **0 / 0** | **0** | **0** | **0** | **0** | **PASS** |
| **Phase B 独立调优集（7 源 / 2,460 cues）** | **0 / 0** | **0** | **0** | **0** | **0** | **PASS** |

- 完整性检查：`span_mismatch_count = 0`、`duplicate_id_count = 0`、`disallowed_licenses = []`、`missing_categories = []`、`seal_hash_matches = true`。

---

## 4. 帕累托 4,600 待审包统计与 200 条盲抽统计效能披露

### 4.1 帕累托预筛分布（仅消费 Phase A + Phase B 调优集，零接触黄金集）

- 候选总池：`9,018` 个 `CoarseSense`；选取 **`4,600`** 条（`1,214` 唯一词元），**100% 囊括头部 80% 词元（`1,043` 词元、`4,429` 条 CoarseSense）且不挤占任何高频词**，其余 `171` 条为紧随其后的 Tier-1 单义/同释补充项。
- **双口径与有初稿子集透明披露**：
  - PWN 可索引 A2 未知生词次分母（`7,225` 词次）：全部选入词元覆盖 **`5,967 / 7,225 = 82.59%`**；仅计含 ≥1 条 COW 中文初稿的词元覆盖 **`5,110 / 7,225 = 70.73%`**。
  - 含 OOV（`404` 词次不在 PWN 3.0）全量分母（`7,629` 词次）：全部选入词元覆盖 **`5,967 / 7,629 = 78.21%`**；仅计含 COW 中文初稿词元覆盖 **`5,110 / 7,629 = 66.98%`**。
- **分桶分布**：
  - `tier1_strict_monosemy`：**286**
  - `tier1_coarse_merged`：**16**（`cs-v1` 刻意保守，近义微细归并留待 `#163` 人工审定）
  - `polysemous_cow_covered`：**2,067**
  - `uncovered_needs_authoring`：**2,231**（明确暴露需要第一方原创补写的高频缺口）
- **风险标记**：`cross_pos_homograph` `2,313`、`needs_first_party_authoring` `2,231`、`high_risk_review` `2,107`、`sibling_uncovered_gap` `1,757`、`secondary_gloss_check` `807`、`known_homograph_high_risk` `61`、`rescued_add_excluded` `30`。
- **拆分原因诊断（全池 `9,018` 统计）**：`uncovered_synset` `4,190`、`sibling_uncovered_synset` `3,010`、`lex_filenum_mismatch` `2,470`、`no_shared_core_gloss` `1,420`、`transitive_chain_blocked` `30`、`stopword_only_overlap` `12`。
- **合规硬断言**：`pronunciations_stripped = 82,506`（`retained = 0`）、`rescued_add_included_count = 0`、`sense_level_objective_level_populated = false`、`f3_eval.harness --gloss-db-dir tool/f3_eval/artifacts` **`finding_count = 0`**、`overall_passed = true`。

### 4.2 200 条随机盲抽表与二项置信上界说明

- **抽样池与分桶样本数**（`seed = 20261225`，默认 `glossed_only = true` 从 `2,369` 条含 COW 初稿条目中无放回均匀抽样，排除 `2,231` 条空缺项，确保 **`200/200`** 均有可审中文初稿；随机乱序不透明 ID `BA-001`..`BA-200`）：`polysemous_cow_covered` `175`、`tier1_strict_monosemy` `25`。
- **与黄金集词元交集透明披露**：盲抽表与黄金集正向词元有 **`4`** 个词元重合（源自各自独立语料自然高频词），建议 `#163` 人工审校时**先独立完成 200 条盲抽签核，再独立复核黄金集高风险项**（或安排双人分角色审校）。
- **统计效能透明披露（避免过度解读点估计）**：
  - 按 `#136`/`#163` 约定，点估计错率门槛为 **≤1%（≤2/200，且 `must_reject_leak` 强制 = 0）**。
  - 若严格按单侧 95% Clopper-Pearson 置信上界核算：`0/200` → **`1.49%`**、`1/200` → **`2.35%`**、`2/200` → **`3.11%`**（即 `n=200` 只能验证点估计 ≤1%，不能在 95% 置信度下证明真实总体错率 ≤1%）；是否追加抽检样本量由 `#163` 人工审校决策。

---

## 5. 一键复跑命令

```powershell
$env:PYTHONPATH = "tool/f3_eval"

# 1. 全部 F3 单测（含 Phase A-1/A-2 + Phase B-1 归并/隔离/帕累托/盲抽/提交产物一致性）
py -3.12 -m unittest discover -s tool/f3_eval/tests -v

# 2. 校验黄金集 SHA-256 封存与三向零重合（含在线 git ref 69582ea）
py -3.12 -m f3_eval.golden_isolation verify --blind-gold-git-ref 69582ea

# 3. 复建帕累托 4,600 待审包与 200 条全有初稿盲抽表（仅开发集，零接触黄金集）
py -3.12 -m f3_eval.pareto_prescreen --target-count 4600
py -3.12 -m f3_eval.blind_audit_200 sample

# 4. 许可证/物理隔离/零 CC BY-SA/零拼音扫描（含 artifacts 目录深度扫描）
py -3.12 -m f3_eval.harness run --require-upstream-files --blind-gold-git-ref 69582ea --gloss-db-dir tool/f3_eval/artifacts
py -3.12 -m f3_eval.notice_gen --check

# 5. 全仓四层架构 AST 守卫
dart run tool/check_architecture.dart
```

---

## 6. 留待 F3-04 (#163) 人工签核项（本票不代签）

- [ ] 复核上游 4 源许可与 `1,078` 条 `corrections/senses.tsv` `add` 拯救条目处理策略。
- [ ] 完成 4,600 条帕累托高频 `CoarseSense` 人工审校与缺口项（`2,231` 条）第一方原创补写，并评估是否人工归并近义微细拆分项（特别核查 Phase A-2 提示的低覆盖风险：若要达 Phase B ≥40% Tier-1 覆盖目标，需明确补写/剪枝策略）。
- [ ] 独立完成 `blind_audit_200_sheet.jsonl` 盲审并使用 `py -3.12 -m f3_eval.blind_audit_200 score --sheet <已填表>` 核算结果（同步确认是否需扩大样本量以满足 95% 置信上界）。
- [ ] 独立复核封存黄金集 245 处 `high_risk_for_human_review` 项及机器初标 `lemma_hint` / `category`，并锁定最终签核 SHA-256。
