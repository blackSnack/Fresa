#!/usr/bin/env bash
# Portable process-group timeout & cleanup wrapper for CI/rehearsal commands.
# Usage:
#   tool/ci/run_with_timeout.sh --timeout 900 --grace 8 --label ios_e2e -- <cmd...>
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PYTHON_BIN="${CI_HARNESS_PYTHON:-python3}"

if ! command -v "$PYTHON_BIN" >/dev/null 2>&1; then
  echo "[CI_TIMEOUT] ERROR: python3 executable not found ($PYTHON_BIN)" >&2
  exit 127
fi

exec "$PYTHON_BIN" "$SCRIPT_DIR/run_with_timeout.py" "$@"
