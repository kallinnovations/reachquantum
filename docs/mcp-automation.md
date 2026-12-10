# Native MCP Automation Guide

Reach Quantum includes a built-in **MCP** (Model Context Protocol, the open JSON-RPC 2.0 tool standard used by Claude Desktop, Cursor, and custom AI agents) server inside the main `reach-quantum` binary. AI clients connect directly over standard input and output (`stdio`) without external WebDriver processes, browser extensions, or remote debugging bridges.

## Architecture and Design Principles

1. **Zero access logic in the protocol bridge:** The `--mcp` layer only parses JSON-RPC 2.0 frames (supporting both newline-delimited JSON and `Content-Length:` framing) and maps static tool schemas onto Reach Quantum's internal intent engine. Every permission check happens in a single capability admission gate inside the browser session.
2. **Clean `stdout` framing:** Protocol responses on `stdout` are strictly valid JSON-RPC 2.0 frames. Any human-readable startup or Public Alpha evaluation notice is written exclusively to `stderr` so strict MCP clients never encounter non-JSON bytes on `stdout`.
3. **Opaque, generation-checked element references:** Instead of asking an LLM to guess fragile CSS selectors or pixel coordinates, `observe` / `snapshot` returns displayed semantic elements stamped with the current layout generation (for example, `e14@g3`, meaning element `14` at page generation `3`). If the page mutates before the agent acts, stale generation references can be detected deterministically rather than clicking the wrong button.
4. **Nonce-fenced prompt-injection defense:** Any tool output containing untrusted web page content (text, titles, URLs, DOM attributes, console logs, or cookies) is wrapped in a per-call 64-bit random hexadecimal nonce fence:
   ```text
   <<<UNTRUSTED_PAGE_CONTENT_8f3a1c90e4b27d11>>>
   ...page-derived data...
   <<<END_UNTRUSTED_PAGE_CONTENT_8f3a1c90e4b27d11>>>
   ```
   If a hostile web page embeds literal `<<<END_UNTRUSTED_PAGE_CONTENT_...` text in an attempt to break out of the data block and inject instructions into the AI model, Reach Quantum escapes the embedded delimiter prefix before returning the payload.

## Quick Start and Client Configuration

### Claude Desktop / Cursor (`mcpServers` JSON)

For research and summarization tasks where the AI agent should only read, pass `--read-only`. A read-only connection inspects the pages already open in its profile: it refuses `start`, `navigate` and `end`, as well as clicks, form input, scripts and cookie or storage writes. Open the pages first with an ordinary command, for example `reach-quantum --profile agent-research open https://example.com`, then connect the agent:

```json
{
  "mcpServers": {
    "reach-quantum-readonly": {
      "command": "/path/to/reach-quantum",
      "args": [
        "--mcp",
        "--profile",
        "agent-research",
        "--mcp-profile",
        "default",
        "--read-only"
      ]
    }
  }
}
```

For interactive workflows where the agent is permitted to navigate, fill fields, click elements, and manage tabs within an isolated browser profile:

```json
{
  "mcpServers": {
    "reach-quantum": {
      "command": "/path/to/reach-quantum",
      "args": [
        "--mcp",
        "--profile",
        "agent-work",
        "--mcp-profile",
        "extended"
      ]
    }
  }
}
```

If you hold an offline commercial `.rqlic` license file, append `"--license", "/path/to/license.rqlic"` to `"args"`.

## MCP Command-Line Flags

```text
reach-quantum --mcp [--profile <name>] [--socket <path>] [--license <path.rqlic>] \
  [--mcp-profile default|extended] [--read-only] [--empty-grants]
```

| Flag | Description |
| :--- | :--- |
| `--mcp` | Run the JSON-RPC 2.0 MCP server over `stdin` / `stdout`. |
| `--profile <name>` | Attach to (or automatically start) the persistent headless session for `<name>` (default: `default`). |
| `--socket <path>` | Override the local owner-only (`0600`) daemon IPC socket path. |
| `--mcp-profile default` | Expose the compact 6-tool profile (despite its name, not used unless you pass it) (`start`, `end`, `navigate`, `act`, `observe`, `extract`). Recommended when minimizing LLM tool-schema token usage. |
| `--mcp-profile extended` | Expose the full 24-tool profile covering multi-tab management, granular actions, waits, script evaluation, screenshots, console/network logs, cookies, storage, and intent recording (default when `--mcp-profile` is omitted). |
| `--read-only` | Enforce strict read-only admission on this MCP connection. Admits observation and capture calls on pages already open in the profile while refusing everything else (`start`, `end`, `navigate`, `act`, `evaluate`, cookie/storage writes, and tab mutations) with JSON-RPC error `-32001` (`DENIED`). |
| `--empty-grants` | Start with an empty capability grant set where every `tools/call` fails closed with `-32001` (`DENIED`). Useful for testing client error handling and verifying zero ambient authority in the MCP bridge. |
| `--license <path.rqlic>` | Path to a signed commercial `.rqlic` license file lifting Public Alpha session caps. |

## Tool Profiles

### 1. `default` Profile (6 Tools)

Designed for low-context-overhead agent loops:

| Tool | Intent Backing | Read-Only | Parameters | Purpose |
| :--- | :--- | :--- | :--- | :--- |
| `start` | `PAGES.PROFILE` | No | `profile?`, `url?`, `width?`, `height?` | Open or attach to a named Reach Quantum session, optionally navigating to an initial URL. |
| `end` | `PAGES.CLOSE` | No | `session_id?` | Flush encrypted profile state and close the session. |
| `navigate` | `PAGES.NAVIGATE` | No | `url?`, `action?` (`url`\|`back`\|`forward`\|`reload`), `page_id?` | Navigate to a URL or move through tab history. |
| `observe` | `PILOT.SNAPSHOT` | Yes | `displayed_only?` (default `true`), `include_hidden?`, `page_id?` | Return a semantic accessibility snapshot of visible elements with `e<id>@g<gen>` references. |
| `act` | `PILOT.ACT` | No | `action` (`click`\|`type`\|`press`\|`hover`\|`select`\|`scroll`), `ref?`, `value?`, `key?`, `dx?`, `dy?`, `page_id?` | Dispatch a real browser input action against a snapshot reference. |
| `extract` | `PAGES.SELECT` | Yes | `selector?`, `xpath?`, `mode?` (`text`\|`links`\|`selector`), `page_id?` | Extract visible text, links, or selector matches as nonce-fenced untrusted data. |

### 2. `extended` Profile (24 Tools)

Exposes fine-grained control across tabs, storage, diagnostics, and capture:

- **Tabs and Navigation (8 tools):** `page_open` (`url?`), `page_list` (), `page_switch` (`page_id`), `page_close` (`page_id?`), `navigate` (`url`, `page_id?`), `back` (`page_id?`), `forward` (`page_id?`), `reload` (`page_id?`).
- **Observation and Waiting (2 tools):** `snapshot` (`displayed_only?`, `page_id?`), `wait` (`predicate`, `timeout_ms?`, `page_id?`).
- **Real-Input Actions (6 tools):** `click` (`ref`, `page_id?`), `hover` (`ref`, `page_id?`), `type` (`ref`, `value`, `page_id?`), `press` (`key`, `ref?`, `page_id?`), `select` (`ref`, `value`, `page_id?`), `scroll` (`dx?`, `dy?`, `ref?`, `page_id?`).
- **Capture and Diagnostics (3 tools):** `screenshot` (`out?`, `full_page?`, `ref?`, `page_id?`), `console` (`page_id?`), `network` (`page_id?`).
- **Scripting and State (3 tools):** `evaluate` (`expression`, `page_id?`), `cookies` (`action`: `get`\|`set`\|`clear`, `url?`, `name?`, `value?`, `domain?`, `path?`), `storage` (`action`: `get`\|`set`\|`clear`, `origin?`, `key?`, `value?`).
- **Workflow Recording (2 tools):** `record_start` (`lang?`, `out?`), `record_stop` (`lang?`, `out?`).

## Security Containment for AI Agents

- **Privilege ranking and host filesystem protection:** Every caller carries an immutable privilege rank (`Human > Cli > Daemon > Mcp > Replay`). Callers at `Mcp` or `Replay` rank are prohibited from writing arbitrary host filesystem paths: passing a host `out` path to `record_stop` or redirecting `screenshot` outside `<profile>/artifacts/` is refused at admission (`OUT_PATH_MCP_REFUSED`). Screenshots captured by MCP agents without a host path are automatically encrypted inside `<profile>/artifacts/` using the profile's `XChaCha20-Poly1305` vault key.
- **Password masking on screenshots and snapshots:** Password input values (`<input type="password">`) are redacted from semantic snapshots and masked at exact layout box coordinates before PNG encoding during `screenshot` captures.
- **Granular daemon grant groups:** If you pre-start the background daemon via `reach-quantum serve --headless --profile agent-work --grant observe,navigate,capture`, the daemon itself enforces that bitmask for the lifetime of the session: even an MCP client connecting without `--read-only` cannot invoke `act`, `evaluate`, or `cookies` (`-32001 DENIED`).
- **User-Agent integrity:** Automation callers cannot spoof `User-Agent` or `Sec-CH-UA` client-hint headers (`UA_OVERRIDE_FORBIDDEN`).

## Verifying MCP Containment From the Shell

You can test the JSON-RPC 2.0 `stdio` loop directly from a terminal:

```bash
printf '%s\n%s\n%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"test","version":"1.0"}}}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}' \
  '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"observe","arguments":{}}}' \
  | reach-quantum --profile verify-mcp --mcp --mcp-profile default --empty-grants
```

Request `id: 3` deterministically returns JSON-RPC error `-32001` (`DENIED`).

## Public Alpha Session Caps

During the 60-day Public Alpha evaluation period, `--mcp` and `serve --headless` sessions allow up to **50 navigations** and **200 tool calls** per session (`PAGES.CLOSE` / `end` always remains permitted for clean shutdown). Once reached, subsequent calls return `ALPHA_EVAL_CAP_REACHED`. Passing a signed commercial license (`--license <path.rqlic>`) removes both session caps; contact **`info@kallinnovations.com`** for commercial licensing.
