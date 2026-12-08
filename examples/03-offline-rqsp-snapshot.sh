#!/usr/bin/env bash
# SPDX-License-Identifier: LicenseRef-KallInnovations-Proprietary
# Example 03: Save & inspect a compact (<100 KB) SHA-256-sealed .rqsp offline
# DOBJ page snapshot, then reopen it completely offline.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PACK_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REACH_BIN="${REACH_BIN:-reach-quantum}"
HTML_IN="${1:-${PACK_DIR}/fixtures/bench-dashboard.html}"
OUT_RQSP="${2:-${PWD}/reach-example-03.rqsp}"

RAW_BYTES="$(wc -c < "${HTML_IN}" | tr -d '[:space:]')"
echo "[1/3] Saving compact .rqsp snapshot from ${HTML_IN} (${RAW_BYTES} bytes raw HTML)..."
"${REACH_BIN}" snapshot-file save "${OUT_RQSP}" --html "${HTML_IN}" --width 1280 --height 800 --scale 1 --json

SNAP_BYTES="$(wc -c < "${OUT_RQSP}" | tr -d '[:space:]')"
MAGIC="$(head -c 4 "${OUT_RQSP}" | tr -cd 'A-Za-z0-9')"
echo "[2/3] Snapshot written: ${OUT_RQSP} (${SNAP_BYTES} bytes, magic=${MAGIC})"

echo "[3/3] Re-opening .rqsp offline (verifies magic, bounds, zlib stream, and SHA-256)..."
"${REACH_BIN}" snapshot-file open "${OUT_RQSP}" --json
