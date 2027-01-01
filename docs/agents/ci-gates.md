# CI Gates & Runner Measurement Manual

Operational manual for Echo Speak CI checks, isolated macOS runner wait measurement, artifact retention, A/B simulator boot experiments, and proposed two-tier gate changes.

> **Anti-Doc-Drift Rule**: Section 1 below reflects the active selective-module CI (`.github/workflows/ci.yml`) and full-release verification gate (`.github/workflows/release.yml`) on this branch/master. Historical baseline snapshots (§2) are preserved verbatim with their measurement dates for before/after comparison.

---

## 1. Current Active CI & Release Gate Structure `[CURRENT / 现状]`

### `.github/workflows/ci.yml` (Selective Module CI on PRs and Normal `master` Pushes)

```text
scope (ubuntu-latest, tool/ci/scope_resolver.py)
  ├─ verify (ubuntu-latest: arch/workflow guard + dart analyze + run_scoped_tests.py)
  ├─ verify-backend (ubuntu-latest: runs npm ci/typecheck/test ONLY if backend touched)
  ├─ windows-build-test (windows-latest, conditional) ──▶ build-windows (ubuntu fail-closed aggregator)
  ├─ ios-build-release (macos-15-intel, conditional)  ──┐
  └─ ios-sim-build (macos-15-intel, build ONCE)         ├──▶ build-ios (ubuntu fail-closed aggregator)
       ├─ ios-e2e-group-a (ZERO Flutter SDK; selected A suites via AOT driver_exe) ─┤
       └─ ios-e2e-group-b (ZERO Flutter SDK; selected B suites via AOT driver_exe) ─┘
```

| Job | Runner | Ruleset Required? | Execution Policy |
| :--- | :--- | :---: | :--- |
| `scope` | `ubuntu-latest` | — | Runs `tool/ci/scope_resolver.py`: dynamically discovers all `pubspec.yaml` / `package.json` / `tool/*/tests` modules (directory-agnostic), transitive dependents, `DomainEventBus` publish→subscribe edges, and static Dart import slices (`echo_app` & large packages). Fail-closed to `full` on git/base_sha errors, `ci.yml` self-change, or root lockfile edits; escalates unmapped code paths to `full_unit`. |
| `verify` | `ubuntu-latest` | **Yes** | Docs-only / backend-only PRs skip Flutter SDK setup (~15s). Dart/Flutter PRs run `arch_guard` + `check_workflows` + `dart analyze --fatal-infos apps packages tool` + `tool/ci/run_scoped_tests.py` (ONLY affected packages/files; `smb_connect` strict gate and Python `unittest` suites run when impacted). |
| `verify-backend` | `ubuntu-latest` | **Yes** | Runs `npm ci` + `tsc --noEmit` + `vitest run` ONLY when `apps/echo_backend/**` (or `ci.yml` / `ci:backend`) is impacted; otherwise verifies backend contract files (~5s). |
| `windows-build-test` → `build-windows` | `windows-latest` → `ubuntu-latest` | **Yes** (`build-windows`) | Runs Windows Release build + 3 real native tests (`smb_connect_transport`, real `libmpv-2.dll` filter, `dictation_sfx_player`) ONLY when Windows native code, `adapter_media`, `adapter_sources`, `smb_connect`, `platform_*`/`dictation_sfx_player`/`media_kit_*`, root lockfiles, `ci.yml`, or `ci:windows` label are impacted. Otherwise `build-windows` fail-closed aggregator verifies `scope` + `verify` + Windows project files (~8s). |
| `ios-build-release` / `ios-sim-build` → `ios-e2e-group-a` & `ios-e2e-group-b` → `build-ios` | `macos-15-intel` → `ubuntu-latest` | **Yes** (`build-ios`) | **Single Build-Once Reuse**: `ios-sim-build` compiles `ci_suite_runner_test.dart` (`Runner.app`) + AOT `driver_exe` (`dart compile exe`) ONCE and shares a SHA-256 verified bundle with Group A & Group B (ZERO Flutter SDK setup or duplicate Xcode builds on E2E runners). Runs ONLY affected suites (e.g., `smb_connect`/`adapter_sources` → `smb_align,issue296`; `adapter_media` → `playback_progress,clip_save`; opt-in labels `e2e:<suite>`, `e2e:group-a`, `e2e:group-b`, `full-ios`). Pure Dart/UI PRs & normal `master` merges skip macOS runners and complete via `build-ios` contract gate (~10s). |

**Agent Local Pre-Push Command (Single Source of Truth)**:
```bash
python3 tool/ci/scope_resolver.py --event local --emit-local-commands
```

**Opt-In PR Expansion Labels (Additive Only — Never Shrinks Scope)**:
- `ci:full` / `full-regression` / `release`: force full cross-platform regression.
- `ci:full-unit`, `ci:windows`, `ci:backend`, `full-ios`.
- `e2e:group-a`, `e2e:group-b`, `e2e:smb_align`, `e2e:issue296`, `e2e:subtitle_layout`, `e2e:playback_progress`, `e2e:clip_save`.

### `.github/workflows/release.yml` (Formal Release Full Verification & Traceable Publish Gate)

- **Triggers**: `push: tags: ['v*']` and `workflow_dispatch` (`tag_name`, optional `publish: true|false` for RC dry-run full verification before tagging).
- **Full Parallel Verification (Zero Duplicate Builds)**:
  1. `verify`: full `arch_guard` + `check_workflows` + `tool/ci/tests` + `dart analyze` + full workspace unit tests + `smb_connect` strict NDJSON gate.
  2. `verify-backend`: full Node 22 gateway typecheck + tests.
  3. `package-windows`: builds Windows Release ONCE with `--build-name`/`--build-number`, runs real `libmpv-2.dll`/SMB/SFX native tests against the packaged binary, embeds `PROVENANCE.txt`, packages ZIP.
  4. `package-ios`: builds iOS Release IPA ONCE with `--build-name`/`--build-number`, embeds `PROVENANCE.txt`, emits `gate_evidence.json`.
  5. `ios-sim-build` → `ios-e2e-group-a` (all 3 suites) + `ios-e2e-group-b` (all 2 suites) → `verify-ios-e2e`: fail-closed `e2e_evidence.py aggregate-ios` verifying all 6 iOS gates on identical `sha` / `tree_sha` / `run_id`.
- **Traceable Publish (`publish-release`)**: Gated on ALL 5 (`verify`, `verify-backend`, `package-windows`, `package-ios`, `verify-ios-e2e`). Publishes `EchoSpeak-<tag>-windows-x64.zip`, `EchoSpeak-<tag>-ios-unsigned.ipa`, `SHA256SUMS.txt`, and `RELEASE_VERIFICATION_MANIFEST.json`.
- **Failure Feedback Loop (`release-failure-triage`)**: On any release gate failure, emits module-attributed failure triage (`release_failure_triage.json` + Step Summary) pointing to owner module(s) and targeted fix PR label (e.g., `e2e:clip_save`) → open module issue → focused fix PR + targeted re-verify → merge → re-run full release verification on the new `origin/master` SHA.

---

## 2. Runner Wait Measurement Method `[CURRENT / 现状]`

Always report **macOS runner acquisition wait** separately from job execution time so runner pool congestion is never conflated with build/test regressions.

### Formula

```text
iOS runner wait = build-ios.startedAt − verify.completedAt
```

*(Strictly `build-ios.startedAt − max(verify.completedAt, verify-backend.completedAt)`; in practice `verify-backend` finishes in <1 min while `verify` finishes in 11–19 min, so `verify.completedAt` is the upstream gate.)*

### Reproducible Query Commands

**Bash / jq**:

```bash
gh run view <run_id> --json databaseId,headSha,event,status,conclusion,createdAt,updatedAt,jobs \
  --jq '{
    id: .databaseId, sha: .headSha[0:7], event, status, conclusion,
    jobs: [.jobs[] | {name, conclusion, startedAt, completedAt}]
  }'
```

**Windows PowerShell 5.1+**:

```powershell
$r = gh run view <run_id> --json databaseId,headSha,event,status,conclusion,createdAt,updatedAt,jobs | ConvertFrom-Json
$v   = $r.jobs | Where-Object { $_.name -eq 'verify' }
$win = $r.jobs | Where-Object { $_.name -eq 'build-windows' }
$ios = $r.jobs | Where-Object { $_.name -eq 'build-ios' }
[pscustomobject]@{
  RunId      = $r.databaseId
  Sha        = $r.headSha.Substring(0, 7)
  Status     = "$($r.status)/$($r.conclusion)"
  WallMin    = [math]::Round(((Get-Date $r.updatedAt) - (Get-Date $r.createdAt)).TotalMinutes, 1)
  VerifyMin  = [math]::Round(((Get-Date $v.completedAt) - (Get-Date $v.startedAt)).TotalMinutes, 1)
  WinMin     = [math]::Round(((Get-Date $win.completedAt) - (Get-Date $win.startedAt)).TotalMinutes, 1)
  IosWaitMin = [math]::Round(((Get-Date $ios.startedAt) - (Get-Date $v.completedAt)).TotalMinutes, 1)
  IosDurMin  = [math]::Round(((Get-Date $ios.completedAt) - (Get-Date $ios.startedAt)).TotalMinutes, 1)
}
```

### Verified Baseline Snapshot (2026-12-29)

**Statistical Method & Percentile Contract**:
- **Run wall time**: `workflow_runs` `updated_at − created_at` (`created`/`updated`).
- **Per-job execution duration**: job `completed_at − started_at` (`verify`, `build-ios`).
- **Isolated `iOS runner wait`**: `build-ios.started_at − verify.completed_at` (listed separately from job execution time).
- **Percentile definition**: **nearest-rank percentile** (最近秩分位).
- **Two parallel windows (strictly terminal CI runs only)**:
  - **Window A (`n = 48`)**: all terminal `ci.yml` runs within the most recent 60 `workflow_runs`.
  - **Window B (`n = 20`)**: the most recent 20 terminal `ci.yml` runs within Window A.

| 指标（单位：分钟；最近秩分位） | 窗口 A (`n = 48`, 近 60 runs 内全部 CI 终态) | 窗口 B (`n = 20`, 其中最近 20 条终态) |
| :--- | :---: | :---: |
| **Run 墙钟时长** (`updated_at − created_at`) | P50 = **27.5** / P90 = **64.8** / max = **86.5** | P50 = **49.9** / P90 = **71.4** / max = **86.5** |
| **`verify` 执行时长** (`completed_at − started_at`) | P50 = **16.2** / P90 = **18.0** | P50 = **17.3** / P90 = **18.1** |
| **`build-ios` 执行时长** (`completed_at − started_at`) | P50 = **10.5** / P90 = **41.9** | P50 = **33.4** / P90 = **43.0** |
| **`iOS runner 等待`（单列）** (`build-ios.started_at − verify.completed_at`) | P50 = **0.1** / P90 = **10.1** / max = **25.6**（**12/48** ≥ 5m） | P50 = **0.1** / P90 = **10.1** / max = **25.6**（**8/20** ≥ 5m） |

**Queue-Acquisition & Window-Sensitivity Conclusions**:
- **Bimodal wait distribution**: Most runs experience virtually zero macOS queue wait (`0.1m`), while occasional **5–25.6m contention spikes** (`12/48` in Window A, `8/20` in Window B) correlate directly with the number of concurrent PR runs competing for `macos-15-intel`.
- **Small-sample artifact retired**: The earlier small-sample/in-flight median claim is a statistical artifact and MUST NOT be cited; across both terminal windows (A and B), median wait is **`0.1m`**.
- **Primary leverage**: The effective lever is **cancelling superseded PR heads (`concurrency`) to shed concurrent demand**, rather than optimizing baseline single-run queuing itself.
- **Window sensitivity of wall time**: Choice of window substantially shifts wall-time P50 because earlier runs in Window A predate the iOS Simulator E2E suites (when `build-ios` took ~10 min, giving Window A `build-ios` P50 = `10.5m` and wall P50 = `27.5m`), whereas Window B reflects post-E2E workloads (`build-ios` P50 = `33.4m`, wall P50 = `49.9m`).

*Always re-run the query above over explicit terminal windows whenever evaluating workflow changes.*

---

## 3. Artifact Naming & Retention

| Workflow | Status | Artifact Name | File Path / Pattern | Retention | Notes |
| :--- | :---: | :--- | :--- | :---: | :--- |
| `ci.yml` | `[CURRENT]` | `echo-speak-dev-windows-x64` | `dist/EchoSpeak-dev-windows-x64.zip` | 14 days | Master 现状：无 `<sha7>` 命名、无 `PROVENANCE.txt`（保持 `pubspec.yaml` 版本语义） |
| `ci.yml` | `[CURRENT]` | `echo-speak-dev-ios-unsigned` | `dist/EchoSpeak-dev-ios-unsigned.ipa` | 14 days | Master 现状：未签名 IPA；无 `<sha7>` 命名、无 `PROVENANCE.txt` |
| `release.yml` | `[CURRENT]` | `release-windows-<run_id>-attempt<N>` | `dist/EchoSpeak-<tag>-windows-x64.zip` | 7 days | Internal Actions artifact uses immutable attempt name + exact `artifact-id` handoff; public GitHub Release asset filename `EchoSpeak-<tag>-windows-x64.zip` + `SHA256SUMS.txt` unchanged |
| `release.yml` | `[CURRENT]` | `release-ios-<run_id>-attempt<N>` | `dist/EchoSpeak-<tag>-ios-unsigned.ipa` | 7 days | Internal Actions artifact uses immutable attempt name + exact `artifact-id` handoff; public GitHub Release asset filename `EchoSpeak-<tag>-ios-unsigned.ipa` + `SHA256SUMS.txt` unchanged |
| `ci.yml` (PR `#305` `62a402ec`) | `[PROPOSED]` | `echo-speak-dev-windows-x64-<sha7>` | `dist/EchoSpeak-dev-windows-x64-<sha7>.zip` + `dist/PROVENANCE.txt` | 14 days | 仅增加 `PROVENANCE.txt` 与 `<sha7>` 命名；**不传 `--build-name`/`--build-number`**（保 `pubspec.yaml` `0.2.0+5` 版本语义） |
| `ci.yml` (PR `#305` `62a402ec`) | `[PROPOSED]` | `echo-speak-dev-ios-unsigned-<sha7>` | `dist/EchoSpeak-dev-ios-unsigned-<sha7>.ipa` + `dist/PROVENANCE.txt` | 14 days | 同上：包内与上传附 `PROVENANCE.txt`；**不传 `--build-name`/`--build-number`** |
| `ci.yml` E2E Evidence (PR `#305` `62a402ec`) | `[PROPOSED]` | `echo-ios-e2e-evidence-<sha7\|run_id>` | `dist/e2e/` | 14 days | Upload with `if: always()` so failing CI runs preserve logs/screenshots |
| `ci-ab-sim-boot.yml` A/B Evidence (PR `#305` `62a402ec`) | `[PROPOSED]` | `ab-sim-boot-<variant>-r<repeat>` / `ab-sim-boot-summary` | `dist/ab_sim_boot/` / `dist/ab_summary/` | 30 days | `if: always()`；PR `#305` 仅含 `ci.yml` 与 `ci-ab-sim-boot.yml`（拟议未合入 `master`） |
| `ci-integration-rehearsal.yml` Rehearsal Evidence (集成 QA 线 `blackSnack/fresa-p0-integration-rehearsal`) | `[PROPOSED]` | `p0-integration-rehearsal-evidence` | `dist/rehearsal/` | 30 days | `if: always()`；属独立集成 QA 线，不在 PR `#305` 内（拟议未合入 `master`） |

---

## 4. A/B Experiment Protocol `[PROPOSED / NOT_RUN]`

> **Current Status**: **`NOT_RUN`** (`PROPOSED` — 未实施，不得写成已执行).
> **Blocking Reasons**:
> 1. GitHub Actions requires a newly added `workflow_dispatch` workflow file to exist on the default branch (`master`) before it can be triggered;
> 2. The hosted `macos-15-intel` runner pool is currently occupied by active PR runs (**待 runner 有界释放后实施**).

**Objective**: Measure whether booting the iOS Simulator before `flutter build ios --release --no-codesign` (Variant A, current `ci.yml` behavior) vs booting after the build completes (Variant B) yields lower total time on hosted `macos-15-intel` runners without CPU contention.

**Protocol**:
1. **Isolation**: Implement strictly as a disposable `workflow_dispatch` matrix job (`variant: [A_preboot, B_postbuild]`) merged onto `master` first; never alter production PR checks during measurement.
2. **Locked SHA**: Pin both variants to the exact same `origin/master` commit SHA (`actions/checkout` with explicit `ref`).
3. **Sample Size**: Run `N >= 3` paired executions per variant and compare medians (not single runs).
4. **Recorded Metrics**:
   - `iOS runner wait` (listed separately per §2);
   - `READY − START_BOOT` (time until `xcrun simctl bootstatus "$SIM_UDID" -b` returns);
   - `flutter build ios --release --no-codesign` duration;
   - E2E test step duration.
5. **Cleanup**: Delete the temporary experiment job immediately after archiving results and run IDs.

---

## 5. Proposed CI Changes `[PROPOSED / 拟议未实施 — 待 Ethan 决定]`

> **Status**: ALL items below are **`PROPOSED` (not yet implemented)** and await Ethan's decision and execution by the CI workflow track. **Workflow files (`.github/workflows/*`) are owned exclusively by the CI workflow track**; docs owners do not edit workflows and must not flip any item to `[CURRENT]` until the corresponding workflow PR merges to `origin/master`.

| ID | Proposed Change (`PROPOSED`) | Goal / Expected Impact | Rollback |
| :---: | :--- | :--- | :--- |
| **A** | Add top-level `concurrency` block (PR `#305` head `62a402ec`, `PROPOSED` / 未合入 `master`): `pull_request` 组按 PR 号隔离 `ci-<workflow>-pr-<number>`，非 PR（含 `push` to `master`）组含 `github.run_id` 即 `ci-<workflow>-<event>-<run_id>`；`cancel-in-progress: ${{ github.event_name == 'pull_request' }}` 仍仅对 `pull_request` 生效 | Cancel superseded PR heads to shed concurrent macOS demand and eliminate 5–25.6m contention spikes and zombie runs while keeping every queued `master` baseline run intact (see semantics note below) | 移除顶层 `concurrency` 块 |
| **B** | Decouple `build-windows` / `build-ios` `needs` from `verify` (depend only on fast `verify-backend`) and add explicit `timeout-minutes` (`build-windows: 25`, `build-ios: 60`) | Overlap macOS runner acquisition with `verify` and cap hung jobs | Restore `needs: [verify, verify-backend]` |
| **C** | **Two-tier gate (`PROPOSED`, 待 Ethan 决定)**: Tier-1 PR fast gate (`verify` + `verify-backend` + `build-windows`) vs Tier-2 release-blocking integration (`build-ios` real E2E + rehearsal on `master` push, `v*` tag, `run-ios-e2e` PR label, and nightly — blocking release rather than every PR) | Bring PR wall time down toward ≤25–30m while preserving all verification gates at release/integration tier | Remove `if:` condition on `build-ios` |
| **D** | Single `flutter build ios --release --no-codesign` followed by sequential Simulator E2E groups in the same job + `if: always()` evidence upload (`ci.yml` E2E 证据 14d，PR `#305` `62a402ec`；A/B 证据 30d 归 `ci-ab-sim-boot.yml`；Rehearsal 证据 30d 归独立集成 QA 线 `ci-integration-rehearsal.yml`) | Avoid paying 2× ~22m iOS builds and 2× macOS queue waits when adding E2E suites | Split second E2E group back into separate job |
| **E** | **Trigger-scope option (`PROPOSED`, 待 Ethan 取舍)**: 收敛 `ci.yml` 的 `on.push.branches`（移除 `'feat/**'` 仅保留 `[master]`） vs 保持现状（保留 `'feat/**'`） | Address known `feat/**` dual-trigger residual risk below (not yet modified; see Residual Risk note) | Re-add `'feat/**'` if narrowed |
| **F** | Add `PROVENANCE.txt` (`sha`, `short_sha`, `tree`, `pr_head_sha`, `ref`, `run`, `built_at`, `flutter`) + `<sha7>` 产物文件名与 artifact 名（PR `#305` head `62a402ec`，`PROPOSED` / 未合入 `master`）；**明确不传 `--build-name`/`--build-number`**，保持 `pubspec.yaml`（`0.2.0+5`）原版本语义不变 | Make Windows zip and unsigned IPA dev builds self-identifying for batch verification records without mutating `pubspec.yaml` version semantics | 移除 `PROVENANCE.txt` 生成步骤与 SHA 命名 |

**Concurrency Group Semantics (`[PROPOSED / 拟议未实施]` — PR `#305` head `62a402ec`，尚未合入 `master`)**:
- 不能仅写成「`master` 不被取消」：GitHub 同一 `concurrency` 组默认只保留 **1 个 running + 1 个 pending**，新的 pending 会替换掉旧的 pending，**即使 `cancel-in-progress: false` 也如此**；因此非 PR 组（含 `push` to `master`）必须把 `github.run_id` 放进 key（`ci-<workflow>-<event>-<run_id>`），才能保证每个必要基线 run 各自的 pending 不会被后来的 push 顶掉。
- `pull_request` 组按 PR 号隔离为 `ci-<workflow>-pr-<number>` 且 `cancel-in-progress: true`，确保同 PR 新提交仅取消该 PR 自身的过时 run。

**Known Residual Risk — `feat/**` Dual Trigger (`[CURRENT / 未修复，待 Ethan 取舍]`)**:
- `ci.yml` 的 `on.push.branches` 当前仍包含 `feat/**`（PR `#305` `62a402ec` 亦未修改此项）。与 `pull_request` 并存时，向 `feat/**` 分支推送并开启 PR 会导致**同一 commit 被触发两次**：`push` 组（`ci-<workflow>-push-<run_id>`）与 PR 组（`ci-<workflow>-pr-<number>`）的 concurrency key 不同、**互不取消**，等于多占一次 `macos-15-intel` runner。
- 当前 6 个 open PR 均为 PR 单触发，不受影响。
- **待 Ethan 取舍选项**（仅记录，不实施）：① 收敛 `on.push.branches` 触发范围（移除 `feat/**`，仅保留 `master`）；② 保持现状并依赖分支命名规范规避 `feat/**`。

**Proposed Sequencing (CI Workflow Track)**:
1. Merge existing fail-closed architecture guard fix first (`ci.yml` minimal diff).
2. Land Proposals A + C (and Proposal E if Ethan elects to narrow `on.push.branches`) via the CI workflow track (after Ethan approves Tier-1 vs Tier-2 split).
3. Land Proposals B + D reusing verified multi-group Simulator E2E steps.
4. Run A/B experiment (§4, currently `NOT_RUN`) **only after the `workflow_dispatch` file exists on `master` and macOS runner pool contention is bounded/released** (`待 runner 有界释放后实施`).
5. Land Proposal F aligned with `release.yml` artifact provenance.
