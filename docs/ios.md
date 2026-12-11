# Reach Quantum on iOS

Every browser on iPhone today, including Chrome, Firefox and Edge, still runs on Apple's WebKit; neither Blink nor Gecko has shipped a production non-WebKit engine on iOS despite the EU Digital Markets Act (DMA) and Japan's Mobile Software Competition Act (MSCA). Reach Quantum brings its own engine.

Reach Quantum compiles natively for iOS, and the iOS build is coming. It is designed for Apple's four-process BrowserEngineKit model (`Host`, `BEWebContentProcess`, `BENetworkingProcess`, and `BERenderingProcess`); process isolation on iOS is not yet verified, so we make no claim for it until it is. The BrowserEngineKit build is designed to layer Rust memory safety with **`arm64e` `PAC`** (Pointer Authentication Codes, CPU cryptographic signatures on return addresses and function pointers that prevent control-flow hijacking) and A19 **`MIE` / `MTE`** (Memory Integrity Enforcement / Arm Memory Tagging Extension, hardware memory tags checked on pointer dereferences, through Apple's Enhanced Security opt-in). Because Reach Quantum uses no JIT compiler, it requests neither `MAP_JIT` nor extended-virtual-addressing entitlements.

We plan to roll it out in Japan, under the Mobile Software Competition Act, and in the European Union, under the Digital Markets Act, once Apple approves the BrowserEngineKit entitlement. Under Apple's platform rules, non-WebKit iOS browser engines require that approval and are restricted to eligible jurisdictions. Desktop builds have no regional restrictions.

<p align="center">
  <img src="./assets/ios-jp-page.png" width="320" alt="Reach Quantum rendering a Japanese article page in the iOS 27 Simulator with the bottom Midnight Glass Swoop Rail" />
</p>

## Architectural comparison on iOS

The Reach Quantum column describes the design of the coming iOS build.

| Property | Reach Quantum (Default, iOS build coming) | Safari (Default) | Safari (Lockdown Mode) |
| :--- | :--- | :--- | :--- |
| Content process codebase | Rust (page engine crates `#![no_std]` and `#![forbid(unsafe_code)]`; zero C/C++ content parsers) | C / C++ (WebKit, JavaScriptCore) | C / C++ (WebKit, JavaScriptCore) |
| JS and WebAssembly execution | Bytecode/structured interpreter (`W^X`, zero JIT) | Multi-tier JIT (`MAP_JIT`) | Interpreter only (JIT disabled) |
| WebAssembly support | Enabled (`99.8%` WPT, interpreted) | Enabled (JIT) | Disabled |
| Custom web fonts (`@font-face`) | Enabled (bounds-checked Rust font shaper) | Enabled | Blocked |
| Inline SVG and image decoding | Enabled (bounds-checked Rust decoders) | Platform C/C++ codecs | Restricted subset |
| Cross-origin `<iframe>` isolation | Designed for a separate content process + `CORB` (not yet verified on iOS) | WebKit site isolation | WebKit site isolation |
| Untrusted GPU shader compilation | Disabled (fixed-function scene renderer) | WebGL / WebGPU enabled | WebGL disabled |
| OS and hardware mitigations | Designed for the iOS BrowserEngineKit sandbox (not yet verified) + `arm64e` `PAC` + A19 `MIE`/`MTE` | Multi-process WebKit + `arm64e` `PAC` + A19 `MIE`/`MTE` | Multi-process WebKit + `arm64e` `PAC` + A19 `MIE`/`MTE` |

Apple's iOS Lockdown Mode proved that high-risk users will give up JavaScript JIT compilation to eliminate JIT exploit chains, yet Lockdown Mode still runs tens of millions of lines of C++ WebKit DOM and layout underneath, and it shrinks the attack surface by disabling WebAssembly, custom web fonts, and parts of media rendering. Reach Quantum removes JIT memory and C/C++ content decoders by default while keeping WebAssembly, `@font-face` typography, and SVG/image rendering active.

The process model on iOS and on desktop is described in [Security Architecture](security-architecture.md).
