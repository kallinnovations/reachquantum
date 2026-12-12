#!/usr/bin/env bash
# SPDX-License-Identifier: LicenseRef-KallInnovations-Proprietary
# Example 01: Persistent headless daemon browse, wait, screenshot, and clean stop.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PACK_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REACH_BIN="${REACH_BIN:-reach-quantum}"
TARGET_URL="${1:-file://${PACK_DIR}/fixtures/bench-dashboard.html}"
OUT_PNG="${2:-${PWD}/reach-example-01.png}"

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/rq-ex01.XXXXXX")"
export REACH_QUANTUM_DATA_DIR="${WORK_DIR}/data"
SOCK="${WORK_DIR}/daemon.sock"
PROFILE="example01"

cleanup() {
  "${REACH_BIN}" --profile "${PROFILE}" --socket "${SOCK}" session close >/dev/null 2>&1 || true
  rm -rf "${WORK_DIR}"
}
trap cleanup EXIT INT TERM

echo "[1/5] Starting persistent headless session (profile=${PROFILE})..."
"${REACH_BIN}" --profile "${PROFILE}" --socket "${SOCK}" session start

echo "[2/5] Opening ${TARGET_URL}..."
"${REACH_BIN}" --profile "${PROFILE}" --socket "${SOCK}" open "${TARGET_URL}"

echo "[3/5] Waiting for page settle..."
"${REACH_BIN}" --profile "${PROFILE}" --socket "${SOCK}" wait load --timeout 5000 || true

echo "[4/5] Capturing screenshot to ${OUT_PNG}..."
"${REACH_BIN}" --profile "${PROFILE}" --socket "${SOCK}" shot --out "${OUT_PNG}" --scale 1

echo "[5/5] Stopping session cleanly..."
"${REACH_BIN}" --profile "${PROFILE}" --socket "${SOCK}" session close

echo "Done. Screenshot saved at: ${OUT_PNG}"
