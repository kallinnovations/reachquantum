# Reach Quantum (Public Alpha)

> **Alpha 1 Security & Evaluation Note:** Public Alpha 1 is a closed-source engineering preview and has not yet undergone an independent third-party security audit. **Do not use Alpha 1 for online banking or primary accounts.** We do not ask for blind trust and we do not ship `curl | sh` installers: download the release archives and `SHA256SUMS.txt` directly from [Releases](../../releases) *(macOS builds are signed with Kall Innovations' Apple Developer ID and notarized by Apple; Windows Alpha 1 builds are not yet code-signed, so SmartScreen may warn on first run)*, run inside a disposable VM or container if you prefer, inspect the plain-text [`verify.sh`](./verify.sh) / [`verify.ps1`](./verify.ps1) scripts yourself, and verify with `otool -L` / `ldd` and `tcpdump` / `lsof` that there are zero wrapped browser engines and **zero telemetry, analytics, or network phone-home**.

Reach Quantum™ is a free, closed-source independent web browser written in Rust by **Kall Innovations, LLC** (Austin, TX). It is not a fork or wrapper around Chromium/Blink, WebKit, or Gecko; it contains zero GPL or LGPL code and zero MPL-licensed engine code (only Mozilla's standard MPL-2.0 Public Suffix List and CA root data tables are bundled, along with permissive Rust crates and MIT/BSD-licensed components documented in full in [`THIRD-PARTY-NOTICES.txt`](./THIRD-PARTY-NOTICES.txt)).

Kall Innovations needed a browser engine that met strict security, memory and architectural standards, so we built our own in Rust. That let us rethink what a daily-driver web browser can be: practical on real websites, with memory-safe zero-JIT security, post-quantum cryptography, process containment, better tab handling and built-in automation for AI agents and scripts. Several upcoming capabilities remain unannounced, and core elements of the technology are patent pending.

### Why an Independent Rust Browser Matters

According to Microsoft Security Response Center (MSRC) and Chromium security telemetry, roughly 70% of browser vulnerabilities are C and C++ memory-safety bugs (such as use-after-free, buffer overflows, and type confusion). Add JavaScript and WebAssembly JIT (just-in-time) compiler bugs and untrusted GPU shader compiler bugs, and those categories account for roughly 80% or more of serious browser exploits used in the wild.

Reach Quantum is built to remove most of those vulnerability classes by architecture rather than chasing them patch by patch: a page engine, JavaScript engine and WebAssembly runtime written in memory-safe Rust with `#![forbid(unsafe_code)]`; no JIT, so no memory page in a content process is ever both writable and executable (`W^X`); every page-content and network process inside the operating system's own sandbox, with a separate process for each tab and each cross-origin frame; and no untrusted WebGL or WebGPU shaders handed to the GPU driver. How each layer works is in [Security Architecture](./docs/security-architecture.md); how each number was measured is in [Benchmarks](./docs/benchmarks.md).

Starting from a clean architecture also lets Reach Quantum do things that browsers built on older engines cannot easily replicate. Automation for AI agents is built into the browser itself rather than bolted on: a native MCP server and a headless daemon in the same binary, one capability gate that every agent request passes, page text fenced so a hostile page cannot pose as instructions to the agent, and actions that can be recorded, signed and replayed. It is also the foundation for AI capabilities we have not announced yet. See [Automation for AI Agents and Scripts](#automation-for-ai-agents-and-scripts).

![Reach Quantum in Midnight Glass on desktop: a sample article page loaded over a post-quantum key exchange, with the PQ badge in the address bar, the floating Swoop Rail, hanging tabs and the scroll fader on the window edge](./docs/assets/midnight-glass-desktop.png)

### What Sets Reach Quantum Apart

- **Third Eye.** People like to say the web browser is the new operating system. If that's true, we thought ours
  deserved a real kernel. As it happens, we had one lying around in the basement: a modern, priority-based,
  preemptive multitasking kernel, written in Rust. So we adapted it to our browser and called it Third Eye. What that
  gives you: a busy page never takes the window down with it, so you can still scroll, select, copy and click, and
  tabs you are not looking at cost next to nothing. What you notice, the
  measured outcomes, how to see them yourself and what comes next are in [`docs/third-eye.md`](./docs/third-eye.md).
- **Isolation by component.** Page content, networking and the browser window each run in their own process, with a separate content process for each tab and each cross-origin frame. On macOS, Windows and Linux, every page-content and network process runs inside the operating system's own sandbox: Seatbelt on macOS, a Less Privileged AppContainer (LPAC) with no capabilities on Windows (networking runs at low integrity), and seccomp on Linux, with Landlock where the kernel has it. The browser window's own process is not sandboxed. Measured on release builds, 2026-12-10.
- **An engine that doesn't depend on the operating system.** 95 of our 108 crates are `#![no_std]`: they are built without Rust's standard library, which is the layer that talks to the operating system. Only the thin platform shell that opens the window and talks to the operating system uses it. Together with `#![forbid(unsafe_code)]`, this means the page engine cannot open a file, a socket or a clock by itself; every one of those goes through the shell. It also means the same engine code runs on every platform, and a new platform needs a new shell, not a new engine. Measured 2026-12-10.
- **We own the stack.** We wrote, or own and maintain in our tree, the engine end to end: DOM, CSS, style, inline layout, painting, the JavaScript and WebAssembly engines, TLS, QUIC and HTTP/3, image and video decoding, and font rasterising. Some of it began as open-source projects that we now carry in our tree with our changes, under their licences; [`THIRD-PARTY-NOTICES.txt`](./THIRD-PARTY-NOTICES.txt) lists each one. Third-party code provides the window-system and GPU API layers, cryptographic primitives and certificate checks. Counting only the crates that ship in the browser: on macOS, 104 of our own, 44 carried in our tree with our changes, and 152 third-party packages; on Windows, 103, 44 and 154; on Linux, 102, 45 and 172 (counted 2026-12-10).
- **The least unsafe code we can manage.** Every page-engine crate we wrote, the JavaScript and WebAssembly engines and the QUIC/HTTP/3 stack is compiled with `#![forbid(unsafe_code)]` (75 of our 108 crates). The unsafe code that remains in our own crates (about 2,600 uses, in 29 crates) sits in memory management, SIMD, threads, and the operating-system, window and GPU glue. The open-source parts we carry in our tree for HTML tokenizing (`html5ever`), layout (`taffy`) and text shaping (`rustybuzz`), and the third-party `tiny-skia` rasteriser, are `no_std` but contain some unsafe code. Measured 2026-12-10.
- **Post-quantum security by default.** Every HTTPS and WebSocket connection offers the post-quantum hybrid key exchange `X25519MLKEM768` first, from one TLS stack in our tree, and HTTP/3 offers it first too. A site that does not support it gets a classical key exchange, and the address bar's post-quantum badge shows you which one the page you are looking at got.
- **Idle costs nothing.** A still page uses no processor. With five tabs open at rest, every Reach Quantum process together used `0.0%` CPU (`0 ms`) over 10 seconds, measured on Windows 11 and Ubuntu 24.04, 2026-12-06. A page that animates or runs timers does use the processor; see [Current Limitations](#current-limitations).
- **Every desktop.** macOS, Windows and Linux (Wayland and X11).
- **Designed for iOS.** Every browser on iPhone today runs on Apple's WebKit. Reach Quantum brings its own engine: our iOS build is designed for Apple's BrowserEngineKit, with page content, networking and drawing in separate sandboxed processes, as Apple requires; that isolation is not yet verified on iOS. Where Apple's rules allow other engines, in Japan under the Mobile Software Competition Act and in the European Union under the Digital Markets Act, we plan to offer it if Apple approves the BrowserEngineKit entitlement. See [iOS](./docs/ios.md).

These come from how the engine was built, not from features added on top of an existing one.

There is much more work to do. This is a Public Alpha, and we're sure there are many more bugs to find and improvements to make. Download builds on the [Releases](../../releases) page; if you hit a broken site, rendering glitch, or crash, please file a report in [GitHub Issues](../../issues/new/choose) using the provided issue templates.

### Documentation

This repository distributes Public Alpha evaluation releases ([Releases](../../releases)), issue tracking ([Issues](../../issues)), [`LICENSE.txt`](./LICENSE.txt), [`SECURITY.md`](./SECURITY.md), [`THIRD-PARTY-NOTICES.txt`](./THIRD-PARTY-NOTICES.txt), and detailed guides:

- [**Third Eye**](./docs/third-eye.md): what you notice when a page is busy, what background tabs cost, how to see it yourself, the measured numbers, the limits and what comes next.
- [**Security Architecture**](./docs/security-architecture.md): the process roles on desktop and the coming iOS build's design, the operating-system sandboxes, `W^X`, `CORB`, post-quantum TLS and the encrypted profile vault.
- [**Benchmarks and Self-Verification**](./docs/benchmarks.md): size and idle CPU, Web Platform Tests and Speedometer methodology, cryptographic test vectors, architecture counts, and the Third Eye measurements.
- [**Midnight Glass**](./docs/midnight-glass.md): the Swoop Rail, hanging tabs, the Fan and the Deck, fork tabs, the scroll fader and the post-quantum badge.
- [**iOS**](./docs/ios.md): the BrowserEngineKit build, the planned rollout in Japan and the EU, and a comparison with Safari and Lockdown Mode.
- [**MCP Automation Guide**](./docs/mcp-automation.md): the native `--mcp` server, its tool profiles, and the `--read-only` and `--empty-grants` admission gates.
- [**Headless Daemon and CLI**](./docs/headless-cli.md): persistent `serve --headless` sessions, tab, navigation and action commands, cookies, storage and screenshots.
- [**Record and Replay**](./docs/record-and-replay.md): recording browser actions with passwords redacted at source, and signed replay.
- [**Offline Snapshots (`.rqsp`)**](./docs/offline-snapshots.md): saving a page into one small file that reopens offline.

---

## Automation for AI Agents and Scripts

Automation is built into the `reach-quantum` binary itself; no WebDriver, external controller or extension is needed. `reach-quantum --mcp` is a native MCP server over `stdio` for any MCP client, with a compact 6-tool profile or a full 24-tool one. Every request, from MCP, the CLI or the headless daemon, passes one capability gate inside the browser: `--read-only` limits an agent to inspecting pages already open, `--empty-grants` starts with nothing allowed, and page text returned to an agent is fenced so a hostile page cannot pose as instructions. `serve --headless` keeps tabs, cookies and storage alive between CLI commands, and uses no CPU while waiting once its pages are still. Actions can be recorded, signed and replayed, and any page can be saved as an offline `.rqsp` snapshot. Details: [MCP](./docs/mcp-automation.md), [headless CLI](./docs/headless-cli.md), [record and replay](./docs/record-and-replay.md), [snapshots](./docs/offline-snapshots.md).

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

## Real-Site Compatibility in Alpha 1

Conformance suites are only half the story, so before this release we loaded more than 60 of the most-visited news, shopping, reference and web-app sites in the desktop window on macOS (Apple silicon and Intel), Windows and Linux, scrolled each one to the bottom, and fixed what we found:

- **Scrolling:** pages that size themselves to the window scroll all the way down, and a site's consent or sign-in dialog locks scrolling underneath it and leaves you where you were when it closes.
- **Pictures:** pictures no longer turn grey or vanish while a page redraws or as you scroll, and very large pictures are decoded at the size they are shown, which saves memory on every platform.
- **Scripts:** Brotli-compressed scripts run, and every script the browser cannot run names its reason in the page console.
- **Speed on heavy pages:** cookie and storage calls from a page answer at once, scripts are compiled while they download and kept for your next visit, and style recalculation on pages with thousands of CSS variables does a fraction of the work it did.
- **Frames:** embedded cross-site frames paint within seconds and exchange messages with their page. Some sign-in and human-verification widgets, reCAPTCHA among them, still show blank in Alpha 1.
- **Recovery:** if a page's process stops responding, the tab tells you and recovers it instead of showing a blank page.
- **Typing:** what you type stays exactly as typed while another tab is busy loading, including in search boxes that reformat as you type, switching tabs never waits on the page you leave, and the text cursor is steady and high-contrast.
- **Text in every script:** language names and text in Armenian, Georgian, Bengali, Tamil, Malayalam, Gurmukhi, Myanmar and other scripts use the fonts already on your computer, and icon fonts load on pages that build their content with scripts.
- **Platform details:** on Windows, text draws from any install folder; on Linux, a missing system keyboard library gets a one-line message naming the package to install; on macOS, the browser asks the keychain once and never shows repeated keychain dialogs.

Some sites still don't work: a few large web apps hit APIs we haven't built yet, and some bot-protection services refuse browsers they don't recognise. Please report any site that breaks using the [issue templates](../../issues/new/choose).

## Standards Conformance

In the WPT score below, each test counts the highest number of subtests Chrome, Firefox or Safari executed for it on `wpt.fyi` (the way Apple quotes WPT results), with our passes capped at that number. Reftests and crashtests have no subtests, so they are not in this score, and legacy encoding tables make up about half of the denominator. Full methodology is in [`docs/benchmarks.md`](./docs/benchmarks.md).

### Reach Script as a Standalone JavaScript Engine

**Reach Script** is both the ECMAScript engine powering Reach Quantum and a standalone product from Kall Innovations releasing separately. It delivers the same pure-Rust `#![no_std]` `#![forbid(unsafe_code)]` architecture as a standalone embeddable JavaScript runtime: strict `W^X` zero-JIT execution (safe on locked-down platforms and multi-tenant sandboxes where JIT memory is prohibited), precompiled bytecode (`.dbc`) support for instant zero-parse cold starts (with ahead-of-time compilation as an option while preserving `W^X`), deterministic per-instance memory and execution budgets, zero C/C++ dependencies, and zero GPL/LGPL/MPL code. Reach Script targets cloud/edge sandboxes, plugin hosts, desktop/mobile apps, and embedded systems where V8 or SpiderMonkey are too heavy or carry unacceptable JIT attack surface. For early standalone licensing inquiries, contact `info@kallinnovations.com`.

### Web Platform Tests (`wpt.fyi` Full Corpus)

Measured over the 127,969 test files of the `wpt.fyi` corpus (December 2026 build): **`2,074,481 / 2,275,702` subtests passed (`91.16%`)**, scored as described above.

| WPT Subtree | Reach Quantum | Reference Browser Comparisons (`wpt.fyi`) |
| :--- | :--- | :--- |
| Full WPT corpus (127,969 tests) | `2,074,481 / 2,275,702` (`91.16%`) | Denominator: the highest subtest count Chrome, Firefox or Safari executed on `wpt.fyi` |
| `WebCryptoAPI` | `70,408 / 70,802` (`99.4%`) | Ahead of Ladybird (`67,145`), Chrome (`55,952`), Firefox (`52,508`), and Safari (`47,878`) |
| `wasm` | `191,768 / 192,213` (`99.8%`) | Ahead of Ladybird (`191,654`) and `+3,835` subtests ahead of Safari (`187,933`) |
| `streams` / `IndexedDB` | `84.6%` / `83.0%` | Ahead of Ladybird on both (`4,906` vs `4,334`; `4,887` vs `4,516`) |
| `cookies` | `82.5%` | Ahead of Safari |
| `domparsing` | `2,181 / 3,757` (`58.1%`) | Ahead of Ladybird (`2,067`); `>2.5x` Firefox (`867`) and Safari (`806`) |
| 7 combined security subtrees | `90,867 / 101,517` (`89.51%`) | `WebCryptoAPI`, `cookies`, `cors`, `referrer-policy`, `mixed-content`, `content-security-policy`, `fetch` |

## Security Architecture

Memory-safe Rust removes most memory corruption (roughly 70% of browser CVEs) from the code that handles web content, with the remaining unsafe code confined and counted, but not every logic bug (such as same-origin, CORS, redirect or storage-partitioning flaws). So Reach Quantum treats all web content as hostile and adds containment around the engine:

- three process roles on desktop: the browser window (Host), one network process, and a content process for each tab and each cross-origin frame, talking only in a schema-checked binary format (DOBJ);
- each content and network process in the operating system's sandbox: Seatbelt on macOS, a zero-capability Less Privileged AppContainer (LPAC) on Windows (networking at low integrity), seccomp on Linux with Landlock where available; the Host process is not sandboxed;
- dynamic code generation blocked by the kernel in content processes, and `CORB` in the network process, so sensitive cross-origin responses never reach a page's process;
- browsing data encrypted at rest with `XChaCha20-Poly1305`, keyed through the operating system's keychain.

The full design, the per-OS sandbox table, and the cryptographic and fuzzing results are in [Security Architecture](./docs/security-architecture.md) and [Benchmarks](./docs/benchmarks.md#4-cryptographic-test-vector-and-security-verification).

## iOS

Our iOS build is designed for Apple's BrowserEngineKit, with its own engine, not WebKit, and needs no JIT entitlements. We plan to offer it in Japan, under the Mobile Software Competition Act, and in the European Union, under the Digital Markets Act, if Apple approves the BrowserEngineKit entitlement. The design, a comparison with Safari and Lockdown Mode, and what is not yet verified on iOS are in [iOS](./docs/ios.md).

<p align="center">
  <img src="./docs/assets/ios-jp-page.png" width="320" alt="Reach Quantum rendering a Japanese article page in the iOS 27 Simulator with the bottom Midnight Glass Swoop Rail" />
</p>

## Midnight Glass Interface

**Midnight Glass™** (with an automatic **Daylight** light mode) is drawn directly on the GPU, with no HTML, CSS or Electron in the interface: a floating Swoop Rail™ at the foot of the window with full-title tabs hanging beneath it, two tab overviews (the Fan and the Deck) with each tab's CPU and memory, one-keystroke fork tabs with their own cookies and cache, a scroll fader on the window edge, and the address bar's post-quantum badge. See [Midnight Glass](./docs/midnight-glass.md).

<p align="center">
  <img src="./docs/assets/pq-badge.png" width="440" alt="The address bar on a sample page loaded over the post-quantum key exchange X25519MLKEM768: the PQ badge is shown" /><br />
  <img src="./docs/assets/pq-badge-absent.png" width="440" alt="The address bar on a sample page loaded over a classical key exchange: no PQ badge" /><br />
  <sub>The address bar's post-quantum badge: shown on a page loaded over <code>X25519MLKEM768</code> (top), absent on a page loaded over a classical key exchange (bottom).</sub>
</p>

## Supported Platforms

- **macOS:** Apple silicon (`arm64`) and Intel (`x86_64`), Metal.
- **Linux:** `x86_64` and `arm64`, Vulkan, Wayland and X11.
- **Windows:** `x86_64`, Direct3D and Vulkan.
- **iOS:** planned (see [iOS](./docs/ios.md)).

The release binary is 41 to 44 MB on every desktop (`42.9 MB` on Windows, `40.9 MB` stripped on Linux x86_64, `41.6 MB` on macOS Apple silicon and `44.2 MB` on macOS Intel). The sandbox used on each one is in [Security Architecture](./docs/security-architecture.md).

## Current Limitations

- **Closed-source Public Alpha (not yet independently audited):** Reach Quantum is closed-source commercial software from Kall Innovations, LLC (Austin, TX), free for personal or internal, non-commercial evaluation and testing under [`LICENSE.txt`](./LICENSE.txt). It has not yet undergone an independent third-party security audit; treat Alpha 1 as an engineering preview and **do not use it for banking or primary accounts**.
- **Media, WebRTC, and DRM:** `<video>`/`<audio>` codec playback, WebRTC calling, and Widevine/EME DRM are not yet enabled in Public Alpha 1.
- **No-JIT peak compute throughput:** Deliberately omitting a JIT compiler keeps content memory strictly `W^X` (`0` `RWX` pages) and cuts startup and memory dramatically, but compute-heavy JavaScript loops run slower than multi-tier C++/assembly JITs such as V8. Some complex single-page web apps (such as large webmail or enterprise office suites) still hit missing Web APIs or rendering quirks in Alpha 1.
- **What Third Eye does not do:** A page's own heavy script still runs as long as it runs; Third Eye keeps the window and your other tabs responsive around it, but anything the page itself must do in answer to you waits for that script. Hidden pages pause and catch up when you return to them. Idle costs nothing only when nothing is happening: a page that animates, plays something or runs timers uses the processor while you look at it. See the limits in [`docs/third-eye.md`](./docs/third-eye.md#limits).
- **Headless `wait load` on very heavy pages:** In this alpha, `wait load` can time out on some very heavy pages whose scripts keep them busy for a long time, and the page may refuse `eval` while it is busy.
- **`SharedArrayBuffer`:** As in Chrome, Firefox and Safari, shared memory is not available to pages that are not cross-origin isolated, and Alpha 1 does not support cross-origin isolation yet, so sites that require shared memory (for example some in-browser editors and video tools) will not work. Sites that check for it take their ordinary path instead. Script clocks are rounded to 5 ms.
- **Saved snapshots leave out large images:** A `.rqsp` snapshot keeps images only up to 32 KiB each and 64 KiB in total; larger images are left out and their space stays blank. See [`docs/offline-snapshots.md`](./docs/offline-snapshots.md).
- **WebGL and WebGPU:** Omitted by design to avoid exposing host GPU shader compilers to untrusted web pages.
- **Web Push and Background Sync:** Standard Service Worker registration, `FetchEvent` interception, and offline Cache Storage PWAs are enabled in Public Alpha 1; background push notifications and periodic background sync are intentionally not enabled so idle CPU stays at `0.0%`.
- **iOS regional availability:** Under Apple's platform rules, non-WebKit iOS browser engines require BrowserEngineKit entitlement approval and are restricted to eligible jurisdictions (targeting Japan first under MSCA, followed by the EU under DMA). Desktop builds have no regional restrictions.

## Reporting Bugs and Site Compatibility Issues

Please submit bug reports, broken websites, rendering issues, and feature requests in the repository's [Issues](../../issues) section using the [provided issue templates](../../issues/new/choose). Using the templates ensures every report includes your OS, CPU architecture, build version, target URL, and reproduction steps so we can triage and fix issues quickly.

Please do not post security vulnerabilities in public Issues. Report security findings privately as described in [`SECURITY.md`](./SECURITY.md) or by emailing `info@kallinnovations.com`.

## Licensing, Intellectual Property, and Third-Party Notices

Reach Quantum™ and Reach Script™ are closed-source commercial software developed by Kall Innovations, LLC. Core engine, protocol, and interface technologies are patent pending. The **Midnight Glass™** user interface (including its Swoop Rail™, hanging-tab silhouette, Arc/Fan, Card/Deck layouts, visual assets, icons, and shaders) is copyrighted (`© 2026 Kall Innovations, LLC. All rights reserved.`) and proprietary to Kall Innovations, LLC; publishing screenshots or evaluation binaries in this repository does not grant any license to copy, clone, redistribute, or build derivative interfaces from the Midnight Glass™ design or assets.

- **Public Alpha evaluation ([`LICENSE.txt`](./LICENSE.txt)):** Free for personal or internal, non-commercial evaluation and testing; LICENSE.txt governs. Each Public Alpha build carries a 60-day offline evaluation window checked locally on the device, against its clock and the time reported by sites you visit, with zero telemetry and no network request made for it (once an alpha build expires, install the latest release to continue free use). Interactive desktop GUI browsing is uncapped during the evaluation window; headless daemon (`serve --headless`) and `--mcp` sessions are capped at 50 navigations and 200 tool calls per session (`ALPHA_EVAL_CAP_REACHED`). See [`LICENSE.txt`](./LICENSE.txt) for full terms.
- **Commercial licensing (`.rqlic`) and Vulnerability Disclosure (VDP):** Use by or for a business, school, government, or other organization requires a commercial license. Offline signed `.rqlic` license files will lift the evaluation expiry and headless/MCP session caps for commercial deployments; Alpha 1 has no commercial signing key enrolled, so it does not accept a `.rqlic` file yet. Each `.rqlic` file is verified offline using a composite classical + post-quantum signature combining **`Ed25519`** (classical elliptic-curve signatures) and **`SLH-DSA-SHA2-128s`** (NIST FIPS 205 stateless hash-based post-quantum signatures, whose security relies solely on SHA-256 hash resistance). For commercial licensing inquiries, contact **`info@kallinnovations.com`**; for security vulnerability reports, see [`SECURITY.md`](./SECURITY.md) or email **`info@kallinnovations.com`**.
- **Third-party notices ([`THIRD-PARTY-NOTICES.txt`](./THIRD-PARTY-NOTICES.txt)):** Reach Quantum contains zero GPL or LGPL code and zero MPL-licensed engine code (Mozilla's standard MPL-2.0 Public Suffix List and CA root data tables are bundled as data files). All third-party Rust crates, MIT/BSD-derived components, data tables, and fonts are documented in full in [`THIRD-PARTY-NOTICES.txt`](./THIRD-PARTY-NOTICES.txt), and every release carries its own matching copy inside the app.

---

*Copyright © 2026 Kall Innovations, LLC. All rights reserved. Reach Quantum™, Reach Script™, Midnight Glass™, Swoop Rail™, and Kall Innovations are trademarks of Kall Innovations, LLC.*
