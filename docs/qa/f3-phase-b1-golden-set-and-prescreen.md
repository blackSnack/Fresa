# F3-03 (Phase B-1) 黄金集封存、粗粒度归并规则与帕累托 4,600 待审预筛报告（含 #163 预审缺陷修复）

- **Issue**: [#162](https://github.com/blackSnack/Fresa/issues/162)（`F3-03: Phase B-1 — 全新不重合 ≥300 处黄金集封存、粗粒度归并规则与帕累托 3k–5k 预筛`）
- **Parent Spec**: [#140](https://github.com/blackSnack/Fresa/issues/140)（决策来源 [#136](https://github.com/blackSnack/Fresa/issues/136) §3）
- **基线提交**: `origin/master` (`e8f207f4d0106a862b51932897cc6926beb33c2b`，含原 `#162`/PR #179)
- **状态**: **`PREPARATION_COMPLETE_PENDING_F3_04_HUMAN_SIGN_OFF`**（本票仅交付防泄漏准备产物与工具链，**未**修改 `apps/`、`packages/` 或任何 F1/F2 生产代码，**未**发布词库，**不**代替 [#163](https://github.com/blackSnack/Fresa/issues/163) 人工签核，**不**启动 `#164`/`#165` 后续票据）

---

## 0. #163 独立预审发现的真实缺陷修复记录（原 #162 范围）

1. **COW `corrections/senses.tsv` `add` 拯救条目 `+` 规范化漏判修复**：
   - **根因**：上游 [`bond-lab/cow` `scripts/build_cow.py` L156–158](https://github.com/bond-lab/cow/blob/75d76e52c80895052e181ee22859c405474015ff/scripts/build_cow.py#L156-L158) 在写入 `cow-1.1.xml` 前执行 `form = form.replace("+", "")`；旧 `lexicon_loader._load_rescued_add_pairs` 仅做 `.strip()`，导致 `1,078` 条 `add` 中 **`145` 条**（如 `有益+的`、`全身+的`、`不太忙+的`、`广阔+的`）未能匹配 `cow-1.1.xml`（仅匹配 `933/1,078`）。
   - **影响与复现**：旧 `4,600` 候选包中 **`9` 条候选 / `19` 个 `(synset_id, zh_lemma)` 词形对**漏判并误标 `rescued_add_included: false`（`beneficial/00064787-a`、`general/01426077-a`、`available/01062631-a`、`broad/01384212-a`、`interior/00951831-a`、`internal/00951831-a`、`tough/00478311-a`、`brief/01442826-a`、`domestic/01038808-a`）；其中 `broad/01384212-a` 与 `domestic/01038808-a` 甚至因漏网短释发生虚假粗粒度合并，`beneficial/00064787-a` 误入 `tier1_strict_monosemy`。
   - **修复与独立交叉断言**：`lexicon_loader.py` 新增 `normalize_cow_add_lemma()`（`strip().replace("+", "")`），修复后 **`1,078/1,078`（100%）** 匹配 `cow-1.1.xml`，全库 `cow_covered_pwn_synsets_quarantine_clean` 从 `43,831` 修正为 **`43,751`**（`-80`；Phase A-2 `sample_50` 受影响 `0/50`）。`pareto_prescreen.py` 新增 `assert_no_rescued_add_leakage()`，独立重读 `corrections_senses.tsv` 逐条交叉断言 4,600 候选零泄漏与 `excluded_rescued_add_count` 精确一致。上述 9 条候选现已全部归为 `uncovered_needs_authoring`（`zh=[]`），虚假合并已拆开（候选总池 `9,018` → `9,019`；边界 `non_head_tier1` 词元 `terminology/n` 顺移出 4,600 名单）。
2. **例句上下文与 POS/义项错配修复（杜绝伪造上下文）**：
   - **根因**：旧逻辑直接取开发语料中该词元首次出现的句子（如 `bolt/n` 错配 `"bolt the door"`、`pound/n` 错配 `"pounding"`、`sub/v` 错配连字符前缀 `"sub-system"`）。
   - **修复**：`pareto_prescreen.py` 改为严格 fail-closed（`select_verified_cue_context` + `_is_standalone_surface_in_cue`）——**仅当**单 PWN 词性（`is_cross_pos = false`）、单 `CoarseSense`（无义项歧义）且独立词形命中（排除连字符复合词邻接）时才在 `pareto_candidates.jsonl` 与 `blind_audit_200_key.json` 保留 `example_cue_text` 与 `example_cue_id`；其余 `4,221/4,600` 条全部显式置空（`example_cue_text = ""`、`example_cue_id = null`）并记录细粒度 `context_status`。同时为消除「有例句 ⇔ `tier1_strict_monosemy`（22/22）」的盲审分桶泄密，**盲审工作表 `blind_audit_200_sheet.jsonl` 统一置空全部 `200/200` 条例句**并标 `context_status = "omitted_for_blind_review_pending_human"`，要求盲审严格对照 `pwn_en_glosses` 评判，绝不伪造上下文或泄漏分桶提示。
   - **已知非阻断语料特征披露**：`pareto_candidates.jsonl` / `key` 中保留的 `22` 条核验单义例句内 `BA-193 battlefield` 命中的是游戏名 *Battlefield 1*（非 POS 错配，供人工审校知悉）。
   - **LF 行尾与历史封存哈希说明**：新增 `tool/f3_eval/.gitattributes` 锁定 `*.json`/`*.jsonl` 为 LF；`pareto_manifest.json` 中 `coarse_sense_rules_sha256` (`7ab15b6a...`)、`phase_b_tuning_corpus.jsonl` (`d5a2be45...`)、`phase_a_corpus.jsonl` (`883656ca...`) 均为规范 LF Git blob 哈希（注：未改动的 `phase_b_golden_seal.json` 历史字段 `phase_a_corpus_sha256 = 44d42117...` 与 Phase A-2 一致，系 Windows CRLF 检出哈希）。
3. **黄金集零改动承诺**：`phase_b_golden_set.jsonl` 与 `phase_b_golden_seal.json` **字节级未改动**（SHA-256 维持 `a59f09a10076bf571d6ff3062fb72401c444b8b8ab5cfa1de444d40803c93efc`），未接触黄金集内容作任何调参。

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
| **Tier-1 覆盖率结构缺口** | 纯未改版 COW v1.1 + 严苛 fail-closed 仅 **12.44%–15.78%**（`all_pos` 最严分母 A2 **7.95%**），低于 Phase B **≥40%** 目标 **24–28 pp** | 帕累托预筛包显式暴露 **2,240** 条 `uncovered_needs_authoring` 缺口与有短释子集覆盖率（`70.66%` PWN 可索引 / `66.92%` 含 OOV），供 `#163` 人工决策补写/剪枝路径 |
| **COW `corrections/senses.tsv` 拯救条目** | `1,078` 条 `action == "add"`（含 `145` 条 `+` 规范化，源自 BOW/SEW/Wiktionary） | Phase B-1 全链路强制 `quarantine_clean = true` 排除（`1,078/1,078` 精确匹配 + 独立 TSV 交叉断言通过；包内影响 **30** 条），留待 `#163` 裁定 |
| **CC-CEDICT 拼音剥离** | `82,506` 条 `<Pronunciation>` | 解析期全部剥离（`retained = 0`），硬断言拦截任何 `pinyin`/`pronunciation` 键；同形异音词改标 `known_homograph_high_risk` |
| **局部错译/古义/语域瑕疵** | 如 `project` 误译 `弹射`、`constantly` `无时无刻`、`diverse` `不一样` | 所有多义项与高风险项均标 `high_risk_review`，不代替人工审校 |

---

## 2. 交付产物与 SHA-256 封存清单

| 交付物 | 路径 | SHA-256 | 关键指标 / 状态 |
| :--- | :--- | :--- | :--- |
| **全新封存黄金集（未改）** | [`tool/f3_eval/corpus/phase_b_golden_set.jsonl`](../../tool/f3_eval/corpus/phase_b_golden_set.jsonl) | `a59f09a10076bf571d6ff3062fb72401c444b8b8ab5cfa1de444d40803c93efc` | **360 处**真实盲听出现位置（≥300），`PENDING_F3_04_HUMAN_REVIEW`（未改切分与哈希） |
| **黄金集封存清单（未改）** | [`tool/f3_eval/config/phase_b_golden_seal.json`](../../tool/f3_eval/config/phase_b_golden_seal.json) | 见 `git` 提交哈希 | 锁定黄金集、源表、调优集、Phase A、`stage295` 排重集与归并规则 SHA-256 |
| **黄金集源与署名** | [`phase_b_golden_sources.json`](../../tool/f3_eval/config/phase_b_golden_sources.json) / [`PHASE_B_GOLDEN_NOTICE.md`](../../tool/f3_eval/corpus/PHASE_B_GOLDEN_NOTICE.md) | — | **8 个** PD / CC BY 3.0 源（原始池 7,929 cues / 63,740 tokens） |
| **独立调优集** | [`phase_b_tuning_corpus.jsonl`](../../tool/f3_eval/corpus/phase_b_tuning_corpus.jsonl) / [`PHASE_B_TUNING_NOTICE.md`](../../tool/f3_eval/corpus/PHASE_B_TUNING_NOTICE.md) | — | **7 个** PD / CC BY 3.0 源（2,460 cues / 20,953 tokens），供帕累托排序及未来 Phase C 阈值调优 |
| **`CoarseSense` 规则规范** | [`f3-coarse-sense-rules.md`](f3-coarse-sense-rules.md) / [`coarse_sense_rules.json`](../../tool/f3_eval/config/coarse_sense_rules.json) | `7ab15b6ad9e3f4d2af8395e5ca664f4d6b77bbf4d6ad0379426699a28e7e8bf6` | `cs-v1`，含 POS 感知规范化、`lex_filenum` 域保护、禁止传递链、14 对真实防误并回归断言 |
| **帕累托 4,600 待审包（已修复重建）** | [`tool/f3_eval/artifacts/pareto_candidates.jsonl`](../../tool/f3_eval/artifacts/pareto_candidates.jsonl) | `f274cb3475cd03eb1a9ac92b2a96ca0066c027cef49e29cf5f14ef676f016441` | **4,600 条**（`4,846,556` B），`1,213` 唯一词元，PWN 可索引口径 **82.57%**，`UNREVIEWED_PRESCREEN_DO_NOT_SHIP` |
| **帕累托清单（已修复重建）** | [`tool/f3_eval/artifacts/pareto_manifest.json`](../../tool/f3_eval/artifacts/pareto_manifest.json) | — | `rescued_add_independent_cross_assert_passed = true`、`golden_set_touched = false`、`shipping_approved = false` |
| **200 条盲抽工作表（已修复重建）** | [`tool/f3_eval/artifacts/blind_audit_200_sheet.jsonl`](../../tool/f3_eval/artifacts/blind_audit_200_sheet.jsonl) | `221fa7257700d0ab035a13e02c9f3eb724006023a948703cf2891dadbb90bc2e` | `seed = 20261225`，从 `2,360` 条有中文初稿条目中抽样（**200/200 非空**）；全部 `200/200` 例句统一置空防分桶泄密（`key` 保留 `22` 核验 / `178` 置空） |
| **200 条盲抽封存密钥（已修复重建）** | [`tool/f3_eval/artifacts/blind_audit_200_key.json`](../../tool/f3_eval/artifacts/blind_audit_200_key.json) | — | `human_review_completed = false`，含二项分布置信上界披露 |

---

## 3. 黄金集分布与三向零交集证明（保持原封存未动）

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

- 三向零重合校验（`golden_isolation verify --blind-gold-git-ref 69582ea`）：与 `stage295_blind_gold`（含在线 `69582ea` 交叉）、Phase A 25 源语料及 Phase B 7 源调优集均 **`hard_overlap_total = 0`**、`seal_hash_matches = true`、`span_mismatch_count = 0`。

---

## 4. 帕累托 4,600 待审包统计与 200 条盲抽统计效能披露

### 4.1 帕累托预筛分布（仅消费 Phase A + Phase B 调优集，零接触黄金集）

- 候选总池：`9,019` 个 `CoarseSense`；选取 **`4,600`** 条（`1,213` 唯一词元），**100% 囊括头部 80% 词元**，其余 `170` 条为紧随其后的 Tier-1 单义/同释补充项。
- **双口径与有初稿子集透明披露**：
  - PWN 可索引 A2 未知生词次分母（`7,225` 词次）：全部选入词元覆盖 **`5,966 / 7,225 = 82.57%`**；仅计含 ≥1 条 COW 中文初稿词元覆盖 **`5,105 / 7,225 = 70.66%`**。
  - 含 OOV（`404` 词次不在 PWN 3.0）全量分母（`7,629` 词次）：全部选入词元覆盖 **`5,966 / 7,629 = 78.20%`**；仅计含 COW 中文初稿词元覆盖 **`5,105 / 7,629 = 66.92%`**。
- **分桶分布**：`tier1_strict_monosemy` **`284`**、`tier1_coarse_merged` **`16`**、`polysemous_cow_covered` **`2,060`**、`uncovered_needs_authoring` **`2,240`**。
- **上下文核验状态分布**：`verified_monosemous_single_pos` **`379`**、`unverified_cross_pos_empty` **`2,314`**、`unverified_polysemous_empty` **`1,904`**、`no_standalone_cue_match_empty` **`3`**。
- **风险标记**：`cross_pos_homograph` `2,314`、`needs_first_party_authoring` `2,240`、`high_risk_review` `2,100`、`sibling_uncovered_gap` `1,750`、`secondary_gloss_check` `806`、`known_homograph_high_risk` `61`、`rescued_add_excluded` `30`。
- **拆分原因诊断（全池 `9,019` 统计）**：`uncovered_synset` `4,204`、`sibling_uncovered_synset` `3,005`、`lex_filenum_mismatch` `2,468`、`no_shared_core_gloss` `1,408`、`transitive_chain_blocked` `28`、`stopword_only_overlap` `12`。
- **合规硬断言**：`pronunciations_stripped = 82,506`（`retained = 0`）、`rescued_add_rows_excluded = 1,078`、`rescued_add_plus_normalized = 145`、`rescued_add_independent_cross_assert_passed = true`、`rescued_add_included_count = 0`、`sense_level_objective_level_populated = false`。

### 4.2 200 条随机盲抽表与二项置信上界说明

- **抽样池与分桶样本数**（`seed = 20261225`，`glossed_only = true`，从 `2,360` 条含 COW 初稿条目中无放回均匀抽样，排除 `2,240` 条空缺项，**200/200 均有可审中文初稿**；工作表统一置空 `200/200` 例句打破分桶泄密，`key` 记录 `22` 条核验单义例句 / `178` 条空缺）：`polysemous_cow_covered` `178`、`tier1_strict_monosemy` `22`。
- **统计效能透明披露**：点估计错率门槛 **≤1%（≤2/200，`must_reject_leak` = 0）**；单侧 95% Clopper-Pearson 上界在 `0/1/2` 错时分别为 **`1.49% / 2.35% / 3.11%`**。

---

## 5. 一键复跑命令

```powershell
$env:PYTHONPATH = "tool/f3_eval"

py -3.12 -m unittest discover -s tool/f3_eval/tests -v
py -3.12 -m f3_eval.golden_isolation verify --blind-gold-git-ref 69582ea
py -3.12 -m f3_eval.pareto_prescreen --target-count 4600
py -3.12 -m f3_eval.blind_audit_200 sample
py -3.12 -m f3_eval.harness run --require-upstream-files --blind-gold-git-ref 69582ea --gloss-db-dir tool/f3_eval/artifacts
py -3.12 -m f3_eval.notice_gen --check
dart run tool/check_architecture.dart
```

---

## 6. 留待 F3-04 (#163) 人工签核项（本票不代签）

- [ ] 复核上游 4 源许可与 `1,078` 条 `corrections/senses.tsv` `add` 拯救条目处理策略。
- [ ] 完成 4,600 条帕累托高频 `CoarseSense` 人工审校与缺口项（`2,240` 条）第一方原创补写，并评估是否人工归并近义微细拆分项。
- [ ] 独立完成新版 `blind_audit_200_sheet.jsonl`（SHA-256 `221fa725...`）盲审并使用 `py -3.12 -m f3_eval.blind_audit_200 score --sheet <已填表>` 核算结果。
- [ ] 独立复核封存黄金集 245 处 `high_risk_for_human_review` 项并锁定最终签核 SHA-256。
