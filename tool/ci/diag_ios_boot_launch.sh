#!/usr/bin/env bash
# Diagnostic-only single-suite iOS Simulator boot/install/launch/VM timing probe v2 (Ref #313).
# Tests concrete hypotheses from CI 52691831543 (97e69531):
#   1) Hardware specs & host CPU/RAM/loadavg before/after boot.
#   2) `open -a Simulator --args -CurrentDeviceUDID` (matching Rehearsal R) vs headless.
#   3) `simctl launch --console-pty` vs plain `simctl launch` (no PTY) + `log show --start`.
#   4) Direct `dart test_driver/integration_test.dart` with `VM_SERVICE_URL` in env (0fd1cc8).
# Never modifies product code, master, or required CI workflows.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=ios_e2e_harness.sh
source "$REPO_ROOT/tool/ci/ios_e2e_harness.sh"

TARGET="integration_test/smb_align_and_proxy_e2e_test.dart"
OUT_DIR="$REPO_ROOT/dist/diag_ios_boot_launch"
FIXTURE_URL=""
DRIVE_TIMEOUT_SEC="240"
BOOT_TIMEOUT_SEC="240"
BUILD_TIMEOUT_SEC="600"
BUNDLE_ID="app.echospeak.echoApp"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --target) TARGET="$2"; shift 2 ;;
    --out-dir) OUT_DIR="$2"; shift 2 ;;
    --fixture-url) FIXTURE_URL="$2"; shift 2 ;;
    --drive-timeout-sec) DRIVE_TIMEOUT_SEC="$2"; shift 2 ;;
    --boot-timeout-sec) BOOT_TIMEOUT_SEC="$2"; shift 2 ;;
    --build-timeout-sec) BUILD_TIMEOUT_SEC="$2"; shift 2 ;;
    *) echo "[DIAG] unknown arg: $1" >&2; exit 2 ;;
  esac
done

mkdir -p "$OUT_DIR"
STATE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/echo_diag_v2.XXXXXX")"
ci_e2e_init "$STATE_DIR" "$OUT_DIR" ""

now_s() { python3 -c 'import time; print(f"{time.time():.3f}")'; }

capture_load() {
  local dest="$1"
  local label="$2"
  {
    echo "=== $label ($(date -u +%Y-%m-%dT%H:%M:%SZ)) ==="
    echo "--- sysctl ---"
    sysctl -n hw.ncpu hw.logicalcpu hw.physicalcpu hw.memsize machdep.cpu.brand_string 2>/dev/null || true
    echo "--- uptime ---"
    uptime || true
    echo "--- vm_stat ---"
    vm_stat || true
    echo "--- ps top CPU (25) ---"
    ps -axo pid,ppid,stat,pcpu,pmem,etime,command 2>/dev/null | sort -k4 -rn | head -n 26 || true
    echo "--- sim/runner/diag procs ---"
    ps -axo pid,ppid,stat,pcpu,pmem,etime,command 2>/dev/null | grep -E 'Runner|SpringBoard|launchd_sim|diagnosticd|installd|simctl|Simulator' | grep -v grep | head -n 30 || true
  } >"$dest" 2>&1 || true
}

redact_file() {
  local p="$1"
  [ -f "$p" ] || return 0
  python3 - "$p" <<'PY' || true
import re, sys
p = sys.argv[1]
txt = open(p, encoding="utf-8", errors="replace").read()
txt = re.sub(r"((?:https?|wss?)://(?:127\.0\.0\.1|localhost|\[::1\]):\d+)/[^/\s\"')]+", r"\1/<redacted>", txt)
open(p, "w", encoding="utf-8").write(txt)
PY
}

cleanup() {
  local rc=$?
  set +e
  # Clean up Probe A background wrapper if still running.
  if [ -n "${PA_WRAPPER_PID:-}" ]; then
    kill "$PA_WRAPPER_PID" >/dev/null 2>&1 || true
    wait "$PA_WRAPPER_PID" >/dev/null 2>&1 || true
  fi
  if [ -n "${SIM_UDID:-}" ]; then
    xcrun simctl terminate "$SIM_UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
  fi
  redact_file "$OUT_DIR/probe_a_pty.log"
  redact_file "$OUT_DIR/probe_b_plain.log"
  redact_file "$OUT_DIR/direct_driver.log"
  ci_e2e_cleanup "$rc"
  rm -rf "$STATE_DIR"
  exit "$rc"
}
trap cleanup EXIT

capture_load "$OUT_DIR/00_initial_load.txt" "initial_host"

echo "[DIAG] Selecting Xcode-SDK-matched iOS Simulator..."
xcrun simctl list runtimes >"$OUT_DIR/runtimes.txt" 2>&1 || true
SIM_UDID="$(python3 "$REPO_ROOT/tool/ci/select_ios_sim.py")"
test -n "$SIM_UDID"
CI_E2E_UDID="$SIM_UDID"
echo "[DIAG] SIM_UDID=$SIM_UDID"
xcrun simctl list devices available | grep "$SIM_UDID" || true

# Phase 1: Cold build with Simulator OFF (matching CI).
APP_PATH="$REPO_ROOT/apps/echo_app/build/ios/iphonesimulator/Runner.app"
echo "[DIAG] Phase 1: Cold build ($TARGET)..."
T0="$(date +%s)"
BUILD_ARGS=(build ios --simulator --debug --no-pub "--target=$TARGET")
if [ -n "$FIXTURE_URL" ]; then
  BUILD_ARGS+=("--dart-define=ECHO_TEST_MKV_URL=$FIXTURE_URL")
fi
(
  cd "$REPO_ROOT/apps/echo_app"
  ci_e2e_run_bounded "$BUILD_TIMEOUT_SEC" 15 "diag_cold_build" \
    --pid-file "$STATE_DIR/build.pid" \
    --summary-json "$OUT_DIR/build_timeout_summary.json" \
    -- flutter "${BUILD_ARGS[@]}"
) >"$OUT_DIR/build.log" 2>&1
BUILD_SEC=$(( $(date +%s) - T0 ))
echo "[DIAG] Phase 1 build done in ${BUILD_SEC}s"
test -f "$APP_PATH/Info.plist"

# Phase 2: Boot WITH `open -a Simulator` (matching Rehearsal R `run_rehearsal.sh:99-103`).
echo "[DIAG] Phase 2: simctl boot + open -a Simulator + bootstatus -b..."
T0="$(date +%s)"
ci_e2e_run_bounded 60 10 "diag_simctl_boot" -- xcrun simctl boot "$SIM_UDID" || true
open -a Simulator --args -CurrentDeviceUDID "$SIM_UDID" || true
BOOT_RC=0
set +e
ci_e2e_run_bounded "$BOOT_TIMEOUT_SEC" 10 "diag_bootstatus" -- \
  xcrun simctl bootstatus "$SIM_UDID" -b >"$OUT_DIR/bootstatus.log" 2>&1
BOOT_RC=$?
set -e
BOOT_SEC=$(( $(date +%s) - T0 ))
capture_load "$OUT_DIR/01_post_boot_load.txt" "post_boot_with_gui"
echo "[DIAG] Phase 2 boot rc=$BOOT_RC sec=${BOOT_SEC}s"
tail -n 15 "$OUT_DIR/bootstatus.log" || true
if [ "$BOOT_RC" != "0" ]; then
  exit "$BOOT_RC"
fi

# Phase 3: Standalone `simctl install` (measure exact time).
echo "[DIAG] Phase 3: simctl install Runner.app..."
T0="$(date +%s)"
ci_e2e_run_bounded 180 10 "diag_simctl_install" -- \
  xcrun simctl install "$SIM_UDID" "$APP_PATH" >"$OUT_DIR/install.log" 2>&1
INSTALL_SEC=$(( $(date +%s) - T0 ))
capture_load "$OUT_DIR/02_post_install_load.txt" "post_install"
echo "[DIAG] Phase 3 install done in ${INSTALL_SEC}s"

# Helper: poll `log show` (and optional PTY log) for fresh Dart VM service URI after `since_iso`.
poll_log_show_uri() {
  local since_iso="$1"
  local timeout_s="$2"
  local out_log="$3"
  local pty_log="${4:-}"
  python3 - "$SIM_UDID" "$since_iso" "$timeout_s" "$out_log" "$pty_log" <<'PY'
import json, os, re, subprocess, sys, time
udid, since_iso, timeout_s, out_log, pty_log = sys.argv[1], sys.argv[2], float(sys.argv[3]), sys.argv[4], sys.argv[5]
uri_re = re.compile(r"Dart VM service is listening on (https?://127\.0\.0\.1:\d+/[^\s\"')]+)")
pred = 'eventType = logEvent AND processImagePath ENDSWITH "Runner" AND eventMessage CONTAINS "Dart VM service"'
t0 = time.monotonic()
deadline = t0 + timeout_s
with open(out_log, "a", encoding="utf-8") as fh:
    while time.monotonic() < deadline:
        if pty_log and os.path.isfile(pty_log):
            try:
                txt = open(pty_log, encoding="utf-8", errors="replace").read()
                m = uri_re.search(txt)
                if m:
                    fh.write(f"[POLL] source=pty found_in={time.monotonic()-t0:.2f}s\n")
                    print(m.group(1))
                    raise SystemExit(0)
            except Exception as e:
                fh.write(f"[POLL] pty_err={e}\n")
        rem = max(1.0, min(10.0, deadline - time.monotonic()))
        try:
            r = subprocess.run(
                ["xcrun", "simctl", "spawn", udid, "log", "show", "--start", since_iso, "--style", "json", "--predicate", pred],
                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=rem
            )
            if r.returncode == 0 and r.stdout.strip():
                items = json.loads(r.stdout)
                for it in reversed(items):
                    m = uri_re.search(it.get("eventMessage", ""))
                    if m:
                        fh.write(f"[POLL] source=log_show found_in={time.monotonic()-t0:.2f}s ts={it.get('timestamp')}\n")
                        print(m.group(1))
                        raise SystemExit(0)
        except Exception as e:
            fh.write(f"[POLL] err={e}\n")
        time.sleep(2.0)
raise SystemExit(1)
PY
}

capture_sim_diag() {
  local dest="$1"
  local since_iso="$2"
  {
    echo "=== sim_diag since=$since_iso ==="
    xcrun simctl spawn "$SIM_UDID" launchctl list 2>&1 | grep -iE 'echo|runner' || true
    echo "--- log show Runner/SpringBoard (errors/launch) ---"
    xcrun simctl spawn "$SIM_UDID" log show --start "$since_iso" --style compact \
      --predicate '(processImagePath ENDSWITH "Runner") OR (eventMessage CONTAINS "echospeak")' 2>&1 | tail -n 80 || true
  } >"$dest" 2>&1 || true
}

LAUNCH_ARGS=(--enable-dart-profiling --disable-vm-service-publication --start-paused --enable-checked-mode --verify-entry-points)

# Phase 4A: Probe A — `simctl launch --console-pty` (60s poll; 420s wrapper so Phase 5 is not killed mid-run).
echo "[DIAG] Phase 4A: Probe A (simctl launch --console-pty, 60s poll)..."
SINCE_A="$(date -u '+%Y-%m-%d %H:%M:%S+0000')"
T0="$(date +%s)"
FOUND_URI=""
set +e
ci_e2e_run_bounded 420 5 "diag_probe_a_pty" -- \
  xcrun simctl launch --console-pty "$SIM_UDID" "$BUNDLE_ID" "${LAUNCH_ARGS[@]}" >"$OUT_DIR/probe_a_pty.log" 2>&1 &
PA_WRAPPER_PID=$!
sleep 3
FOUND_URI="$(poll_log_show_uri "$SINCE_A" 57 "$OUT_DIR/probe_a_pty_poll.log" "$OUT_DIR/probe_a_pty.log" 2>/dev/null || true)"
set -e
PROBE_A_SEC=$(( $(date +%s) - T0 ))
capture_load "$OUT_DIR/03_post_probe_a_load.txt" "post_probe_a_pty"
echo "[DIAG] Probe A sec=${PROBE_A_SEC}s uri_found=$([ -n "$FOUND_URI" ] && echo true || echo false)"
DISCOVERY_WINNER=""
if [ -n "$FOUND_URI" ]; then
  DISCOVERY_WINNER="probe_a_pty"
else
  capture_sim_diag "$OUT_DIR/03_probe_a_sim_diag.txt" "$SINCE_A"
  # Clean Probe A before Probe B!
  kill "$PA_WRAPPER_PID" >/dev/null 2>&1 || true
  wait "$PA_WRAPPER_PID" >/dev/null 2>&1 || true
  PA_WRAPPER_PID=""
  xcrun simctl terminate "$SIM_UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
  sleep 2

  # Phase 4B: Probe B — plain `simctl launch` (NO --console-pty!) + `log show --start`.
  echo "[DIAG] Phase 4B: Probe B (plain simctl launch NO --console-pty, 60s)..."
  SINCE_B="$(date -u '+%Y-%m-%d %H:%M:%S+0000')"
  T0="$(date +%s)"
  set +e
  ci_e2e_run_bounded 60 5 "diag_probe_b_plain" -- \
    xcrun simctl launch "$SIM_UDID" "$BUNDLE_ID" "${LAUNCH_ARGS[@]}" >"$OUT_DIR/probe_b_plain.log" 2>&1
  PROBE_B_LAUNCH_RC=$?
  set -e
  echo "[DIAG] Probe B simctl launch rc=$PROBE_B_LAUNCH_RC stdout=$(cat "$OUT_DIR/probe_b_plain.log" 2>/dev/null | tr '\n' ' ')"
  if [ "$PROBE_B_LAUNCH_RC" = "0" ]; then
    FOUND_URI="$(poll_log_show_uri "$SINCE_B" 60 "$OUT_DIR/probe_b_plain_poll.log" "" 2>/dev/null || true)"
  fi
  PROBE_B_SEC=$(( $(date +%s) - T0 ))
  capture_load "$OUT_DIR/04_post_probe_b_load.txt" "post_probe_b_plain"
  if [ -z "$FOUND_URI" ]; then
    capture_sim_diag "$OUT_DIR/04_probe_b_sim_diag.txt" "$SINCE_B"
  fi
  echo "[DIAG] Probe B sec=${PROBE_B_SEC}s uri_found=$([ -n "$FOUND_URI" ] && echo true || echo false)"
  if [ -n "$FOUND_URI" ]; then
    DISCOVERY_WINNER="probe_b_plain"
  fi
fi

# Phase 5: If we got a live VM Service URI, test direct `dart test_driver/integration_test.dart` (0fd1cc8!).
DRIVE_RC=99
DRIVE_SEC=0
if [ -n "$FOUND_URI" ]; then
  echo "[DIAG] Phase 5: Running direct dart driver via winner=$DISCOVERY_WINNER (budget=${DRIVE_TIMEOUT_SEC}s)..."
  DART_BIN="$(dirname "$(command -v flutter)")/dart"
  [ -x "$DART_BIN" ] || DART_BIN="dart"
  T0="$(date +%s)"
  set +e
  (
    cd "$REPO_ROOT/apps/echo_app"
    VM_SERVICE_URL="$FOUND_URI" \
    ECHO_DRIVER_DEVICE_LOG_PATH="$OUT_DIR/device.log" \
    ECHO_DRIVER_LOG_STATS_PATH="$OUT_DIR/driver_log_stats.json" \
    ci_e2e_run_bounded "$DRIVE_TIMEOUT_SEC" 15 "diag_direct_dart_driver" \
      --pid-file "$STATE_DIR/drive.pid" \
      --summary-json "$OUT_DIR/drive_timeout_summary.json" \
      -- "$DART_BIN" test_driver/integration_test.dart
  ) >"$OUT_DIR/direct_driver.log" 2>&1
  DRIVE_RC=$?
  set -e
  DRIVE_SEC=$(( $(date +%s) - T0 ))
  echo "[DIAG] Phase 5 direct dart driver rc=$DRIVE_RC sec=${DRIVE_SEC}s"
fi

# Clean up Probe A background wrapper if still running.
if [ -n "${PA_WRAPPER_PID:-}" ]; then
  kill "$PA_WRAPPER_PID" >/dev/null 2>&1 || true
  wait "$PA_WRAPPER_PID" >/dev/null 2>&1 || true
fi

ci_e2e_run_bounded 15 3 "diag_final_screenshot" -- \
  xcrun simctl io "$SIM_UDID" screenshot "$OUT_DIR/ios_sim_final_screen.png" </dev/null >/dev/null 2>&1 || true

python3 - "$OUT_DIR/diag_summary.json" "$SIM_UDID" "$BUILD_SEC" "$BOOT_SEC" "$INSTALL_SEC" "${PROBE_A_SEC:-0}" "${PROBE_B_SEC:-0}" "${DISCOVERY_WINNER:-none}" "$DRIVE_RC" "$DRIVE_SEC" <<'PY'
import json, sys
out, udid, build_s, boot_s, inst_s, pa_s, pb_s, winner, d_rc, d_s = sys.argv[1:11]
with open(out, "w", encoding="utf-8") as fh:
    json.dump({
        "udid": udid,
        "build_sec": int(build_s),
        "boot_with_gui_sec": int(boot_s),
        "install_sec": int(inst_s),
        "probe_a_pty_sec": int(pa_s),
        "probe_b_plain_sec": int(pb_s),
        "discovery_winner": winner,
        "direct_driver_rc": int(d_rc),
        "direct_driver_sec": int(d_s),
    }, fh, indent=2)
PY
cat "$OUT_DIR/diag_summary.json"
[ "$DRIVE_RC" = "0" ]
