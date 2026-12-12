#!/usr/bin/env bash
# SPDX-License-Identifier: LicenseRef-KallInnovations-Proprietary
# Example 04: Record headless user/agent intents to a JSON tape, seal with composite
# post-quantum Ed25519 + SLH-DSA-SHA2-128s keys, and replay fail-closed.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PACK_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REACH_BIN="${REACH_BIN:-reach-quantum}"
FIXTURE_URL="file://${PACK_DIR}/fixtures/tab-forms.html"
OUT_REC="${1:-${PWD}/reach-example-04.json}"

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/rq-ex04.XXXXXX")"
export REACH_QUANTUM_DATA_DIR="${WORK_DIR}/data"
SOCK="${WORK_DIR}/daemon.sock"
KEY_PREFIX="${WORK_DIR}/replay-pq"
PROFILE="example04"

cleanup() {
  "${REACH_BIN}" --profile "${PROFILE}" --socket "${SOCK}" session close >/dev/null 2>&1 || true
  rm -rf "${WORK_DIR}"
}
trap cleanup EXIT INT TERM

echo "[1/6] Generating composite post-quantum signing keypair (Ed25519 + SLH-DSA-SHA2-128s)..."
"${REACH_BIN}" record keygen --out "${KEY_PREFIX}" >/dev/null

echo "[2/6] Starting headless session and recording JSON intent tape to ${OUT_REC}..."
"${REACH_BIN}" --profile "${PROFILE}" --socket "${SOCK}" session start >/dev/null
"${REACH_BIN}" --profile "${PROFILE}" --socket "${SOCK}" record start --lang json --out "${OUT_REC}" >/dev/null

echo "[3/6] Navigating and taking an accessibility snapshot..."
"${REACH_BIN}" --profile "${PROFILE}" --socket "${SOCK}" open "${FIXTURE_URL}" >/dev/null
"${REACH_BIN}" --profile "${PROFILE}" --socket "${SOCK}" snapshot --displayed-only >/dev/null

echo "[4/6] Stopping recorder (password fields are automatically redacted at source)..."
"${REACH_BIN}" --profile "${PROFILE}" --socket "${SOCK}" record stop --lang json --out "${OUT_REC}" >/dev/null

if [ -f "${OUT_REC}" ]; then
  echo "[5/6] Signing recorded intent tape with composite Ed25519 + SLH-DSA-SHA2-128s seal..."
  "${REACH_BIN}" record sign "${OUT_REC}" --key "${KEY_PREFIX}.key" >/dev/null
  echo "[6/6] Replaying sealed intent tape with --verify-key ${KEY_PREFIX}.pub..."
  "${REACH_BIN}" --profile "${PROFILE}" --socket "${SOCK}" replay "${OUT_REC}" --verify-key "${KEY_PREFIX}.pub"
else
  echo "[5/6] Recorder returned inline transcript; no separate file written."
fi
