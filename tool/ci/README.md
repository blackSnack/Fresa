# `tool/ci/` — Bounded Process-Group Timeout & iOS Simulator E2E Harness

Portable, stdlib-only CI/rehearsal helpers enforcing:

1. **Process-group timeout & cleanup** (`run_with_timeout.sh` / `run_with_timeout.py`):
   - Launches target commands in their own POSIX process group (`start_new_session=True`).
   - On hard timeout, `SIGINT`/`SIGTERM`, or lingering grandchildren after child exit, sends `SIGTERM` to `-pgid`, waits a bounded `--grace` window (default `5s`), then escalates to `SIGKILL` until zero processes remain in the group.
   - Returns deterministic exit codes: `0` (pass), exact child exit code `N` (fast failure), `124` (timeout, configurable via `--timeout-exit-code`), `128 + sig` (signaled), `127` / `126` (command not found / not executable).
   - Preserves all written output/artifact files and removes `--pid-file` cleanly on exit.

2. **Deterministic iOS Simulator E2E lifecycle** (`ios_e2e_harness.sh` / `proc_ops.py`):
   - **PID-file tracking** (`ci_e2e_start_bg`, `ci_e2e_stop_pidfile`): starts HTTP/SMB helper servers and `simctl io recordVideo` in their own process groups and persists PIDs to explicit files (never pipeline subshell variables).
   - **Per-UDID `simctl io` reaping** (`ci_e2e_reap_simctl_io`): pre-run and post-run reaping scoped strictly to matching `simctl io <UDID>` processes, leaving other UDIDs untouched.
   - **Bounded recorder finalization** (`ci_e2e_start_recorder`, `ci_e2e_stop_recorder`): sends `SIGINT` first so `simctl io recordVideo` flushes the MP4 `moov` atom, then escalates `SIGTERM -> SIGKILL` after a bounded grace window.
   - **Compact failure diagnostics** (`ci_e2e_stage`, `ci_e2e_dump_diagnostics`, `ci_e2e_cleanup`): logs `[E2E_STAGE]` progress and prints bounded `[E2E_DIAG]` last-stage, active-PID, per-UDID `simctl io`, artifact inventory, and log-tail summaries on failure without invoking `simctl diagnose`.
   - **Bounded `xcodebuild test-without-building`** (`ci_e2e_run_xcodebuild_test`): automatically injects `-collect-test-diagnostics never` (overridable via `CI_XCODEBUILD_DIAGNOSTICS` or an explicit caller flag) and executes under `run_with_timeout.py`, eliminating the 600-second Xcode post-failure simulator diagnostic stall while keeping `step_*.json`, screenshots, hierarchy dumps, and video evidence intact.

## Adoption Examples

### 1. CI Workflow (`ci.yml`, wired in `#313`)

```bash
source tool/ci/ios_e2e_harness.sh
ci_e2e_init "$TMP_WORK/state" "$OUT_DIR" "$SIM_UDID"
ci_e2e_install_traps

ci_e2e_stage "http_fixture_server" "port=$HTTP_PORT"
ci_e2e_start_bg "http_server" "$TMP_WORK/state/http.pid" "$TMP_WORK/state/http.log" -- \
  python3 -m http.server "$HTTP_PORT" --bind 127.0.0.1 --directory "$TMP_WORK"

ci_e2e_stage "flutter_integration_test" "udid=$SIM_UDID"
ci_e2e_run_bounded 900 10 "ios_smb_e2e" --pid-file "$TMP_WORK/state/e2e.pid" -- \
  flutter test -r expanded integration_test/smb_align_and_proxy_e2e_test.dart \
    -d "$SIM_UDID" \
    --dart-define=ECHO_TEST_MKV_URL="http://127.0.0.1:${HTTP_PORT}/echo_ios_dd51.mkv"
```

### 2. Rehearsal Harness (`tool/rehearsal/run_rehearsal.sh`)

```bash
source "$REPO_ROOT/tool/ci/ios_e2e_harness.sh"
ci_e2e_init "$WORK_DIR/state" "$OUT_DIR" "$SIM_UDID"
ci_e2e_install_traps

ci_e2e_stage "start_recorder" "video=$VIDEO_PATH"
ci_e2e_start_recorder "$SIM_UDID" "$VIDEO_PATH" "$WORK_DIR/state/recorder.pid" "$OUT_DIR/record_video.log"

ci_e2e_stage "uitest_step01"
ci_e2e_run_xcodebuild_test 300 10 "rehearsal_step01" -- \
  -project "$UITEST_DIR/RehearsalUITests.xcodeproj" \
  -scheme RehearsalUITests \
  -destination "id=$SIM_UDID" \
  -derivedDataPath "$WORK_DIR/uitest_dd" \
  -only-testing:"RehearsalUITests/RehearsalUITests/test01PositiveControlKeyboard"
```

Or pass the exported flag array directly when invoking `xcodebuild test-without-building`:

```bash
xcodebuild test-without-building \
  "${CI_XCODEBUILD_BOUNDED_DIAG_FLAGS[@]}" \
  -project "$UITEST_DIR/RehearsalUITests.xcodeproj" \
  -scheme RehearsalUITests \
  -destination "id=$SIM_UDID"
```

## Offline Verification (No macOS Required)

```bash
bash -n tool/ci/run_with_timeout.sh tool/ci/ios_e2e_harness.sh
python3 -m unittest discover -s tool/ci/tests -v
```
