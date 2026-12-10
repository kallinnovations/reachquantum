# Offline Single-File Snapshots (`.rqsp`)

Reach Quantum saves any rendered web page into a compact, self-contained single-file snapshot with the **`.rqsp`** extension (Reach Quantum Snapshot Page). Typical articles, boarding passes, documentation pages, and dashboards compress to well under **`100 KB`** (often `5 KB` to `35 KB`) and reopen instantly with zero network traffic.

## Why `.rqsp` Instead of HTML Folders or MHTML

Traditional browsers save offline pages either as a sprawling `Page_files/` directory of raw HTML, external CSS stylesheets, and executable JavaScript bundles, or as multi-megabyte MHTML archives that re-run the full HTML/CSS parser on every open.

`.rqsp` takes a fundamentally different approach:

1. **Pre-computed layout in DOBJ format:** Instead of saving raw markup and scripts, Reach Quantum serializes the page's finalized visual publication (positioned layout boxes, shaped text runs, paint layers, scroll-fader section headings, and bounded inline image assets) using **DOBJ format** (Reach Quantum's compact, schema-checked binary serialization protocol), compressed with RFC 1950 zlib.
2. **Inert by design (zero script execution on open):** Reopening a `.rqsp` file runs zero HTML parsing, zero CSS cascade resolution, zero network requests, and zero JavaScript (`js_enabled = false`). Archived snapshots are pure, scrollable, searchable visual documents that cannot execute dormant scripts or phone home when opened offline.
3. **Cryptographic integrity check (`SHA-256`):** Every `.rqsp` file carries a 42-byte header (`4`-byte `RQSP` magic, `1`-byte schema version, `1`-byte compression flags, `4`-byte canonical uncompressed byte length, and a `32`-byte SHA-256 digest of the canonical uncompressed payload). Reach Quantum verifies header bounds, exact decompressed byte length, and the SHA-256 digest before admitting the page into the renderer. Flipping a single bit in the file causes deterministic rejection (`SNAPSHOT_SHA256_MISMATCH` or `SNAPSHOT_DECOMPRESS_FAILED`).
4. **Source-level password stripping and pre-allocation bounds:** Any `<input type="password">` value present on the live page is cleared to an empty string before serialization so credentials never enter a `.rqsp` file. Decoders enforce strict pre-allocation caps (`16 MiB` maximum uncompressed payload, bounded box/text/layer/heading counts, `64 KiB` maximum inline asset budget, and zero trailing bytes) so malformed files cannot trigger large allocations.

### Limits

- **Large images are left out.** A snapshot keeps images up to 32 KiB each and 64 KiB in total. Larger images are left out of the file, and their space on the page stays blank.
- **Snapshots are checked, not encrypted.** A `.rqsp` file is protected against tampering by its SHA-256 digest, but it is not encrypted: anyone who can read the file can read the page it holds, including snapshots saved into your profile.

## Desktop Keyboard Shortcut

In the interactive Reach Quantum desktop app, press **`Cmd+Shift+S`** on macOS (or **`Ctrl+Shift+S`** on Linux and Windows) to save the active tab into `<profile>/Snapshots/<slug>-<timestamp>.rqsp`. A Midnight Glass status toast confirms the file size and SHA-256 verification status.

## CLI Usage (`snapshot-file`)

You can create, verify, inspect, and render `.rqsp` files directly from the command line without a running daemon.

### Saving a Snapshot

Save from a live URL:

```bash
reach-quantum snapshot-file save article.rqsp \
  --url https://example.com \
  --width 1280 --height 800 \
  --json
```

Save completely offline from a local HTML file:

```bash
reach-quantum snapshot-file save dashboard.rqsp \
  --html ./bench-dashboard.html \
  --width 1280 --height 800 \
  --scale 1 \
  --json
```

Example `--json` receipt:

```json
{
  "path": "dashboard.rqsp",
  "url": "file:///.../bench-dashboard.html",
  "title": "Reach Quantum Benchmark Dashboard",
  "encoded_bytes": 4812,
  "raw_bytes": 19440,
  "under_100kb": true,
  "boxes": 142,
  "texts": 96,
  "headings": 6,
  "sha256": "6b8e..."
}
```

### Opening, Verifying, and Rendering Offline

Verify a `.rqsp` file offline (checking magic, version, bounds, zlib stream, and SHA-256 digest) and print its metadata:

```bash
reach-quantum snapshot-file open article.rqsp --json
```

Render an offline `.rqsp` file straight to a Retina PNG screenshot at a specific vertical scroll offset (zero network sockets opened):

```bash
reach-quantum snapshot-file open article.rqsp \
  --screenshot article-scrolled.png \
  --width 1280 --height 800 \
  --scale 2 \
  --scroll-y 320
```

### `snapshot-file` Flag Reference

| Subcommand / Flag | Description |
| :--- | :--- |
| `snapshot-file save <out.rqsp>` | Render a URL or local HTML file and write a zlib-compressed, SHA-256-verified `.rqsp` snapshot. |
| `snapshot-file open <in.rqsp>` | Verify and open an existing `.rqsp` file in strict offline mode (`0 B` network). |
| `--url <url>` | Source URL to load when saving (or label URL when paired with `--html`). |
| `--html <file>` | Local HTML file path to render offline when saving. |
| `--width <px>` / `--height <px>` | Logical viewport dimensions in CSS pixels (default: `1280` x `800`). |
| `--screenshot <out.png>` | On `open`, render the verified snapshot (including Midnight Glass chrome and scroll fader headings) to a lossless PNG file. |
| `--scale <1\|2>` | Raster scale factor for `--screenshot` (`1` for standard DPI, `2` for Retina / HiDPI). |
| `--scroll-y <px>` | On `open`, scroll the restored page vertically to `<px>` CSS pixels before capturing `--screenshot`. |
| `--require-gpu` | On `open --screenshot`, fail with exit status rather than falling back to software rasterization if no hardware GPU is available. |
| `--json` | Global flag (usable before or after `snapshot-file`) emitting machine-readable JSON metadata on `stdout`. |
