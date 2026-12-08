# Benchmarks, Conformance, and Local Verification

Every headline resource, idle-CPU, security, and standards-conformance figure for Reach Quantum is either directly reproducible on your own machine through the bundled verification scripts (`verify.sh` and `verify.ps1`) or measured against unfiltered upstream browser test suites (`tc39/test262` and `wpt.fyi`).

## 1. Resource Footprint vs. Google Chrome (Apple M4)

Measured on Apple M4 using `./verify.sh --vs-chrome` across identical local HTML5/CSS/JS fixture tabs:

| Metric | Reach Quantum | Google Chrome 158 | Ratio |
| :--- | :--- | :--- | :--- |
| Application binary size | `36.3 MB` | `1,493.3 MB` | `41.1x` smaller |
| Cold startup time | `222 ms` | `451 ms` | `2.03x` faster |
| Single-tab RSS (JS dashboard active) | `31.4 MiB` | Multi-process baseline | Low cold footprint |
| 5-tab total process-tree RSS | `43.0 MiB` | `861.2 MiB` (10 processes) | `20.0x` lower RSS |
| 10-second idle CPU (5 tabs open) | `0.0%` (`0 ms`) | Periodic background wakeups | Zero idle wakeups |

### Fair Comparison Methodology

When `--vs-chrome` (or `-VsChrome` on Windows) is enabled, the verification harness enforces three fairness rules:

1. **Clean isolated Chrome profile:** Chrome is launched with `--user-data-dir=<temp-dir> --no-first-run --no-default-browser-check --disable-background-networking --disable-sync`. Your personal Chrome profile, extensions, and dozens of background tabs are never touched or counted against Chrome.
2. **Complete process-tree accounting:** Both resident memory (`MiB`) and 10-second idle CPU time (`ms` and `%`) are summed across the **entire OS process tree** for each browser (parent process plus every content/renderer, GPU, network, and utility child process) after loading the exact same 5 local HTML fixture pages and waiting for load settle.
3. **Deterministic cleanup:** Cleanup traps terminate all spawned browser process trees and delete temporary profile directories on exit or `Ctrl+C`.

### Idle CPU and Laptop Battery Life Context

Browser background wakeups (timers, telemetry ticks, garbage-collection sweeps, and animated UI polling) prevent modern CPUs from entering deep package sleep states. On macOS, Apple's public *"Switch to Safari"* benchmark campaign highlights the real-world battery impact of browser efficiency, citing up to 5 extra hours of wireless 1080p video streaming battery life in Safari compared to Chrome on MacBook Air.

We do not extrapolate unmeasured video-playback hour estimates from synthetic tests. Instead, Reach Quantum enforces a strict zero-work idle invariant that you can measure directly on your hardware in 10 seconds via Proof `02-zero-idle-cpu`: when 5 open tabs are at rest with no pending network bytes, script timers, or active animations, the entire Reach Quantum process tree consumes **`0.0%` (`0 ms`) CPU** with zero background wakeups alongside **`43.0 MiB`** of total RAM on Apple M4.

## 2. Running the Local Self-Verification Pack

### macOS and Linux

```bash
./verify.sh --reach-bin /path/to/reach-quantum --vs-chrome --online \
  --out verification-receipt.md --json verification-report.json
```

### Windows 10 and 11 (PowerShell)

```powershell
.\verify.ps1 -ReachBin C:\path\to\reach-quantum.exe -VsChrome -Online `
  -Out verification-receipt.md -Json verification-report.json
```

### What the 6 Automated Proofs Test

| Proof ID | Verification Scope |
| :--- | :--- |
| `01-perf` | Measures on-disk application size (`MB`), cold start to first rendered page (`ms`), and full process-tree RSS (`MiB`) on `fixtures/bench-dashboard.html`. |
| `02-zero-idle-cpu` | Opens 5 local HTML tabs (`bench-dashboard`, `tab-article`, `tab-forms`, `tab-grid`, `tab-table`), waits for settle, and samples OS process-tree CPU time across a 10-second idle window (side-by-side against Chrome when `--vs-chrome` is passed). |
| `03-cookie-vault` | Stores a sentinel cookie, verifies `cookies.v2` carries `DVE1` (`XChaCha20-Poly1305`) magic and `0` plaintext sentinel bytes on disk, flips 1 bit of ciphertext to confirm deterministic authentication rejection, and verifies concurrent profile lock refusal. |
| `04-post-quantum` | With `--online`, performs a live TLS 1.3 / HTTP/3 hybrid post-quantum (`X25519MLKEM768`) handshake probe and verifies composite (`Ed25519` + `SLH-DSA-SHA2-128s`) signature support. |
| `05-headless-mcp` | Verifies open tabs and `localStorage` survive a full headless daemon restart, confirms `--mcp --empty-grants` fails closed with JSON-RPC `-32001 DENIED`, and round-trips a `<100 KB` SHA-256-verified `.rqsp` offline snapshot with `0 B` network access. |
| `06-conformance` | Executes a 25-assertion offline HTML5, CSS3, DOM, ES2024, and Import-Map micro-suite (`fixtures/conformance/micro-suite.html`) in under 5 seconds. |

### `verify.sh` / `verify.ps1` Flags

- `--reach-bin <path>` / `-ReachBin <path>`: Path to the `reach-quantum` executable.
- `--vs-chrome` / `-VsChrome`: Run side-by-side comparison against local Chrome/Chromium non-interactively.
- `--no-chrome` / `-NoChrome`: Skip Chrome comparison (recommended for headless CI runners).
- `--chrome-bin <path>` / `-ChromeBin <path>`: Explicit Chrome or Chromium executable path.
- `--online` / `-Online`: Enable the live `X25519MLKEM768` post-quantum TLS probe.
- `--out <file.md>` / `--json <file.json>`: Write Markdown and JSON verification receipts.
- `--self-test` / `-SelfTest`: Validate pack fixtures and report generators without a browser binary.

## 3. Unfiltered Standards Conformance

Many experimental engines report pass rates over curated subsets of specifications. Every conformance number below uses the **full, unfiltered upstream denominator**.

### Official ECMAScript Conformance (`tc39/test262`)

- **Unfiltered score:** **`52,988 / 53,795` (`98.50%`)** executed in Reach Quantum's zero-JIT Rust bytecode VM.
- **Reference full-suite comparisons:** Firefox (SpiderMonkey) ~`97.7%`, Chrome (V8) ~`97.2%`, Safari (JavaScriptCore) ~`97.0%`.
- **Exact accounting of all `807` non-passing tests:**
  1. **`615` intentional security refusals (`SharedArrayBuffer` and `Atomics`):** Disabled by policy to eliminate shared-memory high-resolution side-channel timers. Across the `53,180` applicable tests, Reach Quantum passes **`99.64%`**.
  2. **`112` unfinalized `staging/` tests:** Draft proposals not yet part of the finalized ECMAScript specification.
  3. **`80` genuine specification gaps:** Remaining edge cases across finalized ECMAScript, ECMA-402 (`Intl`), and AnnexB tests, yielding a **`99.85%`** pass rate across finalized applicable specifications.

### Official Web Platform Tests (`wpt.fyi` Full Corpus)

- **Full-corpus unfiltered score:** **`2,071,317 / 2,275,702` subtests passed (`91.02%`)** across all **127,969** upstream WPT test files.
- **Stability under adversarial edge cases:** **`0` hangs** across the entire 2.27-million-subtest run (`1` offscreen-canvas worker crash on `2d.gradient.interpolate.zerosize.strokeText.worker.html`).

| WPT Subtree | Reach Quantum Score | Upstream `wpt.fyi` Context |
| :--- | :--- | :--- |
| **Full WPT Corpus (127,969 tests)** | **`2,071,317 / 2,275,702` (`91.02%`)** | `0` hangs (`1` offscreen-canvas worker crash) |
| **`WebCryptoAPI`** | **`70,407 / 70,802` (`99.4%`)** | Ahead of Ladybird (`67,145`), Chrome (`55,952`), Firefox (`52,508`), and Safari (`47,878`) |
| **`wasm`** | **`191,608 / 192,213` (`99.7%`)** | `+3,675` subtests ahead of Safari, running 100% interpreted under `W^X` |
| **`cookies`** | **`82.8%`** | RFC 6265bis encrypted jar, ahead of Safari |
| **`domparsing`** | **`2,181 / 3,757` (`58.1%`)** | Ahead of Ladybird (`2,067`) and `>2.5x` Firefox (`867`) and Safari (`806`) |
| **7 Combined Security Subtrees** | **`90,090 / 101,517` (`88.74%`)** | `WebCryptoAPI`, `cookies`, `cors`, `referrer-policy`, `mixed-content`, `content-security-policy`, `fetch` |

### Unmodified Speedometer 3.1 (Apple M4, Zero-JIT)

- **Official iframe runner (`0` patches to upstream Speedometer 3.1):** **`16 / 20`** suites complete (**`15 / 20`** with `0` JavaScript errors; `1,395.4 ms` 15-suite geometric mean, no-JIT score **`0.72`** — `3.12x` faster than early alpha).
- **Trade-off context:** Reach Quantum deliberately omits a JIT compiler to preserve strict `W^X` (`0` `RWX` pages), `222 ms` cold startup, and `20.0x` lower memory footprint. Compute-heavy tight-loop JS benchmarks run slower than multi-tier C++/assembly JITs such as V8, and ongoing zero-JIT bytecode VM and DOM-bridge optimizations continue in each alpha release.

## 4. Cryptographic Test Vector and Security Verification

Reach Quantum's clean-room cryptographic primitives and untrusted-input parsers are verified against external standards vectors, fuzzing, and memory sanitizers:

- **C2SP / Google Project Wycheproof — `1,624 / 1,624` (`100%` PASS):** Edge-case and malleability vectors covering `Ed25519` (strict small-order and non-canonical signature rejection), `XChaCha20-Poly1305`, `ChaCha20-Poly1305`, `HKDF-SHA-256`, and `HMAC-SHA-256`.
- **NIST ACVP (Automated Cryptographic Validation Protocol) — `132 / 132` (`100%` PASS):**
  - **FIPS 203 `ML-KEM-768` (`80 / 80` PASS):** Used in `X25519MLKEM768` hybrid post-quantum TLS 1.3 and QUIC / HTTP/3.
  - **FIPS 205 `SLH-DSA-SHA2-128s` (`52 / 52` PASS):** Used in composite post-quantum `.rqlic` commercial license verification and Record & Replay intent tape seals.
- **Adversarial Fuzzing & Sanitizers:** **`11.2M+` fuzz inputs** with `0` crashes across HTML, CSS, JavaScript, image, font, SVG, and DOBJ decoders; **`89 / 89` `cargo miri`** checks; and Linux/Apple Silicon **`ASan`/`LSan`** verification with **`0 B`** keychain leaks.
