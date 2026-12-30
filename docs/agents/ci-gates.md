# CI Gates & Runner Measurement Manual

Operational manual for Echo Speak CI checks, isolated macOS runner wait measurement, artifact retention, A/B simulator boot experiments, and proposed two-tier gate changes.

> **Anti-Doc-Drift Rule**: Sections below strictly distinguish **`[CURRENT / 现状]`** (verified against `.github/workflows/ci.yml` blob `bd7729cb766537cc4a74768941b801a4c8d008d4` and `.github/workflows/release.yml` on `origin/master` `1b7cca23e0c5f49c746a0a87f9d37e107cae18ae`) from **`[PROPOSED / 拟议未实施]`**. Never treat any `PROPOSED` item as active until the corresponding `.github/workflows/*` change is merged onto `origin/master`.

---

## 1. Current Active CI Structure `[CURRENT / 现状]`

### `.github/workflows/ci.yml` (Active on Every PR and `master` Push)

```text
verify (windows-latest)         ──┐
                                  ├── build-windows (windows-latest)
verify-backend (ubuntu-latest)  ──┘── build-ios (macos-15-intel)
```

| Job | Runner | `needs` | Triggers (Current) | Key Steps |
| :--- | :--- | :--- | :--- | :--- |
| `verify` | `windows-latest` | — | `push: [master, 'feat/**']`, `pull_request: [master]` | `flutter pub get`, `flutter gen-l10n`, `dart run tool/check_architecture.dart`, `dart test tool/arch_guard_test.dart`, `dart run melos run analyze`, `dart run melos run test:unit` |
| `verify-backend` | `ubuntu-latest` | — | Same as above | `npm ci`, `npm run typecheck`, `npm test` (`apps/echo_backend`) |
| `build-windows` | `windows-latest` | `[verify, verify-backend]` | Same as above | `flutter build windows --release`, zip & upload dev artifact |
| `build-ios` | `macos-15-intel` | `[verify, verify-backend]` | Same as above | Pre-boot iOS Simulator (`xcrun simctl boot`), `flutter build ios --release --no-codesign`, `integration_test/smb_align_and_proxy_e2e_test.dart` (`timeout-minutes: 30`), package & upload unsigned IPA |

**Verified Current Caveats**:
- **All 4 jobs currently run on every PR**: `verify`, `verify-backend`, `build-windows`, and `build-ios` are all part of the current PR workflow.
- **No `concurrency` block exists**: Pushing a new commit to a PR does not automatically cancel an older in-flight run on the same PR head.
- **Serial `needs` coupling**: `build-ios` does not even begin queuing for `macos-15-intel` until `verify` completes.
- **Dormant dual-trigger hazard**: `on.push.branches` currently includes `'feat/**'`. Naming a PR branch `feat/<anything>` triggers duplicate `push` and `pull_request` runs on the same SHA.
- **No dev build provenance**: `ci.yml` currently omits `PROVENANCE.txt` and `<sha7>` artifact naming (it preserves `pubspec.yaml` version semantics without passing `--build-name`/`--build-number`; only `release.yml` sets `--build-name`/`--build-number` from `vX.Y.Z` tags and emits `SHA256SUMS.txt`).

### `.github/workflows/release.yml` (Active on `v*` Tags and Manual Dispatch)

- Triggers: `push: tags: ['v*']` and `workflow_dispatch` (`tag_name`).
- Jobs: `verify` + `verify-backend` → `package-windows` & `package-ios` → `publish-release` (computes `SHA256SUMS.txt` and creates/updates the GitHub Release).
- Note: `release.yml` validates `BUILD_NAME` against `^\d+\.\d+\.\d+$` and falls back to `0.1.0` for 4-segment tags (use 3-segment `vX.Y.Z`; see `docs/agents/branch-lifecycle.md`).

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
| `release.yml` | `[CURRENT]` | `release-windows` | `dist/EchoSpeak-<tag>-windows-x64.zip` | 7 days | Published to GitHub Release with `SHA256SUMS.txt` |
| `release.yml` | `[CURRENT]` | `release-ios` | `dist/EchoSpeak-<tag>-ios-unsigned.ipa` | 7 days | Published to GitHub Release with `SHA256SUMS.txt` |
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
