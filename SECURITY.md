# Security

This is the vulnerability disclosure policy for Reach Quantum and its browser engine. The engine covers HTML, CSS, layout, rendering, networking, TLS and the Reach Script JavaScript engine. It is developed by Kall Innovations and built into the app. Anyone may report a security problem to us, including security researchers, other vendors and Apple.

Please report it privately. Do **not** open a public issue for it.

## How to report

- **GitHub:** use [**Report a vulnerability**](https://github.com/kallinnovations/reachquantum/security/advisories/new) on this repository's Security tab. Only Kall Innovations can read reports filed there.
- **Email:** **`info@kallinnovations.com`**, with "Security" in the subject line.

## What to include

- the Reach Quantum version (from **About Reach Quantum**), and your operating system and device;
- the part affected, if you know it: for example the page engine, Reach Script, networking or TLS, the profile vault, the headless daemon or the MCP server;
- what an attacker could do;
- the steps, page or proof of concept that show it;
- whether you know of it being exploited in the wild;
- whether you have told anyone else, and any date you plan to publish;
- the name you want to be credited under, or that you prefer not to be credited.

A short report is fine. We will ask if we need more.

## What to expect from us

| When | What we do |
|---|---|
| Within 3 business days | We acknowledge your report. |
| Within 7 days | We tell you whether we can reproduce it, and how severe we think it is. |
| At least every 7 days | We send a status update until the fix ships, even when nothing has changed. |
| When the fix ships | We tell you the version that fixes it before we publish the advisory. |

- **Fix times.** Vulnerabilities that are being actively exploited come first. For the simplest kinds, we ship a fix within 30 days. We aim to fix most other vulnerabilities within 30 days too. Some are more complex and take longer; when that happens, we tell you why and give you a new date.
- **Fixes come before features.** Resolving reported vulnerabilities takes priority over new feature work. If a Web API that the engine exposes is found to create a vulnerability, we remove or restrict that API until it is safe.
- **Disclosure.** We agree a publication date with you. By default, that is when the fix ships, or 90 days after your report, whichever comes first, unless we agree otherwise.
- **CVEs.** We request a CVE ID for each confirmed vulnerability through GitHub's security advisory process. Every fixed vulnerability is listed by version in [Resolved vulnerabilities](docs/security-fixes.md).
- **Credit.** We credit you in the advisory and the release notes, unless you ask us not to.
- We do not run a paid bug bounty yet.

## Supported versions

Only the newest release receives security fixes during the alpha. Reach Quantum never checks for updates on its own, because it makes no network request you did not ask for. To hear about fixes, watch this repository's **Releases**, or read [Resolved vulnerabilities](docs/security-fixes.md).

## Scope

In scope:
- the Reach Quantum app and its browser engine, on every platform;
- the headless daemon, the CLI and the MCP server;
- the encrypted profile vault;
- `.rqsp` snapshots;
- `.rqlic` license verification;
- the release archives and verify scripts published here.

Out of scope:
- problems that exist only in a website rather than in the browser;
- social engineering;
- attacks that need physical access to an unlocked device;
- scanner output with no demonstrated impact.

## Good-faith research

Reach Quantum is proprietary, closed-source software. We will not take legal action against you for research you do in good faith, provided you:
- do it on your own copy and your own accounts;
- report it privately as described above;
- give us time to fix it.

This does not grant any other rights. The license still applies, so it does not let you:
- copy, redistribute or publish Reach Quantum or any part of it, including disassembled or decompiled code;
- access anyone else's data or accounts;
- use what you learn to build a competing product.
