#!/usr/bin/env bash
# Group 2 (PR #299 mobile_subtitle_layout_e2e_test.dart) guard.
#
# Enforce source: optional 4th argument ENFORCE (defaults to ${REHEARSAL_ENFORCE:-0}).
#
# Rules:
#   1. File PRESENT in checkout -> EXECUTE_REQUIRED (exit 0; NEVER prints NOT_RUN,
#      even when baseline_ref does not yet contain PR #299, e.g. master 1b7cca23).
#   2. File MISSING in checkout AND ENFORCE=1 -> GATE_FAIL (exit 1, fail-closed,
#      reason=enforce1_missing_group2, regardless of baseline contents; NO NOT_RUN).
#   3. File MISSING in checkout AND PRESENT in baseline_ref -> GATE_FAIL (exit 1,
#      fail-closed, reason=missing_vs_baseline).
#   4. File MISSING in checkout AND ENFORCE=0 AND ABSENT in baseline_ref -> NOT_RUN
#      (exit 0, preserves legacy pre-#299 negative-control behavior; NOT a PASS).
set -uo pipefail

REPO_ROOT="${1:-$(pwd)}"
BASELINE_REF="${2:-1b7cca23e0c5f49c746a0a87f9d37e107cae18ae}"
OUT_DIR="${3:-$REPO_ROOT/dist/rehearsal}"
ENFORCE="${4:-${REHEARSAL_ENFORCE:-0}}"
GROUP2_REL="apps/echo_app/integration_test/mobile_subtitle_layout_e2e_test.dart"

mkdir -p "$OUT_DIR"

BASELINE_HAS=0
if git -C "$REPO_ROOT" cat-file -e "${BASELINE_REF}:${GROUP2_REL}" 2>/dev/null; then
  BASELINE_HAS=1
fi
CHECKOUT_SHA="$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"

if [ -f "$REPO_ROOT/$GROUP2_REL" ]; then
  STATE="EXECUTE_REQUIRED"
  REASON="present_in_checkout"
  RC=0
  if [ "$BASELINE_HAS" = "0" ]; then
    NOTE="checkout has ${GROUP2_REL} while baseline ${BASELINE_REF} lacks it (pre-#299 master); MUST execute, skipping is forbidden"
  else
    NOTE="checkout and baseline ${BASELINE_REF} both have ${GROUP2_REL}; MUST execute"
  fi
  echo "GROUP2_GUARD_STATE=EXECUTE_REQUIRED enforce=${ENFORCE} baseline_has_group2=${BASELINE_HAS} baseline_ref=${BASELINE_REF}"
  echo "NOTE: ${NOTE}"
elif [ "$ENFORCE" = "1" ]; then
  STATE="GATE_FAIL"
  REASON="enforce1_missing_group2"
  RC=1
  NOTE="enforce=1 requires ${GROUP2_REL} in checkout (${CHECKOUT_SHA}), regardless of baseline (${BASELINE_REF}, baseline_has_group2=${BASELINE_HAS})"
  echo "GROUP2_GUARD_STATE=GATE_FAIL enforce=1 reason=${REASON} baseline_has_group2=${BASELINE_HAS} baseline_ref=${BASELINE_REF}"
  echo "::error::GATE FAIL: ${NOTE}"
elif [ "$BASELINE_HAS" = "1" ]; then
  STATE="GATE_FAIL"
  REASON="missing_vs_baseline"
  RC=1
  NOTE="${GROUP2_REL} exists in baseline (${BASELINE_REF}) but is missing from checkout (${CHECKOUT_SHA})"
  echo "GROUP2_GUARD_STATE=GATE_FAIL enforce=${ENFORCE} reason=${REASON} baseline_has_group2=1 baseline_ref=${BASELINE_REF}"
  echo "::error::GATE FAIL: ${NOTE}"
else
  STATE="NOT_RUN"
  REASON="absent_in_checkout_and_baseline_pre_pr299"
  RC=0
  NOTE="${GROUP2_REL} is absent in both checkout and baseline (${BASELINE_REF}) with enforce=0; pre-#299 legacy NOT_RUN (NOT a PASS)"
  echo "GROUP2_GUARD_STATE=NOT_RUN enforce=0 baseline_has_group2=0 baseline_ref=${BASELINE_REF}"
  echo "GROUP2_E2E_STATUS=NOT_RUN"
  echo "::notice::GROUP2_E2E_STATUS=NOT_RUN (${NOTE})"
fi

python3 - "$OUT_DIR/group2_guard.json" "$STATE" "$REASON" "$ENFORCE" "$BASELINE_HAS" "$BASELINE_REF" "$CHECKOUT_SHA" "$GROUP2_REL" "$NOTE" <<'PY'
import json, sys
out_path, state, reason, enf, b_has, b_ref, sha, rel, note = sys.argv[1:10]
with open(out_path, "w", encoding="utf-8") as fh:
    json.dump({
        "state": state,
        "reason": reason,
        "enforce": enf == "1",
        "group2_test_rel": rel,
        "baseline_has_group2": b_has == "1",
        "baseline_ref": b_ref,
        "checkout_sha": sha,
        "note": note,
    }, fh, ensure_ascii=False, indent=2)
PY

exit "$RC"
