# Deterministic Record and Replay

Reach Quantum can record live headless CLI or agent sessions into portable, human-readable intent transcripts and replay them deterministically. Unlike brittle pixel-coordinate macro recorders, recording happens directly at the browser's single capability admission gate, capturing semantic browser intents (`PAGES.NAVIGATE`, `PILOT.SNAPSHOT`, `PILOT.ACT`, and related operations) in exact sequence order.

## Security Properties

1. **Automatic secret redaction at source:** Before any admitted intent event enters the in-memory recording ring, Reach Quantum inspects its parameters and replaces password, passphrase, secret, and cookie-value inputs with `"[REDACTED_AT_SOURCE]"`. Raw credentials never enter recorded transcripts.
2. **Fail-closed cryptographic replay verification:** By default, `reach-quantum replay` **refuses** to execute unsigned replay files (`REPLAY_UNSIGNED_REFUSED`). Production automation runners pass `--verify-key <64-hex-ed25519-pubkey>` to verify an **`Ed25519`** signature (a high-speed 128-bit-security elliptic-curve digital signature scheme standardized in RFC 8032) over the canonical SHA-256 digest of the workflow steps before a single browser action runs. Local developers running ad-hoc unsealed recordings must opt in explicitly with `--allow-unsigned`.
3. **Privilege separation on replay and output paths:**
   - Replayed steps execute under the lowest caller privilege rank (`Replay`), preventing a replay tape from writing arbitrary host files or escalating session grants.
   - Only local CLI callers (`Cli` rank) may pass `--out <file>` to write a recording directly to disk (created atomically with `0600` owner-only permissions and path-traversal validation). Untrusted MCP callers receive the recorded transcript inline in the JSON-RPC response and are blocked from writing arbitrary host paths (`OUT_PATH_MCP_REFUSED`).

## Recording a Session

Start a headless session, subscribe the recorder with `record start`, perform any sequence of CLI (or MCP) actions, and emit the transcript with `record stop`:

```bash
# 1. Start a persistent headless session
reach-quantum --profile qa session start

# 2. Begin recording semantic intents as a JSON intent tape
reach-quantum --profile qa record start --lang json

# 3. Perform browser actions (password fields are automatically redacted at source)
reach-quantum --profile qa open https://example.com
reach-quantum --profile qa wait load --timeout 5000
reach-quantum --profile qa snapshot --displayed-only

# 4. Stop recording and write the transcript atomically to workflow.json
reach-quantum --profile qa record stop --lang json --out workflow.json
```

### Supported Output Formats (`--lang`)

`record start` and `record stop` accept `--lang <format>`:

| `--lang` | Format | Notes |
| :--- | :--- | :--- |
| `json` | Canonical JSON intent tape | Recommended for CI and production automation; supports inline cryptographic `Ed25519` `seal` objects verified by `--verify-key`. |
| `drune` | Structured `await intent("ROW", {...});` script | Default when `--lang` is omitted (used in `examples/04-record-and-replay.sh`). |
| `dpython` | Python-style `intent("ROW", {...})` transcript | Readable line-oriented script format accepted directly by `replay`. |
| `dweave` | Pipeline-style `intent ROW {...}` transcript | Compact declarative line format accepted directly by `replay`. |
| `dbasic` | Imperative script transcript | Line-oriented basic automation listing. |

## Signing and Replaying Workflows

### Replaying a Signed JSON Tape (Recommended for CI and Production)

A sealed JSON intent tape carries a `"steps"` array and a `"seal"` object computed over a domain-separated SHA-256 digest of the canonical JSON encoding of `"steps"`:

```json
{
  "steps": [
    {
      "row": "PAGES.NAVIGATE",
      "args": { "action": "url", "url": "https://example.com" }
    },
    {
      "row": "PILOT.SNAPSHOT",
      "args": { "displayed_only": true }
    }
  ],
  "seal": {
    "alg": "ed25519-sha256",
    "signature_hex": "<128-hex-char-ed25519-signature>"
  }
}
```

Verify the signature strictly against a trusted 32-byte (64-hex-character) `Ed25519` public key and replay every step:

```bash
reach-quantum --profile qa replay workflow.json \
  --verify-key <64-hex-char-ed25519-public-key>
```

If even a single character in `"steps"` or `"seal"` is modified, `reach-quantum` aborts before connecting to the browser daemon with:
`REPLAY_SEAL_INVALID: Ed25519 tape signature verification failed`.

### Replaying an Unsigned Local Script

During local test authoring (for example, replaying an unsealed `.json` or `.drune` recording on your workstation), pass `--allow-unsigned` explicitly:

```bash
reach-quantum --profile qa replay workflow.json --allow-unsigned
```

Running `reach-quantum --profile qa replay workflow.json` without `--verify-key` or `--allow-unsigned` fails closed with:
`REPLAY_UNSIGNED_REFUSED: replay tape has no verified cryptographic seal (supply --verify-key <ed25519_hex> or pass --allow-unsigned)`.

## Replay Output and Failure Handling

`replay` dispatches each recorded `(row, args)` pair sequentially through the session admission gate and prints a structured JSON summary:

```json
{
  "replayed": 2,
  "results": [
    { "row": "PAGES.NAVIGATE", "ok": true, "payload": { ... } },
    { "row": "PILOT.SNAPSHOT", "ok": true, "payload": { ... } }
  ]
}
```

Execution stops immediately on the first refused or failing step and exits with code `1`, reporting the exact intent row and refusal code so CI pipelines pinpoint regressions without cascading side effects.
