# Midnight Glass

Reach Quantum's **Midnight Glass™** interface (paired with an automatic **Daylight** light mode) was designed alongside the engine. It is drawn directly as a hardware-accelerated GPU scene (Metal on macOS and iOS, Vulkan on Linux, Direct3D and Vulkan on Windows), with zero HTML/CSS/Electron UI overhead.

![Reach Quantum in Midnight Glass on desktop: a sample article page loaded over a post-quantum key exchange, with the PQ badge in the address bar, the floating Swoop Rail, hanging tabs and the scroll fader on the window edge](./assets/midnight-glass-desktop.png)

- **Bottom Swoop Rail™ and hanging tabs:** Desktop and mobile windows keep the top of the viewport clear for reading, placing navigation controls and the post-quantum address bar inside a centered floating glass pill near the bottom edge, with full-title ruled-curve tabs hanging below it (lifted above the OS home-indicator gesture zone on phones).
- **Arc view (the Fan):** Opening the Fan raises tabs as upright pills riding a curved arc that bows inward from the window edge (right edge on desktop, thumb-side left edge on phones). Selecting or scrolling along the arc opens a live, aspect-accurate page preview card beside the pill, with the tab's CPU and memory.
- **Card cascades (the Deck):** Opening the Deck arranges tabs by group into side-by-side window card cascades, with a live header counting open tabs, sleeping tabs at `0.0%` CPU and total memory, and an instant filter bar at the foot.
- **Fork tabs (`Cmd/Ctrl+Shift+F`):** Forks any tab into an isolated sibling branch (`Fork #1`, `Fork #2`) with a deep-cloned in-memory cookie jar and private cache. Closing the forked tab drops its state in `O(1)` without touching the parent session.
- **Scroll fader:** The scroll fader straddles the window edge with no opaque scrollbar gutter, and places subtle tick marks at document headings for fast navigation in long articles.
- **Post-quantum badge:** The address bar shows when the page you are looking at was loaded over the post-quantum key exchange `X25519MLKEM768`, and not when it was not.

<p align="center">
  <img src="./assets/pq-badge.png" width="440" alt="The address bar on a sample page loaded over the post-quantum key exchange X25519MLKEM768: the PQ badge is shown" /><br />
  <img src="./assets/pq-badge-absent.png" width="440" alt="The address bar on a sample page loaded over a classical key exchange: no PQ badge" />
</p>

The Midnight Glass™ design, its Swoop Rail™, hanging-tab silhouette, Arc/Fan and Card/Deck layouts, visual assets, icons and shaders are proprietary to Kall Innovations, LLC; see the licensing section of the [README](../README.md#licensing-intellectual-property-and-third-party-notices).
