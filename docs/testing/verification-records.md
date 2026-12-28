# Verification Records Template (四值验收记录规范)

Canonical template for recording automated, local-release, and physical-device acceptance results across Echo Speak batches and issue comments.

> **Scope & Ownership**: This document defines the reusable recording contract and table format. Existing per-milestone QA reports under `docs/qa/stage-295-*.md` remain owned by their respective QA leads and are not modified by this template.

## 1. Four-Value Status Contract (严禁假绿)

Every verification item MUST be assigned exactly one of four values:

| 值 | 含义 | 适用条件与红线 |
| :--- | :--- | :--- |
| `PASS` | 实测通过 | 在目标平台与目标基线 SHA 上实际执行且观测结果满足期望，并附可复核证据。 |
| `FAIL` | 实测失败 | 实际执行但未满足期望、崩溃或偏离契约；必须记录现象与失败证据（日志/run id/截图）。 |
| `NOT_RUN` | 未执行 | 尚未运行（例如物理 iPhone/iPad 真机门禁待真机统一验收）。**严禁**以 Windows、模拟器或旧 SHA 结果替代并标为 `PASS`。 |
| `ENV_BLOCKED` | 外部环境受阻 | 因缺少外部硬件/服务/密钥（如真实局域网 NAS、第三方 API Key、非管理员 `net share`）无法实测。**严禁**标为 `PASS`；同一功能的本地回环/受控 Mock 门禁仍须单列并实测。 |

## 2. Batch Binding & Invalidation Rules (批次绑定与重验规则)

Every verification record and physical-device issue comment MUST declare the batch header below:

```markdown
- **批次**：`B<x>`（如 `B1` / `B1+` / `B2` / `B3` / `B4`；阶段定义见 `docs/agents/branch-lifecycle.md`）
- **基线 SHA**：`<40-char origin/master commit SHA>`
- **构建 run id**：`<GitHub Actions run id>`（附链接）
- **包文件名与 SHA-256**：`<EchoSpeak-...zip / .ipa>` — `<64-char sha256>`
- **测试环境与数据隔离**：<OS / 物理机型 / 隔离数据目录声明，确认零触碰真实用户数据>
- **当前状态**：`待真集成` | `Windows 已验收 / 待 iOS 真机统一验收` | `已验收`
```

- **重验规则（硬门）**：批次绑定的**基线 SHA 一旦变更**（例如合入新 PR 或 rebase 产生新提交），该批次下所有既有验收结论**自动作废**，必须在新 SHA 与对应新构建包上重新执行并留痕。
- **单向证据链**：绿色 CI（`verify` / `build-windows` / `build-ios`）仅代表自动化层结果，**不得替代物理真机验收**关闭真机票（见 `docs/agents/issue-tracker.md` 与 `docs/agents/triage-labels.md`）。

## 3. Standard Verification Table (标准验收记录表)

Copy the table below verbatim into QA reports or issue verification comments. Keep the six columns unchanged:

| 项 | 期望 | 实际 | 值(PASS\|FAIL\|NOT_RUN\|ENV_BLOCKED) | 证据(run id\|截图\|SHA-256) | 批次 |
| :--- | :--- | :--- | :---: | :--- | :---: |
| `<检查项或用例编号，如 Case A / AC-01 / #262>` | `<可观测预期结果>` | `<实际观测现象或阻塞原因>` | `PASS` / `FAIL` / `NOT_RUN` / `ENV_BLOCKED` | `run <id>` / `<截图路径>` / `<SHA-256>` | `B<x>` |

### Minimal Filled Example (示例，非实测结论)

| 项 | 期望 | 实际 | 值(PASS\|FAIL\|NOT_RUN\|ENV_BLOCKED) | 证据(run id\|截图\|SHA-256) | 批次 |
| :--- | :--- | :--- | :---: | :--- | :---: |
| `CI baseline (origin/master)` | `verify` / `verify-backend` / `build-windows` / `build-ios` 全绿 | 4/4 `success` | `PASS` | `run 52294969270` (`1b7cca23`) | `B0` |
| `Scenario Fixtures Case A–E` | 按 `scenario_fixtures.md` 完成导入、编码与智能删除校验 | 待在目标批次构建包上实测 | `NOT_RUN` | — | `B1` |
| `真实局域网 SMB/NAS 鉴权流播` | 物理机连接真实 SMB 共享并支持 Range 拖动 | 当前环境无真实局域网 NAS | `ENV_BLOCKED` | 本地回环代理单测另行单列 | `B2` |

## 4. Alignment with Existing Testing & Gate Docs (单一真相源引用)

Do **not** duplicate fixture specs or milestone gate checklists inside verification records; reference the authoritative docs directly:

- **Local media & subtitle fixtures (`Case A–E`)**: See [`scenario_fixtures.md`](scenario_fixtures.md) for licensed presets (`voa-short`, `sprite-fright`, `commons-webm`), one-command setup (`fetch_scenario_fixtures.ps1` / `-CheckOnly`), generated tree (`build/test_fixtures/`), and per-case QA steps.
- **Stage 2.95 three-layer evidence & 6 physical iOS hard gates**: See [`../design/stage-295-acceptance-and-delivery-gates.md`](../design/stage-295-acceptance-and-delivery-gates.md).
- **Issue closure & `Ref` batch-comment rules**: See [`../agents/issue-tracker.md`](../agents/issue-tracker.md) and [`../agents/triage-labels.md`](../agents/triage-labels.md).
