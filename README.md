# Reach Quantum (Public Alpha)

> **Alpha 1 Security & Evaluation Note:** Public Alpha 1 is a closed-source engineering preview and has not yet undergone an independent third-party security audit. **Do not use Alpha 1 for online banking or primary accounts.** We do not ask for blind trust and we do not ship `curl | sh` installers: download the release archives and `SHA256SUMS.txt` directly from [Releases](../../releases) *(macOS builds are signed with Kall Innovations' Apple Developer ID and notarized by Apple; Windows Alpha 1 builds are not yet code-signed, so SmartScreen may warn on first run)*, run inside a disposable VM or container if you prefer, inspect the plain-text [`verify.sh`](./verify.sh) / [`verify.ps1`](./verify.ps1) scripts yourself, and verify with `otool -L` / `ldd` and `tcpdump` / `lsof` that there are zero wrapped browser engines and **zero telemetry, analytics, or network phone-home**.

Reach Quantum™ is a free, closed-source independent web browser written in Rust by **Kall Innovations, LLC** (Austin, TX). It is not a fork or wrapper around Chromium/Blink, WebKit, or Gecko; it contains zero GPL or LGPL code and zero MPL-licensed engine code (only Mozilla's standard MPL-2.0 Public Suffix List and CA root data tables are bundled, along with permissive Rust crates and MIT/BSD-licensed components documented in full in [`THIRD-PARTY-NOTICES.txt`](./THIRD-PARTY-NOTICES.txt)).

Kall Innovations needed a browser engine that met strict security, memory and architectural standards, so we built one from scratch in Rust. That let us rethink what a daily-driver web browser can be: practical on real websites, with memory-safe zero-JIT security, post-quantum cryptography, process containment, better tab handling and built-in automation for AI agents and scripts. Several upcoming capabilities remain unannounced, and core elements of the technology are patent pending.

### What Sets Reach Quantum Apart

- **Third Eye.** People like to say the web browser is the new operating system. If that's true, we thought ours
  deserved a real kernel. As it happens, we had one lying around in the basement: a modern, priority-based,
  preemptive multitasking kernel, written in Rust. So we adapted it to our browser and called it Third Eye. What that
  gives you: a busy page never takes the window down with it, so you can still scroll, select, copy and click, and
  tabs you are not looking at cost next to nothing. What you notice is [below](#third-eye-what-you-notice); the
  measured outcomes, and how to see them yourself, are in [`docs/third-eye.md`](./docs/third-eye.md).
- **Isolation by component.** Page content, networking and the browser window each run in their own process, with a separate content process for each tab and each cross-origin frame. On macOS, Windows and Linux, every page-content and network process runs inside the operating system's own sandbox: Seatbelt on macOS, an AppContainer with no capabilities on Windows (networking runs at low integrity), and seccomp on Linux, with Landlock where the kernel has it. The browser window's own process is not sandboxed. Measured on release builds, 2026-12-10.
- **An engine with no operating system inside it.** 95 of our 108 crates are `#![no_std]`: they use no operating-system library at all. Only the thin platform shell that opens the window and talks to the operating system uses one. That means the page engine cannot open a file, a socket or a clock by itself; every one of those goes through the shell. It also means the same engine code runs on every platform, and a new platform needs a new shell, not a new engine. Measured 2026-12-10.
- **We own the stack.** We wrote, or own and maintain in our tree, the engine end to end: DOM, CSS, style, inline layout, painting, the JavaScript and WebAssembly engines, TLS, QUIC and HTTP/3, image and video decoding, and font rasterising. Some of it began as open-source projects that we now carry in our tree with our changes, under their licences; [`THIRD-PARTY-NOTICES.txt`](./THIRD-PARTY-NOTICES.txt) lists each one. Third-party code provides the window-system and GPU API layers, cryptographic primitives and certificate checks. Counting only the crates that ship in the browser: on macOS, 104 of our own, 44 carried in our tree with our changes, and 152 third-party packages; on Windows, 103, 44 and 154; on Linux, 102, 45 and 172 (counted 2026-12-10).
- **The least unsafe code we can manage.** Every page-engine crate we wrote, the JavaScript and WebAssembly engines and the QUIC/HTTP/3 stack is compiled with `#![forbid(unsafe_code)]` (75 of our 108 crates). The unsafe code that remains in our own crates (about 2,600 uses, in 29 crates) sits in memory management, SIMD, threads, and the operating-system, window and GPU glue. The open-source parts we carry in our tree for HTML tokenizing (`html5ever`), layout (`taffy`) and text shaping (`rustybuzz`), and the third-party `tiny-skia` rasteriser, are `no_std` but contain some unsafe code. Measured 2026-12-10.
- **Post-quantum security by default.** Every HTTPS and WebSocket connection offers the post-quantum hybrid key exchange `X25519MLKEM768` first, from one TLS stack in our tree, and HTTP/3 offers it first too. A site that does not support it gets a classical key exchange, and the address bar's post-quantum badge shows you which one the page you are looking at got.
- **Idle costs nothing.** A still page uses no processor. With five tabs open at rest, every Reach Quantum process together used `0.0%` CPU (`0 ms`) over 10 seconds, measured on Windows 11 and Ubuntu 24.04, 2026-12-06. A page that animates or runs timers does use the processor; see [Current Limitations](#current-limitations).
- **Every desktop.** macOS, Windows and Linux (Wayland and X11), with iOS and Android coming.

These come from how the engine was built, not from features added on top of an existing one.

### Third Eye: What You Notice

A page can be slow. It should not take the window, or your other tabs, down with it. What you get:

- **A busy page never freezes the window.** While a page's own script is stuck, you can still scroll the page and the panels inside it, select and copy text, and click. The selection answers in about `25 ms`, even during a 5-second page freeze.
- **Your input goes first.** On a large, script-heavy sample page, the first keypress registered in `0.23 s` instead of `7.2 s` while the page was still loading scripts.
- **Background tabs cost almost nothing.** Two hidden tabs of busy sample news pages went from `92%` to `3%` of a CPU core over 60 seconds. Hidden tabs are capped to a small share of the CPU, and after 5 minutes frozen at zero, on macOS, Windows and Linux.
- **The window stays smooth under load.** With 40 busy background tabs, the browser's worst stall before a click fell from about `45 ms` to about `7 ms` (Apple silicon MacBook Air).
- **Hidden tabs shrink.** After five minutes hidden, a heavy sample news page drops from about `165 MB` to about `35 MB`, and comes back when you switch to it.
- **Stop works on a runaway page.** When a page stops answering for 10 seconds, a notice offers **Stop script**, then **Close tab**. Stop script halts the page's scripts and leaves the page readable.
- **Idle costs nothing.** A still page does no work.
- **Scripts compile in the background on spare cores.** A script-heavy sample sign-in page spent `4.8 s` of page-thread CPU on its first visit instead of `7.5 s`.
- **A post-quantum badge.** The address bar shows when the page you are looking at was loaded over a post-quantum key exchange (`X25519MLKEM768`), and not when it was not.

Each before-and-after pair compares Reach Quantum with and without that Third Eye change, on the same machine and pages; none is a comparison with another browser. Other browsers also slow down background tabs and give your input priority. Our difference is that the window keeps working (scroll, select, copy, click) while the page itself is stuck, and that background tabs go to zero, not just slower, on every desktop OS. How each number was measured, how to try it yourself on public sites, and the limits are in [`docs/third-eye.md`](./docs/third-eye.md).

### Why an Independent Rust Browser Matters

According to Microsoft Security Response Center (MSRC) and Chromium security telemetry, roughly 70% of browser vulnerabilities are C and C++ memory-safety bugs (such as use-after-free, buffer overflows, and type confusion). Add JavaScript and WebAssembly JIT (just-in-time) compiler bugs and untrusted GPU shader compiler bugs, and those categories account for roughly 80% or more of serious browser exploits used in the wild.

Reach Quantum is built to remove most of those vulnerability classes by architecture rather than chasing them patch by patch:

- **`#![no_std]` and `#![forbid(unsafe_code)]` core engine in OS-isolated processes:** On desktop (macOS, Linux, Windows), Reach Quantum separates authority across **3 OS process roles**: the **Host process** (UI chrome + fixed-function Metal/Vulkan/Direct3D GPU compositor + vault keys), a dedicated **`--role network`** process, and isolated per-tab / per-cross-origin-`<iframe>` **`--role content`** processes. Our iOS build, which is coming, is designed for Apple's **4-process BrowserEngineKit** split (`Host`, `BENetworkingProcess`, `BERenderingProcess`, `BEWebContentProcess`). Processes communicate exclusively over **DOBJ format** (Reach Quantum's compact, schema-verified binary IPC protocol). Our own crates for the page engine (HTML, CSS, style, layout, painting and the DOM), **Reach Script™** (our Rust JavaScript engine), the WebAssembly runtime, the QUIC/HTTP/3 transport, the DOBJ IPC layer, the image decoders and the font rasteriser are built **`#![no_std]`** and **`#![forbid(unsafe_code)]`**. Open-source projects we carry in our tree with our changes (`html5ever` for HTML tokenizing, `taffy` for layout, `rustybuzz` for text shaping) are `#![no_std]` but contain some unsafe code, as does the third-party `tiny-skia` rasteriser used for SVG. Third-party crates such as `wgpu`, `winit` and `RustCrypto` provide the window, GPU and cryptographic layers; every component is listed in [`THIRD-PARTY-NOTICES.txt`](./THIRD-PARTY-NOTICES.txt). Zero C or C++ content decoders run in content processes.
- **Zero JIT runtime code generation (`W^X` / Always NX):** Memory pages in content processes can be writable or executable, never both (`W^X`, write-xor-execute, keeping data memory permanently non-executable). JavaScript and WebAssembly on Reach Quantum™ execute through fast bytecode and structured interpreters rather than generating machine code at runtime, and the OS kernel blocks any attempt to mark writable memory as executable. No untrusted WebGL or WebGPU shaders are compiled on host GPU drivers.
- **Post-quantum cryptography verified against Wycheproof and NIST ACVP:** Encrypted web traffic intercepted today can be recorded and decrypted later as quantum computing advances (the "harvest-now, decrypt-later" threat). Reach Quantum protects live browsing by default with hybrid post-quantum TLS 1.3 and HTTP/3 over QUIC using **`X25519MLKEM768`** (combining classical elliptic-curve key exchange with NIST FIPS 203 ML-KEM-768 lattice cryptography), encrypts local profile data at rest with `XChaCha20-Poly1305` keyed through your OS keychain, and signs/verifies both offline `.rqlic` licenses and recorded automation tapes with composite `Ed25519` + NIST FIPS 205 `SLH-DSA-SHA2-128s` hash-based signatures. Our pure-Rust cryptographic stack (built over `RustCrypto` and pure-Rust PQ implementations) passes **`1,624 / 1,624`** **C2SP / Google Project Wycheproof** edge-case vectors and **`132 / 132`** official **NIST ACVP** post-quantum vectors (`80 / 80` FIPS 203 `ML-KEM-768` + `52 / 52` FIPS 205 `SLH-DSA-SHA2-128s`), backed by **`11.2M+` fuzz inputs**, **`89 / 89` `cargo miri`** checks, and **`0 B` `ASan`/`LSan`** sanitizer leaks.
- **Standards conformance on unfiltered suites:** Without JIT compilation or inherited C++ engine code (JavaScript runs on **Reach Script**, our `#![no_std]` `#![forbid(unsafe_code)]` JavaScript engine, also releasing separately as a standalone embeddable JS engine): across the full 127,969-test `wpt.fyi` Web Platform Tests corpus, Reach Quantum passes **`91.16%` (`2,074,481 / 2,275,702`)** unfiltered (**`0` crashes, `0` hangs**), scoring **`99.4%` on `WebCryptoAPI`** (ahead of Chrome, Firefox, Safari, and Ladybird) and beating Safari and Ladybird on **`wasm` (`99.8%`)**, plus beating Safari on **`cookies` (`82.5%`)** and Ladybird on **`streams` (`84.6%`)**, **`IndexedDB` (`83.0%`)**, and **`service-workers`**. On unmodified Speedometer 3.1 (Apple M4, full multi-process), Reach Quantum completes **`20 / 20` suites with `0` JavaScript errors** at a no-JIT score of **`0.686`** (`1,458 ms` geometric mean, up `3.5x` from early alpha), paired with an encrypted `.dbc` bytecode cache delivering `14.4x` faster warm script startup while preserving zero `RWX` JIT memory.
- **Offline-capable Service Workers and PWAs with zero idle cost:** Reach Quantum includes full `#![no_std]` `#![forbid(unsafe_code)]` **Service Workers** with persistent encrypted registration storage, Cache Storage offline request interception, per-origin third-party storage partitioning, and isolated Fork Tab / Private Window workers. When idle, Service Workers automatically shut down and return `100%` of their memory grant (`0` live workers, `0 B` resident worker heap, `0.0%` idle CPU), waking on demand when a controlled navigation or `fetch()` arrives.
- **Small binary and 0.0% idle CPU:** The Alpha 1 release binary is **`42.3 MB`** on Windows `x86_64`, **`40.3 MB`** stripped on Linux `x86_64` and **`41.1 MB`** on macOS (Apple silicon), and with five tabs open at rest every Reach Quantum process together uses **`0.0%` (`0 ms`) CPU** over 10 seconds (measured on Windows 11 and Ubuntu 24.04, 2026-12-06). For users, that means cooler laptops and longer battery life; for enterprises, cloud fleets and OEMs, it means a small footprint and clean commercial licensing (full third-party notices in [`THIRD-PARTY-NOTICES.txt`](./THIRD-PARTY-NOTICES.txt)).
- **Hardware-accelerated interface ("Midnight Glass™"):** We designed the user interface alongside the engine. Rendered 100% on the GPU (Metal on macOS and iOS, Vulkan on Linux, Direct3D and Vulkan on Windows), **Midnight Glass™** (and its automatic **Daylight** light theme) replaces top-of-screen tab clutter with a centered floating glass Swoop Rail™ at the foot of the viewport and full-title hanging tabs beneath it. Tabs expand into two spatial overviews: an **Arc** view (the Fan) where upright tab pills ride an inward-curving arc beside a live page preview and real per-tab CPU/RAM badges (`0.0% CPU · 1.8 MiB`), and a **Card** view (the Deck) organizing tab groups into side-by-side window card cascades. Any live tab can also be forked (`Cmd/Ctrl+Shift+F`) into an isolated cookie and cache branch in one keystroke.
- **Potential first production non-WebKit engine on iOS:** Every production browser on iOS today, including Chrome, Firefox, and Edge, still runs on Apple's WebKit; neither Blink nor Gecko has shipped a production non-WebKit engine on iOS despite the EU Digital Markets Act (DMA) and Japan's Mobile Software Competition Act (MSCA). Our iOS build, which is coming, is designed for Apple's four-process **iOS BrowserEngineKit** model and needs zero JIT entitlements. We are preparing it for Apple entitlement review (targeting Japan first, then the EU); if approved, Reach Quantum could become the first production non-WebKit browser engine on iOS.

There is much more work to do. This is a Public Alpha, and we're sure there are many more bugs to find and improvements to make. Download builds on the [Releases](../../releases) page; if you hit a broken site, rendering glitch, or crash, please file a report in [GitHub Issues](../../issues/new/choose) using the provided issue templates.

![Reach Quantum in Midnight Glass on desktop: a sample article page loaded over a post-quantum key exchange, with the PQ badge in the address bar, the floating Swoop Rail, hanging tabs and the scroll fader on the window edge](./docs/assets/midnight-glass-desktop.png)

<p align="center">
  <img src="./docs/assets/pq-badge.png" width="440" alt="The address bar on a sample page loaded over the post-quantum key exchange X25519MLKEM768: the PQ badge is shown" /><br />
  <img src="./docs/assets/pq-badge-absent.png" width="440" alt="The address bar on a sample page loaded over a classical key exchange: no PQ badge" /><br />
  <sub>The address bar's post-quantum badge: shown on a page loaded over <code>X25519MLKEM768</code> (top), absent on a page loaded over a classical key exchange (bottom).</sub>
</p>

### Documentation

This repository distributes Public Alpha evaluation releases ([Releases](../../releases)), issue tracking ([Issues](../../issues)), [`LICENSE.txt`](./LICENSE.txt), [`SECURITY.md`](./SECURITY.md), [`THIRD-PARTY-NOTICES.txt`](./THIRD-PARTY-NOTICES.txt), and detailed technical guides:

- [**Third Eye**](./docs/third-eye.md): What you notice when a page is busy, what background tabs cost, how to see it yourself on public sites, the measured numbers, and the limits.
- [**MCP Automation Guide**](./docs/mcp-automation.md): Native `--mcp` server setup, `default` (6-tool) and `extended` tool profiles, `--read-only` and `--empty-grants` admission gates, and nonce-fenced prompt-injection defense.
- [**Headless Daemon and Persistence CLI**](./docs/headless-cli.md): Persistent `serve --headless` sessions, profile encryption, tab/navigation/action subcommands, cookies, storage, and masked PNG screenshots.
- [**Deterministic Record and Replay**](./docs/record-and-replay.md): Recording semantic browser intents, source-level password redaction, and fail-closed composite post-quantum (`Ed25519` + `SLH-DSA-SHA2-128s`) signed replay verification.
- [**Offline Single-File Snapshots (`.rqsp`)**](./docs/offline-snapshots.md): Saving and reopening `<100 KB` SHA-256-verified DOBJ page snapshots with zero network access and zero HTML re-parsing.
- [**Security Architecture**](./docs/security-architecture.md): Multi-process privilege separation (3 process roles on desktop; the coming iOS build's BrowserEngineKit design), OS kernel sandboxes, `W^X` enforcement, `CORB`, post-quantum TLS 1.3, and 100% encrypted profile storage.
- [**Benchmarks and Self-Verification**](./docs/benchmarks.md): Reproducing the size and idle-CPU measurements, WPT methodology, cryptographic test vectors, and the Third Eye measurements and receipts.

---

## Headless Daemon and Native MCP Automation

AI agent and CLI automation are built directly into the `reach-quantum` binary. No WebDriver wrapper, external browser controller, or injected extension is needed:

- **Native MCP server (`--mcp`):** Any client supporting **MCP** (Model Context Protocol, the open JSON-RPC standard used by Claude Desktop, Cursor, and custom AI agents to call local tools) can launch `reach-quantum --mcp` directly over standard input/output (`stdio`). Choose `--mcp-profile default` for a compact 6-tool surface (`start`, `end`, `navigate`, `act`, `observe`, `extract`) or `--mcp-profile extended` for the full 24-tool inspection and interaction suite.
- **Browser-enforced agent containment (`--read-only` and `--empty-grants`):** Every CLI, daemon, and MCP request passes through a single capability admission gate inside the browser. Passing `--read-only` restricts an AI agent at admission to non-mutating inspection of the pages already open in its profile (blocking navigation, clicks, form submissions, script evaluation, and cookie/storage writes), while `--empty-grants` starts in a fail-closed deny-all state (`-32001 DENIED`). All page-derived text returned to an agent is wrapped in per-call 64-bit cryptographic nonce fences (`<<<UNTRUSTED_PAGE_CONTENT_<hex16>>>>`) so hostile web pages cannot break out of data blocks into agent instructions.
- **Zero-idle persistent headless daemon (`serve --headless`):** Keeps tabs, cookies, `localStorage`, and `IndexedDB` alive across separate CLI invocations while parking on an OS condition variable at **`0.0%` CPU** between commands. Local IPC is restricted to an owner-only (`0600`) socket on macOS and Linux, or a random `127.0.0.1` port on Windows, and every request must carry a 256-bit random bearer token.
- **Per-tab isolated cookie jars (Fork Tabs):** Clone any open session tab into an isolated in-memory cookie and cache branch (`Cmd/Ctrl+Shift+F`) so parallel testing or agent workflows never pollute your primary logged-in cookies.
- **Single-file offline snapshots (`.rqsp`):** Save a rendered page into a compact, self-contained **`.rqsp`** file (Reach Quantum Snapshot Page, typically under `100 KB`, zlib-compressed and verified with SHA-256) that reopens instantly offline without re-parsing HTML/CSS or saving sprawling asset folders.
- **Post-quantum cryptographically verifiable record and replay:** Record user or agent actions into a JSON intent tape with automatic password redaction at source, sign tapes offline via `record keygen` and `record sign`, and replay workflows fail-closed using composite **`Ed25519` + NIST FIPS 205 `SLH-DSA-SHA2-128s`** signatures via `--verify-key <key.pub>`.

See [`docs/mcp-automation.md`](./docs/mcp-automation.md), [`docs/headless-cli.md`](./docs/headless-cli.md), [`docs/record-and-replay.md`](./docs/record-and-replay.md), and [`docs/offline-snapshots.md`](./docs/offline-snapshots.md) for complete references.

## Verification and Quick Start

Download release archives and `SHA256SUMS.txt` directly from [Releases](../../releases) (no `curl | sh`). On macOS, the app is signed with Kall Innovations' Apple Developer ID and notarized by Apple, so it opens normally. On Windows, Public Alpha 1 is not yet code-signed, so SmartScreen may show "Windows protected your PC" on first run; check the archive's SHA-256 against `SHA256SUMS.txt` first, then choose **More info → Run anyway**. Before running anything, you can verify directly that the binary links zero Chromium, WebKit, Gecko, V8, or Servo libraries:

```bash
# macOS: inspect dynamic library dependencies (OS frameworks only)
otool -L "/path/to/Reach Quantum.app/Contents/MacOS/Reach Quantum"

# Linux: inspect shared library dependencies (standard system libs only)
ldd /path/to/reach-quantum
```

Verify memory, 10-second idle CPU, encrypted cookie storage, post-quantum TLS, MCP fail-closed containment, and offline `.rqsp` snapshots on your own machine (existing Chrome user profiles are never touched; inspect [`verify.sh`](./verify.sh) / [`verify.ps1`](./verify.ps1) in plain text first):

```bash
# macOS and Linux
./verify.sh --reach-bin /path/to/reach-quantum --vs-chrome --online
```

```powershell
# Windows (PowerShell)
.\verify.ps1 -ReachBin C:\path\to\reach-quantum.exe -VsChrome -Online
```

Run a persistent headless CLI session:

```bash
reach-quantum --profile work session start
reach-quantum --profile work open https://example.com
reach-quantum --profile work wait load --timeout 5000
reach-quantum --profile work snapshot --displayed-only
reach-quantum --profile work act click e1@g1
reach-quantum --profile work shot --out page.png --scale 2
reach-quantum --profile work session close
```

Launch Reach Quantum as a native MCP server over `stdio`:

```bash
# Compact 6-tool profile in strict read-only inspection mode
reach-quantum --mcp --profile work --mcp-profile default --read-only

# Full 24-tool local automation profile
reach-quantum --mcp --profile work --mcp-profile extended
```

Save and reopen an offline `.rqsp` snapshot:

```bash
reach-quantum snapshot-file save article.rqsp --url https://example.com --width 1280 --height 800 --json
reach-quantum snapshot-file open article.rqsp --screenshot article.png --scale 2
```

## Standards Conformance

All conformance figures below are unfiltered upstream suite runs with zero subset cherry-picking or denominator filtering. Full methodology is documented in [`docs/benchmarks.md`](./docs/benchmarks.md).

### Reach Script as a Standalone JavaScript Engine

**Reach Script** is both the ECMAScript engine powering Reach Quantum and a standalone product from Kall Innovations releasing separately. It delivers the same pure-Rust `#![no_std]` `#![forbid(unsafe_code)]` architecture as a standalone embeddable JavaScript runtime: strict `W^X` zero-JIT execution (safe on locked-down platforms and multi-tenant sandboxes where JIT memory is prohibited), precompiled bytecode (`.dbc`) support for instant zero-parse cold starts (with ahead-of-time compilation as an option while preserving `W^X`), deterministic per-instance memory and execution budgets, zero C/C++ dependencies, and zero GPL/LGPL/MPL code. Reach Script targets cloud/edge sandboxes, plugin hosts, desktop/mobile apps, and embedded systems where V8 or SpiderMonkey are too heavy or carry unacceptable JIT attack surface. For early standalone licensing inquiries, contact `info@kallinnovations.com`.

### Web Platform Tests (`wpt.fyi` Full Corpus)

Evaluated across the complete 127,969-test `wpt.fyi` corpus: **`2,074,481 / 2,275,702` subtests passed (`91.16%` unfiltered)** with **`0` crashes and `0` hangs**.

| WPT Subtree | Reach Quantum | Reference Browser Comparisons (`wpt.fyi`) |
| :--- | :--- | :--- |
| Full WPT corpus (127,969 tests) | `2,074,481 / 2,275,702` (`91.16%`) | **`0` crashes, `0` hangs** |
| `WebCryptoAPI` | `70,408 / 70,802` (`99.4%`) | Ahead of Ladybird (`67,145`), Chrome (`55,952`), Firefox (`52,508`), and Safari (`47,878`) |
| `wasm` | `191,768 / 192,213` (`99.8%`) | Ahead of Ladybird (`191,654`) and `+3,835` subtests ahead of Safari (`187,933`) |
| `streams` / `IndexedDB` | `84.6%` / `83.0%` | Ahead of Ladybird on both (`4,906` vs `4,334`; `4,887` vs `4,516`) |
| `cookies` | `82.5%` | Ahead of Safari |
| `domparsing` | `2,181 / 3,757` (`58.1%`) | Ahead of Ladybird (`2,067`); `>2.5x` Firefox (`867`) and Safari (`806`) |
| 7 combined security subtrees | `90,867 / 101,517` (`89.51%`) | `WebCryptoAPI`, `cookies`, `cors`, `referrer-policy`, `mixed-content`, `content-security-policy`, `fetch` |

## Process Isolation and Security Architecture

Apple's iOS Lockdown Mode proved that high-risk users will give up JavaScript JIT compilation to eliminate JIT exploit chains, yet Lockdown Mode still runs tens of millions of lines of C++ WebKit DOM and layout underneath. Conversely, most from-scratch Rust browsers run inside a single unsandboxed process or introduce a custom `unsafe` JIT compiler (reopening the exact `RWX` code-generation attack surface).

Memory-safe Rust removes most spatial and temporal memory corruption (roughly 70% of browser CVEs) from the code that handles web content, with the remaining unsafe code confined and counted (see [`docs/benchmarks.md`](./docs/benchmarks.md#6-architecture-facts)), but not every logic bug (such as same-origin, CORS, redirect, or storage-partitioning flaws). That is why Reach Quantum treats all web content as hostile and pairs **`#![no_std]` + `#![forbid(unsafe_code)]`** core engine parsing and zero-JIT `W^X` execution with strict OS kernel multi-process containment (3 OS roles on desktop — Host+Compositor, Network, and per-tab/per-site Content; see [`docs/security-architecture.md`](./docs/security-architecture.md)):

- **`#![no_std]` and `#![forbid(unsafe_code)]` core engine:** Content processes execute zero C or C++ HTML, CSS, JavaScript, WebAssembly, image, font, or SVG decoders, and the Rust compiler rejects any `unsafe` block inside our own page-engine crates, the Reach Script™ VM, the WebAssembly runtime, the DOBJ IPC codecs, the image decoders and the font rasteriser. The carried `html5ever`, `taffy` and `rustybuzz` and the third-party `tiny-skia` rasteriser contain some unsafe code. Platform FFI is confined strictly to thin OS windowing, GPU, and sandbox boundary shims.
- **Strict `W^X` / Always NX memory (no runtime code generation):** Under **`W^X`** (write-xor-execute, also called Always NX for non-executable data memory), no memory page is ever both writable and executable. Because JavaScript and WebAssembly run without a JIT compiler, the OS kernel permanently blocks dynamic code generation (`seccomp-bpf` `TSYNC` `PROT_EXEC` denial on Linux, **macOS Seatbelt (Apple's kernel process sandbox)** `(deny dynamic-code-generation)` on macOS, creation-time `PROHIBIT_DYNAMIC_CODE_ALWAYS_ON` on Windows; the coming iOS build requests no JIT entitlements).
- **OS kernel sandboxing in Content and Network processes:** Content processes hold no profile encryption keys and no `HttpOnly` cookies, and run under strict OS confinement: fail-closed **`seccomp-bpf` (`TSYNC`)** on Linux, with **`Landlock`** added where the kernel supports it (for both `--role content` and `--role network`), **macOS Seatbelt** on macOS, and a **zero-capability Windows AppContainer + creation-time `WIN32K_SYSTEM_CALL_DISABLE` + `ACG` + `/DELAYLOAD` GUI DLLs + Job Objects** on Windows `--role content` (and **Low Integrity Level + `Win32k` disable + `ACG`** on Windows `--role network`). The Host process, which owns the window, is not sandboxed. Measured on release builds of all three desktops, 2026-12-10.
- **Cross-origin `<iframe>` site isolation and `CORB`:** Cross-origin child frames run in separate OS content processes with host-enforced origin locks and **`CORB`** (Cross-Origin Read Blocking, which strips sensitive cross-origin responses inside the Network process before bytes ever enter a content process). A compromised third-party frame process cannot read parent DOM state, cookies, `localStorage`, `IndexedDB`, or `Cache Storage`.
- **DOBJ format inter-process messaging:** Processes exchange typed messages in **DOBJ format**, Reach Quantum's binary serialization protocol (serving a role similar to Protobuf, decoded without `unsafe` Rust code and checked on every message against a SHA-256 schema digest plus hard size and nesting caps).
- **Fixed-function GPU scene rendering:** Content processes output declarative layout boxes and display commands rather than feeding untrusted WebGL or WebGPU shaders into kernel graphics drivers.
- **Post-quantum transport and 100% encrypted profile vault:** Network connections support hybrid post-quantum TLS 1.3 and HTTP/3 over QUIC using **`X25519MLKEM768`** (combining classical X25519 elliptic-curve key exchange with NIST FIPS 203 ML-KEM-768 lattice key encapsulation to protect traffic against harvest-now, decrypt-later attacks). Your browsing data in `<profile>/` (cookies, history, bookmarks, session/workspaces, `localStorage`, `IndexedDB`, `Cache Storage`, Service Workers, settings, window geometry, and console logs) is encrypted at rest using `XChaCha20-Poly1305` authenticated encryption, keyed via macOS/iOS Keychain, Windows DPAPI, or Linux Secret Service with monotonic generation counters to detect rollback. Pages you save as `.rqsp` snapshots are integrity-checked but not encrypted, and a few housekeeping files (profile metadata, the vault salt, the daemon's address and process id) are stored plainly.

### Cryptographic and Security Test Verification

| Security / Crypto Suite | Verified Result | Scope |
| :--- | :--- | :--- |
| **C2SP / Google Project Wycheproof** | **`1,624 / 1,624` (`100%`)** | `Ed25519` (strict small-order & non-canonical rejection), `XChaCha20-Poly1305`, `ChaCha20-Poly1305`, `HKDF-SHA-256`, `HMAC-SHA-256` |
| **NIST ACVP (FIPS 203 `ML-KEM-768`)** | **`80 / 80` (`100%`)** | Official NIST keygen, encapsulation, and decapsulation post-quantum vectors |
| **NIST ACVP (FIPS 205 `SLH-DSA-SHA2-128s`)** | **`52 / 52` (`100%`)** | Official NIST stateless hash-based post-quantum signature vectors |
| **WPT 7 Combined Security Subtrees** | **`90,867 / 101,517` (`89.51%`)** | `WebCryptoAPI` (`99.4%`), `cookies` (`82.5%`), `cors`, `referrer-policy` (`78.1%`), `mixed-content`, `content-security-policy`, `fetch` |
| **Parser / Decoder Fuzzing** | **`11.2M+` inputs, `0` crashes** | Untrusted HTML, CSS, JS, image, font, SVG, and DOBJ codec surfaces |
| **Undefined-Behavior & Leak Sanitizers** | **`89 / 89` `cargo miri`**, **`0 B` `ASan`/`LSan`** | Verified on Linux and Apple Silicon (`M4`) across core unsafe FFI shims and keychain paths |

## iOS and BrowserEngineKit

Reach Quantum compiles natively for iOS, and the iOS build is coming. It is designed for Apple's four-process BrowserEngineKit model (`Host`, `BEWebContentProcess`, `BENetworkingProcess`, and `BERenderingProcess`); process isolation on iOS is not yet verified, so we make no claim for it until it is. The BrowserEngineKit build is designed to layer Rust memory safety with **`arm64e` `PAC`** (Pointer Authentication Codes, CPU cryptographic signatures on return addresses and function pointers that prevent control-flow hijacking) and A19 **`MIE` / `MTE`** (Memory Integrity Enforcement / Arm Memory Tagging Extension, hardware memory tags checked on pointer dereferences, through Apple's Enhanced Security opt-in). Because Reach Quantum uses no JIT compiler, it requests neither `MAP_JIT` nor extended-virtual-addressing entitlements.

We are preparing the iOS build for Apple BrowserEngineKit entitlement review, targeting Japan first under the Mobile Software Competition Act (MSCA) and the European Union under the Digital Markets Act (DMA).

<p align="center">
  <img src="./docs/assets/ios-jp-page.png" width="320" alt="Reach Quantum rendering Japanese Wikipedia live on iOS 27 with the bottom Midnight Glass Swoop Rail" />
</p>

### Architectural Comparison on iOS

The Reach Quantum column describes the design of the coming iOS build.

| Property | Reach Quantum (Default, iOS build coming) | Safari (Default) | Safari (Lockdown Mode) |
| :--- | :--- | :--- | :--- |
| Content process codebase | Pure Rust (`#![no_std]` `#![forbid(unsafe_code)]`; zero C/C++ content parsers) | C / C++ (WebKit, JavaScriptCore) | C / C++ (WebKit, JavaScriptCore) |
| JS and WebAssembly execution | Bytecode/structured interpreter (`W^X`, zero JIT) | Multi-tier JIT (`MAP_JIT`) | Interpreter only (JIT disabled) |
| WebAssembly support | Enabled (`99.8%` WPT, interpreted) | Enabled (JIT) | Disabled |
| Custom web fonts (`@font-face`) | Enabled (bounds-checked Rust font shaper) | Enabled | Blocked |
| Inline SVG and image decoding | Enabled (bounds-checked Rust decoders) | Platform C/C++ codecs | Restricted subset |
| Cross-origin `<iframe>` isolation | Designed for a separate content process + `CORB` (not yet verified on iOS) | WebKit site isolation | WebKit site isolation |
| Untrusted GPU shader compilation | Disabled (fixed-function scene renderer) | WebGL / WebGPU enabled | WebGL disabled |
| OS and hardware mitigations | Designed for the iOS BrowserEngineKit sandbox (not yet verified) + `arm64e` `PAC` + A19 `MIE`/`MTE` | Multi-process WebKit + `arm64e` `PAC` + A19 `MIE`/`MTE` | Multi-process WebKit + `arm64e` `PAC` + A19 `MIE`/`MTE` |

Safari's Lockdown Mode shrinks C++ and JIT attack surface by disabling WebAssembly, custom web fonts, and parts of media rendering. Reach Quantum removes JIT memory and C/C++ content decoders by default while keeping WebAssembly, `@font-face` typography, and SVG/image rendering active.

## Resource Footprint and Battery Efficiency

Measured with `./verify.sh --vs-chrome --online` (Ubuntu 24.04) and `.\verify.ps1 -VsChrome -Online` (Windows 11), Intel Core i9-9900X, 2026-12-06:

| Metric | Windows 11 `x86_64` | Ubuntu 24.04 `x86_64` |
| :--- | :--- | :--- |
| Release binary size (Alpha 1 release build, 2026-12-10) | `42.3 MB` | `40.3 MB` (stripped) |
| 10-second idle CPU (5 tabs open, every Reach Quantum process) | `0.0%` (`0 ms`) | `0.0%` (`0 ms`) |
| Profile cookies encrypted at rest (`03-cookie-vault`) | Pass | Pass |

Memory usage is bounded by explicit per-role memory grants, OS demand-paged script heaps, and digest-checked LRU font caches. When no network socket, animation frame, or script timer is due, every Reach Quantum process parks on OS kernel event notification with zero background polling.

On battery life: Apple's public *"Switch to Safari"* campaign on macOS highlights how much background browser overhead drains laptop batteries, citing up to 5 extra hours of wireless 1080p video streaming battery life in Safari compared to Chrome on MacBook Air. We have not measured battery hours and do not extrapolate them. What we have measured is the browser at rest: **`0.0%` (`0 ms`) CPU** over a 10-second idle window with 5 open tabs, on Windows 11 and Ubuntu 24.04 (2026-12-06).

## Midnight Glass Interface: Arc, Cards, and Forked Tabs

Reach Quantum's **Midnight Glass** interface (paired with an automatic **Daylight** light mode) is drawn directly as a hardware-accelerated GPU scene with zero HTML/CSS/Electron UI overhead:

- **Bottom Swoop Rail and Hanging Tabs:** Desktop and mobile windows keep the top of the viewport clear for reading, placing navigation controls and the post-quantum address bar inside a centered floating glass pill near the bottom edge with full-title ruled-curve tabs hanging cleanly below it (lifted above the OS home-indicator gesture zone on phones).
- **Arc View (The Fan):** Opening the Fan raises tabs as upright pills riding a curved arc that bows inward from the window edge (right edge on desktop, thumb-side left edge on phones). Selecting or scrolling along the arc opens a live, aspect-accurate page preview card beside the pill with real per-tab CPU and memory telemetry (`0.0% CPU · 1.8 MiB`).
- **Card Cascades (The Deck):** Opening the Deck arranges tabs by group into side-by-side window card cascades, displaying a live header rollup of total open tabs, sleeping tabs at `0.0%` CPU, and aggregate memory usage, with an instant filter bar at the foot.
- **Instant Fork Tabs (`Cmd/Ctrl+Shift+F`):** Forks any tab into an isolated sibling branch (`Fork #1`, `Fork #2`) with a deep-cloned in-memory cookie jar and private cache. Closing the forked tab drops its state in `O(1)` without touching the parent session.
- **Semantic Scroll Fader:** The viewport scroll fader straddles the window edge with zero opaque scrollbar gutter and places subtle tick marks at document headings for fast long-article navigation.

#### Desktop: Arc View (The Fan) and Card Cascades (The Deck)

![Reach Quantum desktop Arc view (the Fan): five tabs as pills on the arc, beside a preview of the selected tab with its CPU and memory badge](./docs/assets/arc-fan-desktop.png)

![Reach Quantum desktop Card view (the Deck): tabs in three groups as card cascades, each with its CPU and memory badge, under a header counting the tabs sleeping at 0.0% CPU](./docs/assets/card-deck-desktop.png)

#### Mobile: Thumb-Side Arc and Card Cascades

<table>
  <tr>
    <td align="center">
      <img src="./docs/assets/arc-fan-mobile.png" width="280" alt="Reach Quantum Mobile Arc View (The Fan)" /><br />
      <sub>Mobile Arc View (The Fan)</sub>
    </td>
    <td align="center">
      <img src="./docs/assets/card-deck-mobile.png" width="280" alt="Reach Quantum Mobile Card Cascades (The Deck)" /><br />
      <sub>Mobile Card Cascades (The Deck)</sub>
    </td>
  </tr>
</table>

## Supported Platforms

- **macOS:** Apple Silicon (`arm64`) and Intel (`x86_64`), Metal GPU backend, **macOS Seatbelt (Apple's kernel process sandbox)**.
- **Linux:** `x86_64` and `arm64`, Vulkan / Wayland / X11 backends, `seccomp-bpf` kernel sandbox, plus `Landlock` where the kernel supports it.
- **Windows:** `x86_64`, Direct3D / Vulkan backends, zero-capability Windows **AppContainer** + creation-time `WIN32K_SYSTEM_CALL_DISABLE` + `PROHIBIT_DYNAMIC_CODE_ALWAYS_ON` (ACG) + Job Objects (`--role content`), Low IL + `Win32k` disable (`--role network`).
- **iOS:** coming. Metal GPU backend; the BrowserEngineKit build is designed for `arm64e`, designed for the iOS BrowserEngineKit sandbox + `PAC` + A19 `MIE`/`MTE` (Japan MSCA and EU DMA regions pending Apple entitlement approval).
- **Android:** coming.


## Current Limitations

- **Closed-source Public Alpha (not yet independently audited):** Reach Quantum is closed-source commercial software from Kall Innovations, LLC (Austin, TX), free for personal home use and non-commercial evaluation. It has not yet undergone an independent third-party security audit; treat Alpha 1 as an engineering preview and **do not use it for banking or primary accounts**.
- **Media, WebRTC, and DRM:** `<video>`/`<audio>` codec playback, WebRTC calling, and Widevine/EME DRM are not yet enabled in Public Alpha 1.
- **No-JIT peak compute throughput:** Deliberately omitting a JIT compiler keeps content memory strictly `W^X` (`0` `RWX` pages) and cuts startup and memory dramatically, but compute-heavy JavaScript loops run slower than multi-tier C++/assembly JITs such as V8. Some complex single-page web apps (such as large webmail or enterprise office suites) still hit missing Web APIs or rendering quirks in Alpha 1.
- **What Third Eye does not do:** A page's own heavy script still runs as long as it runs; Third Eye keeps the window and your other tabs responsive around it, but anything the page itself must do in answer to you waits for that script. Hidden pages pause and catch up when you return to them. Idle costs nothing only when nothing is happening: a page that animates, plays something or runs timers uses the processor while you look at it. See the limits in [`docs/third-eye.md`](./docs/third-eye.md#limits).
- **Headless `wait load` on very heavy pages:** In this alpha, `wait load` can time out on some very heavy pages whose scripts keep them busy for a long time, and the page may refuse `eval` while it is busy. The desktop window is not affected. We are working on a fix.
- **`SharedArrayBuffer` and `Atomics`:** Disabled by design, so scripts cannot build high-resolution shared-memory timers; script clocks are rounded to 5 ms. Sites that require shared memory (for example some in-browser editors and video tools) will not work.
- **Saved snapshots leave out large images:** A `.rqsp` snapshot keeps images only up to 32 KiB each and 64 KiB in total; larger images are left out and their space stays blank. See [`docs/offline-snapshots.md`](./docs/offline-snapshots.md).
- **WebGL and WebGPU:** Omitted by design to avoid exposing host GPU shader compilers to untrusted web pages.
- **Web Push and Background Sync:** Standard Service Worker registration, `FetchEvent` interception, and offline Cache Storage PWAs are enabled in Public Alpha 1; background push notifications and periodic background sync are intentionally not enabled so idle CPU stays at `0.0%`.
- **iOS regional availability:** Under Apple's platform rules, non-WebKit iOS browser engines require BrowserEngineKit entitlement approval and are restricted to eligible jurisdictions (targeting Japan first under MSCA, followed by the EU under DMA). Desktop builds have no regional restrictions.

## Reporting Bugs and Site Compatibility Issues

Please submit bug reports, broken websites, rendering issues, and feature requests in the repository's [Issues](../../issues) section using the [provided issue templates](../../issues/new/choose). Using the templates ensures every report includes your OS, CPU architecture, build version, target URL, and reproduction steps so we can triage and fix issues quickly.

Please do not post security vulnerabilities in public Issues. Report security findings privately as described in [`SECURITY.md`](./SECURITY.md) or by emailing `info@kallinnovations.com`.

## Licensing, Intellectual Property, and Third-Party Notices

Reach Quantum™ and Reach Script™ are closed-source commercial software developed by Kall Innovations, LLC. Core engine, protocol, and interface technologies are patent pending. The **Midnight Glass™** user interface (including its Swoop Rail™, hanging-tab silhouette, Arc/Fan, Card/Deck layouts, visual assets, icons, and shaders) is copyrighted (`© 2026 Kall Innovations, LLC. All rights reserved.`) and proprietary to Kall Innovations, LLC; publishing screenshots or evaluation binaries in this repository does not grant any license to copy, clone, redistribute, or build derivative interfaces from the Midnight Glass™ design or assets.

- **Public Alpha evaluation ([`LICENSE.txt`](./LICENSE.txt)):** Free for personal home use and non-commercial evaluation. Each Public Alpha build carries a 60-day offline evaluation window checked locally on the device, against its clock and the time reported by sites you visit, with zero telemetry and no network request made for it (once an alpha build expires, simply install the latest release to continue free use, or supply a commercial `.rqlic` file). Interactive desktop GUI browsing is uncapped during the evaluation window; headless daemon (`serve --headless`) and `--mcp` sessions are capped at 50 navigations and 200 tool calls per session (`ALPHA_EVAL_CAP_REACHED`). See [`LICENSE.txt`](./LICENSE.txt) for full terms.
- **Commercial licensing (`.rqlic`) and Vulnerability Disclosure (VDP):** Use by or for a business, school, government, or other organization requires a commercial license. Offline signed `.rqlic` license files lift the evaluation expiry and headless/MCP session caps for commercial, enterprise, SaaS/automation, and OEM deployments. Each `.rqlic` file is verified offline using a composite classical + post-quantum signature combining **`Ed25519`** (classical elliptic-curve signatures) and **`SLH-DSA-SHA2-128s`** (NIST FIPS 205 stateless hash-based post-quantum signatures, whose security relies solely on SHA-256 hash resistance). For commercial licensing inquiries, contact **`info@kallinnovations.com`**; for security vulnerability reports, see [`SECURITY.md`](./SECURITY.md) or email **`info@kallinnovations.com`**.
- **Third-party notices ([`THIRD-PARTY-NOTICES.txt`](./THIRD-PARTY-NOTICES.txt)):** Reach Quantum contains zero GPL or LGPL code and zero MPL-licensed engine code (Mozilla's standard MPL-2.0 Public Suffix List and CA root data tables are bundled as data files). All third-party Rust crates, MIT/BSD-derived components, data tables, and fonts are documented in full in [`THIRD-PARTY-NOTICES.txt`](./THIRD-PARTY-NOTICES.txt), and every release carries its own matching copy inside the app.

---

*Copyright © 2026 Kall Innovations, LLC. All rights reserved. Reach Quantum™, Reach Script™, Midnight Glass™, Swoop Rail™, and Kall Innovations are trademarks of Kall Innovations, LLC.*
