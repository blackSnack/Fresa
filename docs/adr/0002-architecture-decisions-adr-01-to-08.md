# ADR-0002: System Architecture Decisions (ADR-01 to ADR-08)

- **Status**: Accepted (Frozen Baseline from Architecture Review)
- **Source**: Imported from `docs/reference/02_Decision_Log_ADR.md`

## Decisions

| ID | Topic | Final Decision | Engineering Rationale |
| :--- | :--- | :--- | :--- |
| **ADR-01** | Target Platforms & Client Stack | First-class **Windows (10/11) + iOS / iPadOS** (macOS secondary) built with **Flutter 3.x + Riverpod + Drift (SQLite + FTS5) + `media_kit (libmpv)` + `libsodium`**. | Windows requirement eliminates pure SwiftUI; native MKV hardware decoding, audio focus, and 120fps waveforms eliminate web wrappers. |
| **ADR-02** | Modular Monolith Topology | **Melos Modular Monolith** (`apps/*`, `packages/core_*`, `packages/engine_*`, `packages/feature_*`) enforced by compile-time/CI dependency guards rather than dynamic microkernel UI slots. | Without a third-party plugin ecosystem, dynamic UI slot injection adds complexity with little benefit; package boundaries provide 95% of the decoupling. |
| **ADR-03** | Decoupled 4-Dimension Skin Engine | `EchoStyleTokens` via `ThemeExtension` covers **4 dimensions only** (palette, border/radii, subtitle font family, vocab highlight style) while locking layout skeleton and widget sets. | Prevents `N skins × 3 viewports` layout regressions and keeps theme switching zero-jank. |
| **ADR-04** | Media Kernel Stage Strategy | **Stage 1** uses stock prebuilt `media_kit` packages; **Stage 3** replaces them before App Store submission with a custom **LGPL-only `libmpv`** build (no V1 iOS AVPlayer/libmpv dual-kernel router). | Unblocks Stage 1 delivery immediately while guaranteeing App Store GPL compliance before release. |
| **ADR-05** | Remote Streaming Transport | Reject `127.0.0.1` loopback HTTP proxy; use in-process **`libmpv` `stream_cb` + ring pre-read buffer**. Implement WebDAV/RSS before SMB (`libsmb2`) in Stage 2. | iOS suspends local loopback sockets when backgrounded/locked; in-process stream callbacks remain resilient. |
| **ADR-06** | Anti-HFP Bluetooth Shadowing | Dedicated `AudioSessionManager`: Windows WASAPI independent output/mic device selection; iOS forces `setPreferredInput` to built-in mic during recording so headphones keep A2DP stereo. | Prevents Bluetooth headphones from collapsing to 8kHz mono HFP call quality during shadowing. |
| **ADR-07** | Sync Protocol & Cloud Backend | Drop LAN mDNS big-video transfer and hand-rolled CRDT; standardize backend on **Cloudflare (Workers + Hono + KV + Durable Objects Hibernation + Dual R2)** behind `ISyncBackend`. | Zero-ops, near-zero cost, cleanly isolated behind `ISyncBackend` for future backend portability. |
| **ADR-08** | On-Device AI Subtitle OOM Guard | `whisper.cpp` (Windows Vulkan/DirectML, iOS Metal) selects quantized model tiers by device RAM; mobile uses foreground wake lock + 30s chunk checkpointing. | Prevents iOS Jetsam kills on older devices and avoids losing transcription progress after 30s background limits. |
