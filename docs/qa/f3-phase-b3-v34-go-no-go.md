# F3-05 Phase B-3：`v3.4` 内部候选语义资源包实测指标与 Go/No-Go 裁决

- **日期**：2026-12-26（UTC+8）
- **关联工单**：`blackSnack/Fresa#164`（2026-12-26 20:31 最新业主裁定：解除 `#163` 对工程候选封装的硬前置；`#232` 独立追踪词库质量盲审，**21:00 确认 `#232` 固定 200 条独立质量验收未通过**；正式上线门禁不降低）
- **基线分支 / HEAD**：`issue164_v34_semantic_pack`（已对齐 `origin/master` `3856ab2b`；与 PR `#223` / `#222` 零文件重叠）
- **冻结候选输入**：`tool/f3_eval/drafts/issue163_v33_independent_review/candidate_v34_lexical_remediation_only/candidate_v34_lexical_remediation_all_3530.jsonl`（SHA-256 `70556726addc77b2a8ceb7806de3145ee1563e6ff819f8ea3c0a0ac9b189129f`，字节未变）
- **结构化指标 JSON**：[`f3-phase-b3-v34-metrics.json`](./f3-phase-b3-v34-metrics.json)

---

## 1. Go / No-Go 裁决结论

| 决策项 | 裁决 | 依据 |
| --- | --- | --- |
| **正式上线 / F2-05 默认启用 / 公开发布 / 删除旧库** | **`NO-GO`** | ① **`#232` 固定 200 条独立质量验收未通过**（本次不得宣称质量通过；`human_sign_off_completed=false`）；② 封存 360 黄金集尚为 `PENDING_F3_04_HUMAN_REVIEW`，无人工签核目标义项标签，无法证明语义精确率 `≥95%` 与严重跨义误导率 `≤1%`；③ 本地缺失 7,929 句黄金盲听原始池，且严格 fail-closed Tier-1 在 dev 语料上的代理覆盖率仅 `11.53%–19.62%`，远低于 `≥40%`。 |
| **`#172` / `#173` 内部开发加载测试候选包** | **`GO`（仅内部非生产、可回滚、`default_enabled=false`）** | 确定性双次重建字节级一致；F2 `manifest.json` v1、`NOTICE`、独立 Octanove 物理隔离与 `license_audit`（0 违例）全过；真实展开（含 `manifest.json`）**`3.155 MiB`**（4 KiB 簇对齐 **`3.168 MiB`**），远低于 `25 MiB`；真实 `SemanticResourcePackManager` 契约测试通过（含 1 字节篡改拦截与零损伤卸载）；`objective_level` 严格全 `NULL`；App 首包增量恒为 `0`；旧 `assets/dict/en_core_dict.sqlite` 未移除。 |
| **可选 Phase C（`#165` Tier-2 端侧消歧器）** | **建议后续单独评估（本轮不自动启动）** | `v3.4` 的 `1,116` 个唯一词元中有 `2,405` 行属于多义/多行词元、`598` 行为 `context_required_only`，仅 `309` 行为严格完备单义 `standard_keep`，导致零模型 Tier-1 代理覆盖率仅 ~`12%–20%`。待 `#232` 与人工黄金标签就绪后，有客观依据单独评估是否授权启动 `#165`。 |

---

## 2. 资源包产物、校验与体积（不进 Git、不进首包）

输出目录（gitignored）：`build/f3_eval/packs/en-zh-v3.4-rc1-internal/`

- **`packId`**：`echo-en-zh-layer0-tier1-internal-v3.4`
- **`version`**：`3.4.0-rc1-internal`
- **`glossLanguage`**：`zh-Hans`
- **`manifest.json` SHA-256**：`5d6e3c8f0ee03acaa21512d446ba29138f0831d858a64464c5087bcc945c8811`（`840 B`，两次独立临时目录重建完全一致）
- **`NOTICE` SHA-256**：`f4749b6f0394cf3cdcd12681577f0e858865b721c735122484bb6651dfdb7b84`（与 `tool/f3_eval/NOTICE` 逐字节一致）
- **体积核算（上限 `26,214,400 B` = `25 MiB`）**：
  - `expandedBytes`（`NOTICE` + 5 个 payload 文件，不含 `manifest.json`）：`3,307,813 B`（`3.155 MiB`）
  - 真实总字节（含 `manifest.json`）：**`3,308,653 B`（`3.155 MiB`）**，余量 `22,905,747 B`
  - 4 KiB 簇对齐磁盘占用（含 `manifest.json`）：**`3,321,856 B`（`3.168 MiB`）**，余量 `22,892,544 B`

| 包内文件 | SHA-256 | 说明 |
| --- | --- | --- |
| `gloss_db.sqlite` | `a975c9316f193768a02ccecc02a96735c97a2c0a4a640a8370034ed1b3bf62b4` | `3,014,656 B`；主键 `coarse_sense_id`（3,530 行），子表 `(coarse_sense_id, synset_id)`（3,717 行），`CHECK(objective_level IS NULL)`，`CHECK(human_sign_off_completed IS 0)`，`CHECK(shipping_approved IS 0)`，无 `pinyin`/`pronunciation` 列，无 CEFR/Octanove 行 |
| `filter_data.json` | `a58a166b98aa00b4fbf4cdcf88fde3d173144240d9a793cfde57780db30d1f15` | 对齐 Dart `LanguageFilterPackData`；大小写隔离 `hmm` vs `HMM` |
| `layer0/cefrj-vocabulary-profile-1.5.csv` | `b0dd3c635f1c9a4fdf1490c7e5b7c48e8bbe55b652ad0c9860a95f98e10ae498` | 独立 A1–B2 文件（7,799 原始行） |
| `isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv` | `18c33a407f2f89f7b8de9671c6d45fe3ea0bce45e7d2d7dcaab48d73e0f7b380` | 物理隔离独立 CC BY-SA 4.0 文件（2,135 有效映射行） |
| `pack_metadata.json` | `3692f6f6e05eacc45cc5e9ed8744ac926d50ba5b3be144976c27f4436d9cd821` | `default_enabled=false`、`replaces_legacy_en_core_dict=false`、回滚说明 |

### 候选结构与 Tier-1 严格资格（3,530 行，无丢弃）

- `unique_lemma_pos`: `1,401`｜`unique_lemmas`: `1,116`｜`visible_rows`: `3,491`｜`hidden_rows`: `39`
- `display_policy`：`standard_keep=2,801`、`context_required_only=598`、`split_required_per_synset=89`、`withheld_pending_human_context_gate=24`、`WITHHOLD=15`、`split_required_partial_withhold=3`
- **`tier1_eligible_rows = 309`**（fail-closed：仅当 `standard_keep`、`show_in_ui=1`、子义项全可见、跨全词性唯一候选行、PWN 3.0 存在且全部同义集已覆盖时为 `1`）：
  - `eligible_strict_complete_monosemy`: `309`
  - `multiple_pack_rows_for_lemma`: `2,405`
  - `policy_context_required_only`: `598`
  - `policy_split_required_per_synset`: `89`
  - `uncovered_pwn30_synsets`: `87`
  - `row_hidden`: `39`
  - `policy_split_required_partial_withhold`: `3`

---

## 3. 门禁实测矩阵（严禁将 dev 语料或负例检测混同为语义精确率）

| 门禁 | 阈值 | 实测 | 判定 |
| --- | --- | --- | --- |
| 包结构 / SHA / `NOTICE` / 隔离审计 | 0 违例 | `finding_count=0`，`upstream_bytes_verified=true` | **`PASS`** |
| 真实展开增量（含 `manifest.json`） | `≤ 25 MiB`（`26,214,400 B`） | 原始 `3,308,653 B` / 4 KiB 对齐 `3,321,856 B` | **`PASS`** |
| Layer 0 不回写义项 `objective_level` | `0` 非空（实时 SQLite 审计） | DB `0` / 运行时 `0` | **`PASS`** |
| 黄金集 `must_reject` 负例防漏（非精确率） | `0 / 105` | `0 / 105`（filler `0/35`、proper_noun `0/40`、abbr `0/30`） | **`PASS_NEGATIVE_ONLY`** |
| Tier-1 语义精确率 | `≥ 95%`（人工签核黄金集） | `null`（`#232` 未通过且缺人工目标义项签核标签） | **`NOT_PASSED_ISSUE_232_FAILED_AND_HUMAN_GOLDEN_LABELS_PENDING`** |
| Tier-1 严重跨义误导率 | `≤ 1%`（人工签核黄金集） | `null`（`#232` 未通过；仅确认负例 0 漏与全大写 0 漏） | **`NOT_PASSED_ISSUE_232_FAILED_AND_HUMAN_GOLDEN_LABELS_PENDING`** |
| 未知盲听生词词次有效覆盖率 | `≥ 40%`（盲听原始池） | `null`（7,929 句原始池本地缺失；dev 代理 A2 仅 `11.53%`–`13.00%`） | **`UNVERIFIED_RAW_POOL_ABSENT_AND_DEV_PROXY_BELOW_40PCT`** |

### 3.1 封存黄金集只读单轮核验（360 处，`a59f09a1...`，未曝光答案）

- `must_reject`：`0 / 105` 泄漏（`0%`）
- `show_gloss` 目标（255 处）：安全发射 **`6 / 255`（`2.35%`）**（`regular`: `4/60`、`inflected`: `2/55`、`polysemous`: `0/75`、`homograph`: `0/65`），弃权 `249`；已发射 `6/6` 均命中 `candidate_synset_ids`（`0` 跨词形偏移），ALL-CAPS 泄漏 `0`，非空 `objective_level` 泄漏 `0`。
- 说明：`222/360` 处因 `absent_from_pack_gloss_db` 弃权，另有 `23` 处因 `multiple_coarse_senses_for_lemma`、`3` 处因 `uncovered_pwn30_synsets`、`1` 处因 `split_required_per_synset` 弃权。

### 3.2 Dev 语料诊断（`DEV_CORPUS_DIAGNOSTIC_NOT_UNSEEN_BLIND_CORPUS`，不得与黄金集混算）

| 语料 | A2 严格 Tier-1 | B1 严格 Tier-1 | B2 严格 Tier-1 | C1 严格 Tier-1 | 备注（不安全 pack-only 诊断，禁用） |
| --- | ---: | ---: | ---: | ---: | --- |
| `phase_b_tuning_corpus`（2,460 句 / 20,953 tokens） | `11.53%` (`293/2,542`) | `15.00%` (`199/1,327`) | `17.92%` (`141/787`) | `18.66%` (`137/734`) | A2 `15.15%` / C1 `21.12%` |
| `phase_a_corpus`（3,811 句 / 38,977 tokens） | `13.00%` (`671/5,161`) | `17.44%` (`473/2,712`) | `18.86%` (`305/1,617`) | `19.62%` (`292/1,488`) | A2 `16.10%` / C1 `23.52%` |

---

## 4. `#172` / `#173` 只读衔接与 `#222` 避让说明

1. **只读衔接方案（不改 F1/F2）**：`#172` 由 Alex 协调在唯一组合根显式传入 `build/f3_eval/packs/en-zh-v3.4-rc1-internal/`，通过既有 `SemanticResourcePackManager(maxExpandedBytes: 25 * 1024 * 1024)` 安装并校验，默认保持关闭；回滚调用 `uninstallPack(StudyLibraryId.en)` 仅清资源目录与派生 `cue_gloss_cache`，不影响学习库、`CAS` 或既有 `assets/dict/en_core_dict.sqlite`。
2. **`#222` / PR `#223` 避让**：本分支未修改 PR `#223` 涉及的 9 个文件中的任何一个，未触碰 `apps/echo_app/`、`packages/*/lib/` 或任何 `#232` 盲评私钥/答案文件；PR `#223` 已于 20:48 合入 `master` `3856ab2b`，本分支待 `master` 四绿后对齐主干再开独立 PR。
3. **本轮未做的事**：未签核 `#163` / `#232`，未修改冻结 `v3.4` 或黄金集，未默认启用语义包，未移除旧英文词库，未启动 `#165`。

## 5. 可复现命令

```powershell
$env:PYTHONPATH = "tool/f3_eval"
py -3.12 -m f3_eval.pack_builder `
  --candidate tool/f3_eval/drafts/issue163_v33_independent_review/candidate_v34_lexical_remediation_only/candidate_v34_lexical_remediation_all_3530.jsonl `
  --out-dir build/f3_eval/packs/en-zh-v3.4-rc1-internal
py -3.12 -m f3_eval.phase_b_eval `
  --pack-dir build/f3_eval/packs/en-zh-v3.4-rc1-internal `
  --blind-gold-git-ref 69582ea `
  --output docs/qa/f3-phase-b3-v34-metrics.json
py -3.12 -m unittest discover -s tool/f3_eval/tests -v
$env:FRESA_V34_PACK_DIR = (Resolve-Path "build/f3_eval/packs/en-zh-v3.4-rc1-internal").Path
Push-Location packages/adapter_storage; dart test test/v34_candidate_pack_contract_test.dart; Pop-Location
```
