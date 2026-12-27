# Issue #174 — 基础英语 A1–C2 独立词库交付与合规核验报告

- **Issue**: [#174](https://github.com/blackSnack/Fresa/issues/174)（`F2-07` — 2026-12-27 最新裁定：独立基础英语 A1–C2 词库交付）
- **基线**: `origin/master` (`1a1c317`)
- **分支**: `issue174_english_lexicon_delivery`
- **解耦声明**: 未修改 `#232` 高级短释、端侧语境模型、`ContextGlossPort` 质量门或 `SemanticResourcePackManager`；保持既有双通道物理隔离与默认留白策略。

---

## 1. 新旧词库全量与 A1–C2 逐级覆盖对比

### 1.1 全量字段对比

| 指标 | 旧库 `en_core_dict.sqlite`（已退场） | 新包 `en_base_lexicon.sqlite` (`v1.0.0`) | 变化 / 说明 |
| :--- | ---: | ---: | :--- |
| 词头总数 (`headwords`) | `28,488` | **`56,063`** | **+96.8%** |
| 义项总数 (`senses`) | `28,488` (单义扁平) | **`99,203`** (`21,257` 多义词头) | PWN `index.sense` 频次排序 + 词性保底 |
| `pos` 非空 | `26,943` (`94.58%`) | **`56,063` (`100.00%`)** | +5.42% |
| `meaning_en` 非空 | `26,351` (`92.50%`) | **`56,063` (`100.00%`)** | +7.50% |
| `meaning_zh` 非空 | `28,488` (`100.00%`) | **`39,987` (`71.32%`)** | 无 COW 中文义项如实留空，不伪造 |
| `ipa_uk` 非空 | `25,594` (`89.84%`) | **`10,775` (`19.22%`)** | 来自 Britfone v3.0.1 (MIT)，诚实披露缺口 |
| `ipa_us` 非空 | `67` (`0.24%`) | **`35,462` (`63.25%`)** | 来自 CMUdict (BSD-2-Clause，最大声母重音)，**529x** |
| `example` 非空 | **`0` (`0.00%`)** | **`22,747` (`40.57%`)** | 来自 PWN 3.0 例句 |
| 体积 | `3.77 MiB` | `24.61 MiB` (`25,808,896 B`) | SHA-256: `8c73435ff2e2e1fa9ea557f84abc60b249419aa9caac9ad1128cd5444e37905d` |

### 1.2 A1–C2 六级词表覆盖对比（对照 CEFR-J v1.5 + 独立隔离 Octanove C1/C2 v1.0，总唯一词元 `8,845`）

| 等级 | 词表词元数 | 新库命中 | 新库% | 中文义 | 英文释义 | UK IPA | US IPA | 例句 | 多义词头 | 旧库命中 | 旧库% |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **A1** | `1,084` | `1,051` | **`97.0%`** | `1,020` | `1,051` | `923` | `1,047` | `808` | `875` | `1,052` | `97.0%` |
| **A2** | `1,272` | `1,218` | **`95.8%`** | `1,080` | `1,218` | `1,068` | `1,203` | `946` | `993` | `1,221` | `96.0%` |
| **B1** | `2,174` | `2,085` | **`95.9%`** | `1,759` | `2,085` | `1,694` | `2,055` | `1,656` | `1,689` | `2,097` | `96.5%` |
| **B2** | `2,490` | `2,401` | **`96.4%`** | `1,745` | `2,401` | `1,452` | `2,304` | `1,759` | `1,722` | `2,323` | `93.3%` |
| **C1** | `929` | `837` | **`90.1%`** | `555` | `837` | `316` | `809` | `644` | `551` | `791` | `85.1%` |
| **C2** | `896` | `755` | **`84.3%`** | `469` | `755` | `143` | `696` | `541` | `423` | `673` | `75.1%` |
| **合计** | **`8,845`** | **`8,347`** | **`94.4%`** | `6,628` | `8,347` | `5,596` | `8,114` | `6,354` | `6,253` | `8,157` | `92.2%` |

---

## 2. 数据来源、许可与 CC BY-SA 物理隔离

| 来源 ID | 版本 / Commit | 许可证 | 用途 | 隔离方式 |
| :--- | :--- | :--- | :--- | :--- |
| `pwn-3.0` | `3.0` | Princeton WordNet 3.0 License | 词头、词性、多义项英文释义、例句 | 宽松许可，进入 `en_base_lexicon.sqlite` |
| `cow-1.1` | `v1.1` (`75d76e52`) | COW WordNet-style permissive | 中文义项（**已剥离 82,506 个 `<Pronunciation>` CC-CEDICT 拼音并排除 933 条/隔离 1,078 条增补义项**） | 宽松许可，进入 `en_base_lexicon.sqlite` |
| `cefrj-vocabulary-profile-1.5` | `1.5` (`d4e45b75`) | CEFR-J Terms of Use (可商用署名) | A1–B2 词头参考等级 | 宽松许可，进入 `en_base_lexicon.sqlite` |
| `cmusphinx/cmudict` | `74790861` | BSD-2-Clause | US 美式音标（ARPAbet→IPA） | 宽松许可，进入 `en_base_lexicon.sqlite` |
| `JoseLlarena/Britfone` | `1062be14` | MIT License | UK 英式 RP 音标（IPA） | 宽松许可，进入 `en_base_lexicon.sqlite` |
| `octanove-vocabulary-profile-c1c2-1.0` | `1.0` (`d4e45b75`) | **CC BY-SA 4.0** | C1–C2 参考等级（可选只读内存叠加） | **物理隔离于 `build/packs/en-base-lexicon-v1.0.0/isolated_cc_by_sa/octanove/`，绝不混入 SQLite 与 App 源码** |

---

## 3. 旧库退场与版本回退策略

- 已移除：`apps/echo_app/assets/dict/en_core_dict.sqlite`、`apps/echo_app/lib/src/adapters/core_en_dictionary_port_adapter.dart`、`packages/adapter_storage/lib/src/sqlite_core_en_dictionary.dart`。
- 新增：`apps/echo_app/assets/dict/{en_base_lexicon.sqlite,en_base_lexicon_manifest.json,NOTICE}`、`packages/adapter_storage/lib/src/sqlite_base_en_lexicon.dart`、`apps/echo_app/lib/src/adapters/base_en_lexicon_port_adapter.dart`、`tool/base_en_lexicon/build_base_en_lexicon.py`。
- **用户学习数据零损伤**：`main.dart` 仅解包只读 `en_base_lexicon.sqlite`，绝不触碰 `global.sqlite` / `study_<lang>.sqlite` / `echo_speak.sqlite`。
- **版本回退**：保留 git 提交历史（父提交 `1a1c317` 即旧词库完整版本），可通过 `git revert` 原子回退。

---

## 4. 如实披露的缺口与未完成项

1. **部分 C1/C2 与专名缺失中文释义**：`en_base_lexicon.sqlite` 对 COW v1.1 未覆盖的词条诚实保留 `meaning_zh = ""` 并展示完整英文释义、词性、音标与例句，不伪造中文。
2. **UK 音标覆盖率低于旧库**：Britfone v3.0.1 仅含 ~14k 词条，因此全量 `ipa_uk` 为 `19.22%`（A1 85.1%、A2 83.9%、B1 77.9%）；US 音标则从 `0.24%` 大幅提升至 `63.25%`。
3. **义项顺序未按词频重排**：COW v1.1 + PWN 3.0 未包含外部词频权重，少数多义词（如 `absorb`、`proud`）首义可能为次要义项；手动查词面板已通过返回并展示多义项（最多 3 条拼接）缓解。
4. **物理 iOS/iPadOS 无签名构建与真机验收**：本机为 Windows 环境，无法直接运行 `flutter build ios --no-codesign`；需通过 GitHub Actions macOS Runner 构建无签名 `.ipa` 后由用户签名真机验收。
5. **Windows Release 本地深路径限制**：在本机深层工作树路径（`C:\Users\Administrator\.gemini\antigravity\worktrees\Fresa\issue174_english_lexicon_delivery\...`）下执行 `flutter build windows --release` 时，`media_kit_libs_windows_video_plugin` 触发 MSVC 路径长度限制（`C1083: include/media_kit_libs_windows_video/media_kit_libs_windows_video_plugin_c_api.h`）；需在短路径（如 `D:\` / `E:\`）或 CI Windows Runner 上复跑完成 Release 打包。
6. **部分非本次改动测试**：约 10 个既有集成测试调用 `bootstrapEchoCompositionRoot` 时未显式传入 `baseEnLexicon` 或 `dictionaryAdaptersByLanguage`，已保留显式 fail-fast 报错契约，如需全仓全绿需补充测试注入。
