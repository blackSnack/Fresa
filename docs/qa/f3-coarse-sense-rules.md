# F3 `CoarseSense` 粗粒度义项归并规则规范（冻结版 `cs-v1`）

- **Issue**: [#162](https://github.com/blackSnack/Fresa/issues/162)（`F3-03: Phase B-1`）
- **Parent Spec**: [#140](https://github.com/blackSnack/Fresa/issues/140)（决策来源 [#136](https://github.com/blackSnack/Fresa/issues/136) §3）
- **机器可读规则配置**: [`tool/f3_eval/config/coarse_sense_rules.json`](../../tool/f3_eval/config/coarse_sense_rules.json)
- **确定性实现**: [`tool/f3_eval/f3_eval/coarse_sense.py`](../../tool/f3_eval/f3_eval/coarse_sense.py)
- **回归单测**: [`tool/f3_eval/tests/test_coarse_sense.py`](../../tool/f3_eval/tests/test_coarse_sense.py)
- **状态**: `FROZEN_FOR_PHASE_B_PRESCREEN_PENDING_F3_04_SIGN_OFF`（**不**直接发布、**不**代替 [#163](https://github.com/blackSnack/Fresa/issues/163) 人工审校签核）

---

## 1. 作用域与合规不变量

1. **严格按 `(lemma, pos)` 隔离**：绝不跨词性归并（如 `run/n` 与 `run/v`、`light/n` 与 `light/a`、`bank/n` 与 `bank/v` 永远属于不同 `CoarseSense`）。
2. **先隔离、后归并（Quarantine First）**：
   - COW v1.1 原始 XML 中 `82,506` 条源自 CC-CEDICT 的 `<Pronunciation>` 拼音节点在解析期**全部剥离**（`retained = 0`）。
   - `corrections/senses.tsv` 中 `1,078` 条 `action == "add"` 拯救条目按上游 [`bond-lab/cow` `scripts/build_cow.py` L156–158](https://github.com/bond-lab/cow/blob/75d76e52c80895052e181ee22859c405474015ff/scripts/build_cow.py#L156-L158) 规范化规则（`raw_lemma.strip().replace("+", "")`）展开 **`145`** 条含 `+` 词形后（`1,078/1,078` 精确匹配 `cow-1.1.xml`），默认**全部排除**（`quarantine_clean = true`，`cow_covered_pwn_synsets_quarantine_clean = 43,751`），待 F3-04 人工决定。
3. **第 0 层永不回写义项难度**：所有 `CoarseSense` 的 `objective_level` 恒为 `null`；Octanove C1/C2（CC BY-SA 4.0）物理隔离于 `isolated_cc_by_sa/octanove/`，绝不进入任何短释归并或预筛输出。
4. **版本化 128 位稳定 ID**：
   ```text
   {rule_version}:{escaped_lemma}:{escaped_pos}:{sha256_hex[:32]}
   ```
   其中摘要输入为规范化 JSON 数组 `[rule_version, lemma.casefold(), pos, sorted(synset_ids)]`（防 `:` 冲突转义，并断言构建期内零 ID 碰撞）；同时在 `pareto_manifest.json` 钉死 `coarse_sense_rules.json` 与语料 SHA-256，防止上游变动造成静默 ID 漂移。

---

## 2. 确定性归并规则（严格 Fail-Closed）

给定同一 `(lemma, pos)` 下的 PWN 3.0 全部 synset 集合（不截断）：

1. **POS 感知规范化（`normalize_core_gloss`）**：
   - `NFKC` 归一化并去除空白字符。
   - **仅在 `pos ∈ {a, r}` 且词长 ≥ 2 且不在 `lexicalized_exceptions` 例外表中时**，剥离词尾虚词 `的/地`（例如 `准确的` → `准确`、`轻便地` → `轻便`）。
   - **绝不剥离词尾 `了`**（避免误伤 `明了`、`算了`、`罢了`），也绝不剥离名词/动词例外词（如 `目的`、`打的`、`天地`、`基地`、`当地`、`了不起`）。
2. **泛化高频词阻断**：
   - 过滤 `generic_single_char_stopwords`（如 `打`、`搞`、`弄`、`做`、`开`、`走`、`看`、`说`、`跑`、`营`、`行` 等）与 `generic_multi_char_blocklist`（如 `意思`、`方式`、`东西`、`问题`、`状态`、`情况`、`进行`、`产生` 等），禁止其充当跨 synset 归并桥梁。
3. **未覆盖 synset Fail-Closed**：
   - 任意缺失 COW v1.1 有效中文词元（在 `quarantine_clean` 后为空）的 synset **强制单独成项**（`merge_status = "uncovered_needs_authoring"`），并标注 `split_reasons: ["uncovered_synset"]`，严禁与已覆盖 synset 合并。
4. **PWN `lex_filenum` 语义域保护**：
   - 两个 synset 的 WordNet 词典文件域号（`lex_filenum`）不同时**强制拆分**（如 `bank/n` 的 `14: noun.group`「银行」vs `17: noun.object`「河岸」；`run/v` 的 `38: verb.motion`「跑步」vs `41: verb.social`「经营」），并记录 `lex_filenum_mismatch`。
5. **禁止传递链漂移（Shared Anchor Clique）**：
   - 若 `A={明确}`、`B={明确, 清楚}`、`C={清楚}`，禁止通过并查集把 `A/B/C` 链式合并为 1 项；必须采用确定性贪心最大锚点团算法（按团规模降序、`(lex_filenum, anchor_gloss)` 字典序破平局），确保**簇内每个成员都共同拥有至少一个完全相同的核心锚点短释**，并记录 `transitive_chain_blocked`。
6. **拒绝原因可观测性（`split_reasons`）**：
   - 每次拆分均输出结构化原因码：`uncovered_synset`、`sibling_uncovered_synset`、`lex_filenum_mismatch`、`stopword_only_overlap`、`no_shared_core_gloss`、`transitive_chain_blocked`，便于 Phase B 人工区分「真实跨义拆分」与「上游 `lex_filenum` 噪声/缺覆盖」。

---

## 3. 典型防误并与归并回归用例

全部以下关键跨义对均固化在 `coarse_sense_rules.json` 的 `forbidden_merge_pairs` 中，并由 `test_coarse_sense.py` 直接在真实 **PWN 3.0 + COW v1.1** 词库上强断言（若任意 `synset_id` 缺失或被误并均直接 FAIL）：

| 词元 / 词性 | Synset A | Synset B | 拆分原因 |
| :--- | :--- | :--- | :--- |
| `bank / n` | `08420278-n`（银行） | `09213565-n`（河岸） | `lex_filenum_mismatch` + `no_shared_core_gloss` |
| `bank / n` | `08420278-n`（银行） | `08462066-n`（排/列） | `no_shared_core_gloss` |
| `run / v` | `01926311-v`（跑步） | `02443849-v`（经营/管理） | `lex_filenum_mismatch` + `no_shared_core_gloss` |
| `run / v` | `01926311-v`（跑步） | `02075049-v`（逃脱/逃走） | `stopword_only_overlap`（单字 `跑` 已拦截） |
| `run / v` | `01926311-v`（跑步） | `02685951-v`（延伸） | `lex_filenum_mismatch` + `no_shared_core_gloss` |
| `light / n` | `11473954-n`（光） | `03665366-n`（光源） | `lex_filenum_mismatch` + `no_shared_core_gloss` |
| `light / a` | `01186408-a`（轻） | `00408660-a`（浅色） | `no_shared_core_gloss` |
| `light / v` | `00291873-v`（照明） | `01978700-v`（降落） | `lex_filenum_mismatch` + `no_shared_core_gloss` |
| `charge / n` | `13306870-n`（费用） | `11435028-n`（电荷） | `lex_filenum_mismatch` + `no_shared_core_gloss` |
| `spring / n` | `15237044-n`（春天） | `04288272-n`（弹簧） | `lex_filenum_mismatch` + `no_shared_core_gloss` |
| `plant / n` | `00017222-n`（植物） | `03956922-n`（工厂） | `lex_filenum_mismatch` + `no_shared_core_gloss` |
| `bat / n` | `02139199-n`（蝙蝠） | `02806379-n`（球棒） | `lex_filenum_mismatch` + `no_shared_core_gloss` |
| `bear / v` | `00056930-v`（生下） | `00668099-v`（忍受） | `lex_filenum_mismatch` + `no_shared_core_gloss` |
| `well / a` | `02540578-a`（健康） | `00067638-a`（明智） | `no_shared_core_gloss` |

- **已知限制**：
  1. 英语同形异音词（如 `lead`、`tear`、`wind`、`live`、`row`、`minute`、`bow`）不保留任何 CC-CEDICT 拼音字段，统一纳入 `homograph_high_risk_lemmas` 并在预筛包与黄金集中标记 `high_risk_for_human_review = true`，留待 [#163](https://github.com/blackSnack/Fresa/issues/163) 人工核定。
  2. `cs-v1` 归并刻意采取**保守 fail-closed** 策略（同 `lex_filenum` + 完全相同核心锚点词，不自动合并近义词），因此在帕累托 `4,600` 待审包中仅自动归并 `16` 条 `tier1_coarse_merged`；「学习者无感知差异」的近义微细拆分留待 [#163](https://github.com/blackSnack/Fresa/issues/163) 人工审校确认，宁可保守拆分、绝不静默误并。
- **与 `morphology.py`（Phase A-2）的关系**：Phase A-2 的 `merge_coarse_senses` 保持原样不破坏 `#161` 可复现历史指标；Phase B 起统一使用本文件定义的 `coarse_sense.py`（`cs-v1`）。
