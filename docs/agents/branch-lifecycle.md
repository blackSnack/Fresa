# Branch, Tag & Release Batch Lifecycle

Engineering policy for branch naming, squash-safe remote branch cleanup verification, semantic version tagging (`vX.Y.Z`), and staged verification batches.

> **Authoritative Baseline Rule**: Always run `git fetch origin --prune --tags` and read `origin/master` as the sole baseline. Local `master` refs can drift behind `origin/master` and MUST NOT be used for ancestry, tree, or release decisions.

## 1. Branch Naming Conventions

- **Standard active work**: `<owner>/fresa-<issue>-<short-slug>`, `fix/<issue>-<short-slug>`, or `docs/<topic>`.
- **Avoid `feat/**` for PR branches (current workflow caveat)**: `.github/workflows/ci.yml` currently lists `feat/**` under `on.push.branches`. Pushing a `feat/**` branch with an open PR triggers duplicate `push` + `pull_request` CI runs on the same SHA (see `docs/agents/ci-gates.md`).
- **One-off verification spikes / drills (never merged)**: `spike/<topic>` or `drill/<topic>`.
- **Legacy naming**: Historical `issue<num>_<slug>` branches are archive branches from earlier stages; new branches follow the standard convention above.

## 2. Squash-Safe Branch Cleanup Criterion & Verification Script

### Why `git branch --merged` is FORBIDDEN

This repository merges PRs primarily via **squash merge**. After a squash merge, the branch's commit history diverges from `origin/master` even when its exact file tree is already landed on `origin/master` (verified example on `origin/master` `1b7cca23`: `blackSnack/fresa-291-cefr-cache-hydration` @ `365c63ad` is 2 commits ahead yet has the exact same `^{tree}` as `origin/master`). Relying on `git branch --merged` misclassifies squash-merged branches as unmerged and cannot distinguish them from genuinely unmerged branches whose trees differ.

### Four-Condition Candidate Gate

A remote branch may be listed as a **cleanup candidate** ONLY when ALL four conditions hold after `git fetch origin --prune`:

1. **Content already on `origin/master`**: either `git rev-list --count origin/master..origin/<branch> == 0` (**ancestor relation**) OR `origin/<branch>^{tree} == origin/master^{tree}` (**tree identity**).
2. **Not `master`**.
3. **Not occupied by any worktree**: absent from `git worktree list --porcelain` (deleting a remote branch checked out in a worktree drops its upstream tracking and disrupts active agents).
4. **Not an open PR head**: absent from `gh pr list --state open --json headRefName`.

### Read-Only Verification Scripts (Re-run Before Any Decision)

**Bash / macOS / Linux**:

```bash
git fetch origin --prune
BASE=$(git rev-parse origin/master)
BASE_TREE=$(git rev-parse "$BASE^{tree}")
WT_BRANCHES=$(git worktree list --porcelain | awk '/^branch refs\/heads\//{sub("^branch refs/heads/",""); print}')
PR_HEADS=$(gh pr list --state open --json headRefName --jq '.[].headRefName')

for b in $(git ls-remote --heads origin | awk '{sub("^refs/heads/","",$2); print $2}'); do
  [ "$b" = "master" ] && continue
  sha=$(git rev-parse "origin/$b" 2>/dev/null) || continue
  ahead=$(git rev-list --count "$BASE..$sha")
  tree=$(git rev-parse "$sha^{tree}")
  in_wt=$(printf '%s\n' "$WT_BRANCHES" | grep -Fx -- "$b" || true)
  in_pr=$(printf '%s\n' "$PR_HEADS" | grep -Fx -- "$b" || true)
  if [ "$ahead" = "0" ] || [ "$tree" = "$BASE_TREE" ]; then
    kind=$([ "$ahead" = "0" ] && echo "ANCESTOR" || echo "SAME-TREE")
    if [ -n "$in_wt" ]; then
      echo "SKIP_WORKTREE $kind $b"
    elif [ -n "$in_pr" ]; then
      echo "SKIP_OPEN_PR  $kind $b"
    else
      echo "CANDIDATE     $kind $b"
    fi
  fi
done
```

**Windows PowerShell 5.1+**:

```powershell
git fetch origin --prune
$base = (git rev-parse origin/master).Trim()
$baseTree = (git rev-parse "$base^{tree}").Trim()
$wtBranches = @(git worktree list --porcelain | Where-Object { $_ -like 'branch refs/heads/*' } | ForEach-Object { $_ -replace '^branch refs/heads/', '' })
$prHeads = @(gh pr list --state open --json headRefName --jq '.[].headRefName')

git ls-remote --heads origin | ForEach-Object {
  $b = ($_ -split "\s+")[1] -replace '^refs/heads/', ''
  if ($b -eq 'master') { return }
  $sha = (git rev-parse "origin/$b" 2>$null)
  if (-not $sha) { return }
  $sha = $sha.Trim()
  $ahead = [int](git rev-list --count "$base..$sha").Trim()
  $tree = (git rev-parse "$sha^{tree}").Trim()
  if ($ahead -eq 0 -or $tree -eq $baseTree) {
    $kind = if ($ahead -eq 0) { 'ANCESTOR' } else { 'SAME-TREE' }
    if ($wtBranches -contains $b) { "SKIP_WORKTREE $kind $b" }
    elseif ($prHeads -contains $b) { "SKIP_OPEN_PR  $kind $b" }
    else { "CANDIDATE     $kind $b" }
  }
}
```

### Candidate Status, Retention Cap & Deletion Guardrails

- **2026-12-29 Baseline Snapshot (`origin/master` = `1b7cca23e0c5f49c746a0a87f9d37e107cae18ae`)**: Out of 93 remote branches, 65 are `origin/master` ancestors (43 occupied by local worktrees including `master`; 22 safe ancestor candidates), 1 is a squash-merged same-tree branch (`blackSnack/fresa-291-cefr-cache-hydration`), and 27 have unmerged tree diffs.
- **Candidate-Only Policy (No Auto-Delete)**: The **23 branches (22 safe ancestor candidates + 1 squash same-tree branch) are a read-only candidate list only — none are deleted and no tags are modified here**. Any deletion MUST be preceded by re-running the verification script above, per-branch human review, and explicit separate authorization. This document specifies criteria and verification scripts only and performs no deletion.
- **Archive Branch Retention Cap**: Merged archive branches with no worktree or open PR occupancy should be retained for at most **30 days** before queued human-authorized cleanup.
- **Deletion Order & Hard Command Boundary (Once Authorized)**:
  1. **First**, delete only the 5 legacy `feat/*` stage-skeleton branches (`feat/release-pipeline`, `feat/stage-1-core-loop`, `feat/stage-2a-skins-onboarding`, `feat/stage-2b-vfs-webdav-rss`, `feat/stage-2c-gateway-subtitles`) and observe for one week with no rollback need.
  2. **Then**, process remaining `issue1xx_*` / merged archive candidates after re-running the verification script.
  3. **Allowed command ONLY**: `git push origin --delete <branch>`. **FORBIDDEN**: deleting tags, removing worktrees, or running `git branch -D`.

## 3. Release Tagging (`vX.Y.Z`) & Verification Batches

### Tag Format & Placement Invariant

- **Format**: Use 3-segment semver `vX.Y.Z` (or prerelease `vX.Y.Z-alpha.N` / `vX.Y.Z-rc.N`). Verified in `.github/workflows/release.yml`: `BUILD_NAME` validates `^\d+\.\d+\.\d+$` and silently falls back to `0.1.0` for 4-segment tags such as historical `v0.2.5.4`.
- **Green `origin/master` Only**: A release tag MUST be placed ONLY on a green `origin/master` commit SHA (all CI checks passing). Never tag an unmerged branch or a stale local `master` ref.
- **Baseline Gap Snapshot (2026-12-29)**: Latest tag `v0.2.5.4` (`76dda3f`, 2026-12-23) is linearly behind `origin/master` (`1b7cca23`) by 228 commits (0 ahead, no divergence).

### Staged Candidate Batches (All Post-B0 Batches Remain `待真集成`)

Release and issue states MUST stay **`待真集成`** until each batch's preconditions and real-integration/physical-device gates are satisfied. Do **not** represent candidate batches below as merged or released.

| 批次 | 主题 | 基线 SHA | 前置条件与出口门禁 | 当前状态 |
| :---: | :--- | :--- | :--- | :---: |
| **B0** | 基线 | `1b7cca23` (`origin/master`) | `origin/master` CI run `52294969270` 4/4 `success` | 基线已成立 |
| **B1** | 字幕 / 布局 | 待 B1 成员合入后取新 `origin/master` SHA | #298、#299 全绿合入 `origin/master` 并确认新 master CI 绿；关联真机票（#133/#262/#269）仍保持 OPEN 待真机复验 | `待真集成` |
| **B1+** | 手机横屏 | 落在 B1 基线 SHA 之后 | B1 合入后，#303 基于 B1 基线 SHA rebase 并重跑全绿后方可合入 | `待真集成` |
| **B2** | iOS 输入 / 切片 | B1 / B1+ 合并后之新 `origin/master` SHA | #300（#296/#263）、#301（#131）补齐 `build-ios` 绿门禁并完成真机复验 | `待真集成` |
| **B3** | 进度持久化 | B2 合并后之新 `origin/master` SHA | #302（#297，阻塞 #159/#257）通过模拟器与物理真机双验证 | `待真集成` |
| **B4** | 发布候选 | B3 合并后之绿 `origin/master` SHA | `release.yml` 全绿 + 真集成/rehearsal 门禁 PASS 后，由人工授权打 `vX.Y.Z` tag 并产出带 `SHA256SUMS.txt` 的 Windows zip 与未签名 IPA | `待真集成` |

### Batch Re-Verification Rule (重验规则)

- Every acceptance record and physical-device issue comment binds `批次 Bx / 基线 SHA / 构建 run id / 包 SHA-256` (see `docs/testing/verification-records.md` and `docs/agents/issue-tracker.md`).
- **Invalidation**: Whenever a batch's **baseline SHA changes** (new merge, rebase, or cherry-pick), all prior acceptance verdicts for that batch are **immediately invalidated** and MUST be re-verified on the new SHA and rebuilt artifacts.
