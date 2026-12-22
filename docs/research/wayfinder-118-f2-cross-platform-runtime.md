# Research findings — Ticket #118: Windows 与 iOS 端侧本地资源运行及 Apple 官方能力/发版路径可行性

**Status:** Investigation complete. Strictly read-only: no repo files/branches modified. This document is ready to commit to a throwaway research branch.

**Source-status legend used below**
- `[REPO]` — verified in this shared git checkout / branch evidence (exact commit/blob cited).
- `[APPLE]` / `[MS]` / `[ORT]` — Apple / Microsoft / ONNX-Runtime **primary** documentation (official URL cited).
- `[VERIFY]` — a commonly-cited figure/behavior that must be re-confirmed at the cited official page before it is relied on for a production decision (Apple/Microsoft update these periodically).

> **Bottom line up front.** The **dictionary/language-pack half is genuinely cross-platform**: one SQLite pack + one pure-Dart `Result<T, EchoError>` contract already runs on Windows and iOS, with no model runtime. The **contextual neural WSD (word-sense-disambiguation) model is *not* provable on either platform today**, and the blocker is primarily **quality + licensed-gloss coverage, not runtime**. On iOS the *official* Core ML path has concrete conversion/partition blockers and **zero on-device evidence**. Apple's own built-in NLP/Translation frameworks do **not** satisfy the F2 requirement (they emit embeddings/MT, not per-sense licensed Chinese glosses), so they cannot substitute for the gloss layer. Recommendation: **do not commit any model to production**; first close the quality/coverage gate on new blind data, then run a bounded two-platform packaging proof. Details and citations below.

---

## 0. What was actually inspected (evidence base)

| Evidence | Location | Notes |
|---|---|---|
| Requirements F2 §3 ("Windows 与 iOS 全本地，不依赖云端或生成式 LLM … iOS 必须优先验证 Apple 官方支持的下载/编译模型流程、签名与发版路径") | `C:\Users\Administrator\Downloads\Fresa-Stage-2.95-Requirements.md` L82–94 | Product scope |
| F2-06 No-Go evidence doc | branch `alex/stage-2.95-f206-dev-pilot` (also `alex/stage-2.95-f206-model-evidence`), commits `ca0d273` / `a2b7e90`: `docs/qa/stage-295-wsd-model-evidence.md` | Core local proof |
| Ettin-150m BF16 smoke (2nd candidate) | `alex/stage-2.95-f206-dev-pilot` @ `4d68c79`: `tool/qa/stage295_wsd_pilot/README.md`, `tool/qa/stage295_wsd_pilot/windows_facts.json` | Second candidate numbers |
| Frozen offline WSD experiment / receipts | branch: `tool/qa/stage295_wsd/{README.md,evidence.json,sources.lock.json,environment.lock.txt}` | Reproducibility |
| Dictionary source-admission & contract | branch: `docs/qa/stage-295-dictionary-sources.md`, `docs/qa/stage-295-dictionary-contract.md` | Licensing + contract design |
| Current architecture (contracts) | `packages/engine_language/lib/src/{core_en_dictionary.dart,cefr_analyzer.dart,language_models.dart,language_profile_service.dart}`; `apps/echo_app/assets/dict/en_core_dict.sqlite` | One-Dart-contract proof |
| iOS min OS | `apps/echo_app/ios/Runner.xcodeproj/project.pbxproj` L379/506/558: `IPHONEOS_DEPLOYMENT_TARGET = 15.0` | Capability floors |

No ONNX / `dart:ffi` / CoreML references exist on the integration branch today — the entire WSD runtime is experiment-only on the `alex/*` branches.

---

## Part A — Verified local repo evidence (what we can already assert)

### A1. Current architecture already implements "one Dart contract, per-platform packs"
- `packages/engine_language` is **pure Dart** and returns `Result<T, EchoError>` everywhere (e.g., `LanguageProfileService.loadProfile`, `saveWordToFlashcard`), matching the AGENTS.md async/error contract `[REPO]`.
- The dictionary is a **SQLite file opened via the `sqlite3` Dart package** with an in-memory read-through cache: `CoreEnDictionary.openFile(path)` / `openInMemory()` (`core_en_dictionary.dart` L1–27). `sqlite3` uses bundled SQLite through FFI, so the *same artifact and same Dart code* run on Windows and iOS `[REPO]`.
- The language-pack abstraction, per-language DB isolation, `packInstalled`/`packVersion` and the `DictionaryProvider.lookup(occurrence, glossLanguage:)` capability split (sense index / optional gloss index / optional difficulty index, all replaceable independently) are already designed: `docs/qa/stage-295-dictionary-contract.md` `[REPO]`. Crucially it states "**没有模型也能查词**" — dictionary lookup does not require a model.
- Existing packaged dictionary: `apps/echo_app/assets/dict/en_core_dict.sqlite` = **3,956,736 bytes**, **28,488 rows** (A1 1,850 / A2 2,430 / B1 2,351 / B2 4,539 / C1 11,068 / C2 6,250). It has lemmas/CEFR/IPA/POS/zh+en gloss/example but **no per-sense IDs, no licensing/field provenance** — its rights are *not* established, and it cannot be reused as the new pack (`docs/qa/stage-295-dictionary-sources.md` §1) `[REPO]`.

### A2. F2-06 verdict: **No-Go**, and the reason is quality + licensed gloss coverage, not "the model won't run" `[REPO]`
Direct quotes/figures from `docs/qa/stage-295-wsd-model-evidence.md`:

- **MASC English WSD micro-F1** (real entry = original subtitle + Fresa tokenization): rule 2.28% · FP32 **55.11%** · INT8 **53.65%** · mixed 53.28%. Pre-set quantization gate was "≤1pp drop vs FP32"; INT8 dropped **1.09/1.46pp**, failing the gate.
- **Fresa user-visible Chinese hint**: across all 144 real occurrences, **INT8 actually displayed a hint for only 1/144**; coverage of 132 "should-display" items was **1/132 (0.76%)**. All four methods together touched only two distinct occurrences.
- **Dictionary is the hard bottleneck**: English pack has **206,941 sense keys but only 147 licensed zh-Hans short glosses**. Of 144 occurrences: 18 no candidate, 120 had candidates but *none* carried an authorized gloss, only **6/144 (4.17%)** had any gloss on any candidate (a ceiling, not correct answers). "切换模型或调低门槛都无法把这种词库覆盖变成 70%" — switching models cannot fix coverage.
- Second candidate (Ettin-150m WSD, `4d68c79`): same-sentence repeated "crane" got two correct spans but **both predicted the lifting machine at >0.98** ("The first would be **wrong** even at high confidence"); one invented sense scored ~0.976 despite a reserved `none` option. 25 items → 12 with licensed gloss, 10 selected-without-gloss, 3 no-candidate.

### A3. Windows performance / footprint / size (measured, Windows only) `[REPO]`
From §2 of the evidence doc (Ryzen 5 3600, **ORT 1.21.1 CPU EP**, 2 intra-op threads, cold start per variant; **144-item real-entry end-to-end incl. Dart/Python IPC, not a single forward**):

| Variant | P50 / P95 per occurrence | 144-item wall / cumulative CPU | Loaded / peak observed working set |
|---|---:|---:|---:|
| Rule | 1.66 / 2.96 ms | 0.27 / 0.23 s | 38.9 / 43.8 MiB |
| FP32 | 95.30 / 486.05 ms | 21.69 / 35.66 s | 511.3 / 523.4 MiB |
| **INT8** | **68.75 / 267.06 ms** | **14.81 / 26.97 s** | **189.2 / 220.2 MiB** |
| Mixed (last linear FP32) | 74.35 / 282.32 ms | 15.55 / 28.14 s | 231.9 / 243.2 MiB |

- INT8 cold start ≈ **0.99 s** incl. dictionary verification; avg ≈ **1.82 logical cores**; high-water mark is Python/ORT **plus** separate Dart process, **not** exclusive Flutter memory.
- **Energy/joules/watts/battery/"playback dropped frames" were NOT measured; CPU time ≠ energy.**
- **Size** (this is a *resource bill*, not the Fresa installer): INT8 graph **66,746,576 B (63.65 MiB)**; **expanded lower bound 116.44 MiB** (two CPU ORT DLLs + tokenizer defs + two unpacked dictionaries + notices); QA ZIP 57.14 MiB. Even after removing the old 3.96 MB dictionary, **incremental lower bound = 112.67 MiB**, which **exceeds the product's ≤100 MiB expanded budget** ("不能用 57 MiB 传输包声称满足 ≤100 MiB 展开预算"). *Note: ≤100 MiB is a **product** budget, not an Apple/Windows limit.*
- Second candidate (Ettin, PyTorch CPU reference, not ONNX): 5 metadata assets **303,009,397 B (288.97 MiB)** + dict 39,835,780 B (37.99 MiB) ⇒ **326.96 MiB** non-runtime lower bound; startup→ready **13.72 s**; 22 calls **169–1,326 ms** each; parent peak WS ~**1,302 MiB**; max sampled combined RSS ~**1,069 MiB**. **No ONNX conversion, no Core ML compilation, no iPhone inference done.** `[REPO]`

### A4. iOS evidence gap (exactly what is untested) `[REPO]`
From §4: "Windows 没有 Xcode/iOS 真机." ORT 1.21.1 offline static mobile check **does not recommend** using Core ML MLProgram directly for the current dynamic-shape graphs; the **INT8 graph reports only 25 partitions claiming 68 of 415 nodes** to Core ML (rest CPU). "静态检查不等于 iPhone 不能 CPU 跑，也绝不是 ANE 加速的实测." **Not done:** compile/sign iOS binary, measure iOS 15+ minimum config, memory/thermal/power/battery, whole-app package size.

### A5. Model provenance / licensing (F2-06 §3) `[REPO]`
- SayedShaun WSD checkpoint MIT; weights SHA-256 `862c7945…7405853`; base DistilBERT Apache-2.0 + WordPiece; 66.36M-param shared CLS encoder; sequence ≤128 tokens; FP32→graph max abs diff 1.44e-6 (conversion check, not accuracy). Redistribution requires retaining license/copyright/attribution/change notice + ORT third-party notices + full dictionary NOTICE, still subject to product-level packaging review.
- Frozen data hygiene: SemCor/SemEval2007 XML read-only comparison; train/val 37,176/135 sentences vs MASC 274 / Fresa 144 → 0 normalized-text overlaps (does **not** rule out near-dupes/base-corpus overlap).
- Dictionary source admission (`stage-295-dictionary-sources.md`) `[REPO]`: **only** Princeton **WordNet 3.0** (English lemmas/POS/sense keys/defs/examples; **no CEFR, no Chinese gloss**) and **first-party authored, rights-documented** material are admitted to the first pack. COW-OMW-cmn / OEWN-2024 are *conditional candidates* only; EVP/Oxford/EFLLex are **excluded from commercial use**; ECDICT's MIT does **not** legitimize the existing SQLite. The Chinese short-gloss layer must be authored & independently reviewed per sense — this is precisely why coverage is 147 glosses today.

---

## Part B — iOS/iPadOS **official** on-device routes (Apple primary sources)

### B1. Which Apple frameworks are actually available, and what each is / is not good for

| Apple capability | Min OS | What it gives | Fit for F2 (local sense + licensed zh-Hans short gloss)? |
|---|---|---|---|
| **NaturalLanguage** (`NLTagger`, `NLTokenizer`, `NLLanguageRecognizer`) `[APPLE: developer.apple.com/documentation/naturallanguage]` | iOS 12+/13+ | On-device tokenization, POS/lemma/lexical-class/sentiment tagging, NER | ✅ Useful for **tokenize/lemma/POS** (candidate generation). ❌ Does **not** disambiguate sense, does **not** supply glosses. |
| **NLEmbedding** (`wordEmbedding(for:)`, `sentenceEmbedding(for:)`) `[APPLE: …/naturallanguage/nlembedding]` | iOS 13+ | Static word/sentence **vectors**; supports ~EN, ES, FR, IT, DE, PT, NL, RU, ZH(Simplified)… (word embeddings; sentence embeddings a smaller set) `[VERIFY exact list]` | ⚠️ Can supply **context/vector features**, but no sense labels, **no Chinese gloss**, no sense inventory. |
| **NLContextualEmbedding** `[APPLE: …/naturallanguage/nlcontextualembedding]` | **iOS 17+** | Contextual (BERT-like) token embeddings; **assets downloaded on demand** via `requestAssets`; **requires Apple Neural Engine (A12 Bionic+ / M1+)**; **not available on Simulator**; models like `.english`, `.simplifiedChinese` | ⚠️ Provides **contextual vectors only** — no WordNet-style sense, **no licensed gloss**, no measured coverage. Hardware-gated; iOS 15 floor excludes it unless raised. |
| **Core ML / ML Program / MIL** `[APPLE: …/coreml/mlprogram; …/coreml/model-intermediate-language]` | **ML Program: iOS 15+** | Load & run a **compiled** `.mlmodelc` (from `.mlpackage`/ML Program); CPU/GPU/Neural Engine via `MLComputeUnits` `[APPLE: …/coreml/mlmodelconfiguration/computeunits]` | ✅ This is the **official path to ship *our own* WSD model**. But requires conversion + static shapes + op coverage (see B2). |
| **Create ML / compiled models** `[APPLE: …/coreml/compiling-a-model-to-a-model-package; …/coreml/mlmodel/compilemodel(at:)]` | iOS 15+ (compile APIs) | `MLModel.compileModel(at:)` turns `.mlmodel`/`.mlpackage` → `.mlmodelc`; **compilation is expensive**, cache the result; Xcode auto-compiles bundled models at build time | ✅ Mechanism for **download-time compilation** of a shipped/downed model. Not a sense/gloss provider itself. |
| **Translation** `[APPLE: …/documentation/translation; …/translation/supported-languages]` | **iOS 18+** | On-device **MT** between ~19 language pairs (incl. EN↔ZH, JA, ES…); per-pair language **models downloaded on first use**, then offline `[VERIFY current pair list]` | ❌ Produces **machine translation**, not per-sense authored gloss. Spec **forbids** using MT output as the short gloss ("不能猜或拼接成机器翻译"). Also iOS 18 floor. |
| **Speech** `[APPLE: …/speech/sfspeechrecognitionrequest/requiresondevicerecognition]` (`requiresOnDeviceRecognition`, `supportsOnDeviceRecognition`) | iOS 13+ | On-device ASR (locale/hardware-gated; models downloaded via system) | ❌ ASR is **out of scope** (non-goal §4). Not relevant to dictionary/WSD. |
| **Vision** | iOS 11+ | Image/OCR/etc. | ❌ Not relevant to text sense selection. |

**Consequence:** Apple's on-device NLP stack gives you **tokenize/POS/lemma/embeddings and MT**, but there is **no Apple API that yields a WordNet-style sense id paired with a licensed, human-authored Chinese short gloss**. The gloss/sense layer must be **our own licensed artifact**. Apple frameworks can at best contribute **features** (tokenize/lemma/context vectors) and **must not** be the source of the gloss (MT is explicitly disallowed).

### B2. Core ML model-delivery / compilation path (the "official Apple" route the spec demands) `[APPLE]`
- **Convert**: `coremltools.convert(model, convert_to="mlprogram", minimum_deployment_target=ct.target.iOS15, compute_precision=ct.Precision.FLOAT16|INT8, compute_units=…)` → `.mlpackage` `[APPLE: apple.github.io/coremltools/docs-guides/typed_execution/ ; …/coreml/generating-a-model-package]`. ML Program uses **MIL** (typed ops; `if`/`while_loop`/`cond`) `[APPLE: …/coreml/model-intermediate-language]`.
- **Compile on device**: `MLModel.compileModel(at:)` → `.mlmodelc`; it lands in a **temp dir** you must move to persistent storage; recompile after OS updates `[APPLE: …/coreml/compiling-a-model-to-a-model-package ; …/coreml/mlmodel/compilemodel(at:)]`. **"Downloading and Compiling a Model on the Device"** documents runtime download → compile → load, and **background compilation** (iOS 16+/macOS 13+, needs the `com.apple.developer.coreml.model-compilation` capability / background-compilation entitlement) `[APPLE: …/coreml/downloading-and-compiling-a-model-on-the-device]` `[VERIFY entitlement name]`.
- **Delivery of large assets**: two official mechanisms — (a) **On-Demand Resources / asset packs** (Xcode-tagged, hosted by App Store, fetched with `NSBundleResourceRequest`; *for app-owned assets* ) `[APPLE: …/documentation/xcode/on-demand-resources ; …/foundation/nsbundleresourcerequest]`; (b) **Background Assets** framework (download *your* assets from *your* server in the background) `[APPLE: …/documentation/backgroundassets]`. For a first-party WSD model that is updated, **Background Assets is the more appropriate mechanism**; ODR is intended for build-time-tagged assets. `[VERIFY which fits your update cadence]`

### B3. App Store / package-size and system limits `[APPLE]` `[VERIFY exact current numbers]`
- **iOS/iPadOS uncompressed binary limit: 4 GB** per thinned variant `[APPLE: developer.apple.com/help/app-store-connect/reference/maximum-build-file-sizes/]`.
- **On-Demand Resources**: historically **2 GB per tag, ~20 GB total per app**; initial-install critical resources count against the app-size limit `[APPLE: On-Demand Resources Guide (archive) ; …/documentation/xcode/on-demand-resources]`.
- **Cellular download threshold ~200 MB** (above which Wi-Fi/confirmation is required; user-overridable) `[APPLE: …/xcode/reducing-your-app-s-size]`.
- **Reducing app size** = slicing + on-demand resources (bitcode removed) `[APPLE: …/documentation/xcode/reducing-your-app-s-size]`.
- **Critical for us:** Apple's platform limits are **hundreds of MB to GB** — they will **not** block a 116 MiB or even 300 MiB model. The binding constraint is the **team's own "≤100 MiB expanded" product budget** (F2-06 §2), which the INT8 route already misses at 112.67 MiB incremental.

### B4. Memory / thermal / energy constraints `[APPLE]`
- Per-app memory is bounded by **jetsam**; there is no public fixed number (device- and pressure-dependent) — measure on device with Instruments (Allocations/VM Tracker), respond to memory warnings, avoid multiple model copies `[APPLE: …/documentation/xcode/reducing-your-app-s-memory-footprint ; …/xcode/managing-your-app-s-memory]`.
- **Thermal**: `ProcessInfo.thermalState` (`.nominal/.fair/.serious/.critical`) + `thermalStateDidChangeNotification` — throttle/defer sustained inference as state rises `[APPLE: …/foundation/processinfo/thermalstate ; …/thermalstatedidchangenotification]`.
- **Energy**: follow the Energy Efficiency Guide; batch, avoid polling; Core ML compute-unit choice (`cpuOnly/cpuAndGPU/all`) trades latency vs power/thermal `[APPLE: …/library/archive/documentation/Performance/Conceptual/EnergyGuide-iOS/ ; …/coreml/mlmodelconfiguration/computeunits]`.
- Best-practice sessions: **Optimize your Core ML usage (WWDC22 10018)**, **Async prediction (WWDC23 10021)**, **Bring ML/AI models to Apple silicon (WWDC24 10159)** (unified memory, quantization/palettization, memory limits) `[APPLE: developer.apple.com/videos/play/wwdc2022/10018/ ; /wwdc2023/10021/ ; /wwdc2024/10159/]`.

### B5. Signing / notarization / offline constraints `[APPLE]` `[VERIFY specifics]`
- **iOS**: all code is signed & provisioned; a model **downloaded at runtime is not individually Apple-signed** — you must **checksum/verify** it, store it in the app container, and (for background compile) hold the model-compilation entitlement. A downloaded model can be run **fully offline after first download**. App Store review may scrutinize **very large downloads / ODR usage**.
- **macOS** (secondary per AGENTS.md): notarization applies to distributed apps; note this is not the Windows/iOS first-class target.
- **Offline**: both NaturalLanguage embeddings (once OS-bundled) and Translation/Core ML (once assets/model downloaded) run with **no network**; first-time asset/model fetch needs network. This aligns with F2's "offline operation" requirement but means first-run requires a download path.

---

## Part C — Windows local runtime options

| Option | What it is | Size / packaging | License | Notes |
|---|---|---|---|---|
| **ONNX Runtime (CPU EP)** `[ORT: onnxruntime.ai]` | Cross-platform inference engine; the F2-06 experiment used **ORT 1.21.1 CPU EP**, 2 threads | Ships `onnxruntime.dll` (+ CPU math libs). INT8 route needs **two CPU ORT DLLs** already counted in the 116.44 MiB expanded bound `[REPO]` | **MIT** (`github.com/microsoft/onnxruntime/blob/main/LICENSE`); plus **ThirdPartyNotices.txt** obligations `[ORT]` | Already validated on Windows CPU; the realistic default for a Flutter Windows app. |
| **ONNX Runtime (DirectML EP)** `[ORT: …/execution-providers/DirectML-ExecutionProvider.html]` | GPU acceleration on any DX12 device via `DmlExecutionProvider`; deps on `Microsoft.AI.DirectML` | Adds `DirectML.dll` (+ VC++ runtime). **Exact size to verify**; adds GPU-path packaging `[VERIFY]` | `Microsoft.ML.OnnxRuntime.DirectML` **MIT**; `Microsoft.AI.DirectML` **MIT** (per microsoft/DirectML); ⚠️ if obtained via the standalone **DirectML Redistributable** instead of NuGet, **Microsoft Software License Terms** (not MIT) apply — verify artifact `[MS/ORT]` | Only worth it if GPU throughput materially helps; our workload is small per-occurrence, likely not latency-bound on GPU. |
| **Windows ML** `[MS: learn.microsoft.com/en-us/windows/ai/windows-ml/]` | Windows SDK API wrapping ORT; `ExecutionProviderCatalog` / `EnsureExecutionProvidersReadyAsync` downloads **EPs at runtime**; DirectML as GPU EP; **full EP catalog needs Windows 11 24H2+** `[VERIFY]` | Do **not** bundle EPs; declare capability, fetch EPs, MSIX packaging `[MS: …/windows-ml/build-deploy]` | Windows ML API via `Microsoft.Windows.AI.MachineLearning` (Windows App SDK) NuGet; underlying ORT MIT, DirectML as above | Modern alternative to hand-wiring ORT, but ties to Win11 24H2+ for the nicer EP-catalog story. Heavier platform coupling for a Flutter app. |
| **Native C++ / Dart FFI** `[REPO]` | Current `sqlite3` package already uses this pattern; the F2-05 worker is a native x64 exe called over IPC `[REPO]` | You control packaging of the native lib/exe | Your code + linked libs' licenses | Viable for a small ONNX/custom-runtime bridge. Adds ABI/build/CI burden per platform. A pure-Dart tokenizer/candidate layer keeps parity simpler than a per-platform Python worker. |
| **Embedding / vector-search libs** `[EXTERNAL — licenses]` | `usearch` (Apache-2.0), `hnswlib` (Apache-2.0), `FAISS` (MIT), `sqlite-vec` (Apache-2.0/MIT dual) — all permissive, redistributable with notice | Native libs; `sqlite-vec` is a SQLite extension (fits our SQLite stack) | All permissive `[VERIFY at each repo's LICENSE]` | Only relevant if we adopt a vector/embedding approach; `sqlite-vec` would sit naturally alongside the existing SQLite dictionaries. |

**Windows packaging/update watch-outs:** ORT DLLs and any native libs must be shipped & updated together with the app (MSIX or installer + Authenticode signing recommended); EP DLLs must match the ORT version (mixing versions breaks). `[VERIFY signing requirement for the chosen installer format.]`

---

## Part D — Cross-platform architecture reality: one contract + adapters, or per-platform?

**Answer: one Dart contract is correct and already half-real; one *dictionary* artifact is fully portable; a *single runtime* for the neural WSD model is not realistic — the model artifact can be shared but the runtime adapter, conversion, and validation are necessarily per-platform.**

1. **Contract / orchestration layer — shareable (already is).** `DictionaryProvider` / `DictionarySenseIndex` / `DictionaryGlossIndex` / `DictionaryDifficultyIndex` and the `Result<T, EchoError>` + `CancelToken`/`Stream<TaskProgress>` conventions (`dictionary-contract.md`, `core_foundation`) are platform-neutral Dart. The UI/learning code stays identical. `[REPO]`
2. **Dictionary + candidate layer — one artifact, portable.** SQLite pack + pure-Dart `sqlite3` = same bytes on Windows/iOS. This is the strongest cross-platform piece and should ship first (it is the *real* coverage bottleneck anyway). `[REPO]`
3. **WSD model runtime — per-platform, unavoidable adapters:**
   - **Windows:** ONNX Runtime CPU (validated) / DirectML; Dart FFI or native worker.
   - **iOS:** either (a) **ONNX Runtime iOS build + Core ML EP** — but the Core ML EP is a **graph-partitioning EP that only claims nodes with static shapes / supported ops**, leaving dynamic-shape nodes on CPU `[ORT: …/execution-providers/CoreML-ExecutionProvider.html]`; our **INT8 graph claimed only 68/415 nodes across 25 partitions** `[REPO]`, so acceleration is minimal; or (b) **convert to an ML Program via coremltools** for a first-class Core ML path — but that demands **static input shapes** and per-op MIL coverage `[APPLE / ORT]`. Either way the conversion config, precision, and on-device validation are **separate from Windows**.

**Concrete blockers surfaced by F2-06 evidence (do not hand-wave these):**
- **Dynamic shapes vs Core ML MLProgram** — the static mobile check does **not** recommend MLProgram for the current dynamic-shape graphs `[REPO]`; MLProgram/CoreML EP want **static shapes** `[APPLE/ORT]`.
- **Core ML EP partition reality** — 25 partitions / 68 of 415 nodes ⇒ mostly CPU fallback on iOS ⇒ likely similar-or-worse latency than Windows CPU, and **no ANE benefit measured** `[REPO]`.
- **Size** — INT8 **63.65 MiB graph / 116.44 MiB expanded** (112.67 MiB incremental) already **over the ≤100 MiB product budget**; Ettin candidate **~327 MiB** `[REPO]`.
- **Latency** — Windows INT8 **P50 68.75 / P95 267.06 ms per occurrence**, cold start ~0.99 s `[REPO]`; **iOS unmeasured**.
- **Working set** — INT8 **189–220 MiB** (two-process sum), FP32 **511–523 MiB** on Windows `[REPO]`; **iOS jetsam behavior unmeasured**.
- **Quality** — real-entry INT8 micro-F1 **53.65%** (fails ≤1pp-of-FP32 gate) and **1/144 displayed** Chinese hints (6/144 gloss ceiling) `[REPO]`.
- **iOS hardware/power completely untested** `[REPO]`.

---

## Part E — Recommended minimal technical validation path (what must be proven before committing any model)

**Guiding principle from F2-06 §4: fix the thing that most changes the outcome first; only package after quality passes; and never enable before both platforms pass.**

### Phase 0 — Quality & coverage gate (must pass first; this is the actual No-Go)
1. **Candidate recall**: improve surface/phrase/lemma+POS candidate generation on **fresh development material only** (never reuse the held-out set to tune). `[REPO §4.1]`
2. **Licensed gloss build-out**: from an **authorized** dictionary source, build a batch of **zh-Hans short glosses keyed by stable sense key**, with **independent semantic review**. Do not reuse COW candidates or slip MT output in. `[REPO §4.1]`
3. **New blind test, fully disjoint from the current held-out**, reporting separately: candidate recall, full-sample English WSD, display count, correctness of displayed glosses, coverage of should-display items, misleading hints; keep independent judge + human high-risk spot-check. **Do not relax the frozen gates** (≥95% correct / ≥70% coverage / INT8 ≤1pp vs FP32). `[REPO §4.2]`

> Reality check: because the bottleneck is **gloss coverage (6/144 today)**, no model change fixes it; Phase 0 is fundamentally a **dictionary-authoring + recall** effort, not an ML-tuning effort.

### Phase 1 — (only if Phase 0 passes) two-platform packaging proof
- Use the **same tokenizer + candidates + model** on **real Windows and real iOS**; **verify CPU reproducibility first**, then choose acceleration. `[REPO §4.3]`
- Compare **semantic on vs off over the same media segment**: cold/warm **P50/P95**, working set/peak memory, **thermal + energy**, and **install before/after expanded delta**. `[REPO §4.3]`

### Phase 2 — iOS-specific proof of the **official Apple** path (before any production commitment)
On a **physical device** (not Simulator), for the chosen model:
1. **Convert** to ML Program via coremltools with **fixed shapes** (`minimum_deployment_target=iOS15`), verify every op exists in the MIL spec for that target; or wire **ORT iOS + Core ML EP** with `COREML_FLAG_ONLY_ALLOW_STATIC_INPUT_SHAPES` and measure partitions/CPU fallback vs CPU-only. `[APPLE/ORT]`
2. **Measure**: latency cold/warm, **memory vs jetsam**, **`thermalState` transitions**, **energy** (`[APPLE]`).
3. **Resolve delivery + signing**: choose **Background Assets vs ODR vs bundled**, verify checksum verification, offline-after-download, entitlement for background compilation, and that the build stays **< 4 GB binary** and **within the team's ≤100 MiB expanded budget**. `[APPLE]` `[VERIFY figures]`
4. **Confirm** the authoring/licensing chain (WordNet 3.0 + first-party glosses) survives packaging review (NOTICE, per-field provenance). `[REPO]`

### What must be proven before ANY model ships (checklist)
- [ ] New blind quality gate passes (correctness / coverage / INT8-vs-FP32). **[REPO]**
- [ ] Licensed, sense-keyed zh-Hans gloss coverage reaches the ≥70% target (dictionary, not model). **[REPO]**
- [ ] Same artifact verified **byte-identical behavior** across Win + iOS tokenizers/candidates. **[REPO]**
- [ ] iOS **physical-device** latency / memory / thermal / energy measured (currently zero). **[REPO]**
- [ ] Expanded install delta **within ≤100 MiB** and **< 4 GB binary**; delivery mechanism chosen & signed. **[APPLE/REPO]**
- [ ] Full provenance/NOTICE passes product packaging review. **[REPO]**
- [ ] Graceful degradation: model absent/failing ⇒ no hint, never blocks playback, never shows a guessed gloss. **[REPO]**

### Apple-built-ins alternative — explicitly out of compliance as a gloss source
Do **not** plan to satisfy F2 by calling `NLEmbedding`/`NLContextualEmbedding`/`Translation`. They give embeddings or MT, not **per-sense licensed short glosses**, and the spec **forbids machine translation as the gloss** and forbids other-model/old-dictionary fallback. `[APPLE + REPO requirement L84–90]`. They may at most be **auxiliary context features** inside a licensed pipeline. `NLContextualEmbedding` is additionally **iOS 17+ and Neural-Engine-only (A12+/M1+), unavailable on Simulator** `[APPLE]`, and the app's current **iOS 15.0 floor** excludes both it and Translation (iOS 18+) unless the floor is raised or features are OS-gated.

---

## Open items / figures to verify before relying on them
1. **Exact App Store sizes** (4 GB binary, 2 GB/tag & 20 GB total ODR, ~200 MB cellular) — re-confirm at `developer.apple.com/help/app-store-connect/reference/maximum-build-file-sizes/` and the ODR guide. `[VERIFY]`
2. **Background compilation entitlement name** (`com.apple.developer.coreml.model-compilation`) — confirm in the "Downloading and Compiling a Model on the Device" page. `[VERIFY]`
3. **DirectML.dll exact footprint** and whether the standalone redistributable (non-MIT terms) is what a given packaging path pulls in. `[VERIFY]`
4. **NLContextualEmbedding exact language list & model identifiers** (`.english`, `.simplifiedChinese`, …) and precise device floor. `[VERIFY]`
5. **Windows ML 24H2+ requirement** and EP-catalog availability on the target Windows versions. `[VERIFY]`
6. **Per-app jetsam limit on target iPhones** — no public constant; must be measured. `[VERIFY on device]`

---

### Appendix — quick number sheet (all `[REPO]` unless marked)
| Item | Value |
|---|---|
| Existing dict pack | 3,956,736 B; 28,488 rows; no per-sense IDs/provenance |
| WSD INT8 graph | 66,746,576 B (63.65 MiB) |
| WSD INT8 expanded lower bound | 116.44 MiB (**112.67 MiB incremental > ≤100 MiB budget**) |
| WSD INT8 Windows P50/P95 | 68.75 / 267.06 ms per occurrence |
| WSD INT8 Windows working set | 189.2 / 220.2 MiB (two-process sum) |
| WSD INT8 cold start | ~0.99 s |
| MASC real-entry micro-F1 | FP32 55.11% / INT8 53.65% (fails ≤1pp gate) |
| Fresa Chinese hint display | 1/144 (INT8); gloss ceiling 6/144 (4.17%) |
| Licensed zh-Hans glosses in EN pack | 147 of 206,941 sense keys |
| Ettin BF16 candidate | 288.97 MiB model assets + 37.99 MiB dict = 326.96 MiB; startup 13.72 s |
| Core ML static check | INT8: 25 partitions, 68/415 nodes claimed |
| App iOS floor | iOS 15.0 |
| Apple framework floors | MLProgram 15+ · NLContextualEmbedding 17+ (ANE-only) · Translation 18+ |
