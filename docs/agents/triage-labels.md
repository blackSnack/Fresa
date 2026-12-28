# Triage Labels

The skills speak in terms of five canonical triage roles. This file maps those roles to the actual label strings used in this repo's issue tracker.

| Label in mattpocock/skills | Label in our tracker | Meaning                                  |
| -------------------------- | -------------------- | ---------------------------------------- |
| `needs-triage`             | `needs-triage`       | Maintainer needs to evaluate this issue  |
| `needs-info`               | `needs-info`         | Waiting on reporter for more information |
| `ready-for-agent`          | `ready-for-agent`    | Fully specified, ready for an AFK agent  |
| `ready-for-human`          | `ready-for-human`       | Requires human implementation                                                                                                                     |
| `wontfix`                  | `wontfix`               | Will not be actioned                                                                                                                              |
| — *(repo-local gate)*      | `needs-physical-device` | Requires physical-device acceptance (**CI 绿 ≠ 可关票**; PRs MUST use `Ref`, never `Closes`, and bind `批次 Bx / 基线 SHA / 构建 run id / 包 SHA-256`) |

When a skill mentions a role (e.g. "apply the AFK-ready triage label"), use the corresponding label string from this table.

`needs-physical-device` is a repo-local gate label beyond the five canonical triage roles (not yet provisioned in GitHub's live label list as of 2026-12-29; a maintainer creates it before applying). Until provisioned, combine `ready-for-human` with the `Ref` and batch-binding rules in `docs/agents/issue-tracker.md`.

Edit the "Label in our tracker" column to match whatever vocabulary you actually use.
