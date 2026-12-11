# Benchmarks, Conformance, and Local Verification

Every headline resource, idle-CPU and security figure for Reach Quantum is either directly reproducible on your own machine through the bundled verification scripts (`verify.sh` and `verify.ps1`) or measured on our own machines as stated, and the Web Platform Tests score is scored against `wpt.fyi` data as described in Section 3. Each figure carries the machine and date it was measured on. The Third Eye figures in [Section 5](#5-third-eye-responsiveness-background-tabs-and-memory) were measured on our own test machines under the conditions stated there; most of them can be checked by hand on public sites, as described in [Third Eye](third-eye.md#see-it-yourself).

## 1. Resource Footprint and Idle CPU

Measured with `./verify.sh --vs-chrome --online` on Ubuntu 24.04.5 LTS and `.\verify.ps1 -VsChrome -Online` on Windows 11 Pro, both on an Intel Core i9-9900X, 2026-12-06 (`6 / 6 PASS` on each):

| Metric | Windows 11 `x86_64` | Ubuntu 24.04 `x86_64` |
| :--- | :--- | :--- |
| Release binary size (Alpha 1 release build, 2026-12-11) | `42.9 MB` | `40.9 MB` (stripped) |
| 10-second idle CPU (5 tabs open, every Reach Quantum process) | `0.0%` (`0 ms`) | `0.0%` (`0 ms`) |
| Profile cookies encrypted at rest (`03-cookie-vault`: `DVE1`, `0 B` plaintext, 1-bit tamper refused) | Pass | Pass |
| Leftover processes after the run | `0` | `0` |

### Fair Comparison Methodology

When `--vs-chrome` (or `-VsChrome` on Windows) is enabled, the verification harness enforces three fairness rules:

1. **Clean isolated Chrome profile:** Chrome is launched with `--user-data-dir=<temp-dir> --no-first-run --no-default-browser-check --disable-background-networking --disable-sync`. Your personal Chrome profile, extensions, and dozens of background tabs are never touched or counted against Chrome.
2. **Complete process-tree accounting:** Both resident memory (`MiB`) and 10-second idle CPU time (`ms` and `%`) are summed across the **entire OS process tree** for each browser (parent process plus every content/renderer, GPU, network, and utility child process) after loading the exact same 5 local HTML fixture pages and waiting for load settle.
3. **Deterministic cleanup:** Cleanup traps terminate all spawned browser process trees and delete temporary profile directories on exit or `Ctrl+C`.

### Idle CPU and Laptop Battery Life Context

Browser background wakeups (timers, telemetry ticks, garbage-collection sweeps, and animated UI polling) prevent modern CPUs from entering deep package sleep states.

We have not measured battery hours and do not extrapolate them. What you can measure directly on your hardware in 10 seconds is Proof `02-zero-idle-cpu`: when 5 open tabs are at rest with no pending network bytes, script timers, or active animations, every Reach Quantum process together uses **`0.0%` (`0 ms`) CPU**. A page that animates or runs timers does use the processor while it does so.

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
| `04-post-quantum` | With `--online`, performs a live TLS 1.3 / HTTP/3 hybrid post-quantum (`X25519MLKEM768`) handshake probe. |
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

The WPT score works like this: each test counts the highest number of subtests Chrome, Firefox or Safari executed for it on `wpt.fyi` (the way Apple quotes WPT results), with our passes capped at that number. Reftests and crashtests have no subtests, so they are not in this score, and legacy encoding tables make up about half of the denominator. Other browsers' passes are capped the same way.

### Official Web Platform Tests (`wpt.fyi` Full Corpus)

- **Score:** **`2,074,481 / 2,275,702` subtests passed (`91.16%`)** over the **127,969** test files of the `wpt.fyi` corpus (against a `2,212,670` denominator: **`93.75%`**).

| WPT Subtree | Reach Quantum Score | Upstream `wpt.fyi` Context |
| :--- | :--- | :--- |
| **Full WPT Corpus (127,969 tests)** | **`2,074,481 / 2,275,702` (`91.16%`)** | Denominator: the highest subtest count Chrome, Firefox or Safari executed on `wpt.fyi` |
| **`WebCryptoAPI`** | **`70,408 / 70,802` (`99.4%`)** | Ahead of Ladybird (`67,145`), Chrome (`55,952`), Firefox (`52,508`), and Safari (`47,878`) |
| **`wasm`** | **`191,768 / 192,213` (`99.8%`)** | Ahead of Ladybird (`191,654`) and `+3,835` subtests ahead of Safari, running 100% interpreted under `W^X` |
| **`streams` / `IndexedDB`** | **`4,906 / 5,800` (`84.6%`) / `4,887 / 5,887` (`83.0%`)** | Ahead of Ladybird on both (`4,334` and `4,516`) |
| **`cookies`** | **`82.5%`** | RFC 6265bis encrypted jar, ahead of Safari |
| **`domparsing`** | **`2,181 / 3,757` (`58.1%`)** | Ahead of Ladybird (`2,067`) and `>2.5x` Firefox (`867`) and Safari (`806`) |
| **7 Combined Security Subtrees** | **`90,867 / 101,517` (`89.51%`)** | `WebCryptoAPI`, `cookies`, `cors`, `referrer-policy` (`78.1%`), `mixed-content`, `content-security-policy`, `fetch` |

### Unmodified Speedometer 3.1 (Apple M4, Zero-JIT, Full Multi-Process)

- **Official iframe runner (`0` patches to upstream Speedometer 3.1):** **`20 / 20`** suites complete, all `20` with `0` JavaScript errors. All-20 geometric mean **`1,457.69 ms`**, overall no-JIT score **`0.686`** (`0.6860`, **`3.5x`** faster than early alpha across common suites, running full OS multi-process isolation).
- **Encrypted `.dbc` precompiled script bytecode cache:** Delivers **`14.4x` faster warm script startup** (`3.36x` full-page reload) with `0 B` cold disk I/O and versioned ISA fingerprinting while keeping content memory strictly `W^X`.
- **Trade-off context:** Reach Quantum deliberately omits a JIT compiler to preserve strict `W^X` (`0` `RWX` pages). Compute-heavy tight-loop JS benchmarks run slower than multi-tier C++/assembly JITs such as V8, and ongoing zero-JIT bytecode VM and DOM-bridge optimizations continue in each alpha release.

## 4. Cryptographic Test Vector and Security Verification

Reach Quantum's pure-Rust cryptographic stack and untrusted-input parsers are verified against external standards vectors, fuzzing, and memory sanitizers:

- **C2SP / Google Project Wycheproof — `1,624 / 1,624` (`100%` PASS):** Edge-case and malleability vectors covering `Ed25519` (strict small-order and non-canonical signature rejection), `XChaCha20-Poly1305`, `ChaCha20-Poly1305`, `HKDF-SHA-256`, and `HMAC-SHA-256`.
- **NIST ACVP (Automated Cryptographic Validation Protocol) — `132 / 132` (`100%` PASS):**
  - **FIPS 203 `ML-KEM-768` (`80 / 80` PASS):** Used in `X25519MLKEM768` hybrid post-quantum TLS 1.3 and QUIC / HTTP/3.
  - **FIPS 205 `SLH-DSA-SHA2-128s` (`52 / 52` PASS):** Used in composite post-quantum `.rqlic` commercial license verification and Record & Replay intent tape seals.
- **Adversarial Fuzzing & Sanitizers:** **`11.2M+` fuzz inputs** with `0` crashes across the HTML, CSS, JavaScript, image and SVG decoders, the HTTP, TLS, QUIC and WebSocket parsers, and the signature and encrypted-profile formats; **`89 / 89` `cargo miri`** checks; and Linux/Apple Silicon **`ASan`/`LSan`** verification with **`0 B`** keychain leaks.

## 5. Third Eye: Responsiveness, Background Tabs, and Memory

[Third Eye](third-eye.md) is the kernel that keeps the browser window in charge of the pages. Each before-and-after pair below compares Reach Quantum with and without the Third Eye change, on the same machine and the same pages. None of these rows is a comparison with another browser.

| Outcome | Result | Measured on |
| :--- | :--- | :--- |
| A busy page never freezes the window | Scrolling the page and its inner panels, selecting, copying and clicking all work while the page's script is stuck; the selection answers in about `25 ms` during a 5-second page freeze | A Linux server, 2026-12-10 |
| Your input goes first | First keypress on a large, script-heavy sample page registered in `0.23 s` instead of `7.2 s` | A Linux server under load, 2026-12-10 |
| Background tabs cost almost nothing | Two hidden tabs of busy sample news pages together: `92%` → `3%` of a CPU core over 60 seconds; a frozen tab uses no CPU on macOS, Windows and Linux | A Linux server under load, 2026-12-09; the frozen state on a MacBook Air, a Windows 11 laptop and a Linux server, 2026-12-09 and 2026-12-10 |
| The window stays smooth under load | Worst browser stall before a click with 40 busy background tabs: about `45 ms` → about `7 ms` | An Apple silicon MacBook Air, 2026-12-10 |
| Hidden tabs shrink | A heavy sample news page hidden for 5 minutes: about `165 MB` → about `35 MB`; restored when you switch back | A Linux server, 2026-12-09 |
| Stop works on a runaway page | After 10 seconds without an answer, the notice offers Stop script, then Close tab; Stop script halts the page's scripts and the page stays readable | Tested 2026-12-09 |
| Idle costs nothing | A still page does no work: `0.0%` (`0 ms`) CPU | Windows 11 and Ubuntu 24.04, Intel Core i9-9900X, 2026-12-06 (Section 1) |
| Scripts compile on spare cores | A script-heavy sample sign-in page, first visit: `4.8 s` of page-thread CPU instead of `7.5 s` | A Linux server under load, 2026-12-10 |
| Post-quantum badge | Shown when the page was loaded with `X25519MLKEM768`; not shown otherwise (checked on sample pages served with and without it) | A MacBook Air, 2026-12-10 |

### Receipts

Each row above has a measurement receipt kept by Kall Innovations: the build, the machine, the pages, the method and the raw timings. The receipts record numbers only; they keep no copies of the pages measured.

1. **Busy page, selection during a freeze** (a Linux server, 2026-12-10): the 5-second script on the [busy page](../examples/busy.html); time from pointer movement to the updated selection on screen while the script ran, best of three runs.
2. **First keypress on a script-heavy page** (a Linux server under load, 2026-12-10): release builds, a large live sample page; a key sent as soon as the page first appeared; time until the page received it, two runs with and two without the change.
3. **Two hidden news tabs** (a Linux server under load, 2026-12-09): release builds, two busy live sample news pages; CPU of the two hidden tabs together over 60 seconds, three runs with and three without the change. The frozen state reads zero CPU on a MacBook Air (2026-12-09), a Windows 11 laptop (2026-12-10) and a Linux server (2026-12-09).
4. **40 busy background tabs** (an Apple silicon MacBook Air, 2026-12-10): the longest browser stall before each click, five runs with and five without the change.
5. **Hidden tab memory** (a Linux server, 2026-12-09): a heavy live sample news page; memory of the tab's process before it was hidden and after it was frozen, five runs alternating with and without the freeze; for the measurement the 5-minute wait before freezing was shortened to 5 seconds.
6. **Stop on a runaway page** (2026-12-09): a script that never ends, then Stop script; the page checked for further script work, and for scrolling, selection and links.
7. **Idle** (Windows 11 and Ubuntu 24.04, 2026-12-06): proof `02-zero-idle-cpu` in Section 1, which you can run yourself.
8. **Background script compiling** (a Linux server under load, 2026-12-10): page-thread CPU on a first visit to a script-heavy live sample sign-in page with a fresh profile, until the page was first idle; median of three runs with and three without spare-core compiling.
9. **Post-quantum badge** (a MacBook Air, 2026-12-10): the badge checked on four sites, and the key exchange confirmed with an independent OpenSSL client on three of them.

## 6. Architecture Facts

These describe the code, not a measurement of speed. Each was counted on 2026-12-10 from the source of the browser binary and its full dependency tree.

| Fact | Count |
| :--- | :--- |
| Crates of our own in the browser, all platforms together | `108` |
| Our crates built `#![no_std]` (without Rust's standard library, the layer that talks to the operating system) | `95` of `108`; `5` more are `no_std` in some builds; the rest are the desktop shell and platform glue |
| Our crates compiled with `#![forbid(unsafe_code)]` | `75` of `108`, including every page-engine crate we wrote, the JavaScript and WebAssembly engines, the QUIC/HTTP/3 stack, the image decoders and the font rasteriser |
| Carried and third-party engine parts that contain unsafe code | `html5ever` (HTML tokenizing), `taffy` (layout) and `rustybuzz` (text shaping), carried in our tree with our changes, and the third-party `tiny-skia` rasteriser; all are `no_std` |
| `unsafe` in our own crates | about `2,600` uses, in `29` crates: memory management, SIMD, threads, and the operating-system, window and GPU glue |
| Crates that ship in the browser, by desktop (runtime only; no build-time or macro crates) | macOS: `104` ours, `44` carried in our tree with our changes, `152` third-party packages. Windows: `103`, `44`, `154`. Linux: `102`, `45`, `172` |
| What the third-party packages do | window-system bindings (AppKit, Win32, Wayland, X11), the GPU API layer (`wgpu`), cryptographic primitives (RustCrypto), certificate path checks (`rustls-webpki`), audio output, SVG rasterising and small utilities |
| Open-source projects we carry in our tree with our changes | listed one by one in [`THIRD-PARTY-NOTICES.txt`](../THIRD-PARTY-NOTICES.txt) |
