# Benchmarks, Conformance, and Local Verification

Every headline resource, idle-CPU, security, and standards-conformance figure for Reach Quantum is either directly reproducible on your own machine through the bundled verification scripts (`verify.sh` and `verify.ps1`) or measured against unfiltered upstream browser test suites (`tc39/test262` and `wpt.fyi`). The Third Eye figures in [Section 5](#5-third-eye-responsiveness-background-tabs-and-memory) were measured on our own test machines under the conditions stated there; most of them can be checked by hand on public sites, as described in [Third Eye](third-eye.md#see-it-yourself).

## 1. Resource Footprint vs. Google Chrome (Apple M4 & Linux, Full Multi-Process)

Measured on Apple M4 using `./verify.sh --vs-chrome --online` across identical local HTML5/CSS/JS fixture tabs with full OS multi-process isolation enabled (Host, Network, and isolated Content OS processes):

| Metric | Reach Quantum (Multi-PID) | Google Chrome 158 | Ratio |
| :--- | :--- | :--- | :--- |
| Application binary size | `37.3 MB` | `1,493.3 MB` | `40.0x` smaller |
| Cold startup time (multi-process) | `360 ms` | `878 ms` | `2.44x` faster |
| Total process-tree RSS (all live OS PIDs) | `117.2 MiB` (`4` processes) | `863.8 MiB` (`10` processes) | `7.4x` lower RSS |
| 10-second idle CPU (5 tabs open) | `0.0%` (`0 ms`) | Periodic background wakeups | Zero idle wakeups |

Additional verified multi-process baselines via unmodified `./verify.sh --no-chrome` / `.\verify.ps1 -NoChrome` (all `6 / 6 PASS`, `0` warnings, `0` orphan processes):
- **Linux `x86_64`:** `36.8 MB` stripped binary, **`508 ms`** cold start, **`117.4 MiB`** total RSS (`4` OS processes), **`0.0%` (`0 ms`)** 10s idle CPU.
- **Linux `arm64` (Ubuntu 22.04 `GLIBC <= 2.35`):** `33.4 MB` stripped binary, **`232 ms`** cold start, **`111.3 MiB`** total RSS (`4` OS processes), **`0.0%` (`0 ms`)** 10s idle CPU.
- **Windows `x86_64` (Windows 11):** `38.4 MB` binary, **`749 ms`** cold start, **`103.1 MiB`** total RSS (`4` OS processes), **`0.0%` (`0 ms`)** 10s idle CPU.

### Fair Comparison Methodology

When `--vs-chrome` (or `-VsChrome` on Windows) is enabled, the verification harness enforces three fairness rules:

1. **Clean isolated Chrome profile:** Chrome is launched with `--user-data-dir=<temp-dir> --no-first-run --no-default-browser-check --disable-background-networking --disable-sync`. Your personal Chrome profile, extensions, and dozens of background tabs are never touched or counted against Chrome.
2. **Complete process-tree accounting:** Both resident memory (`MiB`) and 10-second idle CPU time (`ms` and `%`) are summed across the **entire OS process tree** for each browser (parent process plus every content/renderer, GPU, network, and utility child process) after loading the exact same 5 local HTML fixture pages and waiting for load settle.
3. **Deterministic cleanup:** Cleanup traps terminate all spawned browser process trees and delete temporary profile directories on exit or `Ctrl+C`.

### Idle CPU and Laptop Battery Life Context

Browser background wakeups (timers, telemetry ticks, garbage-collection sweeps, and animated UI polling) prevent modern CPUs from entering deep package sleep states. On macOS, Apple's public *"Switch to Safari"* benchmark campaign highlights the real-world battery impact of browser efficiency, citing up to 5 extra hours of wireless 1080p video streaming battery life in Safari compared to Chrome on MacBook Air.

We do not extrapolate unmeasured video-playback hour estimates from synthetic tests. Instead, Reach Quantum enforces a strict zero-work idle invariant that you can measure directly on your hardware in 10 seconds via Proof `02-zero-idle-cpu`: when 5 open tabs are at rest with no pending network bytes, script timers, or active animations, the entire 4-process Reach Quantum tree consumes **`0.0%` (`0 ms`) CPU** with zero background wakeups alongside **`117.2 MiB`** of total RAM on Apple M4 (`103.1 MiB` on Windows `x86_64`, `111.3 MiB` on Linux `arm64`).

## 2. Running the Local Self-Verification Pack

All verification scripts are plain-text and inspectable in this repository — no `curl | sh` installer is used. Before running any binary, you can also verify independently that there are zero wrapped engines (`otool -L` on macOS, `ldd` on Linux, `dumpbin /dependents` on Windows) and zero background network phone-home (`tcpdump` / `lsof -i`).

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

- **Full-corpus unfiltered score:** **`2,074,481 / 2,275,702` subtests passed (`91.16%`)** across all **127,969** upstream WPT test files (alternative `2,212,670` denominator: **`93.75%`**).
- **Stability under adversarial edge cases:** **`0` crashes and `0` hangs** across the entire 2.27-million-subtest run.

| WPT Subtree | Reach Quantum Score | Upstream `wpt.fyi` Context |
| :--- | :--- | :--- |
| **Full WPT Corpus (127,969 tests)** | **`2,074,481 / 2,275,702` (`91.16%`)** | **`0` crashes, `0` hangs** |
| **`WebCryptoAPI`** | **`70,408 / 70,802` (`99.4%`)** | Ahead of Ladybird (`67,145`), Chrome (`55,952`), Firefox (`52,508`), and Safari (`47,878`) |
| **`wasm`** | **`191,768 / 192,213` (`99.8%`)** | Ahead of Ladybird (`191,654`) and `+3,835` subtests ahead of Safari, running 100% interpreted under `W^X` |
| **`streams` / `IndexedDB`** | **`4,906 / 5,800` (`84.6%`) / `4,887 / 5,887` (`83.0%`)** | Ahead of Ladybird on both (`4,334` and `4,516`) |
| **`cookies`** | **`82.5%`** | RFC 6265bis encrypted jar, ahead of Safari |
| **`domparsing`** | **`2,181 / 3,757` (`58.1%`)** | Ahead of Ladybird (`2,067`) and `>2.5x` Firefox (`867`) and Safari (`806`) |
| **7 Combined Security Subtrees** | **`90,867 / 101,517` (`89.51%`)** | `WebCryptoAPI`, `cookies`, `cors`, `referrer-policy` (`78.1%`), `mixed-content`, `content-security-policy`, `fetch` |

### Unmodified Speedometer 3.1 (Apple M4, Zero-JIT, Full Multi-Process)

- **Official iframe runner (`0` patches to upstream Speedometer 3.1):** **`20 / 20`** suites complete — **`20 / 20` with `0` JavaScript errors!** All-20 geometric mean **`1,457.69 ms`**, overall no-JIT score **`0.686`** (`0.6860` — **`3.5x`** faster than early alpha across common suites, running full OS multi-process isolation).
- **Encrypted `.dbc` precompiled script bytecode cache:** Delivers **`14.4x` faster warm script startup** (`3.36x` full-page reload) with `0 B` cold disk I/O and versioned ISA fingerprinting while keeping content memory strictly `W^X`.
- **Trade-off context:** Reach Quantum deliberately omits a JIT compiler to preserve strict `W^X` (`0` `RWX` pages), fast cold starts, and `7.4x` lower multi-process memory footprint. Compute-heavy tight-loop JS benchmarks run slower than multi-tier C++/assembly JITs such as V8, and ongoing zero-JIT bytecode VM and DOM-bridge optimizations continue in each alpha release.

## 4. Cryptographic Test Vector and Security Verification

Reach Quantum's pure-Rust cryptographic stack and untrusted-input parsers are verified against external standards vectors, fuzzing, and memory sanitizers:

- **C2SP / Google Project Wycheproof — `1,624 / 1,624` (`100%` PASS):** Edge-case and malleability vectors covering `Ed25519` (strict small-order and non-canonical signature rejection), `XChaCha20-Poly1305`, `ChaCha20-Poly1305`, `HKDF-SHA-256`, and `HMAC-SHA-256`.
- **NIST ACVP (Automated Cryptographic Validation Protocol) — `132 / 132` (`100%` PASS):**
  - **FIPS 203 `ML-KEM-768` (`80 / 80` PASS):** Used in `X25519MLKEM768` hybrid post-quantum TLS 1.3 and QUIC / HTTP/3.
  - **FIPS 205 `SLH-DSA-SHA2-128s` (`52 / 52` PASS):** Used in composite post-quantum `.rqlic` commercial license verification and Record & Replay intent tape seals.
- **Adversarial Fuzzing & Sanitizers:** **`11.2M+` fuzz inputs** with `0` crashes across HTML, CSS, JavaScript, image, font, SVG, and DOBJ decoders; **`89 / 89` `cargo miri`** checks; and Linux/Apple Silicon **`ASan`/`LSan`** verification with **`0 B`** keychain leaks.

## 5. Third Eye: Responsiveness, Background Tabs, and Memory

[Third Eye](third-eye.md) is the part of Reach Quantum that keeps the browser window in charge of the pages. Each before-and-after pair below compares Reach Quantum with and without the Third Eye change, on the same machine and the same pages. None of these rows is a comparison with another browser.

| Outcome | Result | Measured (machine and conditions) |
| :--- | :--- | :--- |
| A busy page never freezes the window <!-- launch-trim TE1 w4/w5 --> | Scrolling the page and its inner panels, selecting, copying and clicking all work while the page's script is stuck; the selection answers in about `25 ms` during a 5-second page freeze | Test page running a 5-second script; time from pointer movement to the updated selection on screen <!-- CONFIRM machine --> |
| Your input goes first <!-- launch-trim TE2 w4 --> | First keypress registered in `0.23 s` instead of `7.2 s` | github.com, key pressed as soon as the page first appeared, while it was still loading scripts <!-- CONFIRM machine --> |
| Background tabs cost almost nothing <!-- launch-trim TE3 w3/w4 --> | Hidden CNN and BBC tabs: `92%` → `3%` of a CPU over 60 seconds; hidden tabs capped to a small share of the CPU, or frozen at zero, on macOS, Windows and Linux | cnn.com and bbc.com loaded, then hidden; CPU of those tabs over the next 60 seconds <!-- CONFIRM machine --> |
| The window stays smooth under load <!-- launch-trim TE4 w4 --> | Worst browser stall before a click: about `45 ms` → about `7 ms` | Apple silicon MacBook Air, 40 busy background tabs |
| Hidden tabs shrink <!-- launch-trim TE5 w4 --> | Hidden CNN tab: about `165 MB` → about `35 MB`; restored when you switch back | cnn.com loaded, then hidden; memory of the tab's process <!-- CONFIRM machine --> |
| Stop works on a runaway page <!-- launch-trim TE6 w4 --> | Stop halts the page's scripts; the page stays readable | Test page whose script never ends |
| Idle costs nothing <!-- launch-trim TE7 w2/w3 --> | A still page does no work: `0.0%` (`0 ms`) CPU | Proof `02-zero-idle-cpu`, five tabs at rest, 10 seconds (Section 1) |
| Scripts compile on spare cores <!-- launch-trim TE9 w4 --> | Microsoft sign-in, first visit: `4.8 s` of page-thread CPU instead of `7.5 s` | login.live.com, first visit with an empty profile <!-- CONFIRM machine and core count --> |
| Post-quantum badge <!-- launch-trim TE8 w4 --> | Shown when the page was loaded with `X25519MLKEM768` (for example Cloudflare and Wikipedia); not shown otherwise | cloudflare.com and wikipedia.org, and sites without a post-quantum key exchange |

### Receipts

Each row above has a measurement receipt kept by Kall Innovations: the build, the machine, the pages, the method and the raw timings. The receipts record numbers only; they keep no copies of the pages measured.

1. **Busy page, selection during a freeze:** a 5-second script on a test page; selection latency read while the script ran and with the page idle. <!-- CONFIRM date, machine -->
2. **First keypress on GitHub:** a key sent as soon as github.com first appeared; arrival time at the page, with and without the change. <!-- CONFIRM date, machine -->
3. **Hidden CNN and BBC tabs:** CPU of the hidden tabs over 60 seconds, with and without the change; the zero-CPU state checked on macOS, Windows and Linux. <!-- CONFIRM date, machine -->
4. **40 busy background tabs:** the longest browser stall before each click, with and without the change, on an Apple silicon MacBook Air. <!-- CONFIRM date -->
5. **Hidden CNN tab memory:** memory of the tab's process before and after hiding it, alternating runs with and without the change. <!-- CONFIRM date, machine, run count -->
6. **Stop on a runaway page:** a script that never ends, then Stop; the page checked for further script work and for readability. <!-- CONFIRM date -->
7. **Idle:** proof `02-zero-idle-cpu` in Section 1, which you can run yourself.
8. **Background script compiling:** page-thread CPU on a first visit to Microsoft sign-in, with and without spare-core compiling. <!-- CONFIRM date, machine, cores -->
9. **Post-quantum badge:** the badge checked against the key exchange each site used. <!-- CONFIRM date, machine -->
