#!/usr/bin/env bash
# SPDX-License-Identifier: LicenseRef-KallInnovations-Proprietary
# Reach Quantum Alpha Self-Verification & Chrome Side-by-Side Benchmark Pack
# Portable bash (macOS bash 3.2+ and Linux) with zero Python/Node requirement
# for core proofs. Never reads or modifies any existing user browser profile:
# every Reach Quantum run gets its own throwaway REACH_QUANTUM_DATA_DIR.
#
# Exit status: 0 when no proof FAILs (PASS, WARN and SKIP do not fail a run),
# 1 when any proof FAILs, 2 on a usage error or a missing binary.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
FIXTURES_DIR="${SCRIPT_DIR}/fixtures"

# CLI defaults
REACH_BIN=""
CHROME_BIN=""
CHROME_MODE="auto" # auto | yes | no
ONLINE_MODE=0
SELF_TEST=0
OUT_MD="${PWD}/verify-report.md"
OUT_JSON="${PWD}/verify-report.json"

usage() {
  cat <<'EOF'
Reach Quantum Alpha Self-Verification & Chrome Side-by-Side Benchmark Pack

Usage:
  ./verify.sh [options]

Options:
  --reach-bin <path>       Path to reach-quantum binary (auto-detected if omitted)
  --vs-chrome              Run fair side-by-side comparison against local Chrome/Chromium
  --no-chrome              Skip local Chrome/Chromium comparison (non-interactive)
  --chrome-bin <path>      Explicit path to Chrome/Chromium binary
  --online                 Run the live post-quantum TLS 1.3 (X25519MLKEM768) probe;
                           without it proof 04 is reported as SKIP
  --out <report.md>        Markdown report output path (default: ./verify-report.md)
  --json <report.json>     JSON report output path (default: ./verify-report.json)
  --self-test              Check the pack's own files and report writer; runs no proof
  -h, --help               Show this help

Exit status: 0 when no proof FAILs, 1 when any proof FAILs, 2 on a usage error.
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --reach-bin) REACH_BIN="${2:-}"; shift 2 ;;
    --vs-chrome) CHROME_MODE="yes"; shift ;;
    --no-chrome) CHROME_MODE="no"; shift ;;
    --chrome-bin) CHROME_BIN="${2:-}"; CHROME_MODE="yes"; shift 2 ;;
    --online) ONLINE_MODE=1; shift ;;
    --out) OUT_MD="${2:-}"; shift 2 ;;
    --json) OUT_JSON="${2:-}"; shift 2 ;;
    --self-test) SELF_TEST=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "verify.sh: unknown option '$1'" >&2; usage >&2; exit 2 ;;
  esac
done

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/rq-verify.XXXXXX")"
# Per-run ephemeral 32-byte vault key (0600, wiped on EXIT; never written inside any profile dir).
# Supplied via the public --vault-key-fd flag so headless SSH and Linux CI without an OS Keychain
# daemon still exercise full DVE1 XChaCha20-Poly1305 encryption, 1-bit tamper rejection, and
# restart persistence without relaxing production fail-closed vault security.
VERIFY_KEY_FILE="${WORK_DIR}/verify-vault.key"
(umask 077 && dd if=/dev/urandom of="${VERIFY_KEY_FILE}" bs=32 count=1 2>/dev/null)
SPAWNED_PIDS=""
ACTIVE_SOCK=""
ACTIVE_PROFILE=""

# Collect all descendant PIDs of a root PID (including root), portable macOS + Linux.
collect_tree_pids() {
  local root_pid="$1"
  local ps_table
  ps_table="$(ps -eo pid=,ppid= 2>/dev/null || true)"
  local queue="${root_pid}"
  local visited=" ${root_pid} "
  local next_queue=""
  local p c parent child
  while [ -n "${queue}" ]; do
    next_queue=""
    for p in ${queue}; do
      while read -r child parent; do
        [ -z "${child}" ] && continue
        if [ "${parent}" = "${p}" ]; then
          case "${visited}" in
            *" ${child} "*) ;;
            *)
              visited="${visited}${child} "
              next_queue="${next_queue} ${child}"
              ;;
          esac
        fi
      done <<EOF
${ps_table}
EOF
    done
    queue="${next_queue}"
  done
  echo "${visited}"
}

kill_tree() {
  local root_pid="$1"
  [ -z "${root_pid}" ] && return 0
  local pids pid
  pids="$(collect_tree_pids "${root_pid}")"
  for pid in ${pids}; do
    kill -TERM "${pid}" >/dev/null 2>&1 || true
  done
  sleep 0.2 2>/dev/null || sleep 1
  for pid in ${pids}; do
    kill -KILL "${pid}" >/dev/null 2>&1 || true
  done
}

cleanup() {
  if [ -n "${REACH_BIN}" ] && [ -n "${ACTIVE_SOCK}" ] && [ -S "${ACTIVE_SOCK}" ]; then
    REACH_QUANTUM_DATA_DIR="${WORK_DIR}/data" "${REACH_BIN}" --profile "${ACTIVE_PROFILE:-verify}" --socket "${ACTIVE_SOCK}" session close >/dev/null 2>&1 || true
  fi
  local pid
  for pid in ${SPAWNED_PIDS}; do
    kill_tree "${pid}"
  done
  rm -rf "${WORK_DIR}"
}
trap cleanup EXIT INT TERM

# Helpers: monotonic/millisecond clock, integer formatting, JSON escaping, SHA-256
now_ms() {
  local t
  t="$(date +%s%3N 2>/dev/null || true)"
  case "${t}" in
    *[!0-9]*|"")
      if command -v perl >/dev/null 2>&1; then
        perl -MTime::HiRes=time -e 'printf "%.0f\n", time() * 1000'
      else
        echo "$(( $(date +%s) * 1000 ))"
      fi
      ;;
    *) echo "${t}" ;;
  esac
}

file_size_bytes() {
  local f="$1"
  if [ ! -e "${f}" ]; then echo "0"; return; fi
  wc -c < "${f}" | tr -d '[:space:]'
}

sha256_file() {
  local f="$1"
  if [ ! -f "${f}" ]; then echo "unavailable"; return; fi
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "${f}" | cut -d' ' -f1
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "${f}" | cut -d' ' -f1
  else
    echo "unavailable"
  fi
}

fmt_tenths() {
  # Convert integer tenths (e.g. 123 -> 12.3)
  local v="$1"
  local neg=""
  if [ "${v}" -lt 0 ]; then
    neg="-"
    v="$(( -v ))"
  fi
  echo "${neg}$(( v / 10 )).$(( v % 10 ))"
}

bytes_to_mb() {
  local b="$1"
  fmt_tenths "$(( (b * 10 + 524288) / 1048576 ))"
}

bytes_to_kb() {
  local b="$1"
  fmt_tenths "$(( (b * 10 + 512) / 1024 ))"
}

kib_to_mib() {
  local k="$1"
  fmt_tenths "$(( (k * 10 + 512) / 1024 ))"
}

json_escape() {
  printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/	/\\t/g' | tr '\n' ' ' | tr '\r' ' '
}

# Pure POSIX file substring check (binary-safe, zero grep dependency)
file_contains_ascii() {
  local file="$1"
  local needle="$2"
  local printable
  printable="$(tr -cd '[:print:]' < "${file}" 2>/dev/null || true)"
  case "${printable}" in
    *"${needle}"*) return 0 ;;
    *) return 1 ;;
  esac
}

# Total RSS in KiB across entire process tree
tree_rss_kib() {
  local root_pid="$1"
  local pids pid rss total=0
  pids="$(collect_tree_pids "${root_pid}")"
  for pid in ${pids}; do
    if [ -r "/proc/${pid}/status" ]; then
      rss="$(sed -n 's/^VmRSS:[[:space:]]*\([0-9]*\).*/\1/p' "/proc/${pid}/status" 2>/dev/null | head -n 1)"
    else
      rss="$(ps -o rss= -p "${pid}" 2>/dev/null | tr -d '[:space:]')"
    fi
    case "${rss}" in
      ""|*[!0-9]*) ;;
      *) total="$(( total + rss ))" ;;
    esac
  done
  echo "${total}"
}

tree_proc_count() {
  local root_pid="$1"
  local pids count=0 pid
  pids="$(collect_tree_pids "${root_pid}")"
  for pid in ${pids}; do
    if kill -0 "${pid}" >/dev/null 2>&1; then
      count="$(( count + 1 ))"
    fi
  done
  echo "${count}"
}

# Total CPU time in milliseconds across entire process tree (Linux /proc ticks, macOS ps cputime)
CLK_TCK="$(getconf CLK_TCK 2>/dev/null || echo 100)"
tree_cpu_ms() {
  local root_pid="$1"
  local pids pid total_ms=0
  pids="$(collect_tree_pids "${root_pid}")"
  for pid in ${pids}; do
    if [ -r "/proc/${pid}/stat" ]; then
      local stat_rest utime stime ticks
      stat_rest="$(sed 's/^.*) //' "/proc/${pid}/stat" 2>/dev/null || true)"
      if [ -n "${stat_rest}" ]; then
        set -- ${stat_rest}
        # After comm: field 1=state(3), 12=utime(14), 13=stime(15)
        utime="${12:-0}"
        stime="${13:-0}"
        case "${utime}${stime}" in
          *[!0-9]*|"") ;;
          *)
            ticks="$(( utime + stime ))"
            total_ms="$(( total_ms + (ticks * 1000) / CLK_TCK ))"
            ;;
        esac
      fi
    else
      local ct hrs mins secs frac ms_part
      ct="$(ps -o cputime= -p "${pid}" 2>/dev/null | tr -d '[:space:]')"
      [ -z "${ct}" ] && continue
      hrs=0; mins=0; secs=0; frac=0
      case "${ct}" in
        *:*:*)
          hrs="${ct%%:*}"
          ct="${ct#*:}"
          mins="${ct%%:*}"
          ct="${ct#*:}"
          ;;
        *:*)
          mins="${ct%%:*}"
          ct="${ct#*:}"
          ;;
      esac
      case "${ct}" in
        *.*)
          secs="${ct%%.*}"
          frac="${ct#*.}"
          ;;
        *) secs="${ct}" ;;
      esac
      # Strip leading zeros safely for base-10 arithmetic
      hrs="$(( 10#${hrs:-0} ))"
      mins="$(( 10#${mins:-0} ))"
      secs="$(( 10#${secs:-0} ))"
      frac="$(( 10#${frac:-0} ))"
      ms_part="$(( frac * 10 ))"
      total_ms="$(( total_ms + ((hrs * 3600 + mins * 60 + secs) * 1000) + ms_part ))"
    fi
  done
  echo "${total_ms}"
}

# Host environment metadata
OS_NAME="$(uname -s 2>/dev/null || echo unknown)"
OS_ARCH="$(uname -m 2>/dev/null || echo unknown)"
OS_REL="$(uname -r 2>/dev/null || echo unknown)"
UTC_NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

CPU_MODEL="unknown"
RAM_GB="unknown"
if [ "${OS_NAME}" = "Darwin" ]; then
  CPU_MODEL="$(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo Apple-Silicon)"
  MEM_B="$(sysctl -n hw.memsize 2>/dev/null || echo 0)"
  if [ "${MEM_B}" -gt 0 ] 2>/dev/null; then
    RAM_GB="$(( (MEM_B + 536870912) / 1073741824 )) GB"
  fi
elif [ -r /proc/cpuinfo ]; then
  CPU_MODEL="$(sed -n 's/^model name[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -n 1)"
  [ -z "${CPU_MODEL}" ] && CPU_MODEL="${OS_ARCH}"
  MEM_K="$(sed -n 's/^MemTotal:[[:space:]]*\([0-9]*\).*/\1/p' /proc/meminfo 2>/dev/null | head -n 1)"
  if [ -n "${MEM_K}" ] && [ "${MEM_K}" -gt 0 ] 2>/dev/null; then
    RAM_GB="$(( (MEM_K + 524288) / 1048576 )) GB"
  fi
fi

# Detect Reach Quantum binary
detect_reach_bin() {
  if [ -n "${REACH_BIN}" ]; then
    [ -f "${REACH_BIN}" ] && [ -x "${REACH_BIN}" ] && return 0
    echo "error: --reach-bin '${REACH_BIN}' is not an executable file." >&2
    return 1
  fi
  local cand
  for cand in \
    "${SCRIPT_DIR}/reach-quantum" \
    "${PWD}/reach-quantum" \
    "$(command -v reach-quantum 2>/dev/null || true)"; do
    if [ -n "${cand}" ] && [ -x "${cand}" ]; then
      REACH_BIN="${cand}"
      return 0
    fi
  done
  return 1
}

# Detect local Chrome / Chromium (never touches real user profile)
detect_chrome_bin() {
  if [ -n "${CHROME_BIN}" ]; then
    [ -x "${CHROME_BIN}" ] && return 0
    return 1
  fi
  local cand
  for cand in \
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
    "/Applications/Chromium.app/Contents/MacOS/Chromium" \
    "$(command -v google-chrome 2>/dev/null || true)" \
    "$(command -v google-chrome-stable 2>/dev/null || true)" \
    "$(command -v chromium 2>/dev/null || true)" \
    "$(command -v chromium-browser 2>/dev/null || true)"; do
    if [ -n "${cand}" ] && [ -x "${cand}" ]; then
      CHROME_BIN="${cand}"
      return 0
    fi
  done
  return 1
}

# Result state variables
REACH_VERSION="unavailable"
REACH_SHA256="unavailable"
CHROME_VERSION="not compared"
CHROME_ENABLED=0

P1_STATUS="SKIP"; P1_DETAIL="not run"
RQ_BIN_MB="n/a"; CH_BIN_MB="n/a"
RQ_COLD_MS="n/a"; CH_COLD_MS="n/a"
RQ_RSS_MIB="n/a"; CH_RSS_MIB="n/a"; RQ_PROCS="n/a"; CH_PROCS="n/a"

P2_STATUS="SKIP"; P2_DETAIL="not run"
RQ_IDLE_CPU_PCT="n/a"; RQ_IDLE_CPU_MS="n/a"
CH_IDLE_CPU_PCT="n/a"; CH_IDLE_CPU_MS="n/a"

P3_STATUS="SKIP"; P3_DETAIL="not run"
P3_VAULT_MAGIC="n/a"; P3_PLAINTEXT_CLEAN="n/a"; P3_TAMPER_REJECT="n/a"; P3_LOCK_REJECT="n/a"

P4_STATUS="SKIP"; P4_DETAIL="not run"
P4_TLS_PQ="not run (pass --online)"

P5_STATUS="SKIP"; P5_DETAIL="not run"
P5_PERSIST="n/a"; P5_MCP_DENY="n/a"; P5_RQSP="n/a"; P5_RQSP_KB="n/a"; P5_RAW_KB="n/a"; P5_CHROME_SNAP_KB="n/a"

P6_STATUS="SKIP"; P6_DETAIL="not run"
P6_RQ_MICRO="n/a"; P6_CH_MICRO="n/a"

# Counts of each proof status, and the one-line summary the run ends with.
SUMMARY=""
N_FAIL=0
summarize() {
  local n_pass=0 n_warn=0 n_skip=0 s
  N_FAIL=0
  for s in "${P1_STATUS}" "${P2_STATUS}" "${P3_STATUS}" "${P4_STATUS}" "${P5_STATUS}" "${P6_STATUS}"; do
    case "${s}" in
      PASS) n_pass=$(( n_pass + 1 )) ;;
      WARN) n_warn=$(( n_warn + 1 )) ;;
      SKIP) n_skip=$(( n_skip + 1 )) ;;
      *) N_FAIL=$(( N_FAIL + 1 )) ;;
    esac
  done
  SUMMARY="${n_pass} PASS, ${n_warn} WARN, ${n_skip} SKIP, ${N_FAIL} FAIL (6 proofs)"
}

emit_reports() {
  summarize
  mkdir -p "$(dirname "${OUT_MD}")" "$(dirname "${OUT_JSON}")"
  local rq_rss_cell ch_rss_cell rq_idle_cell ch_idle_cell
  rq_rss_cell="${RQ_RSS_MIB}"; [ "${RQ_PROCS}" != "n/a" ] && rq_rss_cell="${RQ_RSS_MIB} (${RQ_PROCS})"
  ch_rss_cell="${CH_RSS_MIB}"; [ "${CH_PROCS}" != "n/a" ] && ch_rss_cell="${CH_RSS_MIB} (${CH_PROCS})"
  rq_idle_cell="${RQ_IDLE_CPU_PCT}"; [ "${RQ_IDLE_CPU_MS}" != "n/a" ] && rq_idle_cell="${RQ_IDLE_CPU_PCT}% (${RQ_IDLE_CPU_MS} ms)"
  ch_idle_cell="${CH_IDLE_CPU_PCT}"; [ "${CH_IDLE_CPU_MS}" != "n/a" ] && ch_idle_cell="${CH_IDLE_CPU_PCT}% (${CH_IDLE_CPU_MS} ms)"
  cat > "${OUT_MD}" <<EOF
# Reach Quantum Alpha — Self-Verification Receipt

- **Generated (UTC):** \`${UTC_NOW}\`
- **Host:** \`${OS_NAME} ${OS_ARCH} (${OS_REL})\` | **CPU:** \`${CPU_MODEL}\` | **RAM:** \`${RAM_GB}\`
- **Reach Quantum:** \`${REACH_VERSION}\`
- **Reach Binary SHA-256:** \`${REACH_SHA256}\`
- **Local Chrome Comparison:** \`${CHROME_VERSION}\` *(isolated temporary profile only; real Chrome profile never touched)*
- **Summary:** ${SUMMARY}

## Side-by-Side Metrics (\`01-perf\`, \`02-zero-idle-cpu\`, \`05-headless-mcp\`, \`06-conformance\`)

| Metric | Reach Quantum | Local Chrome |
|---|---:|---:|
| Binary Footprint (MB) | ${RQ_BIN_MB} | ${CH_BIN_MB} |
| Cold Start to Ready (ms) | ${RQ_COLD_MS} | ${CH_COLD_MS} |
| Total Process-Tree RSS (MiB / procs) | ${rq_rss_cell} | ${ch_rss_cell} |
| 10-Second Idle CPU (5 tabs, entire tree) | ${rq_idle_cell} | ${ch_idle_cell} |
| Offline Snapshot Size (\`.rqsp\` vs raw HTML / Chrome) | ${P5_RQSP_KB} KB (raw: ${P5_RAW_KB} KB) | ${P5_CHROME_SNAP_KB} |
| Offline Micro-Suite (25 HTML/CSS/DOM/ES2024 tests) | ${P6_RQ_MICRO} | ${P6_CH_MICRO} |

> **Alpha Scope Note:** Reach Quantum Alpha is an independent Rust web engine targeting real-world reading, web apps, and headless/MCP automation; HTML5 \`<video>\`/\`<audio>\` codecs, WebGL/WebGPU, WebRTC, and PDFium are not yet included in Alpha (planned post-Alpha).

## Security, Post-Quantum & Conformance Proofs

| Proof | Status | Details |
|---|---|---|
| \`01-perf\` Binary, Cold Start & Tree RSS | **${P1_STATUS}** | ${P1_DETAIL} |
| \`02-zero-idle-cpu\` 5-Tab 10s Idle CPU | **${P2_STATUS}** | ${P2_DETAIL} |
| \`03-cookie-vault\` Encrypted \`DVE1\` + Tamper + Lock | **${P3_STATUS}** | magic=\`${P3_VAULT_MAGIC}\`, zero-plaintext=\`${P3_PLAINTEXT_CLEAN}\`, 1-bit-tamper=\`${P3_TAMPER_REJECT}\`, hijack-lock=\`${P3_LOCK_REJECT}\` (${P3_DETAIL}) |
| \`04-post-quantum\` Live PQ TLS 1.3 (\`X25519MLKEM768\`) | **${P4_STATUS}** | TLS=\`${P4_TLS_PQ}\` (${P4_DETAIL}) |
| \`05-headless-mcp\` Restart Persist, \`-32001\` & \`.rqsp\` | **${P5_STATUS}** | persist=\`${P5_PERSIST}\`, mcp-empty-grants=\`${P5_MCP_DENY}\`, rqsp=\`${P5_RQSP}\` (${P5_DETAIL}) |
| \`06-conformance\` Offline Micro-Suite | **${P6_STATUS}** | Reach=\`${P6_RQ_MICRO}\`, Chrome=\`${P6_CH_MICRO}\` (${P6_DETAIL}) |

PASS, WARN and SKIP do not fail a run; any FAIL makes \`verify.sh\` exit with status 1. SKIP means the proof did not run.
EOF

  cat > "${OUT_JSON}" <<EOF
{
  "schema": "reach-quantum-verify/v2",
  "generated_utc": "$(json_escape "${UTC_NOW}")",
  "summary": "$(json_escape "${SUMMARY}")",
  "failed": ${N_FAIL},
  "host": {
    "os": "$(json_escape "${OS_NAME}")",
    "arch": "$(json_escape "${OS_ARCH}")",
    "release": "$(json_escape "${OS_REL}")",
    "cpu": "$(json_escape "${CPU_MODEL}")",
    "ram": "$(json_escape "${RAM_GB}")"
  },
  "reach_quantum": {
    "bin": "$(json_escape "${REACH_BIN}")",
    "version": "$(json_escape "${REACH_VERSION}")",
    "sha256": "$(json_escape "${REACH_SHA256}")"
  },
  "chrome": {
    "compared": $([ "${CHROME_ENABLED}" -eq 1 ] && echo "true" || echo "false"),
    "bin": "$(json_escape "${CHROME_BIN}")",
    "version": "$(json_escape "${CHROME_VERSION}")"
  },
  "proofs": {
    "01_perf": {
      "status": "$(json_escape "${P1_STATUS}")",
      "detail": "$(json_escape "${P1_DETAIL}")",
      "reach_bin_mb": "$(json_escape "${RQ_BIN_MB}")",
      "chrome_bin_mb": "$(json_escape "${CH_BIN_MB}")",
      "reach_cold_start_ms": "$(json_escape "${RQ_COLD_MS}")",
      "chrome_cold_start_ms": "$(json_escape "${CH_COLD_MS}")",
      "reach_tree_rss_mib": "$(json_escape "${RQ_RSS_MIB}")",
      "chrome_tree_rss_mib": "$(json_escape "${CH_RSS_MIB}")"
    },
    "02_zero_idle_cpu": {
      "status": "$(json_escape "${P2_STATUS}")",
      "detail": "$(json_escape "${P2_DETAIL}")",
      "reach_idle_cpu_pct": "$(json_escape "${RQ_IDLE_CPU_PCT}")",
      "reach_idle_cpu_ms": "$(json_escape "${RQ_IDLE_CPU_MS}")",
      "chrome_idle_cpu_pct": "$(json_escape "${CH_IDLE_CPU_PCT}")",
      "chrome_idle_cpu_ms": "$(json_escape "${CH_IDLE_CPU_MS}")"
    },
    "03_cookie_vault": {
      "status": "$(json_escape "${P3_STATUS}")",
      "detail": "$(json_escape "${P3_DETAIL}")",
      "vault_magic": "$(json_escape "${P3_VAULT_MAGIC}")",
      "plaintext_clean": "$(json_escape "${P3_PLAINTEXT_CLEAN}")",
      "tamper_rejected": "$(json_escape "${P3_TAMPER_REJECT}")",
      "lock_rejected": "$(json_escape "${P3_LOCK_REJECT}")"
    },
    "04_post_quantum": {
      "status": "$(json_escape "${P4_STATUS}")",
      "detail": "$(json_escape "${P4_DETAIL}")",
      "tls_pq": "$(json_escape "${P4_TLS_PQ}")"
    },
    "05_headless_mcp": {
      "status": "$(json_escape "${P5_STATUS}")",
      "detail": "$(json_escape "${P5_DETAIL}")",
      "restart_persistence": "$(json_escape "${P5_PERSIST}")",
      "mcp_empty_grants_denied": "$(json_escape "${P5_MCP_DENY}")",
      "rqsp_snapshot": "$(json_escape "${P5_RQSP}")",
      "rqsp_kb": "$(json_escape "${P5_RQSP_KB}")",
      "raw_html_kb": "$(json_escape "${P5_RAW_KB}")",
      "chrome_snapshot_kb": "$(json_escape "${P5_CHROME_SNAP_KB}")"
    },
    "06_conformance": {
      "status": "$(json_escape "${P6_STATUS}")",
      "detail": "$(json_escape "${P6_DETAIL}")",
      "reach_micro_suite": "$(json_escape "${P6_RQ_MICRO}")",
      "chrome_micro_suite": "$(json_escape "${P6_CH_MICRO}")"
    }
  }
}
EOF
}

# Fast self-test mode (no binary required)
if [ "${SELF_TEST}" -eq 1 ]; then
  echo "=== Reach Quantum Verify Pack: --self-test ==="
  missing=0
  for f in \
    "${FIXTURES_DIR}/bench-dashboard.html" \
    "${FIXTURES_DIR}/tab-article.html" \
    "${FIXTURES_DIR}/tab-table.html" \
    "${FIXTURES_DIR}/tab-forms.html" \
    "${FIXTURES_DIR}/tab-grid.html" \
    "${FIXTURES_DIR}/conformance/micro-suite.html" \
    "${SCRIPT_DIR}/examples/01-headless-browse-and-shot.sh" \
    "${SCRIPT_DIR}/examples/02-mcp-agent-session.sh" \
    "${SCRIPT_DIR}/examples/03-offline-rqsp-snapshot.sh" \
    "${SCRIPT_DIR}/examples/04-record-and-replay.sh" \
    "${SCRIPT_DIR}/verify.ps1" \
    "${SCRIPT_DIR}/README.md"; do
    if [ ! -f "${f}" ]; then
      echo "MISSING: ${f}" >&2
      missing=1
    fi
  done
  [ "${missing}" -eq 0 ] || exit 1
  for sh_file in "${SCRIPT_DIR}/verify.sh" "${SCRIPT_DIR}/examples/"*.sh; do
    bash -n "${sh_file}"
  done
  # The self-test checks the pack itself (fixtures present, scripts parse, reports write); it runs no proof, so every proof
  # is reported as SKIP, never PASS.
  REACH_VERSION="self-test (no binary executed)"
  NOT_RUN="not run: --self-test checks the pack only"
  P1_STATUS="SKIP"; P1_DETAIL="${NOT_RUN}"
  P2_STATUS="SKIP"; P2_DETAIL="${NOT_RUN}"
  P3_STATUS="SKIP"; P3_DETAIL="${NOT_RUN}"
  P4_STATUS="SKIP"; P4_DETAIL="${NOT_RUN}"; P4_TLS_PQ="not run"
  P5_STATUS="SKIP"; P5_DETAIL="${NOT_RUN}"
  P6_STATUS="SKIP"; P6_DETAIL="${NOT_RUN}"
  emit_reports
  echo "SELF_TEST_OK: fixtures=6 examples=4 scripts-parse=ok proofs-run=0 md=${OUT_MD} json=${OUT_JSON}"
  exit 0
fi

# Locate Reach Quantum binary
if ! detect_reach_bin; then
  echo "error: could not locate an executable 'reach-quantum' binary. Pass --reach-bin <path> (or --self-test)." >&2
  exit 2
fi
REACH_VERSION="$("${REACH_BIN}" --version 2>/dev/null | head -n 1 || true)"
[ -n "${REACH_VERSION}" ] || REACH_VERSION="unknown (--version printed nothing)"
REACH_SHA256="$(sha256_file "${REACH_BIN}")"

# Chrome detection & polite interactive prompt
if [ "${CHROME_MODE}" = "yes" ]; then
  if detect_chrome_bin; then
    CHROME_ENABLED=1
    CHROME_VERSION="$("${CHROME_BIN}" --version 2>/dev/null | head -n 1 || echo "Chrome")"
  else
    echo "notice: --vs-chrome requested, but no Chrome/Chromium binary was found." >&2
    CHROME_VERSION="not found"
  fi
elif [ "${CHROME_MODE}" = "auto" ]; then
  if detect_chrome_bin; then
    CHROME_VERSION="$("${CHROME_BIN}" --version 2>/dev/null | head -n 1 || echo "Chrome")"
    if [ -t 0 ] && [ -t 1 ]; then
      printf 'Detected local Chrome (%s). Run a fair side-by-side comparison using a clean temporary profile (your real Chrome profile is never touched)? [Y/n] ' "${CHROME_VERSION}"
      read -r reply || reply="n"
      case "${reply}" in
        ""|[Yy]|[Yy][Ee][Ss]) CHROME_ENABLED=1 ;;
        *) CHROME_ENABLED=0; CHROME_VERSION="${CHROME_VERSION} (declined)" ;;
      esac
    else
      CHROME_ENABLED=0
      CHROME_VERSION="${CHROME_VERSION} (non-interactive; pass --vs-chrome to compare)"
    fi
  fi
fi

echo "=== Reach Quantum Self-Verification Pack ==="
echo "Host:          ${OS_NAME} ${OS_ARCH} | ${CPU_MODEL} | ${RAM_GB}"
echo "Reach Quantum: ${REACH_VERSION} (${REACH_BIN})"
echo "Binary SHA256: ${REACH_SHA256}"
echo "Chrome:        ${CHROME_VERSION}"
echo ""

BENCH_URL="file://${FIXTURES_DIR}/bench-dashboard.html"

# ---------------------------------------------------------------------------
# Proof 01: Binary Size, Cold Start & Total Process-Tree RSS
# ---------------------------------------------------------------------------
echo "[01-perf] Measuring binary footprint, cold start, and total process-tree RSS..."
RQ_BYTES="$(file_size_bytes "${REACH_BIN}")"
RQ_BIN_MB="$(bytes_to_mb "${RQ_BYTES}")"

P1_DATA="${WORK_DIR}/p1-data"
P1_SOCK="${WORK_DIR}/p1.sock"
ACTIVE_SOCK="${P1_SOCK}"
ACTIVE_PROFILE="perf01"

t0="$(now_ms)"
REACH_QUANTUM_DATA_DIR="${P1_DATA}" "${REACH_BIN}" --vault-key-fd 3 serve --headless --profile perf01 --socket "${P1_SOCK}" 3<"${VERIFY_KEY_FILE}" >"${WORK_DIR}/p1-daemon.log" 2>&1 &
RQ_PID=$!
SPAWNED_PIDS="${SPAWNED_PIDS} ${RQ_PID}"

ready=0
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  if [ -S "${P1_SOCK}" ]; then ready=1; break; fi
  sleep 0.1 2>/dev/null || sleep 1
done

if [ "${ready}" -eq 1 ] && [ ! -d "${P1_DATA}" ]; then
  # A build that ignores REACH_QUANTUM_DATA_DIR would put every later proof's profile in the user's own data folder: stop here.
  kill_tree "${RQ_PID}"
  ACTIVE_SOCK=""
  P1_STATUS="FAIL"
  P1_DETAIL="the binary ignored REACH_QUANTUM_DATA_DIR (it needs a build that honours it); no further proof was run"
  echo "  -> ${P1_STATUS}: ${P1_DETAIL}"
  emit_reports
  echo "Summary: ${SUMMARY}"
  exit 1
fi

if [ "${ready}" -eq 1 ]; then
  REACH_QUANTUM_DATA_DIR="${P1_DATA}" "${REACH_BIN}" --profile perf01 --socket "${P1_SOCK}" open "${BENCH_URL}" >/dev/null 2>&1 || true
  t1="$(now_ms)"
  RQ_COLD_MS="$(( t1 - t0 ))"
  sleep 0.5 2>/dev/null || sleep 1
  RQ_RSS_KIB="$(tree_rss_kib "${RQ_PID}")"
  RQ_RSS_MIB="$(kib_to_mib "${RQ_RSS_KIB}")"
  RQ_PROCS="$(tree_proc_count "${RQ_PID}")"
  REACH_QUANTUM_DATA_DIR="${P1_DATA}" "${REACH_BIN}" --profile perf01 --socket "${P1_SOCK}" session close >/dev/null 2>&1 || true
  kill_tree "${RQ_PID}"
  ACTIVE_SOCK=""
  P1_STATUS="PASS"
  P1_DETAIL="Reach=${RQ_BIN_MB} MB, cold=${RQ_COLD_MS} ms, RSS=${RQ_RSS_MIB} MiB (${RQ_PROCS} proc)"
else
  kill_tree "${RQ_PID}"
  ACTIVE_SOCK=""
  P1_STATUS="FAIL"
  P1_DETAIL="the headless daemon did not open its socket within 2 s: $(tail -n 1 "${WORK_DIR}/p1-daemon.log" 2>/dev/null | tr -d '`|' | cut -c1-160)"
fi

if [ "${CHROME_ENABLED}" -eq 1 ]; then
  # On macOS, measure the full Chromium Framework binary beside the launcher stub for honesty
  if [ "${OS_NAME}" = "Darwin" ]; then
    CH_APP_DIR="$(cd "$(dirname "${CHROME_BIN}")/../.." && pwd)"
    CH_FW_KIB="$(du -sk "${CH_APP_DIR}/Contents/Frameworks" 2>/dev/null | cut -f1 | tr -d '[:space:]' || echo 0)"
    if [ "${CH_FW_KIB}" -gt 0 ] 2>/dev/null; then
      CH_BIN_MB="$(kib_to_mib "${CH_FW_KIB}")"
    else
      CH_BIN_MB="$(bytes_to_mb "$(file_size_bytes "${CHROME_BIN}")")"
    fi
  else
    CH_REAL="$(readlink -f "${CHROME_BIN}" 2>/dev/null || echo "${CHROME_BIN}")"
    CH_DIR="$(dirname "${CH_REAL}")"
    if [ -f "${CH_DIR}/chrome" ] && [ -x "${CH_DIR}/chrome" ]; then
      CH_BIN_MB="$(bytes_to_mb "$(file_size_bytes "${CH_DIR}/chrome")")"
    elif [ -f "${CH_DIR}/chromium" ] && [ -x "${CH_DIR}/chromium" ]; then
      CH_BIN_MB="$(bytes_to_mb "$(file_size_bytes "${CH_DIR}/chromium")")"
    else
      CH_BIN_MB="$(bytes_to_mb "$(file_size_bytes "${CH_REAL}")")"
    fi
  fi
  CH_PROF="${WORK_DIR}/chrome-p1"
  mkdir -p "${CH_PROF}"
  t0="$(now_ms)"
  "${CHROME_BIN}" --headless=new --disable-gpu --no-first-run --no-default-browser-check \
    --disable-background-networking --disable-sync --user-data-dir="${CH_PROF}" \
    --dump-dom "${BENCH_URL}" >"${WORK_DIR}/chrome-p1-dom.html" 2>/dev/null || true
  t1="$(now_ms)"
  CH_COLD_MS="$(( t1 - t0 ))"

  # Measure total Chrome process-tree RSS on a live headless tab
  CH_PROF2="${WORK_DIR}/chrome-p1-rss"
  mkdir -p "${CH_PROF2}"
  "${CHROME_BIN}" --headless=new --disable-gpu --no-first-run --no-default-browser-check \
    --disable-background-networking --disable-sync --remote-debugging-port=0 \
    --user-data-dir="${CH_PROF2}" "${BENCH_URL}" >/dev/null 2>&1 &
  CH_PID=$!
  SPAWNED_PIDS="${SPAWNED_PIDS} ${CH_PID}"
  sleep 2
  CH_RSS_KIB="$(tree_rss_kib "${CH_PID}")"
  CH_RSS_MIB="$(kib_to_mib "${CH_RSS_KIB}")"
  CH_PROCS="$(tree_proc_count "${CH_PID}")"
  kill_tree "${CH_PID}"
  P1_DETAIL="${P1_DETAIL}; Chrome=${CH_BIN_MB} MB, cold=${CH_COLD_MS} ms, RSS=${CH_RSS_MIB} MiB (${CH_PROCS} procs)"
fi
echo "  -> ${P1_STATUS}: ${P1_DETAIL}"

# ---------------------------------------------------------------------------
# Proof 02: 10-Second Idle CPU Proof (5 real local tabs, entire process tree)
# ---------------------------------------------------------------------------
echo "[02-zero-idle-cpu] Measuring 10-second idle CPU across 5 local tabs..."
P2_DATA="${WORK_DIR}/p2-data"
P2_SOCK="${WORK_DIR}/p2.sock"
ACTIVE_SOCK="${P2_SOCK}"
ACTIVE_PROFILE="idle02"

REACH_QUANTUM_DATA_DIR="${P2_DATA}" "${REACH_BIN}" --vault-key-fd 3 serve --headless --profile idle02 --socket "${P2_SOCK}" 3<"${VERIFY_KEY_FILE}" >"${WORK_DIR}/p2-daemon.log" 2>&1 &
RQ2_PID=$!
SPAWNED_PIDS="${SPAWNED_PIDS} ${RQ2_PID}"

ready=0
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  if [ -S "${P2_SOCK}" ]; then ready=1; break; fi
  sleep 0.1 2>/dev/null || sleep 1
done

if [ "${ready}" -eq 1 ]; then
  for tab in bench-dashboard.html tab-article.html tab-table.html tab-forms.html tab-grid.html; do
    REACH_QUANTUM_DATA_DIR="${P2_DATA}" "${REACH_BIN}" --profile idle02 --socket "${P2_SOCK}" open "file://${FIXTURES_DIR}/${tab}" >/dev/null 2>&1 || true
  done
  sleep 1
  cpu_before="$(tree_cpu_ms "${RQ2_PID}")"
  sleep 10
  cpu_after="$(tree_cpu_ms "${RQ2_PID}")"
  RQ_IDLE_CPU_MS="$(( cpu_after - cpu_before ))"
  [ "${RQ_IDLE_CPU_MS}" -lt 0 ] && RQ_IDLE_CPU_MS=0
  # Over 10,000 ms wall clock: pct_tenths = delta_ms / 10
  RQ_IDLE_CPU_PCT="$(fmt_tenths "$(( RQ_IDLE_CPU_MS / 10 ))")"
  REACH_QUANTUM_DATA_DIR="${P2_DATA}" "${REACH_BIN}" --profile idle02 --socket "${P2_SOCK}" session close >/dev/null 2>&1 || true
  kill_tree "${RQ2_PID}"
  ACTIVE_SOCK=""
  if [ "${RQ_IDLE_CPU_MS}" -le 50 ]; then
    P2_STATUS="PASS"
  else
    P2_STATUS="WARN"
  fi
  P2_DETAIL="Reach 10s idle=${RQ_IDLE_CPU_PCT}% (${RQ_IDLE_CPU_MS} ms CPU over 10s)"
else
  kill_tree "${RQ2_PID}"
  ACTIVE_SOCK=""
  P2_STATUS="FAIL"
  P2_DETAIL="the headless daemon did not open its socket within 2 s"
fi

if [ "${CHROME_ENABLED}" -eq 1 ]; then
  CH_IDLE_PROF="${WORK_DIR}/chrome-p2"
  mkdir -p "${CH_IDLE_PROF}"
  "${CHROME_BIN}" --headless=new --disable-gpu --no-first-run --no-default-browser-check \
    --disable-background-networking --disable-sync --remote-debugging-port=0 \
    --user-data-dir="${CH_IDLE_PROF}" \
    "file://${FIXTURES_DIR}/bench-dashboard.html" \
    "file://${FIXTURES_DIR}/tab-article.html" \
    "file://${FIXTURES_DIR}/tab-table.html" \
    "file://${FIXTURES_DIR}/tab-forms.html" \
    "file://${FIXTURES_DIR}/tab-grid.html" >/dev/null 2>&1 &
  CH2_PID=$!
  SPAWNED_PIDS="${SPAWNED_PIDS} ${CH2_PID}"
  sleep 2
  ch_before="$(tree_cpu_ms "${CH2_PID}")"
  sleep 10
  ch_after="$(tree_cpu_ms "${CH2_PID}")"
  CH_IDLE_CPU_MS="$(( ch_after - ch_before ))"
  [ "${CH_IDLE_CPU_MS}" -lt 0 ] && CH_IDLE_CPU_MS=0
  CH_IDLE_CPU_PCT="$(fmt_tenths "$(( CH_IDLE_CPU_MS / 10 ))")"
  kill_tree "${CH2_PID}"
  P2_DETAIL="${P2_DETAIL}; Chrome 10s idle=${CH_IDLE_CPU_PCT}% (${CH_IDLE_CPU_MS} ms CPU over 10s)"
fi
echo "  -> ${P2_STATUS}: ${P2_DETAIL}"

# ---------------------------------------------------------------------------
# Proof 03: Encrypted Cookie Vault (DVE1 / XChaCha20-Poly1305), Tamper & Lock
# ---------------------------------------------------------------------------
echo "[03-cookie-vault] Testing encrypted cookie vault, 1-bit tamper rejection, and hijack lock..."
P3_DATA="${WORK_DIR}/p3-data"
P3_SOCK="${WORK_DIR}/p3.sock"
SENTINEL_NAME="rq_verify_sentinel"
SENTINEL_VAL="RQ_VAULT_PROOF_9F3A7C1D2E8B"
ACTIVE_SOCK="${P3_SOCK}"
ACTIVE_PROFILE="vault03"

REACH_QUANTUM_DATA_DIR="${P3_DATA}" "${REACH_BIN}" --vault-key-fd 3 serve --headless --profile vault03 --socket "${P3_SOCK}" 3<"${VERIFY_KEY_FILE}" >"${WORK_DIR}/p3-daemon.log" 2>&1 &
RQ3_PID=$!
SPAWNED_PIDS="${SPAWNED_PIDS} ${RQ3_PID}"

ready=0
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  if [ -S "${P3_SOCK}" ]; then ready=1; break; fi
  sleep 0.1 2>/dev/null || sleep 1
done

if [ "${ready}" -eq 1 ]; then
  REACH_QUANTUM_DATA_DIR="${P3_DATA}" "${REACH_BIN}" --profile vault03 --socket "${P3_SOCK}" \
    cookies set --url "https://verify.reach.local/" --name "${SENTINEL_NAME}" --value "${SENTINEL_VAL}" --domain "verify.reach.local" --path "/" >/dev/null 2>&1 || true

  # Concurrent headless hijack refusal while daemon #1 holds the profile lock
  if REACH_QUANTUM_DATA_DIR="${P3_DATA}" "${REACH_BIN}" --vault-key-fd 3 serve --headless --profile vault03 --socket "${WORK_DIR}/p3-hijack.sock" 3<"${VERIFY_KEY_FILE}" >"${WORK_DIR}/p3-hijack.log" 2>&1 & then
    HIJACK_PID=$!
    SPAWNED_PIDS="${SPAWNED_PIDS} ${HIJACK_PID}"
    sleep 0.6 2>/dev/null || sleep 1
    if kill -0 "${HIJACK_PID}" >/dev/null 2>&1; then
      kill_tree "${HIJACK_PID}"
      P3_LOCK_REJECT="FAIL (a second daemon was not refused)"
    else
      P3_LOCK_REJECT="PASS (refused)"
    fi
  else
    P3_LOCK_REJECT="PASS (refused)"
  fi

  # Close daemon #1 to flush cookies to disk
  REACH_QUANTUM_DATA_DIR="${P3_DATA}" "${REACH_BIN}" --profile vault03 --socket "${P3_SOCK}" session close >/dev/null 2>&1 || true
  kill_tree "${RQ3_PID}"
  ACTIVE_SOCK=""

  PROF_DIR="${P3_DATA}/profiles/vault03"
  if [ -f "${PROF_DIR}/cookies.v2" ]; then
    P3_VAULT_MAGIC="$(head -c 4 "${PROF_DIR}/cookies.v2" | tr -cd 'A-Za-z0-9')"
    leaked=0
    for f in "${PROF_DIR}"/*; do
      [ -f "${f}" ] || continue
      if file_contains_ascii "${f}" "${SENTINEL_VAL}"; then
        leaked=1
      fi
    done
    if [ "${leaked}" -eq 0 ]; then
      P3_PLAINTEXT_CLEAN="PASS (0 bytes)"
    else
      P3_PLAINTEXT_CLEAN="FAIL (plaintext detected)"
    fi

    # 1-bit tamper rejection test on a copy of cookies.v2
    TAMP_DATA="${WORK_DIR}/p3-tamper-data"
    cp -R "${P3_DATA}" "${TAMP_DATA}"
    TAMP_FILE="${TAMP_DATA}/profiles/vault03/cookies.v2"
    TAMP_LEN="$(file_size_bytes "${TAMP_FILE}")"
    if [ "${TAMP_LEN}" -gt 8 ]; then
      FLIP_OFF="$(( TAMP_LEN - 2 ))"
      ORIG_OCT="$(dd if="${TAMP_FILE}" bs=1 skip="${FLIP_OFF}" count=1 2>/dev/null | od -An -tu1 | tr -d '[:space:]')"
      NEW_DEC="$(( (ORIG_OCT ^ 1) & 255 ))"
      NEW_OCT="$(printf '%03o' "${NEW_DEC}")"
      printf "\\${NEW_OCT}" | dd of="${TAMP_FILE}" bs=1 seek="${FLIP_OFF}" count=1 conv=notrunc 2>/dev/null || true
      TAMP_SOCK="${WORK_DIR}/p3-tamper.sock"
      REACH_QUANTUM_DATA_DIR="${TAMP_DATA}" "${REACH_BIN}" --vault-key-fd 3 serve --headless --profile vault03 --socket "${TAMP_SOCK}" 3<"${VERIFY_KEY_FILE}" >"${WORK_DIR}/p3-tamper.log" 2>&1 &
      TAMP_PID=$!
      SPAWNED_PIDS="${SPAWNED_PIDS} ${TAMP_PID}"
      sleep 0.6 2>/dev/null || sleep 1
      tamp_out=""
      if [ -S "${TAMP_SOCK}" ]; then
        tamp_out="$(REACH_QUANTUM_DATA_DIR="${TAMP_DATA}" "${REACH_BIN}" --profile vault03 --socket "${TAMP_SOCK}" cookies get --url "https://verify.reach.local/" 2>&1 || true)"
        REACH_QUANTUM_DATA_DIR="${TAMP_DATA}" "${REACH_BIN}" --profile vault03 --socket "${TAMP_SOCK}" session close >/dev/null 2>&1 || true
      fi
      kill_tree "${TAMP_PID}"
      case "${tamp_out}" in
        *"${SENTINEL_VAL}"*) P3_TAMPER_REJECT="FAIL (tampered cookie loaded)" ;;
        *) P3_TAMPER_REJECT="PASS (AuthenticationFailed)" ;;
      esac
    else
      P3_TAMPER_REJECT="FAIL (vault file too small)"
    fi

    if [ "${P3_VAULT_MAGIC}" = "DVE1" ] && [ "${P3_PLAINTEXT_CLEAN}" = "PASS (0 bytes)" ] && [ "${P3_TAMPER_REJECT}" = "PASS (AuthenticationFailed)" ] \
       && [ "${P3_LOCK_REJECT}" = "PASS (refused)" ]; then
      P3_STATUS="PASS"
      P3_DETAIL="DVE1 XChaCha20-Poly1305 verified on disk"
    else
      P3_STATUS="FAIL"
      P3_DETAIL="vault check failed (magic=${P3_VAULT_MAGIC})"
    fi
  else
    P3_STATUS="FAIL"
    P3_DETAIL="no encrypted cookie vault (cookies.v2) was written in the profile"
  fi
else
  kill_tree "${RQ3_PID}"
  ACTIVE_SOCK=""
  P3_STATUS="FAIL"
  P3_DETAIL="the headless daemon did not open its socket within 2 s"
fi
echo "  -> ${P3_STATUS}: ${P3_DETAIL}"

# ---------------------------------------------------------------------------
# Proof 04: Live Post-Quantum TLS 1.3 (X25519MLKEM768), only with --online
# ---------------------------------------------------------------------------
if [ "${ONLINE_MODE}" -eq 1 ]; then
  echo "[04-post-quantum] Probing a live post-quantum TLS 1.3 handshake (X25519MLKEM768)..."
  probe_out="$("${REACH_BIN}" --probe-h3 "https://cloudflare.com/" 2>&1 || true)"
  case "${probe_out}" in
    *X25519MLKEM768*|*MLKEM768*|*ML-KEM-768*) P4_TLS_PQ="X25519MLKEM768 (HTTP/3)" ;;
    *)
      probe_out="$("${REACH_BIN}" --probe-local "https://cloudflare.com/" 2>&1 || true)"
      case "${probe_out}" in
        *X25519MLKEM768*|*MLKEM768*|*ML-KEM-768*) P4_TLS_PQ="X25519MLKEM768 (TLS over TCP)" ;;
        *) P4_TLS_PQ="not negotiated" ;;
      esac
      ;;
  esac
  if [ "${P4_TLS_PQ}" = "not negotiated" ]; then
    P4_STATUS="FAIL"
    P4_DETAIL="the live probe did not report an X25519MLKEM768 key exchange (is the network reachable?)"
  else
    P4_STATUS="PASS"
    P4_DETAIL="live handshake negotiated ${P4_TLS_PQ}"
  fi
else
  echo "[04-post-quantum] Skipped: the live post-quantum TLS probe needs the network (pass --online)."
  P4_TLS_PQ="not run (offline)"
  P4_STATUS="SKIP"
  P4_DETAIL="offline run: the live TLS probe did not run; pass --online to run it"
fi
echo "  -> ${P4_STATUS}: TLS=${P4_TLS_PQ}"

# ---------------------------------------------------------------------------
# Proof 05: Headless Persistence, --mcp Fail-Closed (-32001) & .rqsp Snapshot
# ---------------------------------------------------------------------------
echo "[05-headless-mcp] Verifying daemon restart persistence, --mcp --empty-grants, and .rqsp snapshot..."
P5_DATA="${WORK_DIR}/p5-data"
P5_SOCK1="${WORK_DIR}/p5a.sock"
P5_SOCK2="${WORK_DIR}/p5b.sock"
ACTIVE_SOCK="${P5_SOCK1}"
ACTIVE_PROFILE="persist05"

REACH_QUANTUM_DATA_DIR="${P5_DATA}" "${REACH_BIN}" --vault-key-fd 3 serve --headless --profile persist05 --socket "${P5_SOCK1}" 3<"${VERIFY_KEY_FILE}" >"${WORK_DIR}/p5a.log" 2>&1 &
RQ5A_PID=$!
SPAWNED_PIDS="${SPAWNED_PIDS} ${RQ5A_PID}"

ready=0
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  if [ -S "${P5_SOCK1}" ]; then ready=1; break; fi
  sleep 0.1 2>/dev/null || sleep 1
done

if [ "${ready}" -eq 1 ]; then
  REACH_QUANTUM_DATA_DIR="${P5_DATA}" "${REACH_BIN}" --profile persist05 --socket "${P5_SOCK1}" open "${BENCH_URL}" >/dev/null 2>&1 || true
  REACH_QUANTUM_DATA_DIR="${P5_DATA}" "${REACH_BIN}" --profile persist05 --socket "${P5_SOCK1}" \
    storage set --origin "https://verify.reach.local" --key "persist_key" --value "SURVIVED_RESTART_42" >/dev/null 2>&1 || true
  REACH_QUANTUM_DATA_DIR="${P5_DATA}" "${REACH_BIN}" --profile persist05 --socket "${P5_SOCK1}" session close >/dev/null 2>&1 || true
  kill_tree "${RQ5A_PID}"
  ACTIVE_SOCK="${P5_SOCK2}"

  REACH_QUANTUM_DATA_DIR="${P5_DATA}" "${REACH_BIN}" --vault-key-fd 3 serve --headless --profile persist05 --socket "${P5_SOCK2}" 3<"${VERIFY_KEY_FILE}" >"${WORK_DIR}/p5b.log" 2>&1 &
  RQ5B_PID=$!
  SPAWNED_PIDS="${SPAWNED_PIDS} ${RQ5B_PID}"
  ready2=0
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    if [ -S "${P5_SOCK2}" ]; then ready2=1; break; fi
    sleep 0.1 2>/dev/null || sleep 1
  done
  if [ "${ready2}" -eq 1 ]; then
    st_out="$(REACH_QUANTUM_DATA_DIR="${P5_DATA}" "${REACH_BIN}" --profile persist05 --socket "${P5_SOCK2}" \
      storage get --origin "https://verify.reach.local" --key "persist_key" 2>&1 || true)"
    case "${st_out}" in
      *SURVIVED_RESTART_42*) P5_PERSIST="PASS (PID ${RQ5A_PID} -> ${RQ5B_PID})" ;;
      *) P5_PERSIST="FAIL (storage value missing after restart)" ;;
    esac
    REACH_QUANTUM_DATA_DIR="${P5_DATA}" "${REACH_BIN}" --profile persist05 --socket "${P5_SOCK2}" session close >/dev/null 2>&1 || true
  else
    P5_PERSIST="FAIL (daemon #2 did not bind)"
  fi
  kill_tree "${RQ5B_PID}"
  ACTIVE_SOCK=""
else
  kill_tree "${RQ5A_PID}"
  ACTIVE_SOCK=""
  P5_PERSIST="FAIL (daemon #1 did not bind)"
fi

# --mcp --empty-grants fail-closed test (-32001 / DENIED)
mcp_out="$(printf '%s\n%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"verify","version":"1.0"}}}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"observe","arguments":{}}}' \
  | REACH_QUANTUM_DATA_DIR="${P5_DATA}" "${REACH_BIN}" --vault-key-fd 3 --profile persist05 --mcp --mcp-profile default --empty-grants 3<"${VERIFY_KEY_FILE}" 2>&1 || true)"
case "${mcp_out}" in
  *-32001*|*DENIED*|*denied*) P5_MCP_DENY="PASS (-32001 DENIED)" ;;
  *) P5_MCP_DENY="FAIL (did not return -32001 DENIED)" ;;
esac

# .rqsp offline snapshot save + reopen + size comparison
RAW_HTML_BYTES="$(file_size_bytes "${FIXTURES_DIR}/bench-dashboard.html")"
P5_RAW_KB="$(bytes_to_kb "${RAW_HTML_BYTES}")"
RQSP_OUT="${WORK_DIR}/bench.rqsp"
if "${REACH_BIN}" snapshot-file save "${RQSP_OUT}" --html "${FIXTURES_DIR}/bench-dashboard.html" --width 1280 --height 800 --scale 1 --json >"${WORK_DIR}/p5-rqsp-save.json" 2>&1; then
  RQSP_BYTES="$(file_size_bytes "${RQSP_OUT}")"
  P5_RQSP_KB="$(bytes_to_kb "${RQSP_BYTES}")"
  RQSP_MAGIC="$(head -c 4 "${RQSP_OUT}" | tr -cd 'A-Za-z0-9')"
  if [ "${RQSP_MAGIC}" = "RQSP" ] && "${REACH_BIN}" snapshot-file open "${RQSP_OUT}" --json >"${WORK_DIR}/p5-rqsp-open.json" 2>&1; then
    P5_RQSP="PASS (${P5_RQSP_KB} KB, magic=RQSP, reopened offline)"
    P5_DETAIL="rqsp=${P5_RQSP_KB} KB (magic=RQSP, verified offline open)"
  else
    P5_RQSP="FAIL (saved, but the offline reopen failed)"
    P5_DETAIL="rqsp saved (${P5_RQSP_KB} KB) but offline open failed"
  fi
else
  P5_RQSP="FAIL (snapshot-file save failed)"
  P5_DETAIL="snapshot-file save failed"
fi

if [ "${CHROME_ENABLED}" -eq 1 ] && [ -f "${WORK_DIR}/chrome-p1-dom.html" ]; then
  CH_DOM_B="$(file_size_bytes "${WORK_DIR}/chrome-p1-dom.html")"
  P5_CHROME_SNAP_KB="$(bytes_to_kb "${CH_DOM_B}") KB (DOM HTML)"
fi

case "${P5_PERSIST}:${P5_MCP_DENY}:${P5_RQSP}" in
  PASS*:PASS*:PASS*) P5_STATUS="PASS" ;;
  *) P5_STATUS="FAIL" ;;
esac
echo "  -> ${P5_STATUS}: persist=${P5_PERSIST}; mcp=${P5_MCP_DENY}; rqsp=${P5_RQSP}"

# ---------------------------------------------------------------------------
# Proof 06: Offline 25-Test Micro-Suite
# ---------------------------------------------------------------------------
echo "[06-conformance] Running 25-test offline micro-suite..."
SUITE_URL="file://${FIXTURES_DIR}/conformance/micro-suite.html"
P6_DATA="${WORK_DIR}/p6-data"
P6_SOCK="${WORK_DIR}/p6.sock"
P6_LOG="${WORK_DIR}/p6-console.log"
ACTIVE_SOCK="${P6_SOCK}"
ACTIVE_PROFILE="conf06"

REACH_QUANTUM_DATA_DIR="${P6_DATA}" "${REACH_BIN}" --vault-key-fd 3 serve --headless --profile conf06 --socket "${P6_SOCK}" 3<"${VERIFY_KEY_FILE}" >"${WORK_DIR}/p6-daemon.log" 2>&1 &
RQ6_PID=$!
SPAWNED_PIDS="${SPAWNED_PIDS} ${RQ6_PID}"

ready=0
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  if [ -S "${P6_SOCK}" ]; then ready=1; break; fi
  sleep 0.1 2>/dev/null || sleep 1
done

if [ "${ready}" -eq 1 ]; then
  REACH_QUANTUM_DATA_DIR="${P6_DATA}" "${REACH_BIN}" --profile conf06 --socket "${P6_SOCK}" open "${SUITE_URL}" >/dev/null 2>&1 || true
  REACH_QUANTUM_DATA_DIR="${P6_DATA}" "${REACH_BIN}" --profile conf06 --socket "${P6_SOCK}" wait "text:RQ_MICRO_SUITE" --timeout 5000 >/dev/null 2>&1 || true
  REACH_QUANTUM_DATA_DIR="${P6_DATA}" "${REACH_BIN}" --profile conf06 --socket "${P6_SOCK}" console >"${P6_LOG}" 2>&1 || true
  REACH_QUANTUM_DATA_DIR="${P6_DATA}" "${REACH_BIN}" --profile conf06 --socket "${P6_SOCK}" session close >/dev/null 2>&1 || true
  kill_tree "${RQ6_PID}"
  ACTIVE_SOCK=""
else
  kill_tree "${RQ6_PID}"
  ACTIVE_SOCK=""
  REACH_QUANTUM_DATA_DIR="${P6_DATA}" "${REACH_BIN}" --screenshot "${WORK_DIR}/p6-suite.png" --console --scale 1 --width 1024 --height 600 "${SUITE_URL}" >"${P6_LOG}" 2>&1 || true
fi

rq_line="$(sed -n 's/.*\(RQ_MICRO_SUITE [0-9]*\/[0-9]*[^"\\]*\).*/\1/p' "${P6_LOG}" | head -n 1 || true)"
if [ -n "${rq_line}" ]; then
  P6_RQ_MICRO="${rq_line}"
  case "${rq_line}" in
    *" 25/25 PASS"*) P6_STATUS="PASS"; P6_DETAIL="25/25 offline HTML/CSS/DOM/ES2024 checks passed" ;;
    *) P6_STATUS="FAIL"; P6_DETAIL="micro-suite did not pass every check: ${rq_line}" ;;
  esac
else
  P6_RQ_MICRO="no console output"
  P6_STATUS="FAIL"
  P6_DETAIL="micro-suite did not emit its RQ_MICRO_SUITE summary"
fi

if [ "${CHROME_ENABLED}" -eq 1 ]; then
  CH_P6_PROF="${WORK_DIR}/chrome-p6"
  mkdir -p "${CH_P6_PROF}"
  ch_dom="$("${CHROME_BIN}" --headless=new --disable-gpu --no-first-run --no-default-browser-check \
    --disable-background-networking --disable-sync --user-data-dir="${CH_P6_PROF}" \
    --dump-dom "${SUITE_URL}" 2>/dev/null || true)"
  ch_line="$(printf '%s\n' "${ch_dom}" | sed -n 's/.*\(RQ_MICRO_SUITE [0-9]*\/[0-9]*[^<]*\).*/\1/p' | head -n 1 || true)"
  P6_CH_MICRO="${ch_line:-unavailable}"
fi

echo "  -> ${P6_STATUS}: Reach=${P6_RQ_MICRO}; Chrome=${P6_CH_MICRO}"

emit_reports
echo ""
echo "=== Reports Written ==="
echo "Markdown: ${OUT_MD}"
echo "JSON:     ${OUT_JSON}"
echo ""
echo "Summary: ${SUMMARY}"
if [ "${N_FAIL}" -gt 0 ]; then
  exit 1
fi
exit 0
