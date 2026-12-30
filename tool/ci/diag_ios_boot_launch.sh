#!/usr/bin/env bash
# Diagnostic-only single-suite iOS Simulator cold-build / boot / install /
# launch / log-stream / VM Service / business-start timing probe (Ref #313).
#
# - Does NOT modify formal CI workflows, product code, or Release permissions.
# - Compatible with macOS stock Bash 3.2 and Linux Bash 5.x (pure LF).
# - Strictly separates startup/launch wait time from actual business test time
#   while preserving the original 300s `flutter drive` budget.
#
# Usage (from repo root, on macos-15-intel or local macOS):
#   bash tool/ci/diag_ios_boot_launch.sh \
#     [--target integration_test/smb_align_and_proxy_e2e_test.dart] \
#     [--out-dir dist/diag_ios_boot_launch] \
#     [--fixture-url http://127.0.0.1:PORT/echo_ios_dd51.mkv] \
#     [--reuse-app path/to/Runner.app] \
#     [--reuse-app-sha <expected-40-hex-sha>] \
#     [--drive-timeout-sec 300]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
# shellcheck source=ios_e2e_harness.sh
source "$SCRIPT_DIR/ios_e2e_harness.sh"

TARGET="integration_test/smb_align_and_proxy_e2e_test.dart"
OUT_DIR="$REPO_ROOT/dist/diag_ios_boot_launch"
FIXTURE_URL=""
REUSE_APP=""
REUSE_APP_SHA=""
BUILD_TIMEOUT_SEC=900
BOOT_TIMEOUT_SEC=240
DRIVE_TIMEOUT_SEC=300
SIM_UDID="${SIM_UDID:-}"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --target)
      TARGET="$2"
      shift 2
      ;;
    --out-dir)
      OUT_DIR="$2"
      shift 2
      ;;
    --fixture-url)
      FIXTURE_URL="$2"
      shift 2
      ;;
    --reuse-app)
      REUSE_APP="$2"
      shift 2
      ;;
    --reuse-app-sha)
      REUSE_APP_SHA="$2"
      shift 2
      ;;
    --drive-timeout-sec)
      DRIVE_TIMEOUT_SEC="$2"
      shift 2
      ;;
    --sim-udid)
      SIM_UDID="$2"
      shift 2
      ;;
    -h|--help)
      sed -n '2,20p' "$0"
      exit 0
      ;;
    *)
      echo "[DIAG] ERROR: unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

mkdir -p "$OUT_DIR"
TMP_WORK="$(mktemp -d "${TMPDIR:-/tmp}/echo_diag_boot_launch.XXXXXX")"
STATE_DIR="$TMP_WORK/state"
EVENTS_JSONL="$OUT_DIR/phase_timings.jsonl"
: >"$EVENTS_JSONL"

now_ms() {
  python3 -c 'import time; print(int(time.time() * 1000))'
}

record_event() {
  local phase="$1"
  local state="$2"
  local detail="${3:-}"
  python3 - "$EVENTS_JSONL" "$phase" "$state" "$detail" <<'PY'
import datetime, json, sys, time
path, phase, state, detail = sys.argv[1:5]
rec = {
    "ts_utc": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z",
    "epoch_ms": int(time.time() * 1000),
    "phase": phase,
    "state": state,
    "detail": detail,
}
with open(path, "a", encoding="utf-8", newline="\n") as fh:
    fh.write(json.dumps(rec) + "\n")
PY
}

capture_host_load() {
  local out_file="$1"
  {
    echo "=== utc ==="
    date -u +"%Y-%m-%dT%H:%M:%SZ"
    echo "=== uptime ==="
    uptime || true
    echo "=== vm_stat ==="
    vm_stat || true
    echo "=== iostat -d 1 2 ==="
    iostat -d 1 2 || true
    echo "=== top cpu processes (25) ==="
    ps -axo pid,pcpu,pmem,etime,comm 2>/dev/null | head -n 1 || true
    ps -axo pid,pcpu,pmem,etime,comm 2>/dev/null | sed '1d' | sort -k2 -rn | head -n 25 || true
    echo "=== simulator/migration/index daemons ==="
    ps -axo pid,pcpu,pmem,etime,command 2>/dev/null | grep -E 'migrator|mds|mdworker|SpringBoard|installd|logd|CoreSimulator|assetsd|cloudd|biomesyncd|launchd_sim' | grep -v grep || true
  } >"$out_file" 2>&1
}

timestamp_stream() {
  perl -MTime::HiRes=gettimeofday -MPOSIX=strftime -ne '
    BEGIN { $| = 1; }
    my ($s, $us) = gettimeofday();
    my $ts = strftime("%Y-%m-%dT%H:%M:%S", gmtime($s));
    printf("%s.%03dZ %s", $ts, int($us / 1000), $_);
  '
}

CHECKOUT_SHA="$(git -C "$REPO_ROOT" rev-parse HEAD)"
TREE_SHA="$(git -C "$REPO_ROOT" rev-parse 'HEAD^{tree}')"
if [ -z "$SIM_UDID" ]; then
  SIM_UDID="$(xcrun simctl list devices available -j | python3 -c '
import json, re, sys
d = json.load(sys.stdin)["devices"]
cands = []
for rt, xs in d.items():
    if "iOS" not in rt:
        continue
    nums = tuple(int(n) for n in re.findall(r"\d+", rt))
    for x in xs:
        if x.get("isAvailable") and "iPhone" in x.get("name", ""):
            cands.append((1 if x.get("state") == "Booted" else 0, nums, x["udid"]))
cands.sort(reverse=True)
print(cands[0][2] if cands else "")
')"
fi
test -n "$SIM_UDID"

ci_e2e_init "$STATE_DIR" "$OUT_DIR" "$SIM_UDID"

BUILD_STATUS="NOT_RUN"
BOOT_STATUS="NOT_RUN"
INSTALL_STATUS="NOT_RUN"
DRIVE_STATUS="NOT_RUN"
BUILD_MS=0
BOOT_MS=0
INSTALL_MS=0
DRIVE_MS=0
APP_PATH="$REPO_ROOT/apps/echo_app/build/ios/iphonesimulator/Runner.app"
REUSED_APP="false"

write_summary() {
  local overall_rc="$1"
  python3 - "$OUT_DIR" "$CHECKOUT_SHA" "$TREE_SHA" "$SIM_UDID" "$TARGET" \
    "$REUSED_APP" "$BUILD_STATUS" "$BOOT_STATUS" "$INSTALL_STATUS" "$DRIVE_STATUS" \
    "$BUILD_MS" "$BOOT_MS" "$INSTALL_MS" "$DRIVE_MS" "$DRIVE_TIMEOUT_SEC" "$overall_rc" <<'PY'
import datetime, json, os, re, sys

(
    out_dir, sha, tree_sha, sim_udid, target,
    reused_app, build_st, boot_st, install_st, drive_st,
    build_ms, boot_ms, install_ms, drive_ms, drive_budget_s, rc_str,
) = sys.argv[1:17]

def parse_ts_ms(line):
    m = re.match(r"^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3})Z ", line)
    if not m:
        return None
    dt = datetime.datetime.strptime(m.group(1), "%Y-%m-%dT%H:%M:%S.%f").replace(
        tzinfo=datetime.timezone.utc
    )
    return int(dt.timestamp() * 1000)

drive_log = os.path.join(out_dir, "drive_verbose_ts.log")
markers = {
    "t_drive_first_line": None,
    "t_drive_install": None,
    "t_simctl_launch": None,
    "t_log_stream": None,
    "t_vm_url_listening": None,
    "t_driver_connecting": None,
    "t_driver_connected": None,
    "t_test_start": None,
    "t_native_ref": None,
    "t_align_done": None,
    "t_all_tests_passed": None,
}
patterns = {
    "t_drive_install": "simctl install",
    "t_simctl_launch": "simctl launch",
    "t_log_stream": "log stream",
    "t_vm_url_listening": "Dart VM Service is listening on",
    "t_driver_connecting": "VMServiceFlutterDriver: Connecting",
    "t_driver_connected": "VMServiceFlutterDriver: Connected",
    "t_test_start": "flutter: 00:00 +0:",
    "t_native_ref": "media_kit: NativeReferenceHolder",
    "t_align_done": "[IOS-E2E-ALIGN]",
    "t_all_tests_passed": "All tests passed.",
}
drive_install_lines = []
if os.path.exists(drive_log):
    with open(drive_log, "r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            ms = parse_ts_ms(line)
            if ms is None:
                continue
            if markers["t_drive_first_line"] is None:
                markers["t_drive_first_line"] = ms
            if ("simctl install" in line or "Installing " in line or "simctl uninstall" in line) and len(drive_install_lines) < 20:
                drive_install_lines.append(line.strip())
            for key, needle in patterns.items():
                if markers[key] is None and needle in line:
                    markers[key] = ms

def delta_s(a, b):
    if a is None or b is None:
        return None
    return round((b - a) / 1000.0, 3)

t0 = markers["t_drive_first_line"]
t_start = markers["t_test_start"]
t_end = markers["t_all_tests_passed"]
overall = "PASS" if int(rc_str) == 0 and drive_st == "PASS" else "FAIL"

summary = {
    "schema_version": 1,
    "scope": "diagnostic-only-ios-boot-launch",
    "replaces_required_ci": False,
    "sha": sha,
    "tree_sha": tree_sha,
    "sim_udid": sim_udid,
    "target": target,
    "reused_app": reused_app == "true",
    "drive_budget_sec": int(drive_budget_s),
    "overall_status": overall,
    "phases": {
        "build": {"status": build_st, "duration_sec": round(int(build_ms) / 1000.0, 3)},
        "boot_and_bootstatus": {"status": boot_st, "duration_sec": round(int(boot_ms) / 1000.0, 3)},
        "simctl_install": {"status": install_st, "duration_sec": round(int(install_ms) / 1000.0, 3)},
        "flutter_drive": {"status": drive_st, "duration_sec": round(int(drive_ms) / 1000.0, 3)},
    },
    "drive_reinstalled_app": bool(drive_install_lines),
    "drive_install_lines": drive_install_lines,
    "drive_breakdown_sec": {
        "first_line_to_drive_install": delta_s(t0, markers["t_drive_install"]),
        "drive_install_to_simctl_launch": delta_s(markers["t_drive_install"], markers["t_simctl_launch"]),
        "first_line_to_simctl_launch": delta_s(t0, markers["t_simctl_launch"]),
        "first_line_to_log_stream": delta_s(t0, markers["t_log_stream"]),
        "first_line_to_vm_url_listening": delta_s(t0, markers["t_vm_url_listening"]),
        "first_line_to_driver_connecting": delta_s(t0, markers["t_driver_connecting"]),
        "first_line_to_driver_connected": delta_s(t0, markers["t_driver_connected"]),
        "startup_wait_to_test_start": delta_s(t0, t_start),
        "test_start_to_native_ref": delta_s(t_start, markers["t_native_ref"]),
        "test_start_to_align_done": delta_s(t_start, markers["t_align_done"]),
        "business_exec_to_all_passed": delta_s(t_start, t_end),
    },
    "markers_epoch_ms": markers,
}
with open(os.path.join(out_dir, "diag_summary.json"), "w", encoding="utf-8", newline="\n") as fh:
    json.dump(summary, fh, indent=2)
    fh.write("\n")
print(json.dumps(summary, indent=2))
PY
}

cleanup() {
  local rc=$?
  ci_e2e_cleanup "$rc"
  xcrun simctl terminate "$SIM_UDID" app.echospeak.echoApp >/dev/null 2>&1 || true
  rm -rf "$TMP_WORK"
  write_summary "$rc" || true
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Phase 1: Reuse verified same-SHA Simulator Runner.app if provided; else single cold compile.
if [ -n "$REUSE_APP" ]; then
  if [ -z "$REUSE_APP_SHA" ] || [ "$REUSE_APP_SHA" != "$CHECKOUT_SHA" ]; then
    echo "[DIAG] ERROR: --reuse-app requires matching --reuse-app-sha=$CHECKOUT_SHA" >&2
    exit 2
  fi
  test -f "$REUSE_APP/Info.plist"
  APP_PATH="$REUSE_APP"
  REUSED_APP="true"
  BUILD_STATUS="PASS"
  record_event "phase1_cold_build" "reused" "$APP_PATH"
else
  ci_e2e_stage "diag_cold_build" "udid=$SIM_UDID"
  record_event "phase1_cold_build" "start" "$TARGET"
  BUILD_ARGS=(build ios --simulator --debug --no-pub --target="$TARGET")
  if [ -n "$FIXTURE_URL" ]; then
    BUILD_ARGS+=(--dart-define=ECHO_TEST_MKV_URL="$FIXTURE_URL")
  fi
  T0="$(now_ms)"
  BUILD_RC=0
  set +e
  (
    cd "$REPO_ROOT/apps/echo_app"
    ci_e2e_run_bounded "$BUILD_TIMEOUT_SEC" 15 "diag_cold_build" \
      --pid-file "$STATE_DIR/build.pid" \
      --summary-json "$OUT_DIR/build_timeout_summary.json" \
      -- flutter "${BUILD_ARGS[@]}" 2>&1 | timestamp_stream | tee "$OUT_DIR/build_ts.log"
    exit "${PIPESTATUS[0]}"
  )
  BUILD_RC=$?
  set -e
  BUILD_MS=$(( $(now_ms) - T0 ))
  if [ "$BUILD_RC" != "0" ]; then
    BUILD_STATUS="FAIL"
    record_event "phase1_cold_build" "fail" "rc=$BUILD_RC ms=$BUILD_MS"
    exit "$BUILD_RC"
  fi
  test -f "$APP_PATH/Info.plist"
  BUILD_STATUS="PASS"
  record_event "phase1_cold_build" "pass" "ms=$BUILD_MS"
fi

# Phase 2: Cold Simulator boot + bootstatus -b, followed immediately by CPU/IO load snapshot.
ci_e2e_stage "diag_boot_and_bootstatus" "udid=$SIM_UDID"
record_event "phase2_boot_and_bootstatus" "start" "$SIM_UDID"
T0="$(now_ms)"
BOOT_RC=0
set +e
xcrun simctl boot "$SIM_UDID" || true
ci_e2e_run_bounded "$BOOT_TIMEOUT_SEC" 10 "diag_bootstatus" -- \
  xcrun simctl bootstatus "$SIM_UDID" -b 2>&1 | timestamp_stream | tee "$OUT_DIR/bootstatus_ts.log"
BOOT_RC="${PIPESTATUS[0]}"
set -e
BOOT_MS=$(( $(now_ms) - T0 ))
capture_host_load "$OUT_DIR/post_boot_load.txt"
if [ "$BOOT_RC" != "0" ]; then
  BOOT_STATUS="FAIL"
  record_event "phase2_boot_and_bootstatus" "fail" "rc=$BOOT_RC ms=$BOOT_MS"
  exit "$BOOT_RC"
fi
BOOT_STATUS="PASS"
record_event "phase2_boot_and_bootstatus" "pass" "ms=$BOOT_MS"

# Phase 3a: Isolate `xcrun simctl install` from `flutter drive`.
ci_e2e_stage "diag_simctl_install" "udid=$SIM_UDID"
record_event "phase3a_simctl_install" "start" "$APP_PATH"
T0="$(now_ms)"
INSTALL_RC=0
set +e
ci_e2e_run_bounded 180 10 "diag_simctl_install" -- \
  xcrun simctl install "$SIM_UDID" "$APP_PATH" 2>&1 | timestamp_stream | tee "$OUT_DIR/install_ts.log"
INSTALL_RC="${PIPESTATUS[0]}"
set -e
INSTALL_MS=$(( $(now_ms) - T0 ))
capture_host_load "$OUT_DIR/post_install_load.txt"
if [ "$INSTALL_RC" != "0" ]; then
  INSTALL_STATUS="FAIL"
  record_event "phase3a_simctl_install" "fail" "rc=$INSTALL_RC ms=$INSTALL_MS"
  exit "$INSTALL_RC"
fi
INSTALL_STATUS="PASS"
record_event "phase3a_simctl_install" "pass" "ms=$INSTALL_MS"

# Phase 3b: Verbose timestamped `flutter drive` keeping the original 300s budget.
ci_e2e_stage "diag_flutter_drive_verbose" "udid=$SIM_UDID"
record_event "phase3b_flutter_drive" "start" "budget=${DRIVE_TIMEOUT_SEC}s"
T0="$(now_ms)"
DRIVE_RC=0
set +e
(
  cd "$REPO_ROOT/apps/echo_app"
  ECHO_DRIVER_DEVICE_LOG_PATH="$OUT_DIR/device.log" \
  ECHO_DRIVER_LOG_STATS_PATH="$OUT_DIR/driver_log_stats.json" \
  ci_e2e_run_bounded "$DRIVE_TIMEOUT_SEC" 15 "diag_flutter_drive" \
    --pid-file "$STATE_DIR/drive.pid" \
    --summary-json "$OUT_DIR/drive_timeout_summary.json" \
    -- flutter drive -v --no-pub \
      --use-application-binary="$APP_PATH" \
      --driver=test_driver/integration_test.dart \
      --target="$TARGET" \
      --keep-app-running \
      -d "$SIM_UDID" 2>&1 | timestamp_stream | tee "$OUT_DIR/drive_verbose_ts.log"
  exit "${PIPESTATUS[0]}"
)
DRIVE_RC=$?
set -e
DRIVE_MS=$(( $(now_ms) - T0 ))
capture_host_load "$OUT_DIR/post_drive_load.txt"
ci_e2e_run_bounded 15 3 "diag_final_screenshot" -- \
  xcrun simctl io "$SIM_UDID" screenshot "$OUT_DIR/ios_sim_final_screen.png" </dev/null >/dev/null 2>&1 || true
if [ "$DRIVE_RC" != "0" ]; then
  DRIVE_STATUS="FAIL"
  record_event "phase3b_flutter_drive" "fail" "rc=$DRIVE_RC ms=$DRIVE_MS"
  xcrun simctl spawn "$SIM_UDID" log show --last 3m --style compact --predicate 'process == "Runner"' \
    >"$OUT_DIR/runner_unified_log_3m.txt" 2>&1 || true
  exit "$DRIVE_RC"
fi
DRIVE_STATUS="PASS"
record_event "phase3b_flutter_drive" "pass" "ms=$DRIVE_MS"
exit 0
