# Security

If you find a security problem in Reach Quantum, please report it privately. Do **not** open a public
issue for it.

## How to report

Report it on this repository's [Security](../../security) tab with **Report a vulnerability**. Only
Kall Innovations can read reports filed there. If you cannot use GitHub, email
**`info@kallinnovations.com`** with "Security" in the subject.

Please include:

- the Reach Quantum version (from **About Reach Quantum**) and your operating system;
- what an attacker could do, and the steps or page that show it;
- whether you have told anyone else.

## What happens next

- We reply on the report, confirm whether we can reproduce it, and keep you updated until it is fixed.
- Please give us a reasonable time to ship a fix before you publish anything. We will agree a date with you.
- When a fix ships, its release notes say so. We credit you by name unless you ask us not to.
- We do not run a paid bug bounty yet.

## Supported versions

Only the newest release receives security fixes during the alpha. Reach Quantum never checks for updates
on its own (it makes no network request you did not ask for), so to hear about fixes, watch this
repository's **Releases**.

## Scope

In scope: the Reach Quantum app on every platform; the headless daemon, the CLI and the MCP server; the
encrypted profile vault; `.rqsp` snapshots; `.rqlic` license verification; and the release archives and
verify scripts published here.

Out of scope: problems that exist only in a website rather than in the browser; social engineering;
attacks that need physical access to an unlocked device; and scanner output with no demonstrated impact.

## Good-faith research

Reach Quantum is proprietary, closed-source software. If you research a vulnerability in good faith on your
own copy and your own accounts, report it privately as described above, and give us time to fix it, we will
not take legal action against you for that research.

This does not grant any other rights. The license still applies: it does not let you copy, redistribute or
publish Reach Quantum or any part of it (including disassembled or decompiled code), access anyone else's
data or accounts, or use what you learn to build a competing product.
