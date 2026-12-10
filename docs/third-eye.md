# Third Eye

People like to say the web browser is the new operating system. If that's true, we thought ours deserved a real
kernel. As it happens, we had one lying around in the basement: a modern, priority-based, preemptive multitasking
kernel, written in no_std Rust, with no unsafe code in its scheduler or its policies. So we adapted it to our browser
and called it Third Eye.
<!-- launch-trim THIRD-EYE-CORE w5: keep the line above only if w5 moves the Third Eye decision code into the shared no_std kernel. If not, the sentence becomes, word for word as in the README: "As it happens, we had one lying around in the basement: a modern, priority-based, preemptive multitasking kernel, written in Rust. So we adapted it to our browser and called it Third Eye." -->

Here is what it does for you. A page can be slow. It should not take the window, or your other tabs, down with it.

Other browsers also slow down background tabs and give your input priority. What we add is this:

- the window keeps working (you can scroll, select, copy and click) while the page itself is stuck;
- background tabs go to zero CPU, not just slower, on macOS, Windows and Linux.

Every before-and-after number on this page compares Reach Quantum with and without the Third Eye change, on the same
machine and the same pages. None of them is a comparison with another browser.

## What you notice

### A busy page never freezes the window
<!-- launch-trim TE1 wave w4 (scroll, panels, click) / w4-or-w5 (selection, copy) -->

While a page's own script is stuck, you can still scroll the page and the panels inside it, select text, copy it, and
click. The selection follows your pointer in about 25 ms, even during a 5-second page freeze.

Clicks you make during a freeze are delivered to the page, in order, as soon as its script is free.

*Measured on a Linux server, 2026-12-10:* the [busy page](../examples/busy.html) running its 5-second script; time
from pointer movement to the updated selection on screen while the script ran, best of three runs.

### Your input goes first
<!-- launch-trim TE2 wave w4 -->

When you type into a page that is still loading, your keys do not wait for the page to finish loading. On GitHub, the
first keypress registered in 0.23 s instead of 7.2 s while the page was still loading scripts.

*Measured on a Linux server under load, 2026-12-10:* release builds, live github.com, a key pressed as soon as the
page first appeared; time until the page received the key, two runs each way.

### Background tabs cost almost nothing
<!-- launch-trim TE3 wave w3/w4 -->

Tabs you are not looking at are capped to a small share of the CPU, or frozen at zero. This works on macOS, Windows
and Linux. Hidden CNN and BBC tabs went from 92% to 3% of a CPU core over 60 seconds.

*Measured on a Linux server under load, 2026-12-09:* release builds, live cnn.com and bbc.com loaded, then hidden
behind another tab; CPU used by the two hidden tabs together over the next 60 seconds, three runs each way. A frozen
tab used no CPU at all, measured on a MacBook Air, a Windows 11 laptop and a Linux server, 2026-12-09 and 2026-12-10.

### The window stays smooth under load
<!-- launch-trim TE4 wave w4 -->

With 40 busy background tabs, the browser's worst stall before a click fell from about 45 ms to about 7 ms.

*Measured on an Apple silicon MacBook Air, 2026-12-10:* 40 background tabs each running a script that never rests;
the longest time the browser window was unable to respond before each click, five runs each way.

### Hidden tabs shrink
<!-- launch-trim TE5 wave w4 -->

A tab you have not looked at for 5 minutes is frozen and gives most of its memory back. After five minutes hidden, a CNN
tab drops from about 165 MB to about 35 MB. When you switch back to it, it comes back as you left it.

*Measured on a Linux server, 2026-12-09:* cnn.com loaded, then hidden; memory of that tab's process before it was
hidden and after it was frozen, five runs. For the measurement the 5-minute wait was shortened to 5 seconds; with the
default setting the same drop comes 5 minutes after you hide the tab.

### Stop works on a runaway page
<!-- launch-trim TE6 wave w4 -->

If a page stops answering your input for more than 10 seconds, a notice offers **Stop script**, and then **Close
tab**. Stop script halts the page's scripts and leaves the page readable: you can still scroll, select and copy what
it shows, and its links still work.

*Tested 2026-12-09* with the busy page's **Freeze until stopped** button.

### Idle costs nothing
<!-- launch-trim TE7 wave w2/w3 -->

A still page does no work. When nothing on screen changes and no network data, timer or animation is due, Reach
Quantum uses no CPU. That matters for battery life.

*Measured on Windows 11 and Ubuntu 24.04 (Intel Core i9-9900X), 2026-12-06:* five open tabs at rest, CPU time of
every Reach Quantum process over 10 seconds: `0.0%` (`0 ms`). This is proof `02-zero-idle-cpu` in
[`verify.sh`](../verify.sh) and [`verify.ps1`](../verify.ps1), so you can run it yourself; see [Benchmarks](benchmarks.md).

### Scripts compile in the background on spare cores
<!-- launch-trim TE9 wave w4 -->

On a first visit, the work of preparing a page's scripts is spread over spare processor cores instead of the page's
own thread. On Microsoft sign-in, the first visit spent 4.8 s of page-thread CPU instead of 7.5 s.

*Measured on a Linux server under load, 2026-12-10:* login.live.com, first visit with an empty profile; CPU time on
the page's own thread until the page was first idle, median of three runs each way.

### A post-quantum badge you can check
<!-- launch-trim TE8 wave w4 -->

The address bar shows a post-quantum badge when the page you are looking at was loaded over a post-quantum key
exchange (`X25519MLKEM768`), and does not show it when it was not.

*Checked on a MacBook Air, 2026-12-10:* cloudflare.com, wikipedia.org and news.ycombinator.com show the badge;
www.gnu.org, which does not offer a post-quantum key exchange, does not. An independent OpenSSL client agreed on
all four.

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

1. Open cnn.com and bbc.com in two tabs and let them finish loading.
2. Switch to a third tab, so both are hidden.
3. Watch the Reach Quantum processes in Activity Monitor (macOS), Task Manager (Windows) or `top` (Linux) for a
   minute. Each tab runs in its own process. The hidden tabs' CPU falls to near zero. After 5 minutes hidden, they
   are frozen and their memory drops.
4. Switch back to cnn.com. It comes back as you left it.

### Your input first

Open a large repository page on github.com and start typing into the page's search box as soon as the page
appears, while it is still loading. Your keys arrive without waiting for the page to finish loading.

### Idle

Leave a few finished pages open and do nothing. Reach Quantum's CPU in your system monitor stays at zero. For a
measured number, run proof `02-zero-idle-cpu`, as described in [Benchmarks](benchmarks.md).

### The post-quantum badge

Visit cloudflare.com or wikipedia.org and look for the post-quantum badge in the address bar. Then visit
www.gnu.org; the badge is not shown. To check the key exchange from the command line, run `./verify.sh --online`
(proof `04-post-quantum`).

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
