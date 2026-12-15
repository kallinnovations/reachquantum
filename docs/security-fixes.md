# Resolved vulnerabilities

This page lists the security vulnerabilities fixed in each released version of Reach Quantum, with their CVE IDs.

The browser engine (page engine, networking, TLS and the Reach Script JavaScript engine) is built into Reach Quantum and shares its version number. So the version below is both the app version and the engine version.

To report a vulnerability, see the [security policy](../SECURITY.md). Each Kall Innovations advisory (KALL-) will also be published as a GitHub security advisory on this repository's [Security tab](https://github.com/kallinnovations/reachquantum/security/advisories).

## By version

| Version | Released | CVE | Severity | Component | Fixed vulnerability | Credit |
|---|---|---|---|---|---|---|
| v0.1.0-alpha.2 | 2026-12-15 | — (KALL-2026-0002) | High | Page input | Between a navigation and the new page appearing on screen, a click or typed text (which could be a password) aimed at the old page could reach the new page, which can belong to another site. Input now reaches only the page it was aimed at. | Kall Innovations |
| v0.1.0-alpha.2 | 2026-12-15 | CVE-2026-111943 (RUSTSEC-2026-0382) | High | TLS: rustls-webpki | Certificate verification could accept a chain through a distrusted intermediate. Fixed in rustls-webpki 0.103.16. | — |
| v0.1.0-alpha.2 | 2026-12-15 | — (KALL-2026-0001) | Medium | TLS: root store | Mozilla's distrust-after dates for four root certificates were not enforced. | Kall Innovations |
| v0.1.0-alpha.2 | 2026-12-15 | CVE-2023-49092 (RUSTSEC-2023-0071) | Medium | TLS: RSA | RSA private-key operations could leak timing ("Marvin"). The affected library is replaced by Reach Quantum's own RSA implementation, with blinding and constant-time decoding. | — |
| v0.1.0-alpha.2 | 2026-12-15 | — (RUSTSEC-2026-0387) | Medium | crypto-bigint | Some big-integer operations on private keys were not constant time. Upstream's fix is ported into our copy. | — |
| v0.1.0-alpha.2 | 2026-12-15 | — (RUSTSEC-2026-0385) | Low | ctutils | Timing in post-quantum key-exchange helpers. Fixed in ctutils 0.4.4. | — |
| v0.1.0-alpha.2 | 2026-12-15 | — (RUSTSEC-2026-0574 to 0582, RUSTSEC-2026-0486) | Informational | heapless; rustix (Linux) | Soundness fixes in heapless 0.9.4 and rustix 1.1.6. | — |
| v0.1.0-alpha.1 | 2026-12-11 | — | — | — | No vulnerabilities reported or fixed. | — |

New entries are added at the top when a release containing a security fix is published.

## Open

| Advisory | Severity | Affects | Issue | Workaround | Fix |
|---|---|---|---|---|---|
| KALL-2026-0003 | Low | v0.1.0-alpha.1, v0.1.0-alpha.2 | Some values typed into fields that a page marks as not to be remembered (card details, one-time codes, new or current passwords on fields that are not password fields, fields marked `autocomplete="off"`) are kept on your device, encrypted with your profile's key: in kept page copies and, in Alpha 2, in the saved session of open tabs. Password-type fields are never kept, and the values are sent nowhere. | Fill in such forms in a private window. To remove values already kept, close the tab, wait a few seconds, then restart Reach Quantum and clear browsing data with History ticked. | The next release. |
