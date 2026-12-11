# Third Eye

People like to say the web browser is the new operating system. If that's true, we thought ours deserved a real
kernel. As it happens, we had one lying around in the basement: a modern, priority-based, preemptive multitasking
kernel, written in Rust. So we adapted it to our browser and called it Third Eye.

Third Eye's policy core, which decides each tab's priority, is no_std Rust with no unsafe code; each operating
system's own scheduler carries out those decisions through its priority controls.

Here is what it does for you. A page can be slow. It should not take the window, or your other tabs, down with it.

Other browsers also slow down background tabs and give your input priority. What we add is this:

- the window keeps working (you can scroll, select, copy and click) while the page itself is stuck;
- background tabs are frozen at zero CPU after 5 minutes hidden, not just slowed, on macOS, Windows and Linux;
- a tab whose page crashed, or was closed for not answering, stays readable instead of turning into an error page.

Every before-and-after number on this page compares Reach Quantum with and without the Third Eye change, on the same
machine and the same pages. None of them is a comparison with another browser.

## What you notice

### A busy page never freezes the window

While a page's own script is stuck, you can still scroll the page and the panels inside it, select text, copy it, and
click. The selection follows your pointer in about 25 ms, even during a 5-second page freeze.

Clicks you make during a freeze are delivered to the page, in order, as soon as its script is free.

*Measured on a Linux server, 2026-12-10:* the [busy page](../examples/busy.html) running its 5-second script; time
from pointer movement to the updated selection on screen while the script ran, best of three runs.

### Your input goes first

When you type into a page that is still loading, your keys do not wait for the page to finish loading. On a large,
script-heavy sample page, the first keypress registered in 0.23 s instead of 7.2 s while the page was still loading
scripts.

*Measured on a Linux server under load, 2026-12-10:* release builds, a large live sample page, a key pressed as soon
as the page first appeared; time until the page received the key, two runs each way.

### Background tabs cost almost nothing

Tabs you are not looking at are capped to a small share of the CPU, or frozen at zero. This works on macOS, Windows
and Linux. Two hidden tabs of busy sample news pages went from 92% to 3% of a CPU core over 60 seconds.

*Measured on a Linux server under load, 2026-12-09:* release builds, two busy live sample news pages loaded, then
hidden behind another tab; CPU used by the two hidden tabs together over the next 60 seconds, three runs each way. A frozen
tab used no CPU at all, measured on a MacBook Air, a Windows 11 laptop and a Linux server, 2026-12-09 and 2026-12-10.

### The window stays smooth under load

With 40 busy background tabs, the browser's worst stall before a click fell from about 45 ms to about 7 ms.

*Measured on an Apple silicon MacBook Air, 2026-12-10:* 40 background tabs each running a script that never rests;
the longest time the browser window was unable to respond before each click, five runs each way.

### Hidden tabs shrink

A tab you have not looked at for 5 minutes is frozen, and on macOS and Linux it gives most of its memory back. After five minutes hidden, a heavy
sample news page drops from about 165 MB to about 35 MB. When you switch back to it, it comes back as you left it.

*Measured on a Linux server, 2026-12-09:* a heavy live sample news page loaded, then hidden; memory of that tab's process before it was
hidden and after it was frozen, five runs. For the measurement the 5-minute wait was shortened to 5 seconds; with the
default setting the same drop comes 5 minutes after you hide the tab.

### Stop works on a runaway page

If a page stops answering your input for more than 10 seconds, a notice offers **Stop script**, and then **Close
tab**. Stop script halts the page's scripts and leaves the page readable: you can still scroll, select and copy what
it shows, and its links still work.

*Tested 2026-12-09* with the busy page's **Freeze until stopped** button.

### Tabs are always there

When a tab's page crashes, is ended by the system for want of memory, or is closed with **Close tab**, the tab keeps
the last picture of the page instead of showing an error. You can still scroll it, find text in it, select and copy,
and see where its links go. The tab is marked **Not live**, with the time of the picture, so you always know it is
not the running page. Click a plain link and it opens; click a button, a menu or a form, or start typing, and the
page starts again behind the picture.

The same pictures make a restart instant: when you reopen Reach Quantum, every restored tab shows its last picture
straight away, marked not live, while the live page loads behind it. The pictures are encrypted on disk with your
profile's key, a picture that has been tampered with is never shown, private windows keep nothing, a page that asks
not to be stored is kept in memory only, and clearing your browsing history clears them all.

*Tested 2026-12-09 and 2026-12-10* by ending a tab's page from outside the browser, and by quitting and killing the
browser with tabs open. Restoring a large (4 MB) picture took at most 82 ms on a Linux server and 40 ms on a MacBook
Air.

### Idle costs nothing

A still page does no work. When nothing on screen changes and no network data, timer or animation is due, Reach
Quantum uses no CPU. That matters for battery life.

*Measured on Windows 11 and Ubuntu 24.04 (Intel Core i9-9900X), 2026-12-06:* five open tabs at rest, CPU time of
every Reach Quantum process over 10 seconds: `0.0%` (`0 ms`). This is proof `02-zero-idle-cpu` in
[`verify.sh`](../verify.sh) and [`verify.ps1`](../verify.ps1), so you can run it yourself; see [Benchmarks](benchmarks.md).

### Scripts compile in the background on spare cores

On a first visit, the work of preparing a page's scripts is spread over spare processor cores instead of the page's
own thread. On a script-heavy sample sign-in page, the first visit spent 4.8 s of page-thread CPU instead of 7.5 s.

*Measured on a Linux server under load, 2026-12-10:* a script-heavy live sample sign-in page, first visit with an
empty profile; CPU time on
the page's own thread until the page was first idle, median of three runs each way.

### A post-quantum badge you can check

The address bar shows a post-quantum badge when the page you are looking at was loaded over a post-quantum key
exchange (`X25519MLKEM768`), and does not show it when it was not.

![The address bar on a sample page loaded over the post-quantum key exchange X25519MLKEM768: the PQ badge is shown](assets/pq-badge.png)

![The address bar on a sample page loaded over a classical key exchange: no PQ badge](assets/pq-badge-absent.png)

*Checked on a MacBook Air, 2026-12-10:* sample pages served with a post-quantum key exchange show the badge, and a
sample page served without one does not. An independent OpenSSL client agreed on every page checked.

## See it yourself

### A page that freezes

Use [`examples/busy.html`](../examples/busy.html). Serve its folder with any local web server, for example
`python3 -m http.server 8000`, and open `http://localhost:8000/busy.html` in Reach Quantum.

1. Press **Freeze for 5 seconds**. While the page is frozen, scroll the page, scroll the bordered panel, drag to
   select a few paragraphs, and copy them (`Cmd+C` on macOS, `Ctrl+C` elsewhere). Paste into another app.
2. Press **Freeze for 5 seconds** again, then click **Count my clicks** three times during the freeze. When the
   freeze ends, the count shows your clicks.
3. Press **Freeze until stopped**. This script never ends. Try to use the page; after 10 seconds a notice offers
   **Stop script**. Choose it. The page stops running script and stays readable.

You can open the same page in the browser you use now and compare.

### Background tabs and memory

1. Open two busy pages of your choice, for example large news pages, in two tabs and let them finish loading.
2. Switch to a third tab, so both are hidden.
3. Watch the Reach Quantum processes in Activity Monitor (macOS), Task Manager (Windows) or `top` (Linux) for a
   minute. Each tab runs in its own process. The hidden tabs' CPU falls to near zero. After 5 minutes hidden, they
   are frozen, and on macOS and Linux their memory drops.
4. Switch back to one of them. It comes back as you left it.

### Your input first

Open a large, script-heavy page with a search box and start typing into it as soon as the page appears, while it is still loading. Your keys arrive without waiting for the page to finish loading.

### Idle

Leave a few finished pages open and do nothing. Reach Quantum's CPU in your system monitor stays at zero. For a
measured number, run proof `02-zero-idle-cpu`, as described in [Benchmarks](benchmarks.md).

### The post-quantum badge

Visit a few large sites and look for the post-quantum badge in the address bar: it is shown where the site offers
a post-quantum key exchange, as many sites behind large content-delivery networks now do, and not shown where it
does not. To check the key exchange from the command line, run `./verify.sh --online`
(proof `04-post-quantum`).

## Coming next

This alpha has the first part of Third Eye. These are the goals for the rest of it: what we are building next, not
promises with dates. Each ships when it passes its own measured test.

- **A graphics crash never costs you your tabs.** Drawing moves into a process of its own, apart from the part of the
  browser that holds your windows, tabs, focus and what you are typing. If a graphics driver fails, drawing restarts
  and the window comes back within a few frames, with every tab, the focused field and your half-typed text as they
  were, and no page has to load again.
- **Your typing never waits on drawing.** Your keys and clicks are handled before any frame is drawn, so a slow frame
  can never delay them, and the added step costs at most one frame.
- **The busy-page promise on every machine.** On a computer with a single core, and in a few special modes, a page's
  script can still share time with the window today. Next, a page's script never runs on the window's own thread, so a
  busy page cannot slow your scrolling or typing on any machine.
- **The same kernel, all the way down.** The full priority core of the kernel Third Eye comes from takes over the
  browser's own work: work done for the tab you are looking at runs at that tab's priority, wherever in the browser it
  happens, and lower-priority work keeps moving slowly rather than waiting forever behind it. The browser's record of
  windows, tabs, focus and input will be generated from the same contract as the kernel's own, rather than written by
  hand.
- **Idle means idle in automation too.** A headless or automated session with busy pages open in the background will
  cost no more than the pages themselves, as the desktop window already does.
- **Back and forward from the picture.** Going back or forward shows the page's last picture at once, marked not live,
  while it loads behind it.

## Limits

- **A page's own heavy script still runs as long as it runs.** Third Eye keeps the window and your other tabs
  responsive around it. It does not make that script finish sooner. Anything the page itself must do in answer to
  you, such as opening a menu its script draws, waits until the script is free.
- **Hidden pages pause.** A hidden page's scripts run rarely, and after 5 minutes not at all. A page that expects to
  keep working in the background, such as a web chat or a countdown, catches up when you switch back to it.
  Background push notifications are not enabled in this alpha.
- **Moving pages use the processor.** Idle costs nothing only when nothing is happening. A page that animates, plays
  something or runs timers uses the processor while you are looking at it.
- **Spare cores need to exist.** On a machine with a single core there are no spare cores, so script preparation
  gets no faster. The gain is on a first visit; later visits reuse what was prepared.
- **The badge describes the page itself.** It shows how the page you are looking at was loaded, not every picture
  or script the page pulls in from other sites.
- **Your numbers will differ.** Sites change every day, and every number here was measured on one machine under the
  stated conditions. The method for each is in [Benchmarks](benchmarks.md#5-third-eye-responsiveness-background-tabs-and-memory).
- **Desktop measurements.** Every number on this page was measured on desktop builds.
