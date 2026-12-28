#!/usr/bin/env bash
# Three-state Group 2 (PR #299 mobile_subtitle_layout_e2e_test.dart) guard.
#
# States:
#   1. File PRESENT in checkout -> EXECUTE_REQUIRED (exit 0; NEVER emits NOT_RUN,
#      even when baseline_ref does not yet contain PR #299, e.g. master 1b7cca23).
#   2. File MISSING in checkout AND PRESENT in baseline_ref -> GATE_FAIL (exit 1, fail-closed).
#   3. File MISSING in checkout AND ABSENT in baseline_ref -> NOT_RUN (exit 0, legacy pre-#299).
set -uo pipefail

REPO_ROOT="${1:-$(pwd)}"
BASELINE_REF="${2:-1b7cca23e0c5f49c746a0a87f9d37e107cae18ae}"
OUT_DIR="${3:-$REPO_ROOT/dist/rehearsal}"
GROUP2_REL="apps/echo_app/integration_test/mobile_subtitle_layout_e2e_test.dart"

mkdir -p "$OUT_DIR"

BASELINE_HAS=0
if git -C "$REPO_ROOT" cat-file -e "${BASELINE_REF}:${GROUP2_REL}" 2>/dev/null; then
  BASELINE_HAS=1
fi
CHECKOUT_SHA="$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"

if [ -f "$REPO_ROOT/$GROUP2_REL" ]; then
  STATE="EXECUTE_REQUIRED"
  RC=0
  if [ "$BASELINE_HAS" = "0" ]; then
    NOTE="checkout has ${GROUP2_REL} while baseline ${BASELINE_REF} lacks it (pre-#299 master); MUST execute, NOT_RUN forbidden"
  else
    NOTE="checkout and baseline ${BASELINE_REF} both have ${GROUP2_REL}; MUST execute"
  fi
  echo "GROUP2_GUARD_STATE=EXECUTE_REQUIRED baseline_has_group2=${BASELINE_HAS} baseline_ref=${BASELINE_REF}"
  echo "NOTE: ${NOTE}"
elif [ "$BASELINE_HAS" = "1" ]; then
  STATE="GATE_FAIL"
  RC=1
  NOTE="${GROUP2_REL} exists in baseline (${BASELINE_REF}) but is missing from checkout (${CHECKOUT_SHA})"
  echo "GROUP2_GUARD_STATE=GATE_FAIL baseline_has_group2=1 baseline_ref=${BASELINE_REF}"
  echo "::error::GATE FAIL: ${NOTE}"
else
  STATE="NOT_RUN"
  RC=0
  NOTE="${GROUP2_REL} is absent in both checkout and baseline (${BASELINE_REF}); pre-#299 legacy NOT_RUN (NOT a PASS)"
  echo "GROUP2_GUARD_STATE=NOT_RUN baseline_has_group2=0 baseline_ref=${BASELINE_REF}"
  echo "GROUP2_E2E_STATUS=NOT_RUN"
  echo "::notice::GROUP2_E2E_STATUS=NOT_RUN (${NOTE})"
fi

python3 - "$OUT_DIR/group2_guard.json" "$STATE" "$BASELINE_HAS" "$BASELINE_REF" "$CHECKOUT_SHA" "$GROUP2_REL" "$NOTE" <<'PY'
import json, sys
out_path, state, b_has, b_ref, sha, rel, note = sys.argv[1:8]
with open(out_path, "w", encoding="utf-8") as fh:
    json.dump({
        "state": state,
        "group2_test_rel": rel,
        "baseline_has_group2": b_has == "1",
        "baseline_ref": b_ref,
        "checkout_sha": sha,
        "note": note,
    }, fh, ensure_ascii=False, indent=2)
PY

exit "$RC"
