# Architecture Decision Records (ADR) Index

Canonical index of accepted Architecture Decision Records for **Echo Speak (`blackSnack/Fresa`)**. Four-digit ADR numbering uniqueness, filename-to-heading consistency, and relative links in this index are enforced fail-closed by `tool/check_architecture.dart` (`adr-id-unique-and-consistent`, Ref `#318`).

| ID | Title | Status | Date | File |
|---|---|---|---|---|
| **ADR-0001** | Global & 6-Station Product Decisions (DEC-01 to DEC-14) | Accepted | Frozen Baseline | [0001-product-decisions-dec-01-to-14.md](0001-product-decisions-dec-01-to-14.md) |
| **ADR-0002** | System Architecture Decisions (ADR-01 to ADR-08) | Accepted | Frozen Baseline | [0002-architecture-decisions-adr-01-to-08.md](0002-architecture-decisions-adr-01-to-08.md) |
| **ADR-0003** | Stage 1 Repository, Schema & Toolchain Decisions | Accepted | 2026-12-16 | [0003-stage-1-engineering-decisions.md](0003-stage-1-engineering-decisions.md) |
| **ADR-0004** | Modular Service Provider Layer & E2EE Peer-Delegated Execution | Accepted | 2026-12-21 | [0004-service-provider-and-peer-delegation.md](0004-service-provider-and-peer-delegation.md) |
| **ADR-0005** | Device Identity vs Platform Capabilities（设备身份与平台能力边界） | Accepted | 2026-12-24 | [0005-device-identity-and-platform-capability-boundary.md](0005-device-identity-and-platform-capability-boundary.md) |
| **ADR-0006** | Study Library Ownership, Shared Sources & Background Tasks（学习语库、共享来源与后台任务的归属） | Accepted *(renumbered from duplicate `0005` in `#318`)* | 2026-12-24 | [0006-study-library-ownership.md](0006-study-library-ownership.md) |
| **ADR-0007** | Four-Layer Ports, Adapters & Composition Root（四层端口、适配器与唯一组合根） | Accepted | 2026-12-24 | [0007-layer-ports-and-composition-root.md](0007-layer-ports-and-composition-root.md) |
| **ADR-0008** | Per-Library Storage Lifecycle, Asset Ledger & Background Isolation（分库存储生命周期、库内资产账本与后台隔离执行） | Accepted | 2026-12-25 | [0008-per-library-storage-lifecycle-and-asset-ledger.md](0008-per-library-storage-lifecycle-and-asset-ledger.md) |
| **ADR-0009** | F2 Blind-Gloss Pipeline, Dual-Channel Isolation & Immutable Revision Pre-Analysis | Amended by [ADR-0010](0010-universal-blind-gloss-and-automatic-fallback.md) | 2026-12-25 | [0009-f2-blind-gloss-pipeline-and-dual-channel-isolation.md](0009-f2-blind-gloss-pipeline-and-dual-channel-isolation.md) |
| **ADR-0010** | Universal Blind-Gloss Pipeline, Automatic Capability Detection & Basic First-Sense Fallback | Accepted | 2026-12-27 | [0010-universal-blind-gloss-and-automatic-fallback.md](0010-universal-blind-gloss-and-automatic-fallback.md) |

## Numbering Policy

- Every ADR file under `docs/adr/` MUST use a unique four-digit prefix `NNNN-<slug>.md` matching its top-level H1 heading `# ADR-NNNN: ...`.
- `ADR-0005` refers exclusively to **Device Identity & Platform Capability Boundary**.
- `ADR-0006` refers exclusively to **Study Library Ownership, Shared Sources & Background Tasks**.
