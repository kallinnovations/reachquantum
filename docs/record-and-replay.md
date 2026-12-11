# Deterministic Record and Replay

Reach Quantum™ can record live headless CLI or agent sessions into portable JSON intent tapes and replay them deterministically. Unlike brittle pixel-coordinate macro recorders, recording happens directly at the browser's single capability admission gate, capturing semantic browser intents (`PAGES.NAVIGATE`, `PILOT.SNAPSHOT`, `PILOT.ACT`, and related operations) in exact sequence order.

## Security Properties

1. **Automatic secret redaction at source:** Before any admitted intent event enters the in-memory intent stream or recording ring, Reach Quantum inspects both field semantics (including `masked: true` replies from `<input type="password">` fields) and parameter names (any containing `password`, `passphrase` or `secret`), replacing raw secret inputs with `"[REDACTED_AT_SOURCE]"`. Raw passwords never reach disk. Cookie values set with `cookies set` are recorded as given, so do not record a session that sets a secret cookie.
2. **Fail-closed composite post-quantum tape verification:** By default, `reach-quantum replay` **refuses** to execute unsigned replay tapes (`REPLAY_UNSIGNED_REFUSED`). Production automation runners seal tapes with a composite post-quantum signature combining **`Ed25519`** (classical RFC 8032 elliptic-curve signatures with strict canonical verification) and **`SLH-DSA-SHA2-128s`** (NIST FIPS 205 stateless hash-based post-quantum signatures, whose security relies solely on SHA-256 hash resistance) over the canonical SHA-256 digest of `"steps"`. Verification via `--verify-key <key.pub|128-hex>` checks **both** signatures under disjoint signing contexts before connecting to the browser daemon; if either signature is missing, malformed, or tampered with—or if a legacy classical-only key is supplied—replay aborts immediately. Local developers running ad-hoc unsealed recordings must opt in explicitly with `--allow-unsigned`.
3. **Privilege separation on replay and output paths:**
   - Replayed steps execute under the lowest caller privilege rank (`Replay`), preventing a replay tape from writing arbitrary host files or escalating session grants.
   - Only local CLI callers (`Cli` rank) may pass `--out <file>` to write a recording directly to disk (created atomically with `0600` owner-only permissions and symlink/path-traversal validation). Untrusted MCP callers receive the recorded transcript inline in the JSON-RPC response and are blocked from writing arbitrary host paths (`OUT_PATH_MCP_REFUSED`).

## Recording a Session

Start a headless session, subscribe the recorder with `record start --lang json`, perform any sequence of CLI (or MCP) actions, and emit the JSON intent tape with `record stop`:

```bash
# 1. Start a persistent headless session
reach-quantum --profile qa session start

# 2. Begin recording semantic intents as a JSON intent tape
reach-quantum --profile qa record start --lang json

# 3. Perform browser actions (password inputs are automatically redacted at source)
reach-quantum --profile qa open https://example.com
reach-quantum --profile qa wait load --timeout 5000
reach-quantum --profile qa snapshot --displayed-only
reach-quantum --profile qa act fill e2@g1 "alice@example.com"
reach-quantum --profile qa act fill e3@g1 "example-password"

# 4. Stop recording and write the transcript atomically to workflow.json
reach-quantum --profile qa record stop --lang json --out workflow.json
```

When `--out` ends in `.json`, `record stop` also infers `--lang json` automatically.

## Generating Keys, Signing, and Replaying Tapes

### 1. Generate a Composite Post-Quantum Signing Keypair

`record keygen` draws entropy directly from the operating system's cryptographic RNG and writes two files: `<prefix>.key` (owner-only `0600`, private key — never commit to version control) and `<prefix>.pub` (`0644`, 64-byte / 128-hex-character composite public key):

```bash
reach-quantum record keygen --out ci-replay
# Writes ci-replay.key (0600) and ci-replay.pub
```

Pass `--force` to overwrite an existing keypair.

### 2. Seal a Recorded JSON Intent Tape

`record sign` computes the canonical SHA-256 digest of `"steps"`, signs it with both `Ed25519` and `SLH-DSA-SHA2-128s`, self-verifies the output before writing, and saves the sealed JSON tape:

```bash
reach-quantum record sign workflow.json --key ci-replay.key --out workflow.signed.json
```

Omitting `--out` updates `workflow.json` in place atomically.

A sealed JSON intent tape carries a `"steps"` array and a composite post-quantum `"seal"` object:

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
    "alg": "ed25519+slh-dsa-sha2-128s",
    "ed25519_sig_hex": "<128-hex-char-ed25519-signature>",
    "slh_dsa_sig_hex": "<15712-hex-char-slh-dsa-sha2-128s-signature>"
  }
}
```

### 3. Verify and Replay a Sealed Tape (Recommended for CI and Production)

Pass either the `.pub` file path or the raw 128-hex-character composite public key to `--verify-key`:

```bash
reach-quantum --profile qa replay workflow.signed.json --verify-key ci-replay.pub
```

Verification runs offline before `reach-quantum` even opens the daemon socket. If a single byte in `"steps"`, `"ed25519_sig_hex"`, or `"slh_dsa_sig_hex"` is modified—or if the wrong key is supplied—execution aborts immediately with `REPLAY_SEAL_INVALID`.

### 4. Replaying an Unsigned Local Tape

During local test authoring on your own workstation, pass `--allow-unsigned` explicitly:

```bash
reach-quantum --profile qa replay workflow.json --allow-unsigned
```

Running `reach-quantum --profile qa replay workflow.json` without `--verify-key` or `--allow-unsigned` fails closed with `REPLAY_UNSIGNED_REFUSED`.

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

Execution stops immediately on the first refused or failing step and exits with code `1`, reporting the exact step and refusal code so CI pipelines pinpoint regressions without cascading side effects.
