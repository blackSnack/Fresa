# Stage 2.95 F1-16 — Windows Real Substitutability Drills Evidence Report

- **Issue**: [#156](https://github.com/blackSnack/Fresa/issues/156) (`F1-16: Windows 两项真实可替换性演练（抽帧/磁吸实机替换 + 播放内核一次性 Spike 分支）`)
- **Parent Spec**: [#138](https://github.com/blackSnack/Fresa/issues/138) (`docs/specs/stage-2.95-f1-architecture-and-cross-platform.md`, decisions [#123 §6](https://github.com/blackSnack/Fresa/issues/123) & [#126 §4](https://github.com/blackSnack/Fresa/issues/126))
- **Completed Dependencies**: [#150](https://github.com/blackSnack/Fresa/issues/150) (closed), [#154](https://github.com/blackSnack/Fresa/issues/154) (closed at `080c0313`)
- **Drill Base Commit**: `080c0313ebf68d4c8ba95e6fb47b397c0ee55839` (`origin/master` after PR #195)
- **PR Merge-Target Sync**: `31312d15588c27f7e8e036eefbf78275df8283b3` (PR #196 merged; zero file overlap)
- **Production Default Kernel Status**: **Unchanged** — `master` keeps stock prebuilt `media_kit` (`MediaKitEngineAdapter`, `MediaKitFrameThumbnailAdapter`, `MagneticClipTimelineStrategy`). Neither the Drill 1 branch nor the Spike branch is merged into `master`.
- **Test Environment**:
  - OS: Microsoft Windows 11 (`10.0.26300.10248`, `windows-x64`, `zh-CN`)
  - Flutter / Dart: `3.50.3` stable (`493b58a7f9`) / Dart `3.14.3`
  - C++ Toolchain: Visual Studio Community 2019 (`16.11.32`, `D:\vs2019`), Windows 10 SDK `10.0.19041.0`
  - External Host Tools (NOT bundled in repo): `ffmpeg` / `ffprobe` `9.1-full_build-www.gyan.dev` via WinGet
  - Data / Process Isolation: Dedicated temp directories under conversation scratch (`drill1_data_tol0`, `drill1_data_tol250`, `spike2_mf_data_v3`, `spike2_mf_data_v8`); zero running production `echo_app` instances and zero reads/writes to user `%APPDATA%`
- **Synthetic Test Fixtures** (generated locally via `ffmpeg`, never committed):
  - `timecode_test.mp4`: `640×360`, H.264 Constrained Baseline (`keyint=250`, keyframes at `0.000s` & `16.667s`) + AAC-LC `64 kbps`, `15 fps`, `20.000s`, `1,613,694 B`, SHA-256 `002bcf054dac7ddc438a34a4211960a33abfa4f97fc1316b85248ab29ab24025`, burned-in `T=HH:MM:SS.mmm` timecode + `testsrc2` color bars + 440 Hz sine audio
  - `timecode_test_gop15.mp4`: identical content encoded with `-g 15 -keyint_min 15` (1-second GOP), `1,809,085 B`, SHA-256 `f784dd15bd263114edf3c4b55933637ccb0e1017acb4e049ecaadce2a436ebaa`
  - `timecode_test_en.srt`: 4 cues (`00:00:01,000–00:00:04,500`, `00:00:05,500–00:00:09,000`, `00:00:10,000–00:00:14,000`, `00:00:15,000–00:00:19,000`), `320 B`, SHA-256 `7144445ae3b6c6dd252edaef8ef8265c2eecd633b69aca5335033a63d97899bd`
- **Telemetry JSON Digests** (local scratch artifacts from the real Windows runs):
  - `drill1_tol0_telemetry_v2.json`: `3,210 B`, SHA-256 `514255a4a02dfb1c6d204d07eb88c5a639116b64a618abf62c7817fee7427242`
  - `drill1_tol250_telemetry_v2.json`: `3,214 B`, SHA-256 `1dfbd47b91b5c64325cde4e9573bdec12216c02efeaf0ef72126d84f7d2dde0b`
  - `spike2_mf_telemetry_v8.json`: `16,757 B`, SHA-256 `872c21dbfa773057d5a388fbab83f1113dc8c164be0a60533db464965f5e2683`
  - `spike2_mf_telemetry_long_gop.json`: `14,805 B`, SHA-256 `37d05169f694308df7cc463f04e338028e6db004b799b713af8f2ed143013d2a`
  - `spike2_mf_telemetry_demo_mp4.json`: `14,787 B`, SHA-256 `2b8a164aafdf3186d0725005fb973016e15aa80307b9b84d38368c5ddfb5701d`
- **Compliance & Non-Bundling Note**: `ffmpeg` / `ffprobe` (`9.1-full_build-www.gyan.dev`, GPL-enabled build) is strictly an external host tool invoked by subprocess on the sealed Drill 1 branch only. No `ffmpeg` binary or GPL library is bundled, linked, or added to repository dependencies. Likewise, the Spike branch links only OS-provided Windows SDK libraries (`mfplat.lib`, `mfuuid.lib`, `d3d11.lib`, `dxgi.lib`, `ole32.lib`, `oleaut32.lib`).

---

## Summary Verdict

| Drill | Sealed Branch | Sealed Commit SHA | `feature_*` / `engine_*` / `providers.dart` / `composition_root.dart` Diff | AST Guard | Real Windows Execution | Merged to `master` |
| :--- | :--- | :--- | :---: | :---: | :---: | :---: |
| **Drill 1**: `ffmpeg` `FrameThumbnailPort` + `IndexedClipTimelineStrategy` (`tol=0` & `tol=250`) | `drill/issue156-ffmpeg-timeline` | `f74d37f3a26e9261f6d898044009a51016cbc2b7` | **0 files** | `0 violations` (15 enabled, 11 pending) | **PASS** (12/12 real `ffmpeg.exe` frames + real Win32 drag comparison) | **NO** (sealed) |
| **Drill 2 (Spike)**: Windows Media Foundation `IMFMediaEngine` `PlaybackTransportPort` + opaque `VideoRenderSurface` | `spike/issue156-mf-playback` | `aa90af5aa8885815dd542a91fb723798c65a3910` | **0 files** | `0 violations` (15 enabled, 11 pending) | **PASS** (MP4 open / play / pause / seek / texture render, `mediaKitInitialized=false`) | **NO** (strictly forbidden) |

---

## 1. Drill 1 — `ffmpeg` `FrameThumbnailPort` + Second `ClipTimelineStrategy`

### 1.1 Sealed Branch & Exact Diff Paths (`080c0313..f74d37f3`)

- **Branch**: `drill/issue156-ffmpeg-timeline` (pushed to `origin/drill/issue156-ffmpeg-timeline`, no PR)
- **Commit SHA**: `f74d37f3a26e9261f6d898044009a51016cbc2b7`
- **Commit Message**: `chore(drill): add ffmpeg FrameThumbnailPort and Drill 1 entrypoint (#156)`
- **Diff Stat**: `4 files changed, 1183 insertions(+)`

```text
apps/echo_app/lib/main_drill_ffmpeg.dart                         | 361 ++++++++++++
packages/adapter_media/lib/adapter_media.dart                    |   1 +
packages/adapter_media/lib/src/ffmpeg_frame_thumbnail_adapter.dart | 611 +++++++++++++++++++++
packages/adapter_media/test/ffmpeg_frame_thumbnail_adapter_test.dart | 210 +++++++
```

Proof of zero business/port diff:
- `feature_*`: **0 files changed**
- `engine_*`: **0 files changed** (`IndexedClipTimelineStrategy` with configurable `defaultToleranceMs` already existed in `packages/engine_media/lib/src/clip_timeline_strategy.dart` at `080c0313`)
- `core_*`: **0 files changed**
- `apps/echo_app/lib/src/providers.dart`, `composition_root.dart`, `main.dart`: **0 files changed**

*(Note: 4 Flutter-regenerated plugin registrant files modified locally by `flutter pub get --offline` were intentionally left unstaged and excluded from the commit.)*

### 1.2 Automated Verification on Drill 1 Branch

- `flutter test test/ffmpeg_frame_thumbnail_adapter_test.dart` (in `packages/adapter_media`): **4/4 passed** (input validation, `CancelToken`, HTTP `-headers` forwarding, LRU cache hit verification, invalid-JPEG & non-zero exit rejection, `ffprobe` JSON parsing, and live Windows `ffmpeg.exe` + `ffprobe.exe` extraction against `demo_sprite_fright.mp4`).
- `dart analyze apps/echo_app/lib/main_drill_ffmpeg.dart`: **No issues found**.
- `dart run tool/check_architecture.dart`: **`AST architecture guard passed: 0 violations (15 enabled rules, 11 pending ratchet rules, 307 Dart files, 23 pubspecs scanned).`**
  - Initial run caught 2 `[no-hardcoded-color]` violations in the Drill 1 status banner; replaced with `darkTokens.accentPrimary` and `darkTokens.mediaOverlayForeground`, then rebuilt cleanly.
- `flutter build windows --release --target=lib/main_drill_ffmpeg.dart`: **`√ Built build\windows\x64\runner\Release\echo_app.exe` (83.5s incremental)**.
- **Repro Commands**:
  ```powershell
  # Build & run Drill 1 (sealed branch drill/issue156-ffmpeg-timeline @ f74d37f3)
  flutter build windows --release --target=lib/main_drill_ffmpeg.dart
  .\build\windows\x64\runner\Release\echo_app.exe --data-dir=<isolated-dir> --media=<timecode_test.mp4> --srt=<timecode_test_en.srt> --tolerance-ms=0 --log=<out.json>
  # Repeat with --tolerance-ms=250 to compare wide configurable snap against free drag
  ```

### 1.3 Live Windows Execution & Telemetry

The real Release `echo_app.exe` launched against isolated `--data-dir` directories, mounting the real `IntensivePlayerView` and `MagneticClipperPanel` via `buildRootProviderOverrides(frameThumbnailPort: FfmpegFrameThumbnailAdapter(...), clipTimelineStrategy: IndexedClipTimelineStrategy(minSpanMs: 300, defaultToleranceMs: tol, detailZoomSpanMs: 4000))`.

An identical real Win32 mouse drag (`SetCursorPos` + `mouse_event`, client `1264×681`: `(313, 581) -> (321, 581)`, targeting the left In handle) was executed under both `tol=0` (no-snap) and `tol=250` (wide configurable threshold, strictly greater than default `150ms`):

| Metric | `tol=0` (No-Snap) | `tol=250` (Wide Configurable Snap) |
| :--- | :--- | :--- |
| Telemetry File | `drill1_tol0_telemetry_v2.json` | `drill1_tol250_telemetry_v2.json` |
| `captureProcessCount` (`ffmpeg.exe`) | **12** | **12** |
| `cacheHitCount` | `0` (12 distinct timestamps; cache hits verified in unit test) | `0` |
| Subprocess Exit Codes | `[0]` (12/12 succeeded) | `[0]` (12/12 succeeded) |
| Per-frame Latency (`elapsedMs`) | `132–228 ms` (avg `165.9 ms`) | `102–271 ms` (avg `171.1 ms`) |
| JPEG Payload Size (`outputBytes`) | `1,705–1,987 B` | `1,705–2,027 B` |
| Strategy Probe (`raw 1120ms` vs cue #1 `1000ms`) | `1120ms -> 1120ms` | `1120ms -> 1000ms` |
| Captured Timestamps (ms) | `[835, 2505, 4175, 5844, 7514, 9184, 10854, 12524, 14194, 17533, 15863, 4260]` | `[835, 2505, 4175, 5844, 7514, 9184, 10854, 12524, 14194, 17533, 15863, 4500]` |
| Post-Drag Selection Range | **`00:04.260 — 00:09.000`** (`4.74s`, free stop **240ms** off `00:04.500`) | **`00:04.500 — 00:09.000`** (`4.50s`, **snapped** onto cue #1 end `00:04.500`; 240ms > default 150ms, <= 250ms) |
| Foreground Preview After Drag | Remained at `T= 00:00:05.533` during screenshot settle | Updated to `T= 00:00:04.533` |

### 1.4 Drill 1 Windows Screenshots

Before drag (`tol=0`, selection `00:05.500 — 00:09.000`, `ffmpeg.exe` strip tiles visibly progressing `T=00:00:00.867` through `T=00:00:17.533`):

![Drill 1 tol=0 before drag](assets/stage-295-substitutability/drill1_tol0_timeline_before_drag.png)

After identical Win32 drag with `tol=0` (**no-snap**, lands freely at `00:04.260 — 00:09.000`, `proc=12`):

![Drill 1 tol=0 after drag](assets/stage-295-substitutability/drill1_tol0_timeline_after_drag.png)

After identical Win32 drag with `tol=250` (**configurable snap > default 150ms**, snaps straight to `00:04.500 — 00:09.000`, preview at `T=00:00:04.533`, `proc=12`):

![Drill 1 tol=250 after drag](assets/stage-295-substitutability/drill1_tol250_timeline_after_drag.png)

---

## 2. Drill 2 (Disposable Spike) — Windows Media Foundation `PlaybackTransportPort` + Opaque `VideoRenderSurface`

> [!CAUTION]
> **DO NOT MERGE `spike/issue156-mf-playback` (`aa90af5a`) INTO `master`.** No pull request was opened for this branch. Production `master` remains exclusively on stock prebuilt `media_kit`.

### 2.1 Why Native Windows Media Foundation (`IMFMediaEngine`)

`flutter doctor -v` reported a TLS handshake failure reaching `https://pub.dev/` in this environment, so pulling `video_player_win` was unavailable. - Using the already-installed VS2019 + Windows 10 SDK `10.0.19041.0` toolchain, the Spike implemented a native Win32 runner plugin with **zero third-party Dart package dependencies** (using Windows system Media Foundation / Direct3D 11 APIs directly) combining:
- `IMFMediaEngine` + `ID3D11Device` (`WARP` fallback) + `IMFDXGIDeviceManager` in frame-server mode (`DXGI_FORMAT_B8G8R8A8_UNORM`)
- BGRA→RGBA8888 row copy into Flutter's `PixelBufferTexture` (`TextureRegistrar`) with per-frame heap ownership (`release_callback`)
- `MfPlaybackTransportAdapter` over `MethodChannel('app.echospeak/mf_media_engine')` + opaque `MfVideoRenderSurface` (`Texture(textureId: ...)`)
- `main_spike_mf.dart` **never imports `package:media_kit` and never calls `MediaKit.ensureInitialized()`** (and injects `InMemoryFrameThumbnailPort` so zero `media_kit` objects are allocated)

### 2.2 Sealed Spike Branch & Exact Diff Paths (`080c0313..aa90af5a`)

- **Branch**: `spike/issue156-mf-playback` (pushed to `origin/spike/issue156-mf-playback`, **NO PR**, sealed)
- **Commit SHA**: `aa90af5aa8885815dd542a91fb723798c65a3910`
- **Commit Message**: `chore(spike): disposable Windows Media Foundation PlaybackTransportPort spike (#156 - DO NOT MERGE)`
- **Diff Stat**: `9 files changed, 1736 insertions(+), 1 deletion(-)`

```text
apps/echo_app/lib/main_spike_mf.dart                             | 344 ++++++++++
apps/echo_app/windows/runner/CMakeLists.txt                      |   6 +-
apps/echo_app/windows/runner/flutter_window.cpp                  |  10 +
apps/echo_app/windows/runner/flutter_window.h                    |   4 +
apps/echo_app/windows/runner/mf_media_engine_plugin.cpp          | 761 +++++++++++++++++++++
apps/echo_app/windows/runner/mf_media_engine_plugin.h            | 104 +++
packages/adapter_media/lib/adapter_media.dart                    |   2 +
packages/adapter_media/lib/src/mf_playback_transport_adapter.dart | 398 +++++++++++
packages/adapter_media/lib/src/mf_render_surface.dart            | 108 +++
```

Proof of zero business/port diff:
- `feature_*`: **0 files changed**
- `engine_*`: **0 files changed**
- `core_*`: **0 files changed**
- `apps/echo_app/lib/src/providers.dart`, `composition_root.dart`, `main.dart`: **0 files changed**

*(Worktree path note: `issue156_spike_mf_playback` exceeded Windows 260-char `MAX_PATH` on `media_kit_libs_windows_video_plugin_c_api.h` causing MSVC `C1083`. Moving the worktree to `...\s156` dropped the path to ~242 chars and resolved it immediately.)*

### 2.3 Automated Checks & Key Spike Findings During Live Debugging

- `dart analyze packages/adapter_media/lib/src/mf_playback_transport_adapter.dart packages/adapter_media/lib/src/mf_render_surface.dart apps/echo_app/lib/main_spike_mf.dart`: **No issues found**.
- `dart run tool/check_architecture.dart`: **`AST architecture guard passed: 0 violations (15 enabled rules, 11 pending ratchet rules, 308 Dart files, 23 pubspecs scanned).`**
- `flutter build windows --release --target=lib/main_spike_mf.dart`: **`√ Built build\windows\x64\runner\Release\echo_app.exe` (17.8s incremental)**.
- **Repro Commands**:
  ```powershell
  # Build & run Spike (sealed branch spike/issue156-mf-playback @ aa90af5a — NEVER merge)
  flutter build windows --release --target=lib/main_spike_mf.dart
  .\build\windows\x64\runner\Release\echo_app.exe --data-dir=<isolated-dir> --media=<timecode_test_gop15.mp4> --srt=<timecode_test_en.srt> --mode=play_pause_seek --seek-ms=12500 --log=<out.json>
  ```
- **Real issues caught & resolved only by visual Windows inspection (never mocks)**:
  1. `v1` screenshot inspection caught stale frame `00:00:02.133` after `seek(12500ms)` despite subtitle updating to cue #3 and banner showing `pos=12500ms`.
  2. `v4–v7` native diagnostic telemetry (`readyState`, `isSeeking`, `nativePosMs`, `recentEvents`) proved that on Windows `IMFMediaEngine` frame-server mode, calling `SetCurrentTime()` while paused emitted `[9(PAUSE), 16(SEEKING), 18(TIMEUPDATE)]` and stalled with `IsSeeking()==TRUE` indefinitely (even on `-g 15` 1-second GOP MP4s!).
  3. Fix (`v8`): when `seek()` is invoked while paused, mute temporarily (`SetMuted(TRUE)`), call `SetCurrentTime()` + `Play()` to tick the clock, and once `MF_MEDIA_ENGINE_EVENT_SEEKED (17)` fires and the post-seek frame transfers to the Flutter texture, immediately call `Pause()` and restore the previous mute state. Also note `MF_MEDIA_ENGINE_WAITFORSTABLE_STATE` stalled `readyState` at `0` (`v6`) and was reverted to flags `0`.

### 2.4 Live Windows Telemetry (`spike2_mf_telemetry_v8.json`, `mediaKitInitialized: false`)

- Initial paused frame (captured in `v3` on `timecode_test.mp4`): `tex=1828912633760`, `640×360`, `frames=9`, `playing=false`, `pos=0ms / 20000ms`, video frame `T= 00:00:00.000`.
- Full playback/pause/seek cycle (`v8` on `timecode_test_gop15.mp4`, `tex=1322581548208`, `640×360`, `duration=20000ms`, `errorMessage=null`):

| Phase | `framesTransferred` | `isPlaying` | `nativePosMs` | `readyState` | `isSeeking` | `seekEventCount` | Visible Frame Timecode |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `opened` (telemetry / screenshot) | `26` / `34` | `true` | `842 ms` / `1,342 ms` | `4` | `false` | `0` | `T= 00:00:01.400` |
| `playing_started` | `42` | `true` | `1,818 ms` | `4` | `false` | `0` | — |
| Playing screenshot | `63` | `true` | `3,143 ms` | `4` | `false` | `0` | `T= 00:00:03.133` |
| `playing_advanced` | `78` | `true` | `3,942 ms` | `4` | `false` | `0` | — |
| `paused_1` | `81` | `false` | `4,050 ms` | `4` | `false` | `0` | `T= 00:00:04.000` |
| `paused_2` (+900ms hold) | `81` | `false` | `4,050 ms` | `4` | `false` | `0` | *(held steady)* |
| `seeked` (target `12500ms`) | **`95`** | **`false`** | **`12,510 ms`** | `4` | **`false`** | **`1`** | **`T= 00:00:12.467`** |

- Additional post-fix retests using the same compiled `v8` binary (zero rebuild):
  - **Long-GOP MP4** (`timecode_test.mp4`, `keyint=250`, keyframes at `0.000s` & `16.667s`, target `12500ms`): `frames=63`, `playing=false`, `nativePosMs=12510ms`, `duration=20000ms`, `isSeeking=false`, `seekEventCount=1`, `errorMessage=null`; visually confirmed `T= 00:00:12.467` with progress bar at `00:12 / 00:20`.
  - **Bundled Demo MP4** (`demo_sprite_fright.mp4`, `30.000s`, target `15000ms`): `frames=62`, `playing=false`, `nativePosMs=15010ms`, `duration=30000ms`, `isSeeking=false`, `seekEventCount=1`, `errorMessage=null`; subtitle synced to cue #4 (`00:15`).

Native event sequence ending at `seeked`:
`[9(PAUSE), 16(SEEKING), 18(TIMEUPDATE), 22(VOLUMECHANGE/MUTE), 18, 8(PLAY), 18, 17(SEEKED), 18, 13(PLAYING), 18, 9(PAUSE), 22(VOLUMECHANGE/UNMUTE)]`.

### 2.5 Drill 2 Windows Screenshots

Initial paused frame (`v3`, `T=00:00:00.000`, `playing=false`, `pos=0ms / 20000ms`, `frames=9`):

![Spike MF initial paused frame](assets/stage-295-substitutability/spike2_mf_00_initial_paused.png)

Playing at ~1.3s (`v8`, `T=00:00:01.400`, `frames=34`, `playing=true`):

![Spike MF playing 1s](assets/stage-295-substitutability/spike2_mf_01_playing_1s.png)

Playing at ~3.1s (`v8`, `T=00:00:03.133`, `frames=63`, `playing=true`):

![Spike MF playing 3s](assets/stage-295-substitutability/spike2_mf_02_playing_3s.png)

Paused hold (`v8`, `T=00:00:04.000`, `frames=81`, `playing=false`, `pos=4050ms` identical across `paused_1`/`paused_2`):

![Spike MF paused 4s](assets/stage-295-substitutability/spike2_mf_03_paused_4s.png)

Post-seek (`v8`, target `12500ms`, **`T=00:00:12.467`**, `frames=95`, `playing=false`, `seeking=false`, `seeks=1`, subtitle synced to cue #3 `"Second strategy verifies snap and free drag."`):

![Spike MF seeked 12.5s](assets/stage-295-substitutability/spike2_mf_04_seeked_12s5.png)

---

## 3. Port Completeness Findings & Honest Limitations

No blocking port signature defect prevented either substitution drill from succeeding with zero `feature_*` / `engine_*` changes. The following non-blocking observations were discovered during real execution and are recorded for future polish (not modified in #156 to keep scope minimal and avoid shared-file conflicts):

1. **`MagneticClipperPanel` hardcodes `MagneticSnapMath.minSpanMs` & `zoomProgressStep`**: `packages/feature_player/lib/src/magnetic_clipper_panel.dart:1048` reads `MagneticSnapMath.minSpanMs` directly instead of `_clipStrategy.minSpanMs` (lines 1104/1134/1227/1228 also reference `MagneticSnapMath.zoomProgressStep`). Both `MagneticClipTimelineStrategy` and `IndexedClipTimelineStrategy` use `minSpanMs: 300`, so Drill 1 passed unchanged, but a custom strategy specifying a different `minSpanMs` would encounter a clamp discrepancy.
2. **Snap hint copy & indicator heuristic decoupled from strategy tolerance**: `MagneticClipperPanel` unconditionally renders `"靠近字幕边界自动磁吸"` even when `defaultToleranceMs == 0` (no-snap), and infers `"已吸附句首"` / `"已吸附句尾"` via `(edgeMs - cueBoundary).abs() <= 2` (`magnetic_clipper_panel.dart:984-994`) rather than receiving a structured snap result from `ClipTimelineStrategy`. Note also that `_finishDrag()` clears the transient snap badge on pointer release, which is why the post-release `drill1_tol250_timeline_after_drag.png` screenshot shows the default `"靠近字幕边界自动磁吸"` hint even though the selection snapped exactly to `00:04.500`.
3. **12-tile thumbnail strip right-edge gap with `prioritySampleMs`**: Both `MagneticClipTimelineStrategy` and `IndexedClipTimelineStrategy` insert `prioritySampleMs` at slot 0 before stopping at `sampleCount == 12`, dropping the rightmost uniform midpoint (`19203ms` on a 20s video) and leaving `18.3s–20.0s` empty on the initial strip (visible in Drill 1 screenshots).
4. **Live-frame shortcut on first thumbnail tile**: `MagneticClipperPanel._fetchThumbnail` (`magnetic_clipper_panel.dart:374-390`) attempts `engine.captureCurrentFrame` before falling through to `FrameThumbnailPort` when the active cue start lies within 1000ms of playback position. In Drill 1 v2, initial slot 0 (`5500ms`, `prioritySampleMs`) used that live-frame shortcut; the 12 recorded `ffmpeg.exe` calls consist of **11 initial uniform midpoints (`835..17533ms`) + 1 post-drag priority timestamp (`4260ms` for `tol=0`, `4500ms` for `tol=250`)**.
5. **Drill 1 helper import & header sanitization hygiene**: On the sealed Drill 1 branch, `ffmpeg_frame_thumbnail_adapter.dart:10,153` reuses the pure-Dart `MpvAudioFilterBuilder.canonicalHeadersDigest` helper (zero `media_kit`/`libmpv` imports) and `_formatHttpHeaders` does not strip CR/LF inside header keys/values (unlike `sanitizeHeaderFields`); flagged for hardening if ever promoted to production.
6. **`bootstrapEchoCompositionRoot` parameter forwarding**: `buildRootProviderOverrides` accepts `playbackTransport`, `frameThumbnailPort`, and `clipTimelineStrategy`, while `bootstrapEchoCompositionRoot` does not forward them directly. Both drills therefore invoked `buildRootProviderOverrides` from dedicated entrypoints (`main_drill_ffmpeg.dart`, `main_spike_mf.dart`).
7. **Spike unimplemented port capabilities (honestly returning `EchoError`)**: `MfPlaybackTransportAdapter` implements open/play/pause/seek/setRate/AB-loop metadata/opaque Texture rendering only. `selectAudioTrack`, `applyAudioTrackConfig`, `setPreferredOutputDevice`, `captureCurrentFrame`, and `MfVideoRenderSurface.toggleFullscreen` return explicit `EchoErrorCode.resourceUnavailable` errors without fake success. Audio output audibility was not recorded via microphone (verified only that `IMFMediaEngine` was instantiated without `MF_MEDIA_ENGINE_FORCEMUTE` and reported zero engine errors). Note that this Spike proves *feasibility* of swapping `PlaybackTransportPort` + `VideoRenderSurface` on Windows for MP4 playback; it is **not** a production-ready replacement and remains sealed with no PR.
8. **Single-pair drag sample scope in Drill 1**: Interactive Win32 handle dragging verified one matched pair (`tol=0` -> `00:04.260` vs `tol=250` -> `00:04.500`) plus the unit contract suite in `clip_timeline_strategy_test.dart`; broader multi-cue drag sweeps were not performed in the live GUI.
9. **Branch sealing governance**: Both `drill/issue156-ffmpeg-timeline` and `spike/issue156-mf-playback` are pushed to `origin` with no PR opened; `master` is protected by GitHub Ruleset `30492511` requiring PR + 4 status checks (`verify`, `verify-backend`, `build-windows`, `build-ios`). Adding explicit branch-protection rulesets against PRs/pushes on `spike/*` requires repository admin settings outside this PR.
10. **Out of scope**: iOS substitution drills are explicitly excluded by #156.

---

## 4. Archived Evidence Screenshots (SHA-256)

| File | Bytes | SHA-256 |
| :--- | ---: | :--- |
| `docs/qa/assets/stage-295-substitutability/drill1_tol0_timeline_before_drag.png` | `157,482` | `75598f512e6b7e81e654c0ddab3bb22b823baa27eb623d0ed768f6351bfaaa8f` |
| `docs/qa/assets/stage-295-substitutability/drill1_tol0_timeline_after_drag.png` | `158,304` | `f114d72050311fff62bfef34330713ae37589dabf1bf933bf2fe650a32416477` |
| `docs/qa/assets/stage-295-substitutability/drill1_tol250_timeline_after_drag.png` | `158,647` | `4d31ac5cc60d154bb117dcbaca18f4c141a6a991c02b8ab6fa00930b2a64caf3` |
| `docs/qa/assets/stage-295-substitutability/spike2_mf_00_initial_paused.png` | `126,307` | `32aea8c8820c34d5efd3e0562e5e6262db9caac599ddfcc430c2ee8b1b41183c` |
| `docs/qa/assets/stage-295-substitutability/spike2_mf_01_playing_1s.png` | `132,711` | `1c9d0941c39c11e859f5416e8fbbf1fd16a135ab1fbccb84afb5d5f4226847c8` |
| `docs/qa/assets/stage-295-substitutability/spike2_mf_02_playing_3s.png` | `126,797` | `c1ada54ce625f7578d20d9a722246496658010b01f0f0e91e938f668cc2397c1` |
| `docs/qa/assets/stage-295-substitutability/spike2_mf_03_paused_4s.png` | `126,113` | `1051da01665ff5749d09114131386eb30a2eb93261f9afc39fe5728e428533b1` |
| `docs/qa/assets/stage-295-substitutability/spike2_mf_04_seeked_12s5.png` | `137,748` | `72059a1750e235515c454650c947ddcf32bc7f566ba45fc330d7f9462ff2f3c9` |

---

## 5. Acceptance Criteria Checklist (#156)

- [x] `docs/qa/stage-295-substitutability-drills.md` records both drills' real SHAs (`f74d37f3` / `aa90af5a`), exact diff path lists proving zero `feature_*` / `engine_*` business changes, and real Windows screenshots with SHA-256 digests.
- [x] Drill 1 proves swapping only `adapter_media` + composition-root entrypoint (`main_drill_ffmpeg.dart`) runs the real Windows `MagneticClipperPanel` timeline with 12/12 `ffmpeg.exe` frames and configurable/no-snap `IndexedClipTimelineStrategy` (`tol=0` -> `00:04.260` vs `tol=250` -> snapped `00:04.500`).
- [x] Drill 2 Spike branch proves MP4 open, play, pause hold, seek repaint (`T=00:00:12.467` on both `-g 15` and `keyint=250` MP4s; `demo_sprite_fright.mp4` seek to `15010ms`), and opaque `VideoRenderSurface` mounting on Windows with zero `feature_*` / `engine_*` / `providers.dart` / `composition_root.dart` changes and zero `MediaKit.ensureInitialized()` — plus 5 Win32 runner C++ host files (`apps/echo_app/windows/runner/*`) solely because `pub.dev` TLS failure prevented pulling `video_player_win`. `master` remains clean and unmerged with that Spike.
