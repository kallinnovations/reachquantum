# Headless Daemon and Persistence CLI

Reach Quantum provides a built-in headless browser daemon (`serve --headless`) and a full Persistence CLI (`reach-quantum <subcommand>`). Open tabs, cookies, `localStorage`, `IndexedDB`, and history persist cleanly across separate shell commands while the background daemon parks at **`0.0%` CPU** whenever no page work or RPC is active.

## How Session Persistence Works

When you run a CLI command such as `reach-quantum --profile work open https://example.com`, the CLI connects to the named profile's background daemon (spawning it automatically if not yet running) over a local IPC endpoint:

- **Owner-only IPC and bearer authentication:** On macOS and Linux, the daemon binds a `0600` (owner-only) Unix domain socket inside the profile directory along with a `0600` 256-bit random bearer token file. On Windows, it listens on a random `127.0.0.1` port (written to `daemon.addr` in the profile) and requires the same 256-bit bearer token; those files are protected by your user profile's permissions. Unauthenticated local processes cannot issue commands to your session, and the daemon never listens beyond your own machine.
- **Zero-polling idle parking:** Between commands, when open tabs have finished loading and no JavaScript timer or animation frame is due, the daemon blocks on an OS condition variable with zero background polling ticks (`0.0%` / `0 ms` idle CPU). Asynchronous socket readiness wakes the loop immediately when network bytes or new CLI requests arrive.
- **Encrypted profile state at rest (`DVE1`):** Session tabs (`session.v2`), RFC 6265bis cookies (`cookies.v2`), `localStorage` (`web_storage.v2`), and history (`history.v2`) are encrypted at rest with `XChaCha20-Poly1305` authenticated encryption (`DVE1` envelope format). Plaintext cookies and storage values are zeroized in memory after sealing and never touch disk unencrypted.

## Common Global Flags

These flags may precede any headless subcommand:

| Flag | Description |
| :--- | :--- |
| `--profile <name>` | Target browser profile name (default: `default`). Each profile has its own daemon socket, cookie jar, storage, and vault key. |
| `--socket <path>` | Override the daemon Unix domain socket / IPC endpoint path (useful for isolated CI jobs and temporary test directories). |
| `--license <path.rqlic>` | Supply an offline signed commercial `.rqlic` license file. |
| `--json` | Emit structured JSON output for commands such as `snapshot` and `snapshot-file` that otherwise print human-readable summaries. |
| `--read-only` | Restrict this CLI invocation at the admission gate to non-mutating inspection commands only. |

## Typical Workflow

```bash
# 1. Start (or attach to) a persistent headless daemon for profile "work"
reach-quantum --profile work session start

# 2. Open a URL in a new tab and wait for network + layout settle
reach-quantum --profile work open https://example.com
reach-quantum --profile work wait load --timeout 5000

# 3. Inspect visible interactive elements (prints generation-stamped refs like e1@g1)
reach-quantum --profile work snapshot --displayed-only

# 4. Interact with elements by opaque snapshot reference
reach-quantum --profile work act click e1@g1

# 5. Capture a 2x Retina PNG screenshot (password boxes are automatically masked)
reach-quantum --profile work shot --out example.png --scale 2

# 6. Flush encrypted profile state and stop the daemon cleanly
reach-quantum --profile work session close
```

## Subcommand Reference

### Daemon and Session Lifecycle

```bash
# Run the headless daemon in the foreground with explicit viewport and capability grants
reach-quantum serve --headless [--profile <name>] [--socket <path>] \
  [--offline] [--width <px>] [--height <px>] [--grant <groups>] [--license <path.rqlic>]

# Manage background daemon sessions
reach-quantum [--profile <name>] session start
reach-quantum [--profile <name>] session status
reach-quantum [--profile <name>] session attach
reach-quantum [--profile <name>] session list
reach-quantum [--profile <name>] session close
reach-quantum [--profile <name>] stop
```

Supported `--grant` comma-separated capability groups on `serve --headless`:
`observe`, `act`, `navigate`, `script`, `network`, `storage`, `capture`, `record`, `profile`, `emulate`, `all`, or `none`.

### Profile Management

```bash
reach-quantum profile list
reach-quantum profile create <name>
reach-quantum profile delete <name>
reach-quantum profile export <name> <out-file>
reach-quantum profile import <name> <bundle-file>
```

`profile export` refuses to run unless the environment variable `DOS_PAGES_EXPORT_PASSPHRASE` holds a passphrase. It writes a bundle sealed with that passphrase (Argon2id and `XChaCha20-Poly1305`), not plain JSON; keep the passphrase to import it.

### Tabs and Navigation

```bash
reach-quantum --profile work open https://example.com     # Open URL in a new active tab
reach-quantum --profile work goto https://example.org     # Navigate the current active tab
reach-quantum --profile work back                         # Navigate back one history entry
reach-quantum --profile work forward                      # Navigate forward one history entry
reach-quantum --profile work reload                       # Reload the active tab
reach-quantum --profile work tabs                         # List open tabs (page_id, index, url, title)
reach-quantum --profile work switch <page_id>             # Switch active tab by page_id
```

### Accessibility Snapshots, Locators, and Waiting

```bash
# Human-readable semantic tree of visible elements
reach-quantum --profile work snapshot --displayed-only

# Include non-displayed elements or emit raw JSON
reach-quantum --profile work --json snapshot --all

# Query visible text/role/link matches
reach-quantum --profile work locate "Sign in"

# Event-driven wait (default timeout: 5000 ms)
reach-quantum --profile work wait load --timeout 10000
```

### Real-Input Actions and Script Evaluation

All actions travel through the browser's real hit-testing, focus, and keyboard/pointer event pipeline:

```bash
reach-quantum --profile work act click <ref>
reach-quantum --profile work act hover <ref>
reach-quantum --profile work act type <ref> "search query"
reach-quantum --profile work act fill <ref> "search query"
reach-quantum --profile work act select <ref> "option-value"
reach-quantum --profile work act press Enter [<ref>]
reach-quantum --profile work act scroll 400               # Scroll vertically by delta pixels
reach-quantum --profile work act scroll <ref>             # Scroll element reference into view

# Shorthand aliases for common actions
reach-quantum --profile work click <ref>
reach-quantum --profile work fill <ref> "search query"
reach-quantum --profile work press Enter

# Evaluate a JavaScript expression in the active page's script realm (requires 'script' grant)
reach-quantum --profile work eval "document.title"
```

**Limits of `eval`:**
- On a page whose scripts stay busy, an evaluation can be refused as busy. Try again, or use `snapshot` and `locate`
  instead.
- Some forms are refused by name rather than run, for example a dynamic `import()` while the page's own module graph
  is still loading. The refusal and its reason are also written to the page's console log.

### Screenshots (`shot` / `screenshot`)

```bash
# Viewport PNG capture at 1x or 2x scale
reach-quantum --profile work shot --out viewport.png --scale 2

# Full-page capture (up to 4096 logical px tall) or single-element crop
reach-quantum --profile work shot --out full.png --full-page
reach-quantum --profile work shot --out button.png --ref e3@g1

# Vault-sealed capture (omitting --out stores an XChaCha20-Poly1305 sealed artifact in <profile>/artifacts/)
reach-quantum --profile work shot
```

For one-shot headless captures without starting a background daemon, you can also invoke the standalone renderer directly:

```bash
reach-quantum --width 1280 --height 800 --scale 2 --screenshot out.png https://example.com
```

### Cookies, Web Storage, Console, and Network Logs

```bash
# Cookies (RFC 6265bis encrypted cookie jar)
reach-quantum --profile work cookies get [--url https://example.com] [--name sid]
reach-quantum --profile work cookies set --url https://example.com --name pref --value dark --path /
reach-quantum --profile work cookies clear

# Origin-scoped localStorage
reach-quantum --profile work storage list [--origin https://example.com]
reach-quantum --profile work storage get --origin https://example.com --key theme
reach-quantum --profile work storage set --origin https://example.com --key theme --value midnight
reach-quantum --profile work storage remove --origin https://example.com --key theme
reach-quantum --profile work storage clear [--origin https://example.com | --all]

# Drained page console lines and recorded navigation events
reach-quantum --profile work console
reach-quantum --profile work network
```

## Stalled-Load Protection

In long-running automation daemons, one unresponsive third-party subresource should never wedge subsequent commands. Reach Quantum's daemon loop automatically cancels stalled background tab loads when opening or navigating new pages and enforces bounded load-age ceilings while keeping healthy active tabs responsive.
