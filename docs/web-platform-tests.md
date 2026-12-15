# Web Platform Tests and Test262 results

This page shows Reach Quantum's conformance results. We keep it updated: each new full run replaces the numbers here,
and the date of every number is stated.

## Summary

| | Result | Measured |
|---|---|---|
| **Web Platform Tests — Alpha 2** (wpt.fyi front-page measure at WPT revision `67903cd58b`) | **1,999,759 of 2,275,702 subtests = 87.87%** | 2026-12-15, Alpha 2's code (commit `7d414e2cc1`), Linux x86_64; method under [Alpha 2](#alpha-2) |
| **Web Platform Tests** (wpt.fyi front-page measure at WPT revision `3d7a5a5ccb`) | **2,088,600 of 2,283,257 subtests = 91.47%** | 2026-12-14, at the front page's own WPT revision |
| **Test262** (JavaScript) | **52,316 of 53,180 applicable tests = 98.38%** (97.25% of all 53,795) | 2026-12-15, Alpha 2's code (commit `7d414e2cc1`), Linux x86_64, no JIT; the same on 2026-12-14, Apple M4 (macOS, arm64) |

## Web Platform Tests

### Alpha 2

- **Build measured:** Public Alpha 2 (commit `7d414e2cc1`), measured 2026-12-15 on Linux x86_64 in a headless build of
  the Reach Quantum engine with the shipped feature set.
- **Front page used:** the aligned stable runs at WPT revision `67903cd58bad06f6eb145dd58c5ff2822b5204b8` (2026-11-28):
  Chrome 158 (`158.0.8127.88`), Firefox 161 (`161.0`), and Safari 27.2. Executed subtests per browser: Chrome 2,275,702,
  Firefox 2,264,187, Safari 2,259,413. Chrome 158's **2,275,702** is the highest, so it is the denominator.
- **Reach Quantum (Alpha 2):** **1,999,759 of 2,275,702 subtests = 87.87%** across the 127,969-test front-page universe
  (94,577 runnable `testharness.js` tests executed, 0 crashes or hangs; 33,381 unrunnable test kinds such as reftests,
  crashtests, manual and WebDriver tests, and 11 missing files scored 0).
- **Method:** strict full sweep at WPT revision `67903cd58bad06f6eb145dd58c5ff2822b5204b8` with the stock clock
  (`WPT_VIRTUAL_TIME=0`), untruncated subtest reporting (`WPT_SUBTESTS=1`), 256 MiB per-tab memory grant, 200M per-run
  instruction limit, and a 20 s per-test cap (90 s for `timeout=long`). Per-test passes are capped at Chrome 158's
  executed subtest count, and timed-out or unrun tests score 0.
- **Different WPT revision:** this Alpha 2 figure uses WPT revision `67903cd58b` and denominator 2,275,702, whereas the
  `3d7a5a5ccb` run below uses WPT revision `3d7a5a5ccb` and denominator 2,283,257. Because the two runs measure
  different WPT revisions and front-page snapshots, they are reported separately and not as a side-by-side delta.

### The measure

We count subtests passed as a percentage of the **highest number of subtests executed by any browser on the
[wpt.fyi](https://wpt.fyi) front page**.

- **Front page used:** the aligned stable runs at WPT revision `3d7a5a5ccb0373abe7072dab20be08072ac99753` (2026-12-13).
  They are Chrome 159, Edge 159, Firefox 162 and Safari 27.2, listed by wpt.fyi's own runs API:
  <https://wpt.fyi/api/runs?label=master&label=stable&aligned&max-count=1>. Each run's `results_url` there is its
  per-test summary file.
- **Executed subtests per browser** (the sum of each test's subtest count in that summary): Chrome 2,283,257,
  Edge 2,281,948, Firefox 2,271,731, Safari 2,266,699. Chrome's 2,283,257 is the highest, so it is the denominator.
- **Reach Quantum:** 2,088,600 subtests passed = **91.47%**.

### How we count

1. The list of tests and the expected subtest count for each test come from the denominator browser's summary on wpt.fyi
   (Chrome 159 here).
2. For each test, Reach Quantum's passes are capped at that browser's subtest count for the test. A harness that reports
   extra subtests can never raise the score.
3. A test with no Reach Quantum result scores 0 against its full subtest count. That covers tests we do not run yet
   (reftests, crashtests, manual and WebDriver tests), and tests that crashed or hung.
4. The score is the sum of passes over the denominator.

Our run: every testharness.js test at the front page's own WPT revision `3d7a5a5ccb0373abe7072dab20be08072ac99753`,
run on 2026-12-14 in a headless build of the Reach Quantum engine (Linux, x86_64) with the stock clock, the shipped
feature set, and a 20 s per-test cap (90 s for `timeout=long`). Because the run and the front page share one revision,
no test is scored against a version we did not run.

### Check it yourself

[`wpt-results-3d7a5a5ccb.tsv.gz`](wpt-results-3d7a5a5ccb.tsv.gz) (789 KB; SHA-256
`04ba0f000a79be59a48c6c519c9694f0585fb12f4907c9ef49bc9f4c118eeb01`) lists every test on the front page (129,404 tests)
with three tab-separated columns: `test`, `passes` (Reach Quantum, already capped as in step 2), and `subtests` (Chrome
159's count). Its `subtests` column sums to 2,283,257, and its `passes` column to 2,088,600. Compare the `subtests`
column with Chrome's own summary at the `results_url` above, where each test maps to `{"c": [passes, total]}`.

### wpt.fyi

We have asked wpt.fyi to register Reach Quantum as a results uploader
([web-platform-tests/wpt.fyi#5415](https://github.com/web-platform-tests/wpt.fyi/issues/5415), 2026-12-14). When our
run is on wpt.fyi, this page will link to it there.

### By directory

Every top-level WPT directory. Subtests are Chrome 159's executed count; passes are capped per test as above.

| Directory | Tests | Subtests (Chrome 159) | Reach Quantum passes | % |
|---|---:|---:|---:|---:|
| accelerometer | 12 | 153 | 5 | 3.3 |
| accessibility | 60 | 1 | 0 | 0.0 |
| accname | 22 | 515 | 0 | 0.0 |
| acid | 3 | 100 | 0 | 0.0 |
| ai | 200 | 559 | 1 | 0.2 |
| ambient-light | 10 | 50 | 3 | 6.0 |
| animation-worklet | 39 | 66 | 18 | 27.3 |
| apng | 2 | 1 | 0 | 0.0 |
| aria | 2 | 4 | 0 | 0.0 |
| audio-output | 10 | 45 | 17 | 37.8 |
| audio-session | 3 | 40 | 14 | 35.0 |
| autoplay-policy-detection | 3 | 22 | 14 | 63.6 |
| avif | 2 | 0 | 0 | 0.0 |
| background-fetch | 16 | 258 | 34 | 13.2 |
| background-sync | 3 | 34 | 16 | 47.1 |
| badging | 8 | 67 | 34 | 50.7 |
| battery-status | 17 | 65 | 12 | 18.5 |
| beacon | 17 | 102 | 36 | 35.3 |
| bluetooth | 158 | 229 | 24 | 10.5 |
| captured-mouse-events | 4 | 26 | 2 | 7.7 |
| clear-site-data | 15 | 59 | 2 | 3.4 |
| client-hints | 132 | 205 | 42 | 20.5 |
| clipboard-apis | 62 | 257 | 114 | 44.4 |
| close-watcher | 70 | 100 | 0 | 0.0 |
| compat | 48 | 143 | 75 | 52.4 |
| compression | 78 | 1,316 | 1,252 | 95.1 |
| compute-pressure | 45 | 187 | 8 | 4.3 |
| connection-allowlist | 92 | 375 | 65 | 17.3 |
| console | 19 | 107 | 56 | 52.3 |
| contacts | 1 | 9 | 0 | 0.0 |
| container-timing | 51 | 54 | 0 | 0.0 |
| content-dpr | 6 | 1 | 0 | 0.0 |
| content-index | 5 | 105 | 24 | 22.9 |
| content-security-policy | 989 | 4,866 | 3,371 | 69.3 |
| contenteditable | 6 | 8 | 6 | 75.0 |
| cookies | 89 | 1,298 | 1,072 | 82.6 |
| cookiestore | 76 | 636 | 234 | 36.8 |
| core-aam | 183 | 205 | 0 | 0.0 |
| cors | 27 | 463 | 401 | 86.6 |
| cpu-performance | 1 | 1 | 0 | 0.0 |
| credential-management | 16 | 161 | 32 | 19.9 |
| css | 36,951 | 199,986 | 164,428 | 82.2 |
| cssom | 2 | 0 | 0 | 0.0 |
| custom-elements | 241 | 5,015 | 3,902 | 77.8 |
| delegated-ink | 5 | 14 | 0 | 0.0 |
| density-size-correction | 22 | 6 | 0 | 0.0 |
| deprecation-reporting | 2 | 4 | 4 | 100.0 |
| device-bound-session-credentials | 34 | 74 | 1 | 1.4 |
| device-memory | 4 | 40 | 34 | 85.0 |
| device-posture | 5 | 31 | 14 | 45.2 |
| digital-credentials | 35 | 203 | 3 | 1.5 |
| direct-sockets | 5 | 9 | 0 | 0.0 |
| document-picture-in-picture | 22 | 40 | 1 | 2.5 |
| document-policy | 10 | 19 | 0 | 0.0 |
| dom | 888 | 67,232 | 63,826 | 94.9 |
| domparsing | 102 | 3,793 | 2,221 | 58.6 |
| domxpath | 37 | 1,171 | 1,159 | 99.0 |
| dpub-aam | 1 | 39 | 0 | 0.0 |
| ecmascript | 2 | 21 | 19 | 90.5 |
| editing | 895 | 117,178 | 99,783 | 85.2 |
| element-timing | 53 | 56 | 3 | 5.4 |
| encoding | 1,350 | 1,152,466 | 1,151,940 | 100.0 |
| encoding-detection | 75 | 75 | 0 | 0.0 |
| encrypted-media | 100 | 363 | 29 | 8.0 |
| entries-api | 6 | 100 | 20 | 20.0 |
| event-timing | 77 | 183 | 58 | 31.7 |
| eventsource | 109 | 157 | 102 | 65.0 |
| eyedropper | 2 | 11 | 2 | 18.2 |
| fedcm | 82 | 179 | 1 | 0.6 |
| fenced-frame | 9 | 19 | 1 | 5.3 |
| fetch | 970 | 13,334 | 10,063 | 75.5 |
| file-system-access | 10 | 163 | 32 | 19.6 |
| FileAPI | 117 | 1,650 | 1,471 | 89.2 |
| focus | 43 | 55 | 2 | 3.6 |
| font-access | 12 | 38 | 3 | 7.9 |
| forced-colors-mode | 68 | 47 | 18 | 38.3 |
| fs | 103 | 1,123 | 20 | 1.8 |
| fullscreen | 103 | 249 | 109 | 43.8 |
| gamepad | 6 | 92 | 35 | 38.0 |
| generic-sensor | 3 | 46 | 2 | 4.3 |
| geolocation | 24 | 134 | 27 | 20.1 |
| geolocation-sensor | 1 | 1 | 1 | 100.0 |
| gif | 1 | 0 | 0 | 0.0 |
| gpc | 7 | 101 | 68 | 67.3 |
| graphics-aria | 1 | 3 | 0 | 0.0 |
| gyroscope | 10 | 55 | 3 | 5.5 |
| hr-time | 23 | 167 | 128 | 76.6 |
| hsts | 1 | 1 | 0 | 0.0 |
| html | 11,240 | 161,268 | 136,820 | 84.8 |
| html-aam | 150 | 1,016 | 0 | 0.0 |
| html-media-capture | 2 | 22 | 14 | 63.6 |
| html-ruby-extensions | 84 | 0 | 0 | 0.0 |
| https-upgrades | 6 | 6 | 0 | 0.0 |
| idle-detection | 12 | 93 | 1 | 1.1 |
| imagebitmap-renderingcontext | 14 | 20 | 1 | 5.0 |
| import-maps | 59 | 396 | 56 | 14.1 |
| IndexedDB | 827 | 5,922 | 5,563 | 93.9 |
| inert | 29 | 113 | 23 | 20.4 |
| infrastructure | 220 | 290 | 91 | 31.4 |
| input-device-capabilities | 3 | 28 | 9 | 32.1 |
| input-events | 35 | 3,366 | 317 | 9.4 |
| installedapp | 2 | 18 | 14 | 77.8 |
| intersection-observer | 168 | 457 | 253 | 55.4 |
| intervention-reporting | 2 | 4 | 4 | 100.0 |
| is-input-pending | 12 | 41 | 13 | 31.7 |
| jpegxl | 65 | 17 | 1 | 5.9 |
| js | 35 | 160 | 112 | 70.0 |
| js-self-profiling | 28 | 64 | 2 | 3.1 |
| keyboard-lock | 7 | 38 | 14 | 36.8 |
| keyboard-map | 8 | 27 | 4 | 14.8 |
| largest-contentful-paint | 75 | 124 | 7 | 5.6 |
| layout-instability | 83 | 118 | 35 | 29.7 |
| loading | 53 | 57 | 1 | 1.8 |
| long-animation-frame | 57 | 170 | 0 | 0.0 |
| longtask-timing | 22 | 80 | 2 | 2.5 |
| magnetometer | 10 | 113 | 4 | 3.5 |
| managed | 2 | 9 | 0 | 0.0 |
| mathml | 635 | 4,678 | 1,140 | 24.4 |
| mathml-aam | 4 | 64 | 0 | 0.0 |
| measure-memory | 16 | 20 | 4 | 20.0 |
| media-capabilities | 12 | 351 | 44 | 12.5 |
| media-playback-quality | 1 | 30 | 11 | 36.7 |
| media-source | 99 | 772 | 23 | 3.0 |
| mediacapture-extensions | 13 | 118 | 0 | 0.0 |
| mediacapture-fromelement | 12 | 69 | 23 | 33.3 |
| mediacapture-handle | 1 | 5 | 0 | 0.0 |
| mediacapture-image | 24 | 164 | 13 | 7.9 |
| mediacapture-insertable-streams | 20 | 94 | 4 | 4.3 |
| mediacapture-record | 120 | 732 | 2 | 0.3 |
| mediacapture-region | 1 | 6 | 0 | 0.0 |
| mediacapture-streams | 61 | 501 | 24 | 4.8 |
| mediasession | 9 | 130 | 21 | 16.2 |
| merchant-validation | 4 | 17 | 1 | 5.9 |
| mimesniff | 7 | 3,899 | 2,639 | 67.7 |
| mixed-content | 389 | 2,284 | 1,975 | 86.5 |
| mst-content-hint | 4 | 23 | 5 | 21.7 |
| nav-tracking-mitigations | 2 | 2 | 0 | 0.0 |
| navigation-api | 537 | 626 | 3 | 0.5 |
| navigation-timing | 62 | 468 | 179 | 38.2 |
| netinfo | 3 | 84 | 34 | 40.5 |
| network-error-logging | 12 | 12 | 0 | 0.0 |
| notifications | 31 | 370 | 28 | 7.6 |
| old-tests | 15 | 39 | 8 | 20.5 |
| orientation-event | 29 | 143 | 31 | 21.7 |
| orientation-sensor | 16 | 109 | 4 | 3.7 |
| page-lifecycle | 6 | 23 | 13 | 56.5 |
| page-visibility | 11 | 41 | 22 | 53.7 |
| paint-timing | 59 | 77 | 5 | 6.5 |
| payment-method-basic-card | 4 | 4 | 0 | 0.0 |
| payment-method-id | 1 | 0 | 0 | 0.0 |
| payment-method-manifest | 11 | 50 | 0 | 0.0 |
| payment-request | 33 | 217 | 6 | 2.8 |
| performance-timeline | 76 | 348 | 285 | 81.9 |
| periodic-background-sync | 3 | 68 | 20 | 29.4 |
| permissions | 19 | 212 | 115 | 54.2 |
| permissions-policy | 126 | 646 | 50 | 7.7 |
| permissions-request | 2 | 14 | 8 | 57.1 |
| permissions-revoke | 2 | 14 | 8 | 57.1 |
| picture-in-picture | 18 | 109 | 1 | 0.9 |
| png | 65 | 4 | 0 | 0.0 |
| pointerevents | 263 | 2,779 | 455 | 16.4 |
| pointerlock | 20 | 72 | 39 | 54.2 |
| preload | 90 | 960 | 127 | 13.2 |
| presentation-api | 13 | 115 | 16 | 13.9 |
| print | 1 | 0 | 0 | 0.0 |
| private-click-measurement | 1 | 17 | 15 | 88.2 |
| proximity | 4 | 17 | 3 | 17.6 |
| push-api | 18 | 290 | 70 | 24.1 |
| quirks | 58 | 6,997 | 6,841 | 97.8 |
| referrer-policy | 1,483 | 8,815 | 7,271 | 82.5 |
| remote-playback | 9 | 47 | 12 | 25.5 |
| reporting | 34 | 112 | 47 | 42.0 |
| requestidlecallback | 21 | 59 | 32 | 54.2 |
| resize-observer | 41 | 135 | 78 | 57.8 |
| resource-timing | 176 | 1,230 | 60 | 4.9 |
| sanitizer-api | 51 | 3,845 | 2,648 | 68.9 |
| savedata | 2 | 10 | 6 | 60.0 |
| scheduler | 118 | 343 | 2 | 0.6 |
| screen-capture | 15 | 191 | 14 | 7.3 |
| screen-details | 3 | 9 | 0 | 0.0 |
| screen-orientation | 15 | 64 | 5 | 7.8 |
| screen-wake-lock | 19 | 74 | 14 | 18.9 |
| scroll-animations | 294 | 2,196 | 313 | 14.3 |
| scroll-performance-timing | 1 | 2 | 0 | 0.0 |
| scroll-to-text-fragment | 39 | 206 | 12 | 5.8 |
| secure-contexts | 13 | 86 | 10 | 11.6 |
| secure-payment-confirmation | 20 | 71 | 3 | 4.2 |
| selection | 241 | 34,569 | 33,847 | 97.9 |
| serial | 9 | 139 | 42 | 30.2 |
| server-timing | 10 | 540 | 3 | 0.6 |
| service-workers | 340 | 3,276 | 962 | 29.4 |
| shadow-dom | 441 | 14,790 | 14,102 | 95.3 |
| shape-detection | 28 | 247 | 8 | 3.2 |
| signed-exchange | 60 | 94 | 3 | 3.2 |
| soft-navigation-heuristics | 96 | 126 | 1 | 0.8 |
| speculation-rules | 551 | 646 | 1 | 0.2 |
| speech-api | 18 | 319 | 26 | 8.2 |
| storage | 59 | 488 | 102 | 20.9 |
| storage-access-api | 42 | 140 | 8 | 5.7 |
| streams | 320 | 5,805 | 5,478 | 94.4 |
| subapps | 8 | 51 | 11 | 21.6 |
| subresource-integrity | 39 | 495 | 231 | 46.7 |
| svg | 1,634 | 15,983 | 13,375 | 83.7 |
| svg-aam | 7 | 54 | 0 | 0.0 |
| third_party | 53,871 | 53,871 | 52,206 | 96.9 |
| timing-entrytypes-registry | 3 | 12 | 7 | 58.3 |
| touch-events | 16 | 999 | 56 | 5.6 |
| trust-tokens | 3 | 15 | 6 | 40.0 |
| trusted-types | 251 | 3,762 | 1,737 | 46.2 |
| ua-client-hints | 4 | 94 | 34 | 36.2 |
| uievents | 76 | 500 | 261 | 52.2 |
| upgrade-insecure-requests | 195 | 984 | 280 | 28.5 |
| url | 79 | 13,183 | 11,825 | 89.7 |
| urlpattern | 30 | 3,266 | 2,986 | 91.4 |
| user-timing | 61 | 862 | 846 | 98.1 |
| vibration | 4 | 26 | 13 | 50.0 |
| video-rvfc | 8 | 37 | 12 | 32.4 |
| viewport | 1 | 1 | 0 | 0.0 |
| viewport-segments | 3 | 3 | 0 | 0.0 |
| virtual-keyboard | 3 | 43 | 15 | 34.9 |
| visual-viewport | 21 | 37 | 17 | 45.9 |
| wai-aria | 38 | 633 | 24 | 3.8 |
| wasm | 649 | 193,956 | 192,935 | 99.5 |
| web-animations | 209 | 4,265 | 3,751 | 87.9 |
| web-based-payment-handler | 13 | 145 | 48 | 33.1 |
| web-bundle | 29 | 83 | 1 | 1.2 |
| web-extensions | 7 | 53 | 0 | 0.0 |
| web-install | 5 | 19 | 1 | 5.3 |
| web-locks | 91 | 517 | 71 | 13.7 |
| web-monetization | 1 | 5 | 3 | 60.0 |
| web-nfc | 11 | 174 | 3 | 1.7 |
| web-otp | 1 | 13 | 6 | 46.2 |
| web-share | 15 | 68 | 16 | 23.5 |
| webaudio | 363 | 5,884 | 763 | 13.0 |
| webauthn | 56 | 438 | 69 | 15.8 |
| webcodecs | 375 | 4,772 | 11 | 0.2 |
| WebCryptoAPI | 340 | 70,802 | 70,468 | 99.5 |
| webdriver | 714 | 10,665 | 12 | 0.1 |
| webgl | 31 | 4,296 | 9 | 0.2 |
| webhid | 6 | 162 | 42 | 25.9 |
| webidl | 63 | 838 | 665 | 79.4 |
| webmcp | 91 | 286 | 14 | 4.9 |
| webmessaging | 174 | 326 | 235 | 72.1 |
| webmidi | 1 | 89 | 12 | 13.5 |
| webnn | 625 | 14,512 | 480 | 3.3 |
| webrtc | 271 | 2,425 | 26 | 1.1 |
| webrtc-encoded-transform | 43 | 304 | 23 | 7.6 |
| webrtc-extensions | 14 | 113 | 0 | 0.0 |
| webrtc-ice | 1 | 31 | 0 | 0.0 |
| webrtc-identity | 4 | 68 | 21 | 30.9 |
| webrtc-priority | 2 | 9 | 0 | 0.0 |
| webrtc-stats | 11 | 338 | 2 | 0.6 |
| webrtc-svc | 5 | 67 | 0 | 0.0 |
| websockets | 1,036 | 2,389 | 991 | 41.5 |
| webstorage | 57 | 1,311 | 1,255 | 95.7 |
| webtransport | 155 | 1,470 | 12 | 0.8 |
| webusb | 49 | 865 | 77 | 8.9 |
| webvtt | 329 | 251 | 8 | 3.2 |
| webxr | 184 | 1,371 | 141 | 10.3 |
| window-management | 6 | 23 | 0 | 0.0 |
| workers | 347 | 1,621 | 1,038 | 64.0 |
| worklets | 22 | 286 | 68 | 23.8 |
| x-frame-options | 7 | 164 | 60 | 36.6 |
| xhr | 447 | 2,388 | 1,988 | 83.2 |
| xml | 36 | 253 | 30 | 11.9 |
| **Total** | **129,404** | **2,283,257** | **2,088,600** | **91.47** |

## Test262

Reach Script, Reach Quantum's JavaScript engine, passes **52,316 of the 53,180 applicable Test262 tests (98.38%)**.
Counted against all 53,795 tests, it is 97.25%.

- **Measured:** 2026-12-15, on Alpha 2's code (commit `7d414e2cc1`), Linux x86_64. Every test has the same result as in
  the 2026-12-14 run on an Apple M4 (macOS 27, arm64).
- **No JIT:** Reach Script is an interpreter, with no just-in-time compiler. The score needs none.
- **Corpus:** Test262 as vendored in WPT (`third_party/test262` at WPT revision 67903cd58b), 53,795 test files, including
  `staging/`. Every test runs in each mode its metadata requires (sloppy and strict).
- **What counts as a pass:** the test runs to completion with the expected outcome, under the same execution limits the
  browser ships with. A test that needs more than the shipped per-run instruction limit counts as a failure, even when
  it would pass with more time (with that limit lifted: 53,056 = 99.77%).
- **Not applicable:** 615 tests whose features are `SharedArrayBuffer` or `Atomics`. Reach Quantum does not expose shared
  memory between scripts, by design.

_Last updated 2026-12-15._
