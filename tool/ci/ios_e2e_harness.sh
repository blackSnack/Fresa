#!/usr/bin/env bash
# Deterministic iOS Simulator E2E & rehearsal lifecycle helper.
#
# Compatible with macOS stock Bash 3.2 and Linux Bash 5.x (no Bash 4+ features).
# Can be sourced as a library (`source tool/ci/ios_e2e_harness.sh`) or invoked
# directly (`bash tool/ci/ios_e2e_harness.sh <subcommand> ...`).
#
# Key guarantees:
# - Explicit PID files (never pipeline subshell variables) for `simctl io recordVideo`
#   and background helper servers (HTTP/SMB).
# - Pre-run and post-run per-UDID orphan `simctl io` reaping.
# - Compact `[E2E_STAGE]` progress tracking and bounded `[E2E_DIAG]` failure dumps.
# - Reusable `xcodebuild test-without-building` runner injecting
#   `-collect-test-diagnostics never` by default to eliminate 600s post-failure stalls.

_CI_E2E_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CI_HARNESS_PYTHON="${CI_HARNESS_PYTHON:-python3}"
CI_XCRUN_BIN="${CI_XCRUN_BIN:-xcrun}"
CI_XCODEBUILD_BIN="${CI_XCODEBUILD_BIN:-xcodebuild}"
CI_XCODEBUILD_DIAGNOSTICS="${CI_XCODEBUILD_DIAGNOSTICS:-never}"
CI_XCODEBUILD_BOUNDED_DIAG_FLAGS=(-collect-test-diagnostics "$CI_XCODEBUILD_DIAGNOSTICS")

CI_E2E_STATE_DIR="${CI_E2E_STATE_DIR:-}"
CI_E2E_OUT_DIR="${CI_E2E_OUT_DIR:-}"
CI_E2E_UDID="${CI_E2E_UDID:-}"
CI_E2E_RECORDER_PID_FILE="${CI_E2E_RECORDER_PID_FILE:-}"
_CI_E2E_CLEANED_UP=0

_ci_e2e_utc_now() {
  date -u +"%Y-%m-%dT%H:%M:%SZ"
}

ci_e2e_init() {
  local state_dir="$1"
  local out_dir="${2:-}"
  local udid="${3:-}"
  CI_E2E_STATE_DIR="$state_dir"
  CI_E2E_OUT_DIR="$out_dir"
  CI_E2E_UDID="$udid"
  CI_E2E_RECORDER_PID_FILE=""
  _CI_E2E_CLEANED_UP=0
  mkdir -p "$CI_E2E_STATE_DIR"
  if [ -n "$CI_E2E_OUT_DIR" ]; then
    mkdir -p "$CI_E2E_OUT_DIR"
  fi
  : >"$CI_E2E_STATE_DIR/tracked_pids.list"
}

ci_e2e_stage() {
  local stage_name="$1"
  local detail="${2:-}"
  local ts
  ts="$(_ci_e2e_utc_now)"
  if [ -n "$detail" ]; then
    printf '[E2E_STAGE] %s stage=%s %s\n' "$ts" "$stage_name" "$detail"
  else
    printf '[E2E_STAGE] %s stage=%s\n' "$ts" "$stage_name"
  fi
  if [ -n "${CI_E2E_STATE_DIR:-}" ]; then
    mkdir -p "$CI_E2E_STATE_DIR"
    printf '%s (%s)%s\n' "$stage_name" "$ts" "${detail:+ $detail}" >"$CI_E2E_STATE_DIR/last_stage.txt"
  fi
}

_ci_e2e_register_pidfile() {
  local pid_file="$1"
  if [ -n "${CI_E2E_STATE_DIR:-}" ]; then
    mkdir -p "$CI_E2E_STATE_DIR"
    printf '%s\n' "$pid_file" >>"$CI_E2E_STATE_DIR/tracked_pids.list"
  fi
}

ci_e2e_run_bounded() {
  local timeout_sec="$1"
  local grace_sec="$2"
  local label="$3"
  shift 3
  local pid_file=""
  local summary_json=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --pid-file)
        pid_file="$2"
        shift 2
        ;;
      --summary-json)
        summary_json="$2"
        shift 2
        ;;
      --)
        shift
        break
        ;;
      *)
        break
        ;;
    esac
  done
  local args=(--timeout "$timeout_sec" --grace "$grace_sec" --label "$label")
  if [ -n "$pid_file" ]; then
    args+=(--pid-file "$pid_file")
  fi
  if [ -n "$summary_json" ]; then
    args+=(--summary-json "$summary_json")
  fi
  "$CI_HARNESS_PYTHON" "$_CI_E2E_SCRIPT_DIR/run_with_timeout.py" "${args[@]}" -- "$@"
}

ci_e2e_start_bg() {
  local name="$1"
  local pid_file="$2"
  local log_file="$3"
  shift 3
  if [ "${1:-}" = "--" ]; then
    shift
  fi
  local pid
  pid="$("$CI_HARNESS_PYTHON" "$_CI_E2E_SCRIPT_DIR/proc_ops.py" start-bg \
    --name "$name" \
    --pid-file "$pid_file" \
    --log-file "$log_file" \
    -- "$@")"
  _ci_e2e_register_pidfile "$pid_file"
  printf '%s\n' "$pid"
}

ci_e2e_stop_pidfile() {
  local pid_file="$1"
  local grace_sec="${2:-5}"
  local sig="${3:-TERM}"
  "$CI_HARNESS_PYTHON" "$_CI_E2E_SCRIPT_DIR/proc_ops.py" stop-pidfile \
    --pid-file "$pid_file" \
    --grace "$grace_sec" \
    --signal "$sig"
}

ci_e2e_reap_simctl_io() {
  local udid="$1"
  local grace_sec="${2:-5}"
  "$CI_HARNESS_PYTHON" "$_CI_E2E_SCRIPT_DIR/proc_ops.py" reap-simctl-io \
    --udid "$udid" \
    --grace "$grace_sec"
}

ci_e2e_start_recorder() {
  local udid="$1"
  local video_path="$2"
  local pid_file="$3"
  local log_file="${4:-${pid_file%.pid}.log}"
  local video_dir
  video_dir="$(dirname "$video_path")"
  mkdir -p "$video_dir"

  # Pre-run per-UDID orphan cleanup prevents colliding `simctl io` streams.
  ci_e2e_reap_simctl_io "$udid" 5 >/dev/null || true

  local pid
  pid="$(ci_e2e_start_bg "simctl_recorder" "$pid_file" "$log_file" -- \
    "$CI_XCRUN_BIN" simctl io "$udid" recordVideo --codec=h264 --force "$video_path")"
  CI_E2E_RECORDER_PID_FILE="$pid_file"
  printf '%s\n' "$pid"
}

ci_e2e_stop_recorder() {
  local pid_file="${1:-$CI_E2E_RECORDER_PID_FILE}"
  local grace_sec="${2:-8}"
  if [ -z "$pid_file" ]; then
    return 0
  fi
  # Send SIGINT first so `simctl io recordVideo` flushes the MP4 moov atom;
  # escalate to SIGTERM -> SIGKILL if it stalls.
  ci_e2e_stop_pidfile "$pid_file" "$grace_sec" INT
  if [ "$pid_file" = "${CI_E2E_RECORDER_PID_FILE:-}" ]; then
    CI_E2E_RECORDER_PID_FILE=""
  fi
}

ci_e2e_run_xcodebuild_test() {
  local timeout_sec="$1"
  local grace_sec="$2"
  local label="${3:-xcodebuild_test}"
  shift 3
  local pid_file=""
  local summary_json=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --pid-file)
        pid_file="$2"
        shift 2
        ;;
      --summary-json)
        summary_json="$2"
        shift 2
        ;;
      --)
        shift
        break
        ;;
      *)
        break
        ;;
    esac
  done

  local has_diag_flag=0
  local has_action=0
  local arg
  if [ "${1:-}" = "test-without-building" ] || [ "${1:-}" = "test" ]; then
    has_action=1
  fi
  if [ "$#" -gt 0 ]; then
    for arg in "$@"; do
      if [ "$arg" = "-collect-test-diagnostics" ]; then
        has_diag_flag=1
        break
      fi
    done
  fi

  local cmd=("$CI_XCODEBUILD_BIN")
  if [ "$has_action" -eq 1 ]; then
    cmd+=("$1")
    shift
  else
    cmd+=(test-without-building)
  fi
  if [ "$has_diag_flag" -eq 0 ]; then
    cmd+=(-collect-test-diagnostics "$CI_XCODEBUILD_DIAGNOSTICS")
  fi
  if [ "$#" -gt 0 ]; then
    cmd+=("$@")
  fi

  local run_args=(--timeout "$timeout_sec" --grace "$grace_sec" --label "$label")
  if [ -n "$pid_file" ]; then
    run_args+=(--pid-file "$pid_file")
  fi
  if [ -n "$summary_json" ]; then
    run_args+=(--summary-json "$summary_json")
  fi
  "$CI_HARNESS_PYTHON" "$_CI_E2E_SCRIPT_DIR/run_with_timeout.py" "${run_args[@]}" -- "${cmd[@]}"
}

ci_e2e_dump_diagnostics() {
  local out_dir="${1:-$CI_E2E_OUT_DIR}"
  local udid="${2:-$CI_E2E_UDID}"
  local state_dir="${3:-$CI_E2E_STATE_DIR}"
  "$CI_HARNESS_PYTHON" "$_CI_E2E_SCRIPT_DIR/proc_ops.py" dump-diag \
    --out-dir "$out_dir" \
    --udid "$udid" \
    --state-dir "$state_dir" || true
}

ci_e2e_cleanup() {
  local exit_code="${1:-0}"
  if [ "${_CI_E2E_CLEANED_UP:-0}" = "1" ]; then
    return 0
  fi
  _CI_E2E_CLEANED_UP=1

  if [ "$exit_code" != "0" ]; then
    ci_e2e_dump_diagnostics "$CI_E2E_OUT_DIR" "$CI_E2E_UDID" "$CI_E2E_STATE_DIR"
  fi

  # 1. Finalize recorder gracefully first (SIGINT -> SIGTERM -> SIGKILL).
  if [ -n "${CI_E2E_RECORDER_PID_FILE:-}" ]; then
    ci_e2e_stop_recorder "$CI_E2E_RECORDER_PID_FILE" 8 || true
  fi

  # 2. Stop every other tracked background PID file (HTTP/SMB servers, etc.).
  if [ -n "${CI_E2E_STATE_DIR:-}" ] && [ -f "$CI_E2E_STATE_DIR/tracked_pids.list" ]; then
    local pf
    while IFS= read -r pf; do
      [ -z "$pf" ] && continue
      if [ -f "$pf" ]; then
        ci_e2e_stop_pidfile "$pf" 5 TERM || true
      fi
    done <"$CI_E2E_STATE_DIR/tracked_pids.list"
  fi

  # 3. Post-run per-UDID orphan `simctl io` cleanup.
  if [ -n "${CI_E2E_UDID:-}" ]; then
    ci_e2e_reap_simctl_io "$CI_E2E_UDID" 5 || true
  fi

  return 0
}

ci_e2e_install_traps() {
  trap 'rc=$?; ci_e2e_cleanup "$rc"; exit "$rc"' EXIT
  trap 'ci_e2e_cleanup 130; exit 130' INT
  trap 'ci_e2e_cleanup 143; exit 143' TERM
}

_ci_e2e_cli_main() {
  set -euo pipefail
  local subcmd="${1:-}"
  if [ -z "$subcmd" ]; then
    echo "Usage: ios_e2e_harness.sh <stage|start-bg|stop-pidfile|start-recorder|stop-recorder|reap-simctl-io|xcodebuild-test|dump-diag> [args...]" >&2
    exit 2
  fi
  shift
  case "$subcmd" in
    stage)
      ci_e2e_stage "$@"
      ;;
    start-bg)
      ci_e2e_start_bg "$@"
      ;;
    stop-pidfile)
      ci_e2e_stop_pidfile "$@"
      ;;
    start-recorder)
      ci_e2e_start_recorder "$@"
      ;;
    stop-recorder)
      ci_e2e_stop_recorder "$@"
      ;;
    reap-simctl-io)
      ci_e2e_reap_simctl_io "$@"
      ;;
    xcodebuild-test)
      ci_e2e_run_xcodebuild_test "$@"
      ;;
    dump-diag)
      ci_e2e_dump_diagnostics "$@"
      ;;
    *)
      echo "[E2E_HARNESS] ERROR: unknown subcommand: $subcmd" >&2
      exit 2
      ;;
  esac
}

# Execute CLI dispatch only when invoked directly (not sourced).
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  _ci_e2e_cli_main "$@"
fi
