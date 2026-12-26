# Stage 2.95 F2-06 — 门禁 B 候选软件功能验证准备报告（非正式替换 / 非最终签核）

> [!CAUTION]
> **口径声明（2026-12-26 20:31 业主裁定）**：
> 本报告结论**仅代表「候选软件功能验证结果」**，**严禁**宣称正式词库接替通过、**严禁**宣称 F2 门禁 B 最终通过、**严禁**据此解除 `#174` 门禁或删除旧 `assets/dict/en_core_dict.sqlite`。
>
> - **候选词库质量独立结论（[#232](https://github.com/blackSnack/Fresa/issues/232)）**：2026-12-26 固定 200 条独立双盲验收 **`FAIL`**（193 确认正确 / 4 实质错 / 3 待消歧；确认错误率 2%，上限 98% < 99% 门槛）。
> - **正式词库接替与发版前置**：必须等待 `#232` 数据质量/合规门禁达标、原 F2 门禁 B（`docs/design/stage-295-acceptance-and-delivery-gates.md §6.2`）量化指标达标，以及物理 iOS/iPadOS 真机验证与用户最终签核。

- **关联工单**: [#173](https://github.com/blackSnack/Fresa/issues/173)（`F2-06`），前置依赖 [#172](https://github.com/blackSnack/Fresa/issues/172)（PR #240 已合入 `master`），关联 [#164](https://github.com/blackSnack/Fresa/issues/164)、[#174](https://github.com/blackSnack/Fresa/issues/174)（保持 `blocked_by #232` & `#173`）、[#232](https://github.com/blackSnack/Fresa/issues/232)
- **被测主干 Commit SHA (`origin/master`)**: `ea4e88451f4b8cd5401982faf362f707c74e1c62`（含 `#172` PR #240、`#225` PR #238、`#227` PR #242、`#229` PR #243）
- **日期**: `2026-12-27`（UTC+8）
- **本 PR 改动范围**: **纯文档与验收截图证据（docs-only）**，零产品代码改动，未关闭/修改 `#173/#174/#232` 状态，未触碰 `#214` 用户验收目录与真实 `%APPDATA%\app.echospeak\echo_app`，未删除旧 `en_core_dict.sqlite`。

---

## 1. 候选包版本、来源哈希与独立质量结论

### 1.1 冻结候选语义包（内部开发/隔离验收专用，`default_enabled=false`）

- **Pack ID**: `echo-en-zh-layer0-tier1-internal-v3.4`
- **Version**: `3.4.0-rc1-internal`
- **Gloss Language**: `zh-Hans`
- **冻结源输入（`candidate_v34_lexical_remediation_all_3530.jsonl`）SHA-256**: `70556726addc77b2a8ceb7806de3145ee1563e6ff819f8ea3c0a0ac9b189129f`
- **结构化评测基线**: [`f3-phase-b3-v34-go-no-go.md`](f3-phase-b3-v34-go-no-go.md) / [`f3-phase-b3-v34-metrics.json`](f3-phase-b3-v34-metrics.json)

| 候选包核心文件 | 大小 | SHA-256（实测逐字节核验一致） |
| :--- | ---: | :--- |
| `manifest.json` | `840 B` | `5d6e3c8f0ee03acaa21512d446ba29138f0831d858a64464c5087bcc945c8811` |
| `gloss_db.sqlite` | `3,014,656 B` | `a975c9316f193768a02ccecc02a96735c97a2c0a4a640a8370034ed1b3bf62b4` |
| `NOTICE` | `8,470 B` | `f4749b6f0394cf3cdcd12681577f0e858865b721c735122484bb6651dfdb7b84` |
| `filter_data.json` | `1,004 B` | `a58a166b98aa00b4fbf4cdcf88fde3d173144240d9a793cfde57780db30d1f15` |
| `pack_metadata.json` | `1,134 B` | `3692f6f6e05eacc45cc5e9ed8744ac926d50ba5b3be144976c27f4436d9cd821` |
| 展开总占用（含 `manifest.json`） | `3,308,653 B` (`3.155 MiB`) | 4 KiB 簇对齐 `3,321,856 B` (`3.168 MiB`) ≤ `25 MiB` 上限 |

### 1.2 `#232` 独立质量双盲结论（引用，未达正式上线标准）

- **结论**: **`FAIL`（未达 99% 门槛）**
- **样本与结果**: 预注册剩余总体 888 中固定抽样 200 条（冻结输入 SHA-256 `95f1e41e57e9e8ade66ce08d9c3e79e30a858be1ae6b20e9307019da5d670771`），GPT / Gemini Neon High 双路独立盲审交叉裁决：**193 条确认正确、4 条实质错误、3 条待消歧**（确认错误率 `2.0%`，上限 `98.0% < 99%`）。
- **实质错误例**: `institution`（建筑义误为机构）、`colony`（移民群体义误为聚居区）、`laser`（装置义误为激光）、`aerospace`（物理空间义误为航空航天）。
- **裁决归档 SHA-256**: 裁决报告 `a4da6108c0754552b2203ced115db6a9236da392941d8ca2e1312ebdaa23fcb9`；摘要 `9a0ee1bb26c5623b0a80b0c7d5313004969ec24a34248a3d1dba9c39e45cab35`。

---

## 2. 未知项与实际不可用项清单（必须醒目披露）

### 2.1 未知项（Unknowns / `NOT_RUN`）

1. **Tier-1 真实语义精确率与严重跨义误导率（`UNKNOWN`）**：封存 360 黄金集尚处 `PENDING_F3_04_HUMAN_REVIEW`，无人工目标义项签核标签，无法计算最终语义精确率（`≥95%`）与严重跨义误导率（`≤1%`）。
2. **未知盲听原始池覆盖率（`UNKNOWN`）**：7,929 句盲听原始池本地缺失；仅有的 dev 语料代理覆盖率为 `11.53%–19.62%`，显著低于 `≥40%` 门禁线。
3. **物理 iOS / iPadOS 真机表现（`NOT_RUN`）**：真机内存/发热、后台 Isolate 预分析与真机播放并发、iOS 安全区及按需资源包存储路径等全部留待物理真机验证（见 §5 清单），严禁用 Windows 结果替代。
4. **Tier-2 端侧消歧模型（`OUT_OF_SCOPE / NOT_RUN`）**：`#165` 尚未授权启动，本次仅验证 Layer 0 + Tier-1 候选包接线。

### 2.2 本轮实测确认的实际不可用项（已核定：前两项属设计未批准 / Out of Scope，不登记缺陷；保持「实际不可用」如实披露）

1. **端内按需安装/卸载语义包 GUI 入口（`实际不可用` — 设计未批准 / Out of Scope）**：`packages/adapter_storage` 的 `SemanticResourcePackManager` 已完整实现 `installFromDirectory` / `uninstallPack` 与零损伤清理 `cue_gloss_cache`（程序化接口，已由自动化测试与隔离验收脚本覆盖），`packages/feature_settings` 与 `packages/feature_player` 无面向用户的安装/下载/卸载按钮（UI 仅保留受包状态驱动的「盲听显示极简释义」开关）。经核定，该项属既定设计范围之外（`docs/specs/stage-2.95-f2-blind-gloss-pipeline.md` §Out of Scope 第 123 行明确排除「新增模型选择设置页或运行时热替换模型」，`docs/design/stage-295-f2-blind-gloss-pipeline.md` §5.3 第 96 行明确「不新增未经批准的模型选择界面」，`#172` 亦限定三视图 UI 零改动），非产品缺陷，不另开修复工单。
2. **端内合规署名 `NOTICE` 展示页/弹窗（`实际不可用` — 设计未批准 / Out of Scope）**：候选包内 `NOTICE`（`8,470 B`，SHA-256 `f4749b6f...`）已通过 `SemanticResourcePackManager` 强校验落盘且 `license_audit` 0 违例、`expandedBytes` 3.155 MiB、`default_enabled=false`，已覆盖 Gate B §6.2 的合规与隔离证据要求；`packages/feature_settings` 无面向用户的 `NOTICE` 阅读页/弹窗。经核定，该项属设计未批准新增界面（同引 `docs/specs/stage-2.95-f2-blind-gloss-pipeline.md` §Out of Scope 第 123 行及 `docs/design/stage-295-f2-blind-gloss-pipeline.md` §5.3 第 96 行），非产品缺陷，不另开修复工单。
3. **候选 `v3.4` 词库接替手动点词通道（`NO-GO / 实际不可用`）**：
   - 旧库 `apps/echo_app/assets/dict/en_core_dict.sqlite`（`3,956,736 B`，SHA-256 `0462055c6b93dbf66d65f08c45864a2136f7a6b38de865b1d68b05d723f86e08`）含 **`28,488`** 词条，具备完整 `ipa_uk` / `ipa_us` / `pos` / `meaning_zh` / `meaning_en` / `example` 字段；
   - 候选 `v3.4` `gloss_db.sqlite` 仅含 **`1,116`** 唯一词元（`3,530` 粗义项行、`309` 严格 Tier-1 可展示行），且**无音标列、无例句列**，`#232` 质量未通过，`#172` 未挂载任何 `DictionaryPort` 候选适配器（`replaces_legacy_en_core_dict=false`）。
   - **结论**：手动点词继续 100% 走既有 `en_core_dict.sqlite`，**不批准**执行 `#174`。

---

## 3. Windows 候选软件功能验证矩阵（`ea4e8845`）

| 验收维度 | 候选验证结论 | 实测值 / 事实 | 证据路径 / 命令 |
| :--- | :---: | :--- | :--- |
| **默认发版态关闭（`default_enabled=false`）** | **PASS（软件行为）** | 默认组合根（`enableCandidateSemanticPack: false`）保持 `tierUnavailable`，不自动启用候选包；隔离 Release `default_off` 模式启动 5s 正常且提取 `en_core_dict.sqlite` | `apps/echo_app/test/candidate_semantic_pack_root_integration_test.dart` (Test 1/3)；`E:\Fresa-QA\issue173_gate_b_candidate_qa\launch_default_off.ps1` |
| **覆盖率（候选 `v3.4`）** | **BELOW_GATE_B（如实记录）** | `309/3,530` 严格 Tier-1 行；dev 代理 A2–C1 覆盖率 **`11.53%–19.62%`**；封存 360 黄金集 `show_gloss` 安全发射 **`6/255` (`2.35%`)**；7,929 句盲听原始池缺失（`UNKNOWN`） | [`f3-phase-b3-v34-metrics.json`](f3-phase-b3-v34-metrics.json)；[`f3-phase-b3-v34-go-no-go.md`](f3-phase-b3-v34-go-no-go.md) |
| **准确率 / 不可用态** | **FAIL_QUALITY / PASS_FAIL_CLOSED** | `#232` 200 条双盲 **`FAIL`**（193/4/3）；黄金集 `must_reject` 泄漏 **`0/105`**；`Hmm`（语气词）与 `absorb`（`context_required_only`）严格留白零旧库兜底；1 字节篡改 `gloss_db.sqlite` 被立即拒载 | `packages/adapter_storage/test/v34_candidate_pack_contract_test.dart` + `semantic_pack_adapters_test.dart` (**6/6 PASS**，真实 `FRESA_V34_PACK_DIR`) |
| **三视图一致性** | **PASS（候选接线）** | 挂载真实 `v3.4` 包于盲听句 `Hmm electron complexity absorb.`：普通播放、单句精学、全屏播放逐字输出 **`['电子', '复杂性']`**，`DictionaryPort` Spy 调用 **`0`** 次 | `candidate_semantic_pack_root_integration_test.dart` (**3/3 PASS**)；截图 `gate_b_01` / `gate_b_02` / `gate_b_03` |
| **预分析不卡播 & Seek 抢占取消** | **PASS（自动化 + 隔离启动）** | 真实后台 `Isolate`（`buildCandidateSemanticPackWorker`）执行预分析，Seek 立即取消旧 `CancelToken` 并丢弃迟到结果；隔离 Release `candidate_optin` 模式冷启 5s 稳定运行无崩溃 | `candidate_semantic_pack_root_integration_test.dart` (Test 2/3)；`E:\Fresa-QA\issue173_gate_b_candidate_qa\launch_candidate_optin.ps1` |
| **按需安装 / 卸载零伤学习数据** | **PASS（底层）/ 实际不可用（GUI）** | 底层 `SemanticResourcePackManager` 安装、版本化替换、卸载清空 `cue_gloss_cache` 且零伤 `personal_familiarity` / `language_profiles` / `flashcards`，卸载后三视图立即回归严格留白；**端内缺少安装/卸载 GUI 按钮** | `semantic_pack_adapters_test.dart` + `candidate_semantic_pack_root_integration_test.dart`；截图 `gate_b_05` |
| **合规署名 `NOTICE` 展示** | **PASS（包审计）/ 实际不可用（GUI）** | `NOTICE` SHA-256 强校验通过，`license_audit` `finding_count=0`，Octanove CC BY-SA 物理隔离；**设置页尚无面向用户的 `NOTICE` 展示入口** | `f3-phase-b3-v34-metrics.json`；`packages/feature_settings` 只读扫描 |
| **手动点词（覆盖/音标/多释义/例句/制卡）** | **PASS（旧库回归）/ NO-GO（候选替换）** | 既有 `en_core_dict.sqlite`（28,488 词条）手动点击 `electron` 正常展示音标、释义与制卡且不污染自动盲听；候选 `v3.4`（1,116 词元、无音标/例句、未接 `DictionaryPort`）**不可替换旧库** | `audit_173_dbs.py` 量化对比；截图 `gate_b_04` |
| **架构零豁免守卫** | **PASS** | `dart run tool/check_architecture.dart`：**`0 violations`**（29 条启用规则，0 待收紧规则，375 个 Dart 文件，23 个 pubspec） | 本地复跑于 `ea4e8845` |

---

## 4. Windows 独立隔离验收包与归档截图

### 4.1 独立 Windows Release 验收包（不覆盖、不污染 `#214` 目录与真实 `%APPDATA%`）

- **验收目录**: `E:\Fresa-QA\issue173_gate_b_candidate_qa\`
- **可执行文件**: `E:\Fresa-QA\issue173_gate_b_candidate_qa\release_ea4e884_isolated\echo_app.exe`（基于 `ea4e8845` 干净构建，耗时 `82.2s`）
  - `echo_app.exe` SHA-256: `C186C5655687A4FD68B5FB92131782088BB530715B9491F5DA526BF62318F8EF`
  - `libmpv-2.dll` SHA-256: `D5F0694B08C124E785D858D00082F3E3B158DD9138BFC48C0382BF1EB443A5FC`
- **隔离启动脚本**（强制要求 `ECHO_QA_DATA_DIR`，缺失时立即退出，物理阻断接触真实 `%APPDATA%`）：
  1. 默认关闭态（发版行为）：`powershell -ExecutionPolicy Bypass -File E:\Fresa-QA\issue173_gate_b_candidate_qa\launch_default_off.ps1`（数据目录 `data_default_off\`）
  2. 候选包启用态（仅内部验收）：`powershell -ExecutionPolicy Bypass -File E:\Fresa-QA\issue173_gate_b_candidate_qa\launch_candidate_optin.ps1`（数据目录 `data_candidate_optin\`，自动挂载 `SemanticResourcePacks\en`）
- **真实 `%APPDATA%\app.echospeak\echo_app` 零污染复核**：双模式静默启动实测（各 5s 存活无退出）前后，真实目录全部 12 项文件大小与 `LastWriteTimeUtc` 完全一致（`echo_speak.sqlite` `2026-12-24 17:59:01Z`、`en_core_dict.sqlite` `2026-12-21 16:51:11Z`、`global.sqlite` / `study_en.sqlite` `2026-12-25 17:51:56Z`–`17:52:44Z`）。

### 4.2 真实候选包组合根验证截图（`docs/qa/assets/stage-295-f2-gate-b-candidate/`）

| 截图 | 字节数 | SHA-256 | 验证内容 |
| :--- | ---: | :--- | :--- |
| `gate_b_01_candidate_normal_blind.png` | `291,400` | `99EF5A3454A8E5D2C7C49B7E7A716292BBFFAB89341BFD78C2B7CAA873364E4A` | 真实 `v3.4` 包：普通播放盲听显示 `electron`→`电子`、`complexity`→`复杂性`，`Hmm`/`absorb` 严格留白 |
| `gate_b_02_candidate_sentence_study.png` | `164,766` | `CB9C3B033611B141C6A11F899A69BD103027634148CF0FB326A95CADFA1C3DA1` | 真实 `v3.4` 包：单句精学面板与普通播放逐字一致 |
| `gate_b_03_candidate_fullscreen_blind.png` | `48,532` | `31FADBAD782B505E90868486303FE329B166C0D855310B4B298F5C30AF846C22` | 真实 `v3.4` 包：全屏盲听与普通播放逐字一致 |
| `gate_b_04_manual_lookup_legacy_dict.png` | `295,743` | `9D6CF9D20804D30F419B05676FA8CA532D42B33AB88A7186422B747F383EBBA2` | 真实 `en_core_dict.sqlite` 手动点词 `electron`（音标/释义/制卡正常，双通道物理隔离） |
| `gate_b_05_post_uninstall_unavailable.png` | `290,015` | `D6779AEEC8CAC0F037C5B788585EEED933F41AC2BDEE9049A68D94457076F7E3` | 调用 `uninstallPack(StudyLibraryId.en)` 后立即恢复严格留白（`0` 个 `BlindGlossHint`） |

---

## 5. 物理 iOS / iPadOS 真机执行清单（`NOT_RUN` — 待物理真机与用户签核）

> [!IMPORTANT]
> 本节全部条目当前状态为 **`NOT_RUN（待物理 iPhone / iPad 真机独立验收）`**，**严禁以 Windows 实测或模拟器结果替代**。仅在具备签名真机安装包与用户实测留痕后由用户逐项勾选签核。

### 5.1 前置环境准备（真机）
- [ ] **设备**：物理 iPhone（如 iPhone 15/16 系列）+ 物理 iPad（支持横竖屏与 Split View / Slide Over）。
- [ ] **构建**：基于含 `#172` 及后续修复的 `master` 签名构建真机包（记录 Commit SHA、Xcode / iOS 版本、候选开关状态）。
- [ ] **隔离数据**：使用独立测试语库与测试媒体（含已知生词 `electron` / `complexity` / 语气词 `Hmm` / 多义词 `absorb`），不污染正式学习库。

### 5.2 真机执行步骤与通过判据

| # | 验证项 | 执行步骤 | 通过判据 | 真机结果 |
| :---: | :--- | :--- | :--- | :---: |
| 1 | **默认发版关闭态** | 安装默认配置包（未装候选语义包），进入设置页与全屏抽屉，播放测试视频切至「盲听」 | 「盲听显示极简释义」开关禁用并说明原因；普通/全屏/单句三视图严格留白，零旧词库泄露；手动点词/UK+US 发音/制卡正常 | **`NOT_RUN`** |
| 2 | **候选包按需安装与完整性校验** | 在测试构建中挂载冻结候选包（经测试入口/程序化接口导入；端内安装 UI 属设计未批准范围），并额外验证 1 字节篡改包 | 合法包校验通过并启用；篡改包立即拒载并回落 `ResourceUnavailable`，不闪退 | **`NOT_RUN`** |
| 3 | **三视图逐字一致性（iPhone 竖/横 + iPad）** | 播放同一含 `Hmm electron complexity absorb.` 的字幕句，依次查看普通播放盲听、单句精学、全屏盲听（含竖屏↔横屏旋转及 iPad Slide Over） | 三视图展示的短释逐字一致；`Hmm` / `absorb` 严格留白；无 `RenderFlex overflow` 或遮挡 | **`NOT_RUN`** |
| 4 | **后台预分析不卡播 & 内存/发热** | 连续播放长字幕视频并频繁 Seek / 切换音轨 / 切前后台 | 音视频播放无卡顿、无掉帧、无 jetsam 闪退；Seek 后旧修订释义不闪烁错位 | **`NOT_RUN`** |
| 5 | **卸载零损伤学习数据** | 创建切片、单词闪卡、听写记录后执行卸载语义包，重启 App | `cue_gloss_cache` 清空且三视图立即恢复留白；原有闪卡、切片、熟词度与语库设置 100% 完整保留 | **`NOT_RUN`** |
| 6 | **合规署名 `NOTICE` 真机验证** | 端内无合规署名阅读页（设计未批准新增界面）；证据为已安装包内 `NOTICE`（SHA-256 `f4749b6f...`）与 `license_audit` 0 违例 | 已安装候选包目录内 `NOTICE` 文件存在、校验通过且与 CC BY-SA 隔离声明一致 | **`NOT_RUN / 实际不可用`** |
| 7 | **手动点词接替评估（仅当 `#232` 通过且新词库具备音标/例句/覆盖率后）** | 在真机点词查词、听 UK/US 发音、看多义与例句并加入 FSRS 闪卡 | 由用户独立评估并决定是否签核批准 `#174` 移除旧 `en_core_dict.sqlite` | **`NOT_RUN`（当前阻塞于 `#232`）** |

### 5.3 最终签核栏（仅由业主填写，Agent 严禁代签）

- [ ] **Windows 端 F2 门禁 B 正式结论**：待 `#232` 与量化指标达标后签核（当前：**候选软件功能已验证，正式上线 `NO-GO`**）
- [ ] **iOS / iPadOS 端 F2 门禁 B 正式结论**：**`NOT_RUN`**（待真机实测后签核）
- [ ] **是否批准执行 `#174`（切换 `DictionaryPort` 并删除旧 `en_core_dict.sqlite`）**：**`NO`（当前阻塞于 `#232` FAIL、无音标/例句/覆盖率缺口及真机未验）**
