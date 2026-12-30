#!/usr/bin/env bash
# Orchestrator for Fresa P0 release-chain rehearsal (R) on macOS iOS Simulator.
# Runs the REAL production EchoApp (no fake adapters, no in-memory SQLite, no
# repository bypasses) against a real impacket SMB2 server on 127.0.0.1:445.
#
# Environment variables:
#   REHEARSAL_OUT_DIR     Output directory for screenshots, video, DB JSON, result JSON
#   REHEARSAL_ENFORCE     0 (default, Phase A negative control) | 1 (Phase B hard fail)
#   REHEARSAL_BASE_SHA    Expected base tree SHA (e.g. 1b7cca23...)
#   REHEARSAL_IPA_PATH    Optional path to unsigned device IPA for SHA-256 recording
#   REHEARSAL_SIM_UDID    Optional pre-selected Simulator UDID
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT_DIR="${REHEARSAL_OUT_DIR:-$REPO_ROOT/dist/rehearsal}"
ENFORCE="${REHEARSAL_ENFORCE:-0}"
BASE_SHA="${REHEARSAL_BASE_SHA:-1b7cca23e0c5f49c746a0a87f9d37e107cae18ae}"
IPA_PATH="${REHEARSAL_IPA_PATH:-$OUT_DIR/EchoSpeak-rehearsal-ios-unsigned.ipa}"
BUNDLE_ID="app.echospeak.echoApp"
SMB_HOST="127.0.0.1"
SMB_PORT="445"
SMB_SHARE="echo"
SMB_GUEST_SHARE="echo_ro"
SMB_USER="echouser"
SMB_PASS="echopass"
CLIP_NAME="rehearsalclip"
EP_DURATION_SEC="40"

mkdir -p "$OUT_DIR"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/echo_rehearsal.XXXXXX")"
# Reuse bounded process-group runner / reaping from #313 harness (keep rehearsal's own EXIT trap).
# shellcheck source=../ci/ios_e2e_harness.sh
source "$REPO_ROOT/tool/ci/ios_e2e_harness.sh"
CI_E2E_STATE_DIR="$WORK_DIR/ci_state"
CI_E2E_OUT_DIR="$OUT_DIR"
mkdir -p "$CI_E2E_STATE_DIR"
SMB_PID=""
SMBD_PID=""
VIDEO_PID=""
SMB_BACKEND="impacket"

cleanup() {
  if [ -n "$VIDEO_PID" ]; then
    kill -INT "$VIDEO_PID" >/dev/null 2>&1 || true
    wait "$VIDEO_PID" >/dev/null 2>&1 || true
  fi
  if [ -n "$SMB_PID" ]; then
    sudo kill -TERM "$SMB_PID" >/dev/null 2>&1 || kill -TERM "$SMB_PID" >/dev/null 2>&1 || true
    wait "$SMB_PID" >/dev/null 2>&1 || true
  fi
  if [ -n "$SMBD_PID" ]; then
    sudo kill -TERM "$SMBD_PID" >/dev/null 2>&1 || kill -TERM "$SMBD_PID" >/dev/null 2>&1 || true
    wait "$SMBD_PID" >/dev/null 2>&1 || true
  fi
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

COMMIT_SHA="$(git -C "$REPO_ROOT" rev-parse HEAD)"
TREE_SHA="$(git -C "$REPO_ROOT" rev-parse 'HEAD^{tree}')"
echo "=== Fresa P0 Rehearsal R starting ==="
echo "commit_sha=$COMMIT_SHA tree_sha=$TREE_SHA base_sha=$BASE_SHA enforce=$ENFORCE out_dir=$OUT_DIR"

# 1. Pick available iPhone Simulator & disable hardware keyboard BOTH globally
#    and per-device BEFORE booting so native software keyboard is testable.
if [ -n "${REHEARSAL_SIM_UDID:-}" ]; then
  SIM_UDID="$REHEARSAL_SIM_UDID"
else
  xcrun simctl list runtimes || true
  SIM_UDID="$(python3 "$REPO_ROOT/tool/ci/select_ios_sim.py")"
fi
if [ -z "$SIM_UDID" ]; then
  echo "ERROR: No available iPhone Simulator found"
  exit 2
fi
echo "Selected SIM_UDID=$SIM_UDID"

# Ensure Simulator hardware keyboard is off globally and for this UDID before boot.
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false || true
python3 - "$SIM_UDID" <<'PY' || true
import os, plistlib, sys
udid = sys.argv[1]
plist_path = os.path.expanduser("~/Library/Preferences/com.apple.iphonesimulator.plist")
data = {}
if os.path.exists(plist_path):
    with open(plist_path, "rb") as fh:
        data = plistlib.load(fh)
data["ConnectHardwareKeyboard"] = False
prefs = data.setdefault("DevicePreferences", {})
dev = prefs.setdefault(udid, {})
dev["ConnectHardwareKeyboard"] = False
with open(plist_path, "wb") as fh:
    plistlib.dump(data, fh)
print(f"Wrote ConnectHardwareKeyboard=False globally and for {udid}")
PY
HW_KB_SETTING="$(defaults read com.apple.iphonesimulator ConnectHardwareKeyboard 2>/dev/null || echo unknown)"
echo "ConnectHardwareKeyboard=$HW_KB_SETTING"

ci_e2e_run_bounded 60 10 "rehearsal_simctl_boot" -- \
  xcrun simctl boot "$SIM_UDID" || true
open -a Simulator --args -CurrentDeviceUDID "$SIM_UDID" || true
# Cold first boot of a fresh device runs iOS data migration. Measured cold bootstatus:
# 179s/202s (passing A.1/B.1) and >292s still migrating in diag run 52715012947
# (killed by the old 240s bound). 480s bound = 5c07507's 300s + migration tail margin.
if ! ci_e2e_run_bounded "${REHEARSAL_BOOTSTATUS_TIMEOUT_SEC:-480}" 10 "rehearsal_simctl_bootstatus" -- \
  xcrun simctl bootstatus "$SIM_UDID" -b; then
  ci_e2e_run_bounded 20 5 "rehearsal_simctl_shutdown" -- \
    xcrun simctl shutdown "$SIM_UDID" >/dev/null 2>&1 || true
  echo "ERROR: Simulator $SIM_UDID failed bounded bootstatus"
  exit 2
fi

# Capture simulator metadata.
SIM_META="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
udid = sys.argv[1]
d = json.load(sys.stdin)["devices"]
for rt, xs in d.items():
    for x in xs:
        if x.get("udid") == udid:
            print(json.dumps({"runtime": rt, "name": x.get("name"), "udid": udid}))
            raise SystemExit(0)
print(json.dumps({"runtime": "unknown", "name": "unknown", "udid": udid}))
' "$SIM_UDID")"
echo "SIM_META=$SIM_META"

# 3. Generate deterministic synthetic media (Ep01 DD5.1 +2400ms shift + Ep02).
MEDIA_DIR="$WORK_DIR/smb_share"
bash "$REPO_ROOT/tool/rehearsal/generate_media.sh" "$MEDIA_DIR"
chmod -R a+rX "$MEDIA_DIR" || true
cp "$MEDIA_DIR/media_manifest.json" "$OUT_DIR/media_manifest.json"

# Helper: run the REAL Dart `smb_connect` package directly against 127.0.0.1:445
# (matching SmbConnectTransport.buildConnectConfiguration) to record exact failure stage.
run_dart_smb_probe() {
  local log_file="$1"
  local probe_dart="$WORK_DIR/probe_smb.dart"
  cat >"$probe_dart" <<'DART'
import 'dart:io';
import 'package:smb_connect/smb_connect.dart';
import 'package:smb_connect/src/connect/impl/base_configuration.dart';
import 'package:smb_connect/src/smb/authentication_type.dart';
import 'package:smb_connect/src/smb/ntlm_password_authenticator.dart';

Future<void> probeOne(String label, String host, String share, String user, String pass) async {
  SmbConnect? conn;
  final sw = Stopwatch()..start();
  try {
    print('[PROBE:$label] start host=$host share=$share hasUser=${user.isNotEmpty}');
    final cfg = BaseConfiguration(
      credentials: NtlmPasswordAuthenticator(
        type: AuthenticationType.USER,
        domain: '',
        username: user,
        password: pass,
      ),
      username: user,
      password: pass,
      domain: '',
      bufferCacheSize: 0x1FFF,
      debugPrint: true,
    );
    conn = await SmbConnect.connect(cfg, host).timeout(const Duration(seconds: 6));
    print('[PROBE:$label] connected isSMB2=${conn.transport.isSMB2()} ms=${sw.elapsedMilliseconds}');
    final folder = await conn.file('/$share/').timeout(const Duration(seconds: 12));
    print('[PROBE:$label] file exists=${folder.isExists} isDir=${folder.isDirectory()} ms=${sw.elapsedMilliseconds}');
    final files = await conn.listFiles(folder).timeout(const Duration(seconds: 12));
    print('[PROBE:$label] listFiles OK count=${files.length} names=${files.map((e) => e.name).toList()} ms=${sw.elapsedMilliseconds}');
  } catch (e, st) {
    print('[PROBE:$label] FAIL type=${e.runtimeType} err=$e ms=${sw.elapsedMilliseconds}');
    final firstLines = st.toString().split('\n').take(6).join(' | ');
    print('[PROBE:$label] stack=$firstLines');
  } finally {
    if (conn != null) {
      try {
        await conn.close().timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
  }
}

Future<void> main(List<String> args) async {
  final host = args[0];
  final authShare = args[1];
  final guestShare = args[2];
  final user = args[3];
  final pass = args[4];
  await probeOne('auth', host, authShare, user, pass);
  await probeOne('guest_user_type', host, guestShare, '', '');
  exit(0);
}
DART
  local pkg_cfg="$REPO_ROOT/.dart_tool/package_config.json"
  if [ ! -f "$pkg_cfg" ]; then
    pkg_cfg="$REPO_ROOT/apps/echo_app/.dart_tool/package_config.json"
  fi
  if [ ! -f "$pkg_cfg" ]; then
    echo "WARN: package_config.json not found; skipping Dart SMB probe" >"$log_file"
    return 1
  fi
  dart --packages="$pkg_cfg" "$probe_dart" "$SMB_HOST" "$SMB_SHARE" "$SMB_GUEST_SHARE" "$SMB_USER" "$SMB_PASS" >"$log_file" 2>&1 || true
  echo "--- $log_file ---"
  cat "$log_file" || true
}

# 4. Install impacket (or reuse REHEARSAL_PYTHON) & run SMB2 diagnostic against impacket first.
if [ -n "${REHEARSAL_PYTHON:-}" ] && "$REHEARSAL_PYTHON" -c "import impacket" >/dev/null 2>&1; then
  SMB_PY="$REHEARSAL_PYTHON"
  echo "Reusing preinstalled SMB Python: $SMB_PY ($("$SMB_PY" --version 2>&1))"
else
  python3 -m venv "$WORK_DIR/smb_venv"
  "$WORK_DIR/smb_venv/bin/pip" install --quiet --prefer-binary impacket
  SMB_PY="$WORK_DIR/smb_venv/bin/python"
fi

sudo "$SMB_PY" "$REPO_ROOT/tool/rehearsal/start_smb_server.py" \
  --share-dir "$MEDIA_DIR" \
  --host "$SMB_HOST" \
  --port "$SMB_PORT" \
  --share "$SMB_SHARE" \
  --guest-share "$SMB_GUEST_SHARE" \
  --username "$SMB_USER" \
  --password "$SMB_PASS" \
  --log-file "$OUT_DIR/smbserver.log" \
  --ready-file "$WORK_DIR/smb.ready" \
  >"$OUT_DIR/smbserver_stdout.log" 2>&1 &
SMB_PID=$!

SMB2_READY=0
SMB2_LAST_DIAG=""
for attempt in $(seq 1 30); do
  VERIFY_OUT="$("$SMB_PY" "$REPO_ROOT/tool/rehearsal/start_smb_server.py" \
    --verify-shares \
    --host "$SMB_HOST" \
    --port "$SMB_PORT" \
    --share "$SMB_SHARE" \
    --guest-share "$SMB_GUEST_SHARE" \
    --username "$SMB_USER" \
    --password "$SMB_PASS" 2>&1)" && {
      SMB2_READY=1
      SMB2_LAST_DIAG="$VERIFY_OUT"
      break
    }
  PROBE_OUT="$("$SMB_PY" "$REPO_ROOT/tool/rehearsal/start_smb_server.py" \
    --probe-only \
    --host "$SMB_HOST" \
    --port "$SMB_PORT" 2>&1 || true)"
  SMB2_LAST_DIAG="attempt=$attempt $PROBE_OUT | $VERIFY_OUT"
  sleep 1
done
echo "IMPACKET_SMB2_READY=$SMB2_READY"
echo "IMPACKET_SMB2_DIAG=$SMB2_LAST_DIAG"
if [ "$SMB2_READY" != "1" ] && [ -f "$OUT_DIR/smbserver_stdout.log" ]; then
  echo "--- smbserver_stdout.log ---"
  cat "$OUT_DIR/smbserver_stdout.log" || true
fi

if [ "$SMB2_READY" = "1" ]; then
  echo "Running Dart smb_connect diagnostic probe against impacket..."
  run_dart_smb_probe "$OUT_DIR/smb_dart_probe_impacket.log"
fi

# Check whether guest share works with real Dart smb_connect on default impacket.
DART_GUEST_OK=0
if [ -f "$OUT_DIR/smb_dart_probe_impacket.log" ] && grep -q "\[PROBE:guest_user_type\] listFiles OK" "$OUT_DIR/smb_dart_probe_impacket.log"; then
  DART_GUEST_OK=1
fi
echo "IMPACKET_DART_GUEST_OK=$DART_GUEST_OK"

# If default impacket fails guest smb_connect (signing/session-key mismatch),
# restart impacket with --no-signing (equivalent to Samba `server signing = disabled`)
# and re-probe with the exact same Dart smb_connect client.
if [ "$DART_GUEST_OK" != "1" ] && [ "$SMB2_READY" = "1" ]; then
  echo "Default impacket guest smb_connect failed; restarting impacket with --no-signing..."
  if [ -n "$SMB_PID" ]; then
    sudo kill -TERM "$SMB_PID" >/dev/null 2>&1 || true
    wait "$SMB_PID" >/dev/null 2>&1 || true
    SMB_PID=""
  fi
  sleep 1
  sudo "$SMB_PY" "$REPO_ROOT/tool/rehearsal/start_smb_server.py" \
    --share-dir "$MEDIA_DIR" \
    --host "$SMB_HOST" \
    --port "$SMB_PORT" \
    --share "$SMB_SHARE" \
    --guest-share "$SMB_GUEST_SHARE" \
    --username "$SMB_USER" \
    --password "$SMB_PASS" \
    --no-signing \
    --log-file "$OUT_DIR/smbserver_nosign.log" \
    --ready-file "$WORK_DIR/smb_nosign.ready" \
    >"$OUT_DIR/smbserver_nosign_stdout.log" 2>&1 &
  SMB_PID=$!
  SMB2_READY=0
  for attempt in $(seq 1 20); do
    if "$SMB_PY" "$REPO_ROOT/tool/rehearsal/start_smb_server.py" \
      --verify-shares \
      --host "$SMB_HOST" \
      --port "$SMB_PORT" \
      --share "$SMB_SHARE" \
      --guest-share "$SMB_GUEST_SHARE" \
      --username "$SMB_USER" \
      --password "$SMB_PASS" >/dev/null 2>&1; then
      SMB2_READY=1
      break
    fi
    sleep 1
  done
  echo "IMPACKET_NOSIGN_SMB2_READY=$SMB2_READY"
  if [ "$SMB2_READY" = "1" ]; then
    SMB_BACKEND="impacket_no_signing"
    run_dart_smb_probe "$OUT_DIR/smb_dart_probe_impacket_nosign.log"
    if grep -q "\[PROBE:guest_user_type\] listFiles OK" "$OUT_DIR/smb_dart_probe_impacket_nosign.log"; then
      DART_GUEST_OK=1
    fi
  fi
fi
echo "IMPACKET_FINAL_DART_GUEST_OK=$DART_GUEST_OK"

# Prefer real Samba (smbd) if installed AND impacket guest fails with smb_connect.
SMBD_BIN="${REHEARSAL_SMBD_BIN:-}"
if [ -z "$SMBD_BIN" ] && command -v brew >/dev/null 2>&1; then
  CAND="$(brew --prefix samba 2>/dev/null || true)/sbin/samba-dot-org-smbd"
  if [ -x "$CAND" ]; then SMBD_BIN="$CAND"; fi
fi

if [ "$DART_GUEST_OK" != "1" ] && [ -n "$SMBD_BIN" ] && [ -x "$SMBD_BIN" ]; then
  echo "Switching to real Samba smbd ($SMBD_BIN) for full POSIX SMB2 guest/auth compatibility..."
  if [ -n "$SMB_PID" ]; then
    sudo kill -TERM "$SMB_PID" >/dev/null 2>&1 || true
    wait "$SMB_PID" >/dev/null 2>&1 || true
    SMB_PID=""
  fi
  sleep 1
  SAMBA_DIR="$WORK_DIR/samba"
  mkdir -p "$SAMBA_DIR/run" "$SAMBA_DIR/lock" "$SAMBA_DIR/state" "$SAMBA_DIR/cache" "$SAMBA_DIR/private"
  chmod 755 "$SAMBA_DIR" "$SAMBA_DIR/run" "$SAMBA_DIR/lock" "$SAMBA_DIR/state" "$SAMBA_DIR/cache" "$SAMBA_DIR/private"
  CURRENT_USER="$(id -un)"
  SMB_PASSWD_BIN="$(dirname "$(dirname "$SMBD_BIN")")/bin/smbpasswd"
  cat >"$SAMBA_DIR/usermap" <<EOF
$CURRENT_USER = $SMB_USER
EOF
  cat >"$SAMBA_DIR/smb.conf" <<EOF
[global]
   workgroup = WORKGROUP
   server role = standalone server
   interfaces = $SMB_HOST
   bind interfaces only = yes
   smb ports = $SMB_PORT
   server min protocol = SMB2
   server max protocol = SMB3
   server signing = disabled
   ntlm auth = ntlmv2-only
   map to guest = Bad User
   guest account = nobody
   passdb backend = tdbsam:$SAMBA_DIR/private/passdb.tdb
   username map = $SAMBA_DIR/usermap
   load printers = no
   disable spoolss = yes
   log file = $OUT_DIR/smbd.log
   log level = 2
   pid directory = $SAMBA_DIR/run
   lock directory = $SAMBA_DIR/lock
   state directory = $SAMBA_DIR/state
   cache directory = $SAMBA_DIR/cache
   private dir = $SAMBA_DIR/private

[$SMB_SHARE]
   path = $MEDIA_DIR
   read only = yes
   guest ok = no
   browsable = yes
   valid users = $CURRENT_USER

[$SMB_GUEST_SHARE]
   path = $MEDIA_DIR
   read only = yes
   guest ok = yes
   browsable = yes
   force user = nobody
EOF
  if [ -x "$SMB_PASSWD_BIN" ]; then
    printf "%s\n%s\n" "$SMB_PASS" "$SMB_PASS" | sudo "$SMB_PASSWD_BIN" -c "$SAMBA_DIR/smb.conf" -a -s "$CURRENT_USER" >/dev/null 2>&1 || true
  fi
  sudo "$SMBD_BIN" --configfile="$SAMBA_DIR/smb.conf" --foreground --no-process-group >"$OUT_DIR/smbd_stdout.log" 2>&1 &
  SMBD_PID=$!
  SAMBA_READY=0
  for attempt in $(seq 1 20); do
    if "$SMB_PY" "$REPO_ROOT/tool/rehearsal/start_smb_server.py" \
      --probe-only --host "$SMB_HOST" --port "$SMB_PORT" >/dev/null 2>&1; then
      SAMBA_READY=1
      break
    fi
    sleep 1
  done
  echo "SAMBA_READY=$SAMBA_READY"
  if [ "$SAMBA_READY" = "1" ]; then
    SMB_BACKEND="samba"
    SMB2_READY=1
    echo "Running Dart smb_connect diagnostic probe against Samba..."
    run_dart_smb_probe "$OUT_DIR/smb_dart_probe_samba.log"
    if grep -q "\[PROBE:guest_user_type\] listFiles OK" "$OUT_DIR/smb_dart_probe_samba.log"; then
      DART_GUEST_OK=1
    fi
  else
    echo "--- smbd_stdout.log ---"
    cat "$OUT_DIR/smbd_stdout.log" || true
    echo "--- smbd.log ---"
    cat "$OUT_DIR/smbd.log" || true
    SMB2_READY=0
  fi
fi

echo "FINAL_SMB_BACKEND=$SMB_BACKEND SMB2_READY=$SMB2_READY DART_GUEST_OK=$DART_GUEST_OK"
if [ "$SMB2_READY" != "1" ]; then
  echo "--- lsof :445 ---"
  sudo lsof -nP -iTCP:"$SMB_PORT" -sTCP:LISTEN || true
fi

# 5. Build real EchoApp for iOS Simulator (real main.dart, zero fake overrides) and install.
SIM_APP="$REPO_ROOT/apps/echo_app/build/ios/iphonesimulator/Runner.app"
if [ ! -d "$SIM_APP" ]; then
  echo "Building real Runner.app for iOS Simulator..."
  (cd "$REPO_ROOT/apps/echo_app" && flutter build ios --simulator --debug)
fi
xcrun simctl uninstall "$SIM_UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
xcrun simctl install "$SIM_UDID" "$SIM_APP"

# 6. Prepare standalone XCUITest project (does not touch Runner.xcodeproj).
UITEST_DIR="$WORK_DIR/ios_uitest"
mkdir -p "$UITEST_DIR/RehearsalUITests"
cp "$REPO_ROOT/tool/rehearsal/ios_uitest/RehearsalUITests.swift" "$UITEST_DIR/RehearsalUITests/"
cp "$REPO_ROOT/tool/rehearsal/ios_uitest/Info.plist" "$UITEST_DIR/RehearsalUITests/"
python3 "$REPO_ROOT/tool/rehearsal/ios_uitest/build_uitest_proj.py" "$UITEST_DIR"

echo "Building standalone RehearsalUITests..."
xcodebuild build-for-testing \
  -project "$UITEST_DIR/RehearsalUITests.xcodeproj" \
  -scheme RehearsalUITests \
  -destination "id=$SIM_UDID" \
  -derivedDataPath "$WORK_DIR/uitest_dd" \
  CODE_SIGNING_ALLOWED=NO \
  >"$OUT_DIR/uitest_build.log" 2>&1 || {
    echo "XCUITest build failed; tail of log:"
    tail -n 60 "$OUT_DIR/uitest_build.log"
    UITEST_BUILD_FAILED=1
  }

# Evidence-driven per-step xcodebuild budgets (macOS-15-intel, step #11 cap=80m/4800s).
# Measured passing durations in R 52665211296: test01=299.265s, test02=484.554s.
# Measured pre-steps in R 52677738644: 528s.
# Worst-case 4 steps (420+660+840+480=2400s) + max 1 test01 retry (420s) +
# group2 (480 build + 60 bootstatus + 360 ios_sim_drive = 900s) +
# real pre-steps (528s) + bounded failure cleanup (~225s) = 4473s < 4800s (327s margin).
UITEST_TIMEOUT_TEST01=420
UITEST_TIMEOUT_TEST02=660
UITEST_TIMEOUT_TEST03=840
UITEST_TIMEOUT_TEST04=480

run_uitest_method() {
  local method="$1"
  local log_name="$2"
  local exp_pos_ms="${3:-0}"
  local timeout_sec="${4:-300}"
  local stem="${log_name%.log}"
  local summary_path="$OUT_DIR/${stem}_timeout_summary.json"
  local rc_path="$OUT_DIR/${stem}_rc.txt"
  local fallback_shot="$OUT_DIR/${stem}_final_host.png"
  if [ "${UITEST_BUILD_FAILED:-0}" = "1" ]; then
    echo "Skipping $method because XCUITest build failed"
    printf 'skipped\n' >"$rc_path"
    return 1
  fi
  local rc=0
  set +e
  TEST_RUNNER_REHEARSAL_OUT_DIR="$OUT_DIR" \
  TEST_RUNNER_REHEARSAL_CONN_NAME="RehearsalSMB" \
  TEST_RUNNER_REHEARSAL_SMB_URL="smb://${SMB_HOST}/${SMB_SHARE}" \
  TEST_RUNNER_REHEARSAL_SMB_URL_SUFFIX="${SMB_HOST}/${SMB_SHARE}" \
  TEST_RUNNER_REHEARSAL_SMB_USER="$SMB_USER" \
  TEST_RUNNER_REHEARSAL_SMB_PASS="$SMB_PASS" \
  TEST_RUNNER_REHEARSAL_CLIP_NAME="$CLIP_NAME" \
  TEST_RUNNER_REHEARSAL_EP_DURATION_SEC="$EP_DURATION_SEC" \
  TEST_RUNNER_REHEARSAL_EXPECTED_POS_MS="$exp_pos_ms" \
  TEST_RUNNER_REHEARSAL_ENFORCE="$ENFORCE" \
  ci_e2e_run_xcodebuild_test "$timeout_sec" 15 "rehearsal_${method}" \
    --pid-file "$WORK_DIR/${method}.pid" \
    --summary-json "$summary_path" \
    -- test-without-building \
      -project "$UITEST_DIR/RehearsalUITests.xcodeproj" \
      -scheme RehearsalUITests \
      -destination "id=$SIM_UDID" \
      -derivedDataPath "$WORK_DIR/uitest_dd" \
      -only-testing:"RehearsalUITests/RehearsalUITests/${method}" \
    >"$OUT_DIR/${log_name}" 2>&1
  rc=$?
  set -e
  printf '%s\n' "$rc" >"$rc_path"
  if [ "$rc" != "0" ]; then
    echo "WARNING: $method exited with rc=$rc (timeout_sec=${timeout_sec}); capturing bounded host evidence and continuing independent gates..."
    ci_e2e_run_bounded 15 3 "rehearsal_${stem}_screenshot" -- \
      xcrun simctl io "$SIM_UDID" screenshot "$fallback_shot" </dev/null >/dev/null 2>&1 || true
    ci_e2e_dump_diagnostics "$OUT_DIR" "$SIM_UDID" "$CI_E2E_STATE_DIR" || true
    ci_e2e_run_bounded 15 5 "rehearsal_${stem}_terminate" -- \
      xcrun simctl terminate "$SIM_UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
  fi
  return 0
}

# 7. Start continuous real screen recording (`xcrun simctl io recordVideo`).
VIDEO_PATH="$OUT_DIR/rehearsal.mp4"
xcrun simctl io "$SIM_UDID" recordVideo --codec=h264 --force "$VIDEO_PATH" >"$OUT_DIR/record_video.log" 2>&1 &
VIDEO_PID=$!
sleep 2

# 8. Execute rehearsal steps in order.
# Bounded precheck + single retry for XCTDaemonErrorDomain Code=18 ("Timed out
# waiting for AX loaded notification") on test01 ONLY when step_01 JSON was
# never produced. Never retries real assertion failures and never fakes PASS.
echo "Step 1: Software keyboard positive control (with bounded AX-daemon precheck/retry)..."
run_positive_control_with_retry() {
  local max_attempts=2
  local attempt=1
  local ax_timeout_seen=0
  local json_written=0
  while [ "$attempt" -le "$max_attempts" ]; do
    ci_e2e_run_bounded 60 10 "rehearsal_pctl_bootstatus" -- \
      xcrun simctl bootstatus "$SIM_UDID" -b >/dev/null 2>&1 || true
    local attempt_log="uitest_01_positive_control_attempt${attempt}.log"
    local attempt_stem="${attempt_log%.log}"
    run_uitest_method "test01PositiveControlKeyboard" "$attempt_log" 0 "$UITEST_TIMEOUT_TEST01"
    if [ -f "$OUT_DIR/$attempt_log" ]; then
      cp -f "$OUT_DIR/$attempt_log" "$OUT_DIR/uitest_01_positive_control.log"
    fi
    if [ -f "$OUT_DIR/${attempt_stem}_rc.txt" ]; then
      cp -f "$OUT_DIR/${attempt_stem}_rc.txt" "$OUT_DIR/uitest_01_positive_control_rc.txt"
    fi
    if [ -f "$OUT_DIR/${attempt_stem}_timeout_summary.json" ]; then
      cp -f "$OUT_DIR/${attempt_stem}_timeout_summary.json" "$OUT_DIR/uitest_01_positive_control_timeout_summary.json"
    fi
    if [ -f "$OUT_DIR/${attempt_stem}_final_host.png" ]; then
      cp -f "$OUT_DIR/${attempt_stem}_final_host.png" "$OUT_DIR/uitest_01_positive_control_final_host.png"
    fi
    if [ -f "$OUT_DIR/step_01_positive_control.json" ]; then
      json_written=1
      break
    fi
    if [ -f "$OUT_DIR/$attempt_log" ] && grep -qE "XCTDaemonErrorDomain Code=18|Timed out waiting for AX loaded notification" "$OUT_DIR/$attempt_log"; then
      ax_timeout_seen=1
      if [ "$attempt" -lt "$max_attempts" ]; then
        echo "test01 attempt ${attempt}/${max_attempts} hit XCTDaemonErrorDomain Code=18 before JSON output; waiting 5s before retry..."
        sleep 5
        attempt=$((attempt + 1))
        continue
      fi
    fi
    break
  done
  python3 - "$OUT_DIR/uitest_01_positive_control_retries.json" "$attempt" "$max_attempts" "$ax_timeout_seen" "$json_written" <<'PY'
import json, sys
out_path, attempt, max_attempts, ax_timeout_seen, json_written = sys.argv[1:6]
with open(out_path, "w", encoding="utf-8") as fh:
    json.dump({
        "attempts": int(attempt),
        "max_attempts": int(max_attempts),
        "ax_daemon_timeout_seen": ax_timeout_seen == "1",
        "json_written": json_written == "1",
    }, fh, indent=2)
PY
}
run_positive_control_with_retry

echo "Step 2: Real SMB connection modal keyboard & save (#296)..."
run_uitest_method "test02SmbModalKeyboardAndSave" "uitest_02_g2_smb_modal.log" 0 "$UITEST_TIMEOUT_TEST02"

USED_ANON_SEED=0
G2_STATUS="$(python3 -c '
import json, os, sys
p = sys.argv[1]
if not os.path.exists(p): print("NOT_RUN"); raise SystemExit(0)
print(json.load(open(p)).get("status", "NOT_RUN"))
' "$OUT_DIR/step_02_g2_smb_modal.json")"
echo "G2_STATUS=$G2_STATUS"

if [ "$G2_STATUS" != "PASS" ] && [ "$SMB2_READY" = "1" ]; then
  echo "G2 did not pass ($G2_STATUS). Seeding ONLY anonymous real-SMB2 connection row (smb://${SMB_HOST}/${SMB_GUEST_SHARE}) so G3-G5 can still be independently observed..."
  xcrun simctl terminate "$SIM_UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
  sleep 1
  python3 "$REPO_ROOT/tool/rehearsal/inspect_app_db.py" \
    --udid "$SIM_UDID" \
    --bundle-id "$BUNDLE_ID" \
    --seed-anonymous-smb \
    --endpoint-url "smb://${SMB_HOST}/${SMB_GUEST_SHARE}" \
    --name "Rehearsal SMB Guest" \
    --out "$OUT_DIR/db_seed_fallback.json" || true
  USED_ANON_SEED=1
fi

# Diagnostic-only (default OFF): give test03 a freshly (re)started Simulator so a
# test02 XCTest-runner/AX wedge cannot contaminate it. Data is preserved (NO erase,
# NO uninstall): same UDID is shut down and booted again.
if [ "${REHEARSAL_DIAG_REBOOT_BEFORE_TEST03:-0}" = "1" ]; then
  echo "DIAG: restarting Simulator $SIM_UDID before test03 (data preserved)..."
  xcrun simctl terminate "$SIM_UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
  ci_e2e_run_bounded 30 5 "diag_pre_test03_shutdown" -- \
    xcrun simctl shutdown "$SIM_UDID" >/dev/null 2>&1 || true
  ci_e2e_run_bounded 60 10 "diag_pre_test03_boot" -- \
    xcrun simctl boot "$SIM_UDID" || true
  ci_e2e_run_bounded 240 10 "diag_pre_test03_bootstatus" -- \
    xcrun simctl bootstatus "$SIM_UDID" -b >/dev/null 2>&1 || true
  echo "{\"rebooted_before_test03\": true, \"udid\": \"$SIM_UDID\"}" > "$OUT_DIR/diag_reboot_before_test03.json"
fi

echo "Step 3: Real SMB browse -> import series -> align -> subtitles -> play..."
run_uitest_method "test03BrowseImportAlignSubtitlesPlay" "uitest_03_g3_g5_pre_kill.log" 0 "$UITEST_TIMEOUT_TEST03"

# Diagnostic-only (default OFF): stop after test03; do not run restart/group2/aggregate.
if [ "${REHEARSAL_DIAG_STOP_AFTER_TEST03:-0}" = "1" ]; then
  echo "DIAG: stopping after test03 as requested (no full R)."
  exit 0
fi

# 9. REAL process kill (NO uninstall, NO data clear!) + DB readback BEFORE restart.
echo "Terminating $BUNDLE_ID (real process kill, preserving data)..."
xcrun simctl terminate "$SIM_UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
sleep 2
python3 "$REPO_ROOT/tool/rehearsal/inspect_app_db.py" \
  --udid "$SIM_UDID" \
  --bundle-id "$BUNDLE_ID" \
  --out "$OUT_DIR/db_before_restart.json" || true

# Expected restored position = the real on-disk `media_items.last_position_ms`
# for Ep01 read back from the checked (rejected/integration) tree BEFORE restart.
# Passed to the UI test so it compares the visible player time against it.
DB_BEFORE_POS_MS="$(python3 -c '
import json, os, sys
p = sys.argv[1]
if not os.path.exists(p): print(0); raise SystemExit(0)
snapshot = json.load(open(p)).get("snapshot", {})
items = [m for m in snapshot.get("media_items", []) if "Ep01" in (m.get("title") or "")]
print((items[0].get("last_position_ms") or 0) if items else 0)
' "$OUT_DIR/db_before_restart.json")"
echo "DB_BEFORE_POS_MS=$DB_BEFORE_POS_MS"

# 10. Restart fresh process WITHOUT clearing data -> tap 继续学习!
echo "Step 4: Fresh restart -> 继续学习..."
run_uitest_method "test04VerifyContinueLearningAfterRestart" "uitest_04_g5_after_restart.log" "$DB_BEFORE_POS_MS" "$UITEST_TIMEOUT_TEST04"
sleep 2
python3 "$REPO_ROOT/tool/rehearsal/inspect_app_db.py" \
  --udid "$SIM_UDID" \
  --bundle-id "$BUNDLE_ID" \
  --out "$OUT_DIR/db_after_restart.json" || true

# 11. Stop recording cleanly so MP4 moov atom is written.
if [ -n "$VIDEO_PID" ]; then
  kill -INT "$VIDEO_PID" >/dev/null 2>&1 || true
  wait "$VIDEO_PID" >/dev/null 2>&1 || true
  VIDEO_PID=""
fi

# 11b. Group 2 (PR #299 mobile_subtitle_layout_e2e_test.dart) — guard (enforce-aware)
# + real Simulator execution via direct-dart `tool/ci/ios_sim_drive.py` (same contract as
# CI Group A.3: `IntegrationTestWidgetsFlutterBinding.ensureInitialized()`), avoiding
# `flutter test`'s 306s cold rebuild + unfiltered `log stream` / `log reader failed` hang.
echo "Step 5: Group 2 subtitle layout guard & real Simulator E2E (enforce=${ENFORCE})..."
GROUP2_TARGET="integration_test/mobile_subtitle_layout_e2e_test.dart"
GROUP2_BUILD_LOG="$OUT_DIR/group2_build.log"
GROUP2_LOG="$OUT_DIR/group2_subtitle_layout_e2e.log"
GROUP2_DEVICE_LOG="$OUT_DIR/group2_device.log"
GROUP2_STATS_JSON="$OUT_DIR/group2_driver_log_stats.json"
GROUP2_LAUNCH_JSON="$OUT_DIR/group2_launch_summary.json"
GROUP2_APP_PATH="${REHEARSAL_GROUP2_APP_PATH:-$REPO_ROOT/apps/echo_app/build/ios/iphonesimulator/Runner.app}"
if bash "$REPO_ROOT/tool/rehearsal/check_group2_guard.sh" "$REPO_ROOT" "$BASE_SHA" "$OUT_DIR" "$ENFORCE"; then
  GROUP2_STATE="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("state","NOT_RUN"))' "$OUT_DIR/group2_guard.json")"
  if [ "$GROUP2_STATE" = "EXECUTE_REQUIRED" ]; then
    xcrun simctl terminate "$SIM_UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
    GROUP2_BUILD_RC=0
    if [ "${REHEARSAL_GROUP2_SKIP_BUILD:-0}" = "1" ]; then
      if [ "$ENFORCE" = "1" ]; then
        echo "REFUSED: REHEARSAL_GROUP2_SKIP_BUILD=1 is forbidden when REHEARSAL_ENFORCE=1 (must build target mobile_subtitle_layout_e2e_test.dart freshly)" >"$GROUP2_BUILD_LOG"
        GROUP2_BUILD_RC=1
      else
        echo "Skipping Group 2 build because REHEARSAL_GROUP2_SKIP_BUILD=1 and ENFORCE=0 (app=$GROUP2_APP_PATH)" >"$GROUP2_BUILD_LOG"
        if [ ! -f "$GROUP2_APP_PATH/Info.plist" ]; then
          GROUP2_BUILD_RC=1
        fi
      fi
    else
      set +e
      (
        cd "$REPO_ROOT/apps/echo_app" && \
        ci_e2e_run_bounded 480 15 "rehearsal_group2_build" \
          --pid-file "$WORK_DIR/group2_build.pid" \
          --summary-json "$OUT_DIR/group2_build_timeout_summary.json" \
          -- flutter build ios --simulator --debug --no-pub --target="$GROUP2_TARGET"
      ) >"$GROUP2_BUILD_LOG" 2>&1
      GROUP2_BUILD_RC=$?
      set -e
      if [ "$GROUP2_BUILD_RC" = "0" ] && [ ! -f "$GROUP2_APP_PATH/Info.plist" ]; then
        GROUP2_BUILD_RC=1
      fi
    fi

    GROUP2_RC=1
    if [ "$GROUP2_BUILD_RC" = "0" ]; then
      ci_e2e_run_bounded 60 10 "rehearsal_group2_bootstatus" -- \
        xcrun simctl bootstatus "$SIM_UDID" -b || true
      set +e
      (
        cd "$REPO_ROOT/apps/echo_app" && \
        ECHO_DRIVER_DEVICE_LOG_PATH="$GROUP2_DEVICE_LOG" \
        ECHO_DRIVER_LOG_STATS_PATH="$GROUP2_STATS_JSON" \
        ci_e2e_run_bounded 360 15 "rehearsal_group2_subtitle_layout" \
          --pid-file "$WORK_DIR/group2.pid" \
          --summary-json "$OUT_DIR/group2_timeout_summary.json" \
          -- python3 "$REPO_ROOT/tool/ci/ios_sim_drive.py" \
            --udid "$SIM_UDID" \
            --app-path "$GROUP2_APP_PATH" \
            --driver test_driver/integration_test.dart \
            --target "$GROUP2_TARGET" \
            --total-budget 350 \
            --install-timeout 150 \
            --launch-timeout 90 \
            --min-drive-budget 120 \
            --drive-timeout 350 \
            --max-attempts 2 \
            --summary-json "$GROUP2_LAUNCH_JSON"
      ) >"$GROUP2_LOG" 2>&1
      GROUP2_RC=$?
      set -e
      APP_DATA="$(xcrun simctl get_app_container "$SIM_UDID" "$BUNDLE_ID" data 2>/dev/null || true)"
      if [ -n "$APP_DATA" ] && [ -d "$APP_DATA/Documents/echo_layout_shots" ]; then
        mkdir -p "$OUT_DIR/group2_layout_shots"
        cp -R "$APP_DATA/Documents/echo_layout_shots/." "$OUT_DIR/group2_layout_shots/" || true
      fi
      if [ "$GROUP2_RC" != "0" ]; then
        ci_e2e_run_bounded 15 3 "rehearsal_group2_final_screenshot" -- \
          xcrun simctl io "$SIM_UDID" screenshot "$OUT_DIR/group2_final_host.png" </dev/null >/dev/null 2>&1 || true
      fi
      ci_e2e_run_bounded 15 5 "rehearsal_group2_terminate" -- \
        xcrun simctl terminate "$SIM_UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
    fi

    python3 - "$OUT_DIR/group2_status.json" "$OUT_DIR/group2_guard.json" "$GROUP2_LOG" "$GROUP2_DEVICE_LOG" "$GROUP2_STATS_JSON" "$GROUP2_LAUNCH_JSON" "$OUT_DIR/group2_layout_shots" "$GROUP2_BUILD_RC" "$GROUP2_RC" <<'PY'
import json, os, re, sys
out_path, guard_path, log_path, dev_log_path, stats_path, launch_path, shots_dir, build_rc_s, rc_s = sys.argv[1:10]
build_rc = int(build_rc_s)
rc = int(rc_s)

def _load(p):
    if not os.path.exists(p):
        return {}
    with open(p, encoding="utf-8") as fh:
        return json.load(fh)

guard = _load(guard_path)
stats = _load(stats_path)
launch = _load(launch_path)
dev_txt = open(dev_log_path, encoding="utf-8", errors="replace").read() if os.path.exists(dev_log_path) else ""
log_txt = open(log_path, encoding="utf-8", errors="replace").read() if os.path.exists(log_path) else ""
has_terminal_line = "All tests passed!" in dev_txt
passed_counts = [int(n) for n in re.findall(r"\+(\d+):", dev_txt)]
passed_count = max(passed_counts) if passed_counts else 0
zero_tests = ("No tests ran" in dev_txt) or ("0 tests" in dev_txt) or ("No tests ran" in log_txt)
ws_ok = (stats.get("ws_subscribed") is True) and (stats.get("error") is None) and ((stats.get("stdout_lines") or 0) >= 1)
launch_ok = (launch.get("status") == "ok") and (launch.get("complete") is True)

required_markers = [
    "ECHO_SIM_REC_START",
    "ECHO_SIM_SEEDED",
    "ECHO_SIM_SHOT: ",
    "ECHO_SIM_BASE_YS",
    "ECHO_SIM_REC_STOP",
    "ECHO_SIM_LAYOUT_E2E_COMPLETE",
]
missing_markers = [m for m in required_markers if m not in dev_txt]

PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
MIN_PNG_BYTES = 256
required_pngs = [
    "widget_01_portrait_3line_bilingual.png",
    "widget_04_portrait_1line_bilingual.png",
    "widget_09_landscape_fullscreen_visible.png",
    "widget_10_landscape_fullscreen_hidden.png",
]
shots_count = len([n for n in os.listdir(shots_dir) if n.endswith(".png")]) if os.path.isdir(shots_dir) else 0
missing_or_invalid_pngs = []
png_bytes = {}
for fname in required_pngs:
    p = os.path.join(shots_dir, fname)
    if not os.path.isfile(p):
        missing_or_invalid_pngs.append(f"{fname}:missing")
        continue
    sz = os.path.getsize(p)
    if sz < MIN_PNG_BYTES:
        missing_or_invalid_pngs.append(f"{fname}:too_small({sz}B)")
        continue
    with open(p, "rb") as fh:
        raw = fh.read()
    if not raw.startswith(PNG_MAGIC):
        missing_or_invalid_pngs.append(f"{fname}:invalid_png_magic")
        continue
    png_bytes[fname] = raw

fs_shots_distinct = True
if (
    "widget_09_landscape_fullscreen_visible.png" in png_bytes
    and "widget_10_landscape_fullscreen_hidden.png" in png_bytes
    and png_bytes["widget_09_landscape_fullscreen_visible.png"]
    == png_bytes["widget_10_landscape_fullscreen_hidden.png"]
):
    fs_shots_distinct = False

if (
    build_rc == 0
    and rc == 0
    and launch_ok
    and ws_ok
    and has_terminal_line
    and passed_count >= 1
    and not zero_tests
    and not missing_markers
    and not missing_or_invalid_pngs
    and fs_shots_distinct
):
    status = "PASS"
    reason = f"group2_e2e_passed_count={passed_count},driver_mode={launch.get('driver_mode')},shots={shots_count}"
else:
    status = "FAIL"
    missing = []
    if build_rc != 0:
        missing.append(f"build_rc={build_rc}")
    if rc != 0:
        missing.append(f"rc={rc}")
    if not launch_ok:
        missing.append(f"launch_status={launch.get('status')},complete={launch.get('complete')}")
    if not ws_ok:
        missing.append(f"driver_stats_invalid(ws={stats.get('ws_subscribed')},err={stats.get('error')},lines={stats.get('stdout_lines')})")
    if not has_terminal_line:
        missing.append("missing_terminal_line_in_device_log='All tests passed!'")
    if passed_count < 1:
        missing.append(f"passed_count={passed_count}<1")
    if zero_tests:
        missing.append("zero_tests_marker")
    if missing_markers:
        missing.append(f"missing_markers={missing_markers}")
    if missing_or_invalid_pngs:
        missing.append(f"invalid_pngs={missing_or_invalid_pngs}")
    if not fs_shots_distinct:
        missing.append("fullscreen_visible_and_hidden_identical")
    reason = f"group2_e2e_failed({','.join(missing)})"
with open(out_path, "w", encoding="utf-8") as fh:
    json.dump({
        "status": status,
        "prereq_ready": True,
        "build_exit_code": build_rc,
        "exit_code": rc,
        "driver_mode": launch.get("driver_mode"),
        "launch_status": launch.get("status"),
        "launch_complete": launch.get("complete"),
        "ws_subscribed": stats.get("ws_subscribed"),
        "device_log_lines": stats.get("stdout_lines"),
        "has_terminal_line": has_terminal_line,
        "passed_count": passed_count,
        "zero_tests_marker": zero_tests,
        "missing_markers": missing_markers,
        "required_pngs": required_pngs,
        "missing_or_invalid_pngs": missing_or_invalid_pngs,
        "fullscreen_shots_distinct": fs_shots_distinct,
        "layout_shots_count": shots_count,
        "reason": reason,
        "baseline_has_group2": guard.get("baseline_has_group2", False),
        "baseline_ref": guard.get("baseline_ref", ""),
        "evidence_basis": f"Direct-dart ios_sim_drive execution of mobile_subtitle_layout_e2e_test.dart (build_rc={build_rc}, rc={rc}, launch_status={launch.get('status')}, ws={stats.get('ws_subscribed')}, device_lines={stats.get('stdout_lines')}, passed_count={passed_count}, shots={shots_count}, missing_markers={missing_markers}, invalid_pngs={missing_or_invalid_pngs}, fs_distinct={fs_shots_distinct}); baseline_has_group2={guard.get('baseline_has_group2', False)}",
    }, fh, ensure_ascii=False, indent=2)
PY
  else
    python3 - "$OUT_DIR/group2_status.json" "$OUT_DIR/group2_guard.json" <<'PY'
import json, os, sys
out_path, guard_path = sys.argv[1:3]
guard = json.load(open(guard_path, encoding="utf-8")) if os.path.exists(guard_path) else {}
with open(out_path, "w", encoding="utf-8") as fh:
    json.dump({
        "status": "NOT_RUN",
        "prereq_ready": False,
        "exit_code": 0,
        "reason": guard.get("reason", "absent_in_checkout_and_baseline_pre_pr299"),
        "baseline_has_group2": False,
        "baseline_ref": guard.get("baseline_ref", ""),
        "evidence_basis": guard.get("note", "Pre-#299 legacy NOT_RUN (NOT a PASS)"),
    }, fh, ensure_ascii=False, indent=2)
PY
  fi
else
  GROUP2_GUARD_RC=$?
  python3 - "$OUT_DIR/group2_status.json" "$OUT_DIR/group2_guard.json" "$GROUP2_GUARD_RC" <<'PY'
import json, os, sys
out_path, guard_path, rc_s = sys.argv[1:4]
guard = json.load(open(guard_path, encoding="utf-8")) if os.path.exists(guard_path) else {}
with open(out_path, "w", encoding="utf-8") as fh:
    json.dump({
        "status": "FAIL",
        "prereq_ready": False,
        "exit_code": int(rc_s),
        "reason": guard.get("reason", "group2_guard_gate_fail"),
        "baseline_has_group2": guard.get("baseline_has_group2", True),
        "baseline_ref": guard.get("baseline_ref", ""),
        "evidence_basis": guard.get("note", "GATE FAIL: Group 2 test missing"),
    }, fh, ensure_ascii=False, indent=2)
PY
fi

# 11c. Aggregate real same-SHA Windows CI evidence (bounded wait, bound to run_id & tree_sha, never hardcoded PASS).
echo "Step 6: Aggregating same-SHA Windows CI evidence (verify + build-windows + artifacts)..."
EXPECTED_TREE_SHA="$TREE_SHA"
python3 "$REPO_ROOT/tool/rehearsal/aggregate_external_gates.py" \
  --sha "$COMMIT_SHA" \
  --expected-tree-sha "$EXPECTED_TREE_SHA" \
  --out "$OUT_DIR/windows_gate_evidence.json" \
  --timeout-sec "${WINDOWS_WAIT_TIMEOUT_SEC:-1500}" \
  --poll-sec "${WINDOWS_WAIT_POLL_SEC:-30}" || true

# 12. Compute final structured rehearsal_result.json with hashes & coverage matrix.
python3 - "$OUT_DIR" "$COMMIT_SHA" "$TREE_SHA" "$BASE_SHA" "$ENFORCE" "$SMB2_READY" "$USED_ANON_SEED" "$HW_KB_SETTING" "$SIM_META" "$IPA_PATH" "$CLIP_NAME" "$REPO_ROOT" "$SMB_BACKEND" "$DART_GUEST_OK" <<'PY'
import hashlib, json, os, subprocess, sys

(
    out_dir, commit_sha, tree_sha, base_sha, enforce_s, smb2_ready_s,
    used_seed_s, hw_kb_setting, sim_meta_s, ipa_path, clip_name, repo_root,
    smb_backend, dart_guest_ok_s
) = sys.argv[1:15]

enforce = enforce_s == "1"
smb2_ready = smb2_ready_s == "1"
used_anon_seed = used_seed_s == "1"
dart_guest_ok = dart_guest_ok_s == "1"
sim_meta = json.loads(sim_meta_s)

def load_json(name):
    p = os.path.join(out_dir, name)
    if not os.path.exists(p):
        return None
    with open(p, encoding="utf-8") as fh:
        return json.load(fh)

def sha256_file(p):
    h = hashlib.sha256()
    with open(p, "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()

s1 = load_json("step_01_positive_control.json") or {}
s2 = load_json("step_02_g2_smb_modal.json") or {}
s3 = load_json("step_03_g3_g5_pre_kill.json") or {}
s4 = load_json("step_04_g5_after_restart.json") or {}
db_before = (load_json("db_before_restart.json") or {}).get("snapshot", {})
db_after = (load_json("db_after_restart.json") or {}).get("snapshot", {})
manifest = load_json("media_manifest.json") or {}

# Real harness-only diff vs the base (product) tree (must be tooling only).
diff_files = []
try:
    res = subprocess.run(
        ["git", "-C", repo_root, "diff", "--name-only", base_sha, "HEAD"],
        check=False, capture_output=True, text=True,
    )
    diff_files = [x for x in res.stdout.split("\n") if x.strip()]
except Exception:
    diff_files = []

# Alignment check from real on-disk subtitle_bindings
expected_offset = manifest.get("ep01_expected_applied_offset_ms", -2400)
ep1_items = [m for m in db_before.get("media_items", []) if "Ep01" in (m.get("title") or "")]
ep1_id = ep1_items[0]["id"] if ep1_items else None
ep1_last_pos_before = ep1_items[0]["last_position_ms"] if ep1_items else None
ep1_bindings = [
    b for b in db_before.get("subtitle_bindings", [])
    if ep1_id and b.get("media_id") == ep1_id and b.get("slot") == "primary_target"
]
applied_offset = ep1_bindings[0]["offset_ms"] if ep1_bindings else None
align_error_ms = abs(applied_offset - expected_offset) if applied_offset is not None else None
if applied_offset is not None and align_error_ms <= 450:
    align_status = "PASS"
elif s3.get("auto_align_triggered"):
    align_status = "FAIL"
else:
    align_status = "NOT_RUN"

# Persistence check across kill + restart (real DB + real resumed UI time)
saved_nonzero = ep1_last_pos_before is not None and ep1_last_pos_before >= 3000
restarted_position_sec = s4.get("resumed_position_sec")
restarted_ok = s4.get("resumed_ok") is True
if s4.get("player_reopened") and saved_nonzero and restarted_ok:
    persistence_status = "PASS"
elif s3.get("player_opened"):
    persistence_status = "FAIL"
else:
    persistence_status = "NOT_RUN"

# ---- Clip gates (Owner addendum 22:02, issue #131) ----
clips_before = db_before.get("clips", [])
clips_after = db_after.get("clips", [])
flashcards_before = db_before.get("flashcards", [])
dict_items_before = db_before.get("dictation_items", [])
asset_files_before = db_before.get("asset_files_on_disk", [])

clips_named_before = [c for c in clips_before if c.get("title") == clip_name]
clip_row = clips_named_before[0] if clips_named_before else None
clip_id = clip_row["id"] if clip_row else None
clip_media_ok = bool(clip_row and ep1_id and clip_row.get("media_id") == ep1_id)
clip_audio_hash = clip_row.get("audio_blob_hash") if clip_row else None
clip_fc = [f for f in flashcards_before if clip_id and f.get("clip_id") == clip_id]
clip_dict = [d for d in dict_items_before if clip_id and d.get("clip_id") == clip_id]
clip_asset_matches = [a for a in asset_files_before if clip_audio_hash and a.get("sha256") == clip_audio_hash]
clip_asset_rec = clip_asset_matches[0] if clip_asset_matches else None
clip_asset_ok = bool(
    clip_asset_rec and clip_asset_rec.get("found_on_disk")
    and clip_asset_rec.get("sha256_matches")
)

if s3.get("clip_save_attempted") and s3.get("clip_save_outcome") == "success":
    clip_save_status = "PASS"
elif s3.get("clip_save_attempted"):
    clip_save_status = "FAIL"
else:
    clip_save_status = "NOT_RUN"

if clip_save_status == "PASS":
    disk_ok = bool(
        clip_row and clip_media_ok and clip_audio_hash and clip_asset_ok
        and len(clip_fc) >= 1 and len(clip_dict) >= 1
    )
    clip_disk_status = "PASS" if disk_ok else "FAIL"
elif clip_save_status == "FAIL":
    clip_disk_status = "FAIL"
else:
    clip_disk_status = "NOT_RUN"

if clip_save_status != "PASS":
    clip_list_play_status = "NOT_RUN" if clip_save_status == "NOT_RUN" else "FAIL"
elif s4.get("clip_in_series_tab_after_restart") and s4.get("flashcard_clip_visible") and s4.get("flashcard_play_tapped"):
    clip_list_play_status = "PASS"
elif s4.get("status"):
    clip_list_play_status = "FAIL"
else:
    clip_list_play_status = "NOT_RUN"

clips_named_after = [c for c in clips_after if c.get("title") == clip_name]
if clip_save_status != "PASS":
    clip_after_status = "NOT_RUN" if clip_save_status == "NOT_RUN" else "FAIL"
elif clips_named_after and s4.get("clip_in_series_tab_after_restart"):
    clip_after_status = "PASS"
elif s4.get("status"):
    clip_after_status = "FAIL"
else:
    clip_after_status = "NOT_RUN"

clean_note = ""
if s3.get("clip_save_outcome") == "failure":
    retry = s3.get("clip_save_retry_outcome")
    modal_cleaned = s3.get("clip_modal_cancelled_after_failure") is True
    orphan_rows = len(clips_named_before) if retry != "success" else 0
    if modal_cleaned and orphan_rows == 0:
        clip_cleanup_status = "PASS"
        clean_note = (
            "Real save failure constructed by product defect: error="
            + (s3.get("clip_save_error") or "no message")
            + "; retry_outcome=" + str(retry)
            + "; modal cancelled; no orphan clip row."
        )
    else:
        clip_cleanup_status = "FAIL"
        clean_note = f"modal_cleaned={modal_cleaned}; orphan_rows={orphan_rows}; retry={retry}"
elif s3.get("clip_cancel_modal_ok") is True:
    clip_cleanup_status = "NOT_RUN"
    clean_note = (
        "Cancel clean-up verified via real UI (save modal reopened -> cancel -> modal closed, no extra clip row). "
        "Failure clean-up NOT_RUN in Rehearsal UI: no failure is reachable through valid UI inputs on this tree "
        "(empty name falls back to 精听切片; selection span is clamped so 结束时间必须大于开始时间 cannot happen); "
        "deterministic real failure injection (WebDAV 404) & in-flight cancel are covered separately by "
        "apps/echo_app/integration_test/issue131_clip_save_e2e_test.dart Steps 4-5 (CI Group B.2)."
    )
elif s3.get("clip_save_attempted"):
    clip_cleanup_status = "NOT_RUN"
    clean_note = "Save attempted but neither success cancel-path nor failure path was observed."
else:
    clip_cleanup_status = "NOT_RUN"
    clean_note = "Clip save never reached; clean-up not exercised."

# Subtitle layout & CEFR (Group 2 — Option C required gate, real execution via check_group2_guard.sh).
sub_1line_exists = os.path.exists(os.path.join(out_dir, "08_subtitle_1line.png"))
sub_3line_exists = os.path.exists(os.path.join(out_dir, "09_subtitle_3line.png"))
group2_res = load_json("group2_status.json")
subtitle_status = group2_res.get("status", "NOT_RUN")
subtitle_prereq = bool(group2_res.get("prereq_ready", False))
subtitle_note = group2_res.get(
    "evidence_basis",
    "Group 2 guard/execution output missing (group2_status.json not generated).",
)

# Windows same-SHA CI evidence (Option C required gate, never hardcoded PASS).
win_res = load_json("windows_gate_evidence.json")
win_status = win_res.get("status", "NOT_RUN")
win_prereq = bool(win_res.get("prereq_ready", False))
win_note = win_res.get(
    "evidence_basis",
    "windows_gate_evidence.json not generated; Windows evidence unavailable.",
)

ipa_sha256 = None
ipa_size = None
if ipa_path and os.path.exists(ipa_path):
    ipa_sha256 = sha256_file(ipa_path)
    ipa_size = os.path.getsize(ipa_path)

coverage = {
    "real_smb2_server": {
        "status": "PASS" if smb2_ready else "FAIL",
        "prereq_ready": smb2_ready,
        "evidence_basis": "smbserver_stdout.log + SMB2_VERIFY probe",
        "backend": smb_backend,
        "dart_guest_probe_ok": dart_guest_ok,
        "detail": f"Real {smb_backend} SMB2 server on 127.0.0.1:445 (auth share `echo` + guest share `echo_ro`; dart_guest_ok={dart_guest_ok})",
    },
    "software_keyboard_positive_control": {
        "status": s1.get("status", "NOT_RUN"),
        "prereq_ready": hw_kb_setting == "0",
        "evidence_basis": "step_01_positive_control.json + 01a/01c screenshots (valid for itself only)",
        "detail": (
            f"ConnectHardwareKeyboard={hw_kb_setting}; "
            f"settings_kb={s1.get('settings_keyboard_visible')}; "
            f"settings_typed_value={s1.get('settings_typed_value')!r}; "
            f"echo_lib_kb={s1.get('echo_library_keyboard_visible')}; "
            f"echo_lib_typed_value={s1.get('echo_library_typed_value')!r}"
        ),
    },
    "ui_real_keyboard_input_smb_modal": {
        "status": s2.get("status", "NOT_RUN"),
        "prereq_ready": smb2_ready and (s1.get("status") == "PASS"),
        "evidence_basis": "step_02_g2_smb_modal.json + 02/03a/03 screenshots",
        "detail": s2.get("reason") or (
            f"kb_visible={s2.get('keyboard_visible_on_name')}; "
            f"real_key_typing_ok={s2.get('real_key_typing_ok')}; "
            f"test_conn={s2.get('test_connection_ok')}; "
            f"saved={s2.get('saved_connection_ok')}"
        ),
    },
    "real_smb_authenticated_import": {
        "status": "PASS" if (s2.get("saved_connection_ok") and s3.get("series_imported") and not used_anon_seed)
            else ("FAIL" if (smb2_ready and not used_anon_seed) else "NOT_RUN"),
        "prereq_ready": smb2_ready and bool(s2.get("saved_connection_ok")),
        "evidence_basis": "step_03_g3_g5_pre_kill.json + db_before_restart.json",
        "used_anonymous_smb_seed": used_anon_seed,
        "detail": "Authenticated share `echo` imported via real UI" if not used_anon_seed
            else "Fell back to anonymous real-SMB2 share `echo_ro` seed solely because G2 blocked UI credential entry; NOT counted as G1/G2 pass",
    },
    "known_offset_auto_align": {
        "status": align_status,
        "prereq_ready": bool(s3.get("series_imported")),
        "evidence_basis": "step_03_g3_g5_pre_kill.json + db_before_restart.json subtitle_bindings",
        "expected_offset_ms": expected_offset,
        "applied_offset_ms": applied_offset,
        "error_ms": align_error_ms,
        "auto_align_triggered": s3.get("auto_align_triggered", False),
        "auto_align_toast": s3.get("auto_align_toast", ""),
        "detail": "Real libmpv PCM16 + Silero VAD + FFT alignment over real SMB2",
    },
    "subtitle_1line_3line_bilingual_cefr": {
        "status": subtitle_status,
        "prereq_ready": subtitle_prereq,
        "evidence_basis": subtitle_note,
        "screenshot_1line_exists": sub_1line_exists,
        "screenshot_3line_exists": sub_3line_exists,
        "bilingual_mode_visible": s3.get("bilingual_mode_visible", False),
        "baseline_has_group2": group2_res.get("baseline_has_group2"),
        "reference_pr299": "https://github.com/blackSnack/Fresa/pull/299",
        "detail": subtitle_note,
    },
    "progress_persistence_kill_restart_continue": {
        "status": persistence_status,
        "prereq_ready": bool(s3.get("series_imported")) and bool(s3.get("player_opened")),
        "evidence_basis": "db_before_restart.json + step_04_g5_after_restart.json",
        "ep1_media_id": ep1_id,
        "ep1_last_position_ms_before_restart": ep1_last_pos_before,
        "saved_nonzero": saved_nonzero,
        "player_reopened_after_restart": s4.get("player_reopened", False),
        "routed_via_media_detail_before_player": s4.get("routed_via_media_detail_before_player"),
        "restarted_position_sec": restarted_position_sec,
        "restarted_delta_sec": s4.get("resumed_delta_sec"),
        "detail": "Play to non-zero position -> back -> simctl terminate (no data clear) -> fresh launch -> 继续学习; UI time compared with real on-disk last_position_ms",
    },
    "clip_save_real_ui_keyboard": {
        "status": clip_save_status,
        "prereq_ready": bool(s3.get("player_opened")),
        "evidence_basis": "step_03_g3_g5_pre_kill.json + 14..17 clip screenshots",
        "clip_name": clip_name,
        "attempted": s3.get("clip_save_attempted", False),
        "outcome": s3.get("clip_save_outcome", "NOT_RUN"),
        "error": s3.get("clip_save_error", ""),
        "retry_outcome": s3.get("clip_save_retry_outcome", "NOT_RUN"),
        "modal_found": s3.get("clip_save_modal_found", False),
        "modal_keyboard_visible": s3.get("clip_modal_keyboard_visible", False),
        "name_typed_ok": s3.get("clip_name_typed_ok", False),
        "name_field_value": s3.get("clip_name_field_value", ""),
        "detail": "Real UI: 播放器 -> 打开切片器 -> 保存切片 -> 片段名称 real software-keyboard taps -> 保存 -> toast/error",
    },
    "clip_disk_persistence": {
        "status": clip_disk_status,
        "prereq_ready": clip_save_status == "PASS",
        "evidence_basis": "db_before_restart.json clips/asset_blobs/asset_files_on_disk",
        "clip_id": clip_id,
        "clip_media_id_matches_ep1": clip_media_ok,
        "clip_row_in_db": clip_row,
        "audio_blob_hash": clip_audio_hash,
        "asset_file_on_disk": clip_asset_rec,
        "flashcards_for_clip": clip_fc,
        "dictation_items_for_clip": clip_dict,
        "asset_blobs_count": len(db_before.get("asset_blobs", [])),
        "detail": "Real on-disk: clip row -> media_id == Ep01, CAS asset file (path+size+sha256 recomputed), flashcard cardType clip, dictation_item source_kind intensive",
    },
    "clip_list_and_flashcard_playback": {
        "status": clip_list_play_status,
        "prereq_ready": clip_save_status == "PASS",
        "evidence_basis": "step_04_g5_after_restart.json + 18..19 screenshots",
        "clip_in_series_tab_after_restart": s4.get("clip_in_series_tab_after_restart", False),
        "flashcard_clip_visible": s4.get("flashcard_clip_visible", False),
        "flashcard_play_tapped": s4.get("flashcard_play_tapped", False),
        "detail": "After restart: 切片 (n) tab row with clip title; 闪卡 -> 片段 category card visible; 60pt circular play button tapped with before/during/after screenshots",
    },
    "clip_persists_after_restart": {
        "status": clip_after_status,
        "prereq_ready": clip_save_status == "PASS",
        "evidence_basis": "db_after_restart.json + step_04_g5_after_restart.json",
        "clips_count_before_restart": len(clips_before),
        "clips_count_after_restart": len(clips_after),
        "clip_rows_after_restart": clips_named_after,
        "clip_in_series_tab_after_restart": s4.get("clip_in_series_tab_after_restart", False),
        "detail": "Process kill via simctl terminate (no data clear) -> fresh launch -> clip row still in real DB and listed/playable in UI",
    },
    "clip_failure_cancel_cleanup": {
        "status": clip_cleanup_status,
        "prereq_ready": bool(s3.get("clip_save_attempted")),
        "evidence_basis": "step_03_g3_g5_pre_kill.json + db_before_restart.json",
        "cancel_modal_ok": s3.get("clip_cancel_modal_ok", False),
        "failure_observed": s3.get("clip_save_outcome") == "failure",
        "modal_cancelled_after_failure": s3.get("clip_modal_cancelled_after_failure", False),
        "detail": clean_note,
    },
    "windows_existing_behavior": {
        "status": win_status,
        "prereq_ready": win_prereq,
        "evidence_basis": win_note,
        "scope_declaration": win_res.get(
            "scope_declaration",
            "本项只覆盖同 SHA 的 Windows 静态/单元/构建回归（verify 与 build-windows 两个 job 的结论与产物），不含原生 GPU/audio 实跑，也不是物理验收。",
        ),
        "reason": win_res.get("reason"),
        "checks": win_res.get("checks"),
        "artifact": win_res.get("artifact"),
        "verify_artifact": win_res.get("verify_artifact"),
        "verify_evidence": win_res.get("verify_evidence"),
        "ci_run": win_res.get("ci_run"),
        "detail": win_note,
    },
}

required_gates = [
    "real_smb2_server",
    "software_keyboard_positive_control",
    "ui_real_keyboard_input_smb_modal",
    "real_smb_authenticated_import",
    "known_offset_auto_align",
    "subtitle_1line_3line_bilingual_cefr",
    "progress_persistence_kill_restart_continue",
    "clip_save_real_ui_keyboard",
    "clip_disk_persistence",
    "clip_list_and_flashcard_playback",
    "clip_persists_after_restart",
    "clip_failure_cancel_cleanup",
    "windows_existing_behavior",
]
assert len(required_gates) == 13
assert set(required_gates) == set(coverage.keys())

# Fail-closed XCUITest execution verification: run_uitest_method returns 0 solely
# so independent steps can still run; non-zero rc, timeout, missing rc/summary,
# or missing step JSON MUST fail final aggregation and downgrade owning PASS gates.
uitest_specs = [
    ("test01PositiveControlKeyboard", "uitest_01_positive_control", "step_01_positive_control.json", [
        "software_keyboard_positive_control",
    ]),
    ("test02SmbModalKeyboardAndSave", "uitest_02_g2_smb_modal", "step_02_g2_smb_modal.json", [
        "ui_real_keyboard_input_smb_modal",
    ]),
    ("test03BrowseImportAlignSubtitlesPlay", "uitest_03_g3_g5_pre_kill", "step_03_g3_g5_pre_kill.json", [
        "real_smb_authenticated_import",
        "known_offset_auto_align",
        "clip_save_real_ui_keyboard",
        "clip_disk_persistence",
        "clip_failure_cancel_cleanup",
    ]),
    ("test04VerifyContinueLearningAfterRestart", "uitest_04_g5_after_restart", "step_04_g5_after_restart.json", [
        "progress_persistence_kill_restart_continue",
        "clip_list_and_flashcard_playback",
        "clip_persists_after_restart",
    ]),
]
uitest_step_execution = {}
uitest_execution_failures = []
for method, stem, step_json_name, owned_gates in uitest_specs:
    rc_file = os.path.join(out_dir, f"{stem}_rc.txt")
    if os.path.exists(rc_file):
        with open(rc_file, encoding="utf-8") as fh:
            rc_text = fh.read().strip() or "empty"
    else:
        rc_text = "missing"
    exit_code = int(rc_text) if rc_text.lstrip("-").isdigit() else None
    summary_obj = load_json(f"{stem}_timeout_summary.json")
    summary_status = summary_obj.get("status", "missing") if isinstance(summary_obj, dict) else "missing"
    elapsed_sec = summary_obj.get("elapsed_sec") if isinstance(summary_obj, dict) else None
    timeout_sec = summary_obj.get("timeout_sec") if isinstance(summary_obj, dict) else None
    step_json_exists = os.path.exists(os.path.join(out_dir, step_json_name))
    step_ok = (rc_text == "0") and (summary_status == "ok") and step_json_exists
    failure_reason = None
    if not step_ok:
        failure_reason = (
            f"uitest_exec_failed(rc={rc_text}, summary_status={summary_status}, "
            f"step_json_exists={step_json_exists})"
        )
        uitest_execution_failures.append(f"{method}: {failure_reason}")
        for gk in owned_gates:
            if coverage[gk]["status"] == "PASS":
                prev_detail = coverage[gk].get("detail", "")
                coverage[gk]["status"] = "FAIL"
                coverage[gk]["detail"] = (
                    f"{failure_reason}; downgraded from step PASS ({prev_detail})"
                )
    uitest_step_execution[method] = {
        "ok": step_ok,
        "rc_text": rc_text,
        "exit_code": exit_code,
        "summary_status": summary_status,
        "elapsed_sec": elapsed_sec,
        "timeout_sec": timeout_sec,
        "step_json": step_json_name,
        "step_json_exists": step_json_exists,
        "failure_reason": failure_reason,
    }

uitest_exec_ok = all(v["ok"] for v in uitest_step_execution.values())
overall_pass = (
    all(coverage[k]["status"] == "PASS" for k in required_gates)
    and uitest_exec_ok
)

evidence_files = []
for name in sorted(os.listdir(out_dir)):
    full = os.path.join(out_dir, name)
    if os.path.isfile(full) and name != "rehearsal_result.json":
        evidence_files.append({
            "name": name,
            "size_bytes": os.path.getsize(full),
            "sha256": sha256_file(full),
        })

result = {
    "schema_version": 2,
    "rehearsal": "Fresa P0 release-chain rehearsal R (Phase A negative control unless enforce=1)",
    "commit_sha": commit_sha,
    "tree_sha": tree_sha,
    "base_sha": base_sha,
    "diff_files_vs_base_sha": diff_files,
    "smb_backend": smb_backend,
    "dart_guest_probe_ok": dart_guest_ok,
    "enforce": enforce,
    "overall_status": "PASS" if overall_pass else "FAIL",
    "simulator": sim_meta,
    "connect_hardware_keyboard": hw_kb_setting,
    "ipa_sha256": ipa_sha256,
    "ipa_size_bytes": ipa_size,
    "github_run_id": os.environ.get("GITHUB_RUN_ID"),
    "github_run_url": (
        f"{os.environ.get('GITHUB_SERVER_URL', 'https://github.com')}/"
        f"{os.environ.get('GITHUB_REPOSITORY', '')}/actions/runs/{os.environ.get('GITHUB_RUN_ID')}"
        if os.environ.get("GITHUB_RUN_ID")
        else None
    ),
    "coverage": coverage,
    "required_gates": required_gates,
    "uitest_step_execution": uitest_step_execution,
    "uitest_execution_failures": uitest_execution_failures,
    "steps": {
        "step_01_positive_control": s1,
        "step_02_g2_smb_modal": s2,
        "step_03_g3_g5_pre_kill": s3,
        "step_04_g5_after_restart": s4,
    },
    "db_before_restart_summary": {
        "remote_connections_count": len(db_before.get("remote_connections", [])),
        "media_containers_count": len(db_before.get("media_containers", [])),
        "media_items": db_before.get("media_items", []),
        "subtitle_bindings": db_before.get("subtitle_bindings", []),
        "clips": db_before.get("clips", []),
        "flashcards": db_before.get("flashcards", []),
        "dictation_items": db_before.get("dictation_items", []),
        "asset_blobs": db_before.get("asset_blobs", []),
        "asset_files_on_disk": db_before.get("asset_files_on_disk", []),
        "table_errors": {
            k: v for k, v in db_before.items()
            if k.endswith("_error")
        },
    },
    "db_after_restart_summary": {
        "remote_connections_count": len(db_after.get("remote_connections", [])),
        "media_containers_count": len(db_after.get("media_containers", [])),
        "media_items": db_after.get("media_items", []),
        "subtitle_bindings": db_after.get("subtitle_bindings", []),
        "clips": db_after.get("clips", []),
        "flashcards": db_after.get("flashcards", []),
        "dictation_items": db_after.get("dictation_items", []),
        "asset_files_on_disk": db_after.get("asset_files_on_disk", []),
    },
    "evidence_files": evidence_files,
}

out_path = os.path.join(out_dir, "rehearsal_result.json")
with open(out_path, "w", encoding="utf-8") as fh:
    json.dump(result, fh, ensure_ascii=False, indent=2)

print(json.dumps({
    "overall_status": result["overall_status"],
    "smb_backend": smb_backend,
    "dart_guest_probe_ok": dart_guest_ok,
    "enforce": enforce,
    "coverage_summary": {k: v["status"] for k, v in coverage.items()},
    "required_gates": required_gates,
    "uitest_execution_failures": uitest_execution_failures,
    "ipa_sha256": ipa_sha256,
    "commit_sha": commit_sha,
    "tree_sha": tree_sha,
    "base_sha": base_sha,
}, ensure_ascii=False, indent=2))

if enforce and not overall_pass:
    raise SystemExit(1)
PY
