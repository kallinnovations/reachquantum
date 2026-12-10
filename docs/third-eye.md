# Third Eye

Third Eye is the part of Reach Quantum that keeps the browser window in charge of the pages, not the other way
round. A page can be slow. It should not take the window, or your other tabs, down with it.

Third Eye comes from D/OS, the operating system we build. D/OS is designed so that the interface answers first and
nothing running underneath can freeze it. Reach Quantum uses the same kernel design.

Other browsers also slow down background tabs and give your input priority. What we add is this:

- the window keeps working (you can scroll, select, copy and click) while the page itself is stuck;
- background tabs go to zero CPU, not just slower, on macOS, Windows and Linux;
- the same kernel design runs our own operating system.

Every before-and-after number on this page compares Reach Quantum with and without the Third Eye change, on the same
machine and the same pages. None of them is a comparison with another browser.

## What you notice

### A busy page never freezes the window
<!-- launch-trim TE1 wave w4 (scroll, panels, click) / w4-or-w5 (selection, copy) -->

While a page's own script is stuck, you can still scroll the page and the panels inside it, select text, copy it, and
click. The selection follows your pointer in about 25 ms, even during a 5-second page freeze.

When you click during a freeze, the click goes to what you clicked, and the page receives it as soon as its script
is free.

*Measured:* a test page that runs a 5-second script, the same as the one in [See it yourself](#see-it-yourself);
time from pointer movement to the updated selection on screen, while the script ran.
<!-- CONFIRM machine (Air?) -->

### Your input goes first
<!-- launch-trim TE2 wave w4 -->

When you type into a page that is still loading, your keys do not wait for the page to finish loading. On GitHub, the first keypress registered in 0.23 s instead of 7.2 s while the page was still loading scripts.

*Measured:* github.com, a key pressed as soon as the page first appeared, while it was still loading and running its
scripts; time until the page received the key.
<!-- CONFIRM machine -->

### Background tabs cost almost nothing
<!-- launch-trim TE3 wave w3/w4 -->

Tabs you are not looking at are capped to a small share of the CPU, or frozen at zero. This works on macOS, Windows
and Linux. Hidden CNN and BBC tabs went from 92% to 3% of a CPU over 60 seconds.

*Measured:* cnn.com and bbc.com loaded, then hidden behind another tab; CPU used by those tabs over the next
60 seconds.
<!-- CONFIRM machine; confirm "92% to 3%" is the CNN+BBC pair combined or each -->

### The window stays smooth under load
<!-- launch-trim TE4 wave w4 -->

With 40 busy background tabs, the browser's worst stall before a click fell from about 45 ms to about 7 ms.

*Measured:* Apple silicon MacBook Air, 40 background tabs each running a script that never rests; the longest time
the browser window was unable to respond before each click.

### Hidden tabs shrink
<!-- launch-trim TE5 wave w4 -->

A tab you are not looking at gives most of its memory back. A hidden CNN tab drops from about 165 MB to about
35 MB. When you switch back to it, it comes back as you left it.

*Measured:* cnn.com loaded, then hidden; memory of that tab's process before and after.
<!-- CONFIRM machine; confirm how long the tab must stay hidden before it shrinks -->

### Stop works on a runaway page
<!-- launch-trim TE6 wave w4 -->

If a page's script runs away, Stop halts the page's scripts and leaves the page readable. You can still scroll,
select and copy what it shows.

*Measured:* a test page whose script never ends (the second button in [See it yourself](#see-it-yourself)).
<!-- CONFIRM the Stop control's name in the GUI (toolbar button? key?) -->

### Idle costs nothing
<!-- launch-trim TE7 wave w2/w3 (confirm) -->

A still page does no work. When nothing on screen changes and no network data, timer or animation is due, Reach
Quantum uses no CPU. That matters for battery life.

*Measured:* proof `02-zero-idle-cpu` in [`verify.sh`](../verify.sh) and [`verify.ps1`](../verify.ps1): five open tabs
at rest, CPU time of every Reach Quantum process over 10 seconds: `0.0%` (`0 ms`). You can run it yourself; see
[Benchmarks](benchmarks.md).

### Scripts compile in the background on spare cores
<!-- launch-trim TE9 wave w4 -->

On a first visit, the work of preparing a page's scripts is spread over spare processor cores instead of the page's
own thread. On Microsoft sign-in, the first visit spent 4.8 s of page-thread CPU instead of 7.5 s.

*Measured:* login.live.com, first visit with an empty profile; CPU time on the page's own thread.
<!-- CONFIRM machine and core count -->

### A post-quantum badge you can check
<!-- launch-trim TE8 wave w4 -->

The toolbar shows when a site used a post-quantum key exchange (`X25519MLKEM768`) to load the page, for example
Cloudflare and Wikipedia, and does not show it when the site did not.

*Measured:* cloudflare.com and wikipedia.org (badge shown), and sites that do not offer a post-quantum key exchange
(no badge).

## See it yourself

### A page that freezes

Save this as `busy.html` in an empty folder:

```html
<!doctype html>
<meta charset="utf-8">
<title>Busy page test</title>
<p>
  <button onclick="busy(5000)">Freeze for 5 seconds</button>
  <button onclick="busy(Infinity)">Freeze until stopped</button>
  <button onclick="clicks.textContent = ++n">Count my clicks</button>
  Clicks: <span id="clicks">0</span>
</p>
<div id="panel" style="height: 160px; overflow: auto; border: 1px solid gray"></div>
<div id="text"></div>
<script>
  let n = 0;
  function busy(ms) { const end = Date.now() + ms; while (Date.now() < end) {} }
  for (let i = 1; i <= 100; i++) panel.insertAdjacentHTML("beforeend", "<p>Panel line " + i + "</p>");
  for (let i = 1; i <= 200; i++) text.insertAdjacentHTML("beforeend", "<p>Paragraph " + i + ". Select me and copy me.</p>");
</script>
```

Serve the folder with any local web server, for example `python3 -m http.server 8000`, and open `http://localhost:8000/busy.html` in Reach Quantum.

1. Press **Freeze for 5 seconds**. While the page is frozen, scroll the page, scroll the bordered panel, drag to
   select a few paragraphs, and copy them (`Cmd+C` on macOS, `Ctrl+C` elsewhere). Paste into another app.
2. Press **Freeze for 5 seconds** again, then click **Count my clicks** three times during the freeze. When the
   freeze ends, the count shows your clicks.
3. Press **Freeze until stopped**. This script never ends. Press Stop. The page stops running script and stays
   readable.

You can open the same page in the browser you use now and compare.

### Background tabs and memory

1. Open cnn.com and bbc.com in two tabs and let them finish loading.
2. Switch to a third tab, so both are hidden.
3. Watch the Reach Quantum processes in Activity Monitor (macOS), Task Manager (Windows) or `top` (Linux) for a
   minute. Each tab runs in its own process. The hidden tabs' CPU falls to near zero and their memory drops.
4. Switch back to cnn.com. It comes back as you left it.

### Your input first

Open a large repository page on github.com and start typing into the page's search box as soon as the page
appears, while it is still loading. Your keys arrive without waiting for the page to finish loading.

### Idle

Leave a few finished pages open and do nothing. Reach Quantum's CPU in your system monitor stays at zero. For a
measured number, run proof `02-zero-idle-cpu`, as described in [Benchmarks](benchmarks.md).

### The post-quantum badge

Visit cloudflare.com or wikipedia.org and look at the toolbar for the post-quantum badge. Then visit a site that does
not offer a post-quantum key exchange; the badge is not shown. To check the key exchange from the command line, run
`./verify.sh --online` (proof `04-post-quantum`).

## Limits

- **A page's own heavy script still runs as long as it runs.** Third Eye keeps the window and your other tabs
  responsive around it. It does not make that script finish sooner. Anything the page itself must do in answer to
  you, such as opening a menu its script draws, waits until the script is free.
- **Hidden pages pause.** A hidden page's scripts run rarely or not at all. A page that expects to keep working in
  the background, such as a web chat or a countdown, catches up when you switch back to it. Background push
  notifications are not enabled in this alpha.
- **Spare cores need to exist.** On a machine with a single core there are no spare cores, so script preparation
  gets no faster. The gain is on a first visit; later visits reuse what was prepared.
- **The badge describes the page itself.** It shows how the page you are looking at was loaded, not every picture
  or script the page pulls in from other sites.
- **Your numbers will differ.** Sites change every day, and every number here was measured on one machine under the
  stated conditions. The method for each is in [Benchmarks](benchmarks.md#5-third-eye-responsiveness-background-tabs-and-memory).
- **Desktop measurements.** Every number on this page was measured on desktop builds. On iOS, background apps follow
  Apple's own rules.
