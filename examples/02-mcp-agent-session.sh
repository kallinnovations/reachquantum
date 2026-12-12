#!/usr/bin/env bash
# SPDX-License-Identifier: LicenseRef-KallInnovations-Proprietary
# Example 02: Local stdio JSON-RPC 2.0 MCP bridge (--mcp) tool listing,
# capability-gated call, and fail-closed --empty-grants (-32001 DENIED) proof.
set -euo pipefail

REACH_BIN="${REACH_BIN:-reach-quantum}"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/rq-ex02.XXXXXX")"
export REACH_QUANTUM_DATA_DIR="${WORK_DIR}/data"
SOCK="${WORK_DIR}/daemon.sock"
PROFILE="example02"

cleanup() {
  "${REACH_BIN}" --profile "${PROFILE}" --socket "${SOCK}" session close >/dev/null 2>&1 || true
  rm -rf "${WORK_DIR}"
}
trap cleanup EXIT INT TERM

echo "[1/2] Fail-closed check: --mcp --empty-grants must deny tool execution (-32001):"
printf '%s\n%s\n%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"rq-example","version":"1.0"}}}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}' \
  '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"observe","arguments":{}}}' \
  | "${REACH_BIN}" --profile "${PROFILE}" --mcp --mcp-profile default --empty-grants

echo ""
echo "[2/2] Read-only MCP session (observe allowed, destructive acts denied with -32001):"
"${REACH_BIN}" --profile "${PROFILE}" --socket "${SOCK}" session start >/dev/null
printf '%s\n%s\n%s\n%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"rq-example","version":"1.0"}}}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}' \
  '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"observe","arguments":{}}}' \
  '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"act","arguments":{"action":"click","ref":"e1@g1"}}}' \
  | "${REACH_BIN}" --profile "${PROFILE}" --socket "${SOCK}" --mcp --mcp-profile default --read-only
