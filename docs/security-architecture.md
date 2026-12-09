# Security Architecture

Reach Quantum is engineered around a straightforward premise: every byte arriving from a web origin is potentially hostile, and patching individual C++ memory bugs after the fact cannot match removing entire exploit classes by design.

## 1. Eliminating the Dominant Browser Exploit Classes

Public vulnerability telemetry from Microsoft Security Response Center (MSRC) and the Chromium project consistently shows that roughly 70% of high- and critical-severity browser CVEs stem from C and C++ memory-safety defects (use-after-free, out-of-bounds writes, integer-overflow allocations, and type confusion). When combined with speculative/type-confusion bugs in JavaScript and WebAssembly JIT (just-in-time) compilers and vulnerabilities in GPU shader compilers exposed through WebGL and WebGPU, those categories represent roughly 80% or more of serious browser exploit chains observed in the wild.

Reach Quantum removes all three surfaces structurally:

- **Pure-Rust `#![no_std]` and `#![forbid(unsafe_code)]` core engine:** The HTML5 parser, CSS cascade and layout engine, DOM tree, Reach Script™ bytecode VM, WebAssembly structured interpreter, image codecs, OpenType/TrueType font shaper, SVG renderer, QUIC/HTTP/3 stack, and DOBJ IPC codecs are built clean-room in Rust with **`#![no_std]`** (no OS standard library dependency) and **`#![forbid(unsafe_code)]`** (compiler-enforced ban on unsafe memory operations), isolating platform FFI strictly to thin OS windowing, GPU, and sandbox shims with zero C or C++ content decoders.
- **Strict `W^X` / Always NX memory (zero JIT):** Under **`W^X`** (write-xor-execute, also known as Always NX because data pages remain permanently non-executable), no page of virtual memory in a content process is ever simultaneously writable and executable, and writable pages can never transition to executable at runtime. JavaScript and WebAssembly run through interpreters with zero runtime machine-code generation.
- **Fixed-function GPU scene rendering (no untrusted shaders):** Content processes never submit arbitrary WebGL or WebGPU shader programs to kernel graphics drivers. Instead, they publish declarative layout and paint primitives that the separate Render process composites using pre-compiled, fixed-function Metal, Vulkan, or Direct3D pipelines.

## 2. Four-Process Privilege Separation

Every Reach Quantum browsing session separates authority across four distinct OS process roles:

```text
                  +-------------------------------+
                  |          Host Process         |
                  |  UI chrome, windowing, vault  |
                  |   keys, capability admission  |
                  +---------------+---------------+
                                  |
         +------------------------+------------------------+
         |                        |                        |
         v                        v                        v
+-----------------+     +------------------+     +------------------+
| Network Process |     |  Render Process  |     | Content Process  |
| TLS 1.3 / QUIC, |     | Fixed-function   |     | (1 per tab and   |
| DNS, sockets,   |     | Metal / Vulkan / |     | cross-origin     |
| HttpOnly jar,   |     | Direct3D GPU     |     | iframe; zero     |
| CORB filtering  |     | composition      |     | sockets or files)|
+-----------------+     +------------------+     +------------------+
```

- **Host Process:** Owns native OS windowing, user input routing, profile encryption keys, origin locks, and the capability admission gate for CLI and MCP automation.
- **Network Process:** Owns all TCP and UDP/QUIC sockets, hybrid post-quantum TLS handshakes, RFC 6265bis cookie enforcement (`HttpOnly` cookies never leave the Network process), and **`CORB`** (Cross-Origin Read Blocking, which inspects and blocks sensitive cross-origin HTML, XML, and JSON payloads before bytes ever reach a content process).
- **Render Process:** Owns the hardware GPU context and fixed-function shaders, isolating graphics driver interfaces from untrusted DOM and script execution.
- **Per-Tab and Per-Site Content Processes:** Parse HTML/CSS, compute layout, and run JavaScript and WebAssembly inside bounded memory grants with zero network sockets, zero filesystem write access, and zero access to profile encryption keys.

### DOBJ Format Inter-Process Protocol

All inter-process communication uses **DOBJ format**, Reach Quantum's deterministic binary message protocol (comparable in role to Protobuf, but engineered specifically for hostile process boundaries):

- **Zero `unsafe` decoding:** Decoders are written in safe Rust with bounds-checked cursor readers.
- **Schema digest pinning:** Every frame is validated against an expected SHA-256 schema hash before deserialization.
- **Pre-allocation caps:** Hard limits on frame byte length, array element counts, string lengths, and structure nesting depth prevent a compromised child process from exhausting Host memory via crafted length prefixes.

## 3. OS Kernel Sandboxing and Hardware Mitigations

Memory safety in Rust is backed by mandatory OS kernel sandboxes so a logic bug in a content process still hits an OS wall:

| Platform | Kernel Process Sandbox | Dynamic Code (`W^X`) Enforcement | Hardware Mitigations |
| :--- | :--- | :--- | :--- |
| **macOS** | **macOS Seatbelt (Apple's kernel process sandbox)** denying network sockets, arbitrary file reads/writes, and Mach service lookups | Seatbelt `(deny dynamic-code-generation)` + no `MAP_JIT` | Apple Silicon `W^X` page hardware |
| **iOS** | **iOS BrowserEngineKit mandatory OS sandbox** (`BEWebContentProcess`, `BENetworkingProcess`, `BERenderingProcess`) | Zero JIT / extended-VA entitlements requested | `arm64e` **`PAC`** (Pointer Authentication Codes) + A19 **`MIE`/`MTE`** (hardware memory tagging) |
| **Linux** | **`seccomp-bpf`** (fail-closed syscall filter blocking sockets, file opens, and `PROT_EXEC` in content processes on all kernels 3.5+) + **`Landlock`** (filesystem access control on Linux 5.13+) | `seccomp-bpf` denies `mmap` / `mprotect` with `PROT_EXEC` (fail-closed) | `NX` page tables |
| **Windows** | Job Objects (`ACTIVE_PROCESS_LIMIT=1`, `ProcessMemoryLimit`, 8 `UILIMIT` clipboard/desktop locks) + Restricted Tokens (`DISABLE_MAX_PRIVILEGE \| LUA_TOKEN`; AppContainer / LPAC planned next) | `ProcessDynamicCodePolicy` (`PROHIBIT_DYNAMIC_CODE`) | Hardware DEP / `ACG` (Arbitrary Code Guard) |

## 4. Site Isolation and Side-Channel Mitigations

- **Cross-origin `<iframe>` isolation:** Cross-origin child frames execute in dedicated OS content processes separate from the embedding top-level document. Host-enforced origin locks ensure a child frame process can only request storage or same-origin resources matching its locked origin, and `postMessage` payloads cross process boundaries exclusively as structured-clone data.
- **Timing and speculative side-channel defenses:** `SharedArrayBuffer` and `Atomics` are intentionally disabled (accounting for `615` of the `807` non-passing Test262 cases) so untrusted scripts cannot construct nanosecond shared-memory timers, and script-accessible clocks (`performance.now()`, `Date.now()`) are quantized.
- **Partitioned, zero-idle Service Workers:** Service Workers enforce strict Secure Context (`https://` / `localhost`) origin matching, third-party `(top-site, origin)` storage-key partitioning, isolated RAM-only workers for Private Windows and Fork Tabs, and automatic idle shutdown (`0` live workers, `0 B` resident worker heap, `0.0%` idle CPU) when no events are active.
- **Instant isolated tab branching (Fork Tabs and Private Windows):** Private windows (`--private`) keep cookies, `Cache Storage`, and `IndexedDB` strictly in RAM (`0` bytes written to disk). Manual Fork Tabs (`Cmd/Ctrl+Shift+F`) clone a tab into an isolated memory cookie jar and private cache namespace so parallel logins or workflows never cross-contaminate credentials.

## 5. Post-Quantum Transport and Encrypted Vault Storage

- **Hybrid post-quantum TLS 1.3 and HTTP/3 (`X25519MLKEM768`):** Reach Quantum negotiates hybrid post-quantum key exchange combining classical X25519 ECDH with NIST FIPS 203 ML-KEM-768 lattice key encapsulation over both TLS 1.3 (TCP) and QUIC v1 / HTTP/3 (UDP). Even if future quantum computers break elliptic-curve cryptography, recorded traffic remains protected by ML-KEM-768, while X25519 preserves classical security guarantees today.
- **Encrypted profile vault (`DVE1` / `XChaCha20-Poly1305`):** All persisted browsing data — cookies (`cookies.v2`), session state (`session.v2`), `localStorage` (`web_storage.v2`), `IndexedDB`, `Cache Storage`, Service Worker registrations, precompiled `.dbc` script cache, history (`history.v2`), bookmarks (`bookmarks.v2`), settings (`settings.v2`), console logs, and default headless screenshots (`<profile>/artifacts/*.dve1`) — is sealed on disk with 256-bit `XChaCha20-Poly1305` AEAD encryption (only non-sensitive UI bootstrap metadata such as last window geometry `window.tsv` and the first-run flag remain plaintext). Master vault keys are protected by macOS/iOS Keychain, Windows DPAPI, or Linux Secret Service (or an inherited one-read `--vault-key-fd <fd>` descriptor for headless servers), paired with domain-separated associated data and monotonic generation counters to detect ciphertext swapping or file rollback.
- **Composite post-quantum signatures (`.rqlic` licenses and replay tapes):** Offline commercial `.rqlic` licenses and recorded automation intent tapes both verify a composite classical + post-quantum signature combining **`Ed25519`** (strict canonical verification) and NIST FIPS 205 **`SLH-DSA-SHA2-128s`** stateless hash-based post-quantum signatures under disjoint signing contexts; both signatures must pass independently before admission.

## 6. AI Agent and Automation Containment

When driven via `--mcp` or `serve --headless`, Reach Quantum treats the AI agent itself as an untrusted or semi-trusted caller:

- **Single capability admission gate:** Every CLI, daemon, MCP, and replay operation traverses one central grant checker (`observe`, `act`, `navigate`, `script`, `network`, `storage`, `capture`, `record`, `profile`, `emulate`). `--read-only` and `--empty-grants` narrow session authority monotonically and cannot be widened by subsequent calls.
- **Per-call 64-bit nonce data fencing:** Untrusted page content returned to MCP tools is wrapped in `<<<UNTRUSTED_PAGE_CONTENT_<hex16>>>>` delimiters with embedded prefix escaping to prevent prompt-injection fence breakouts.
- **Source-redacted recordings and post-quantum signed replay:** Password inputs (detected via both `<input type="password">` `masked: true` semantics and sensitive parameter names) are redacted (`[REDACTED_AT_SOURCE]`) before entering recorded intent streams or PNG screenshots, and `replay` refuses unsigned tapes fail-closed unless verified with a composite `Ed25519` + `SLH-DSA-SHA2-128s` key via `--verify-key <key.pub|128-hex>` (or explicit local `--allow-unsigned`).

## 7. Evaluating a Closed-Source Alpha Independently (Zero Blind Trust)

Reach Quantum is developed by **Kall Innovations, LLC** (Austin, TX) and distributed as closed-source evaluation binaries during Public Alpha 1. It has **not** yet undergone an independent third-party security audit. We do not ask evaluators for blind trust:

- **Do not use Public Alpha 1 for banking or primary personal/corporate accounts.** Evaluate it inside a disposable VM, container, or isolated test user account if you want strict separation from your daily host.
- **No `curl | sh` installers:** Download the release archive and `SHA256SUMS.txt` directly from GitHub Releases and verify the SHA-256 checksum locally before extracting.
- **Verify zero wrapped browser engines:** Run `otool -L` (macOS), `ldd` (Linux), or `dumpbin /dependents` (Windows) on `reach-quantum` to confirm zero Chromium/Blink, WebKit, Gecko, V8, SpiderMonkey, Servo, or CEF shared libraries.
- **Verify zero telemetry and zero phone-home:** Launch with `--no-network` or monitor under `tcpdump`, `lsof -i`, or a local firewall (`Little Snitch` / `pf` / `nftables`). Reach Quantum initiates zero analytics, telemetry, crash-upload, update-check, or license-server requests; its 60-day alpha evaluation window is checked strictly offline.
- **Verify sandbox and vault claims locally:** Inspect the plain-text `verify.sh` / `verify.ps1` scripts and run Proof `03-cookie-vault` (1-bit ciphertext tamper rejection + zero plaintext bytes) and Proof `05-headless-mcp` (`--empty-grants` `-32001 DENIED`).

## Vulnerability Disclosure

To report a security vulnerability in Reach Quantum, email **`info@kallinnovations.com`** with reproduction steps and affected platform/build details. Please allow reasonable time for triage and coordinated remediation before public disclosure.
