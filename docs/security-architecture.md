# Security Architecture

Reach Quantum is engineered around a straightforward premise: every byte arriving from a web origin is potentially hostile, and patching individual C++ memory bugs after the fact cannot match removing entire exploit classes by design.

## 1. Eliminating the Dominant Browser Exploit Classes

Public vulnerability telemetry from Microsoft Security Response Center (MSRC) and the Chromium project consistently shows that roughly 70% of high- and critical-severity browser CVEs stem from C and C++ memory-safety defects (use-after-free, out-of-bounds writes, integer-overflow allocations, and type confusion). When combined with speculative/type-confusion bugs in JavaScript and WebAssembly JIT (just-in-time) compilers and vulnerabilities in GPU shader compilers exposed through WebGL and WebGPU, those categories represent roughly 80% or more of serious browser exploit chains observed in the wild.

Reach Quantum removes all three surfaces structurally:

- **Pure-Rust `#![no_std]` and `#![forbid(unsafe_code)]` core engine:** Our own crates for the HTML5/CSS/layout pipeline, DOM tree, painting, Reach Script™ bytecode VM, WebAssembly structured interpreter, QUIC/HTTP/3 stack, DOBJ IPC codecs, image decoders, and font rasteriser are built in safe Rust with **`#![no_std]`** (no OS standard library dependency) and **`#![forbid(unsafe_code)]`** (compiler-enforced ban on unsafe memory operations). The open-source projects we carry in our tree with our changes for HTML tokenizing (`html5ever`), layout (`taffy`) and text shaping (`rustybuzz`), and the third-party `tiny-skia` rasteriser used for SVG, are `#![no_std]` but contain some unsafe code. Third-party crates (`wgpu`, `winit`, `RustCrypto` and others) provide the window, GPU and cryptographic layers; every component is listed with its notice in `THIRD-PARTY-NOTICES.txt`. The engine isolates platform FFI strictly to thin OS windowing, GPU, and sandbox shims, with zero C or C++ content decoders.
- **Strict `W^X` / Always NX memory (zero JIT):** Under **`W^X`** (write-xor-execute, also known as Always NX because data pages remain permanently non-executable), no page of virtual memory in a content process is ever simultaneously writable and executable, and writable pages can never transition to executable at runtime. JavaScript and WebAssembly run through interpreters with zero runtime machine-code generation.
- **Fixed-function GPU scene rendering (no untrusted shaders):** Content processes never submit arbitrary WebGL or WebGPU shader programs to kernel graphics drivers. Instead, they publish declarative DOBJ layout and paint primitives composited through pre-compiled, fixed-function Metal, Vulkan, or Direct3D pipelines (owned by the Host compositor on desktop, and, in the coming iOS build's design, by a dedicated `BERenderingProcess`).

## 2. Multi-Process Privilege Separation (Desktop vs. iOS)

Every Reach Quantum browsing session isolates untrusted web content from networking, credentials, and host OS authority across distinct OS processes:

- **Desktop (macOS, Linux, Windows — 3 OS process roles):** The **Host process** owns native OS windowing, UI chrome, the fixed-function Metal/Vulkan/Direct3D GPU compositor, profile vault keys, and the CLI/MCP capability admission gate. A dedicated **`--role network`** process owns all sockets, TLS/QUIC, `HttpOnly` cookies, and `CORB`. Each tab and each cross-origin `<iframe>` runs in its own sandboxed **`--role content`** OS process. The Host process itself is not sandboxed.
- **iOS (coming; Apple BrowserEngineKit design):** The coming iOS build is designed for Apple's four-process split with a dedicated GPU process: `Host`, `BENetworkingProcess` (Network), `BERenderingProcess` (Render), and `BEWebContentProcess` (Content). Process isolation on iOS is not yet verified, and we claim it only once it is.

```text
Desktop (macOS / Linux / Windows):              iOS design (coming):
+-----------------------------------+           +-------------------------------+
|    Host Process (UI + Fixed-Fn    |           |         Host Process          |
|  Metal/Vulkan/D3D GPU Compositor, |           | UI chrome, keys, origin locks |
|   vault keys, capability gate)    |           +---------------+---------------+
+-----------------+-----------------+                           |
                  |                             +---------------+---------------+
        +---------+---------+                   |               |               |
        v                   v                   v               v               v
+---------------+   +---------------+   +-------------+ +-------------+ +-------------+
| --role network|   | --role content|   | BENetworking| | BERendering | | BEWebContent|
| TLS 1.3/QUIC, |   | (1 per tab &  |   | TLS/QUIC,   | | Fixed-fn    | | (per tab &  |
| DNS, HttpOnly,|   | cross-origin  |   | HttpOnly,   | | Metal GPU   | | cross-origin|
| CORB, vault IO|   | iframe; 0 net |   | CORB        | | composition | | iframe)     |
|               |   | or file I/O)  |   +-------------+ +-------------+ +-------------+
+---------------+   +---------------+
```

- **Host Process:** Owns native OS windowing, user input routing, profile encryption keys, origin locks, the capability admission gate for CLI and MCP automation, and (on desktop) the fixed-function GPU compositor.
- **Network Process (`--role network` / `BENetworkingProcess`):** Owns all TCP and UDP/QUIC sockets, hybrid post-quantum TLS handshakes, RFC 6265bis cookie enforcement (`HttpOnly` cookies never leave the Network process), and **`CORB`** (Cross-Origin Read Blocking, which inspects and blocks sensitive cross-origin HTML, XML, and JSON payloads before bytes ever reach a content process).
- **Render Process (`BERenderingProcess` on iOS; Host fixed-function compositor on desktop):** Owns the hardware GPU context and pre-compiled fixed-function shaders, ensuring untrusted web content never compiles shaders on host graphics drivers.
- **Per-Tab and Per-Site Content Processes (`--role content` / `BEWebContentProcess`):** Parse HTML/CSS, compute layout, decode images on lazily-spawned post-sandbox worker threads (`SECCOMP_FILTER_FLAG_TSYNC` / Seatbelt / AppContainer inherited), and run JavaScript and WebAssembly inside bounded memory grants with zero network sockets, zero filesystem write access, and zero access to profile encryption keys.

### DOBJ Format Inter-Process Protocol

All inter-process communication uses **DOBJ format**, Reach Quantum's deterministic binary message protocol (comparable in role to Protobuf, but engineered specifically for hostile process boundaries):

- **Zero `unsafe` decoding:** Decoders are written in safe Rust with bounds-checked cursor readers.
- **Schema digest pinning:** Every frame is validated against an expected SHA-256 schema hash before deserialization.
- **Pre-allocation caps:** Hard limits on frame byte length, array element counts, string lengths, and structure nesting depth prevent a compromised child process from exhausting Host memory via crafted length prefixes.

## 3. OS Kernel Sandboxing and Hardware Mitigations

Memory safety in Rust is backed by mandatory OS kernel sandboxes on every page-content and network process, so a logic bug in a content process still hits an OS wall. The Host process, which owns the window, is not sandboxed.

| Platform | Kernel Process Sandbox | Dynamic Code (`W^X`) Enforcement | Hardware Mitigations |
| :--- | :--- | :--- | :--- |
| **macOS** | **macOS Seatbelt (Apple's kernel process sandbox)** denying network sockets, arbitrary file reads/writes, and Mach service lookups | Seatbelt `(deny dynamic-code-generation)` + no `MAP_JIT` | Apple Silicon `W^X` page hardware |
| **iOS** (coming) | Designed for the iOS BrowserEngineKit sandbox (`BEWebContentProcess`, `BENetworkingProcess`, `BERenderingProcess`); not yet verified | Zero JIT / extended-VA entitlements requested | `arm64e` **`PAC`** (Pointer Authentication Codes) + A19 **`MIE`/`MTE`** (hardware memory tagging) |
| **Linux** | **`--role content`:** fail-closed **`seccomp-bpf`** (`TSYNC`, blocking sockets, file opens, `execve`), plus **`Landlock`** where the kernel supports it (Linux 5.13+). **`--role network`:** **`Landlock`** VFS confinement where the kernel supports it (read-only CA certs/DNS + scoped profile dir only) + default-deny `x86_64`/`aarch64` **`seccomp-bpf`** (`TSYNC`) allowlist | `seccomp-bpf` (`TSYNC`) denies `mmap` / `mprotect` / `pkey_mprotect` with `PROT_EXEC` in both Content and Network processes | `NX` page tables |
| **Windows** | **`--role content`:** zero-capability **Less Privileged AppContainer (LPAC)** (`TokenIsAppContainer == 1`, opted out of `ALL APPLICATION PACKAGES`, Protected owner+AppContainer pipe DACL) + creation-time **`WIN32K_SYSTEM_CALL_DISABLE`** + `/DELAYLOAD` GUI DLLs (never mapping `user32`/`gdi32`/`ole32`) + Job Objects (`ACTIVE_PROCESS_LIMIT=1`, `ProcessMemoryLimit`, `UILIMIT_ALL`). **`--role network`:** Restricted Token at **Low Integrity Level (`S-1-16-4096`)** + `Win32k` disable + Job Objects + Protected owner-only profile DACL (refusing symlinks/junctions) | Creation-time `PROHIBIT_DYNAMIC_CODE_ALWAYS_ON` + `STRICT_HANDLE_CHECK` + `IMAGE_LOAD_NO_REMOTE \| NO_LOW_LABEL` + `FONT_DISABLE_NONSYSTEM` + `EXTENSION_POINT_DISABLE` | Hardware DEP / `ACG` (Arbitrary Code Guard) |

Measured on release builds, 2026-12-10, on macOS 27 (Apple M4), Windows 11 (build 26300) and Ubuntu 24.04.5 LTS (kernel 7.0): two tabs, one of them with a cross-origin `<iframe>`, ran as five processes (the Host, the network process, and three content processes: one per tab and one for the iframe), and every process except the Host was inside its sandbox. On macOS the content processes were denied fork, network, JIT, file writes and Mach service lookups; on Windows they ran in a zero-capability Less Privileged AppContainer (LPAC), with the network process at low integrity; on Linux every child ran under a seccomp filter.

## 4. Site Isolation and Side-Channel Mitigations

- **Cross-origin `<iframe>` isolation:** Cross-origin child frames execute in dedicated OS content processes separate from the embedding top-level document. Host-enforced origin locks ensure a child frame process can only request storage or same-origin resources matching its locked origin, and `postMessage` payloads cross process boundaries exclusively as structured-clone data.
- **Timing and speculative side-channel defenses:** as in Chrome, Firefox and Safari, `SharedArrayBuffer` is not available to pages that are not cross-origin isolated, and Alpha 1 does not support cross-origin isolation, so untrusted scripts cannot construct nanosecond shared-memory timers; script-accessible clocks (`performance.now()`, `Date.now()`) are rounded to 5 ms.
- **Partitioned, zero-idle Service Workers:** Service Workers enforce strict Secure Context (`https://` / `localhost`) origin matching, third-party `(top-site, origin)` storage-key partitioning, isolated RAM-only workers for Private Windows and Fork Tabs, and automatic idle shutdown (`0` live workers, `0 B` resident worker heap, `0.0%` idle CPU) when no events are active.
- **Saved pages cannot run code:** A `.rqsp` snapshot stores the page as the browser drew it, not its markup or scripts. Opening one runs no JavaScript, makes no network request, and is refused if a single bit of the file has changed (SHA-256 checked before anything is drawn). See [Offline Snapshots](offline-snapshots.md).
- **Instant isolated tab branching (Fork Tabs and Private Windows):** Private windows (`--private`) keep cookies, `Cache Storage`, and `IndexedDB` strictly in RAM (`0` bytes written to disk). Manual Fork Tabs (`Cmd/Ctrl+Shift+F`) clone a tab into an isolated memory cookie jar and private cache namespace so parallel logins or workflows never cross-contaminate credentials.

## 5. Post-Quantum Transport and Encrypted Vault Storage

- **Hybrid post-quantum TLS 1.3 and HTTP/3 (`X25519MLKEM768`):** Reach Quantum negotiates hybrid post-quantum key exchange combining classical X25519 ECDH with NIST FIPS 203 ML-KEM-768 lattice key encapsulation over both TLS 1.3 (TCP) and QUIC v1 / HTTP/3 (UDP). Even if future quantum computers break elliptic-curve cryptography, recorded traffic remains protected by ML-KEM-768, while X25519 preserves classical security guarantees today.
- **Encrypted profile vault at rest (`DVE1` / `XChaCha20-Poly1305`):** Your browsing data inside `<profile>/` — cookies (`cookies.v2`), session & workspace state (`session.v2`), `localStorage` (`web_storage.v2`), `IndexedDB`, `Cache Storage`, Service Worker registrations, precompiled `.dbc` script cache, history (`history.v2`), bookmarks (`bookmarks.v2`), settings (`settings.v2`), window geometry (`window.v2`), first-run state (`first-run.v2`), opt-in console logs, and default headless screenshots (`<profile>/artifacts/*.dve1`) — is sealed on disk with 256-bit `XChaCha20-Poly1305` AEAD encryption. Two kinds of file are not encrypted: pages you save as `.rqsp` snapshots (integrity-checked with SHA-256, but readable by anyone who can read the file), and a few housekeeping files (profile metadata, the vault salt, the daemon's address and process id). Master vault keys are protected by macOS/iOS Keychain, Windows DPAPI, or Linux Secret Service (or an inherited one-read `--vault-key-fd <fd>` descriptor for headless servers), paired with domain-separated associated data and monotonic generation counters to detect ciphertext swapping or file rollback.
- **Composite post-quantum signatures (`.rqlic` licenses and replay tapes):** Offline commercial `.rqlic` licenses and recorded automation intent tapes both verify a composite classical + post-quantum signature combining **`Ed25519`** (strict canonical verification) and NIST FIPS 205 **`SLH-DSA-SHA2-128s`** stateless hash-based post-quantum signatures under disjoint signing contexts; both signatures must pass independently before admission. Alpha 1 has no commercial license key enrolled, so it accepts no `.rqlic` file yet.

## 6. AI Agent and Automation Containment

When driven via `--mcp` or `serve --headless`, Reach Quantum treats the AI agent itself as an untrusted or semi-trusted caller:

- **Single capability admission gate:** Every CLI, daemon, MCP, and replay operation traverses one central grant checker (`observe`, `act`, `navigate`, `script`, `network`, `storage`, `capture`, `record`, `profile`, `emulate`). `--read-only` and `--empty-grants` narrow session authority monotonically and cannot be widened by subsequent calls.
- **Agents see what people see:** By default, `observe` and `snapshot` build their answer from the page the browser actually drew, not from the page's markup. Elements that are fully transparent or have no size are left out, and elements that are not drawn at all never appear. Text a page hides from people, a common way to plant instructions for AI agents, is therefore not handed to the model unless the caller explicitly asks for hidden elements.
- **No acting on a page that changed:** Element references carry the page's generation (`e14@g3`). If the page has changed since the agent looked, a stale reference is detected instead of clicking whatever now sits in that spot.
- **Honest identity:** Automation callers cannot change the `User-Agent` or `Sec-CH-UA` client hints (`EMULATE_UA_FORBIDDEN`), so sites see the real browser.
- **Per-call 64-bit nonce data fencing:** Untrusted page content returned to MCP tools is wrapped in `<<<UNTRUSTED_PAGE_CONTENT_<hex16>>>>` delimiters with embedded prefix escaping to prevent prompt-injection fence breakouts.
- **Source-redacted recordings and post-quantum signed replay:** Password inputs (detected via both `<input type="password">` `masked: true` semantics and sensitive parameter names) are redacted (`[REDACTED_AT_SOURCE]`) before entering recorded intent streams or PNG screenshots, and `replay` refuses unsigned tapes fail-closed unless verified with a composite `Ed25519` + `SLH-DSA-SHA2-128s` key via `--verify-key <key.pub|128-hex>` (or explicit local `--allow-unsigned`).

## 7. Evaluating a Closed-Source Alpha Independently (Zero Blind Trust)

Reach Quantum is developed by **Kall Innovations, LLC** (Austin, TX). It is proprietary, closed-source software that includes patent-pending technology, distributed as evaluation binaries during Public Alpha 1. It has **not** yet undergone an independent third-party security audit. We do not ask evaluators for blind trust:

- **Do not use Public Alpha 1 for banking or primary personal/corporate accounts.** Evaluate it inside a disposable VM, container, or isolated test user account if you want strict separation from your daily host.
- **No `curl | sh` installers:** Download the release archive and `SHA256SUMS.txt` directly from GitHub Releases and verify the SHA-256 checksum locally before extracting. *(macOS builds are signed with Kall Innovations' Apple Developer ID and notarized by Apple. Windows Alpha 1 builds are not yet code-signed, so SmartScreen may warn on first run.)*
- **Verify zero wrapped browser engines:** Run `otool -L "/path/to/Reach Quantum.app/Contents/MacOS/Reach Quantum"` (macOS), `ldd /path/to/reach-quantum` (Linux), or `dumpbin /dependents reach-quantum.exe` (Windows) to confirm zero Chromium/Blink, WebKit, Gecko, V8, SpiderMonkey, Servo, or CEF shared libraries.
- **Verify zero telemetry and zero phone-home:** Monitor Reach Quantum under `tcpdump`, `lsof -i`, or a local firewall (`Little Snitch` / `pf` / `nftables`), or run the headless daemon with `serve --headless --offline`. Reach Quantum initiates zero analytics, telemetry, crash-upload, update-check, or license-server requests; its 60-day alpha evaluation window is checked offline, against the device clock and the time reported by sites you visit, and no request is ever made for it.
- **Verify sandbox and vault claims locally:** Inspect the plain-text `verify.sh` / `verify.ps1` scripts and run Proof `03-cookie-vault` (1-bit ciphertext tamper rejection + zero plaintext bytes) and Proof `05-headless-mcp` (`--empty-grants` `-32001 DENIED`).

## Vulnerability Disclosure

Report security problems privately, as described in [SECURITY.md](../SECURITY.md): on this repository's **Security** tab, or by email to **`info@kallinnovations.com`**. That page also covers supported versions, scope, and good-faith research.
