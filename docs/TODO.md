# PoE2 Toolkit roadmap

The review of 2.2.13 sets priorities. Later releases are proposals. Keep Tablet and Waystone pricing hidden until the estimator is validated.

## Performance and stability
- [x] Run Economy, icon downloads and F10 refreshes off the UI thread. Limit concurrency, ignore stale results and preserve the previous database on failure.
- [x] Share automatic capture for Stash, Ritual and Souls. Pause unnecessary background scans without changing AutoPot timing.
- [x] Run OCR in a dedicated worker. Limit pending requests, prioritize cursor-driven tooltips and ignore cancelled results.
- [x] Run Ritual scoring, Army card matching and learned Stash icon recognition off the UI thread.
- [ ] Share Expedition capture when compatible.
- [x] Reuse unchanged Ritual matches and invalidate overlapping multi-cell candidates, geometry changes and modified icon pools.
- [x] Reuse unchanged Stash counts and icon signatures. Reset on layout or language changes and reprice on database updates.
- [ ] Measure frame time, hotkey latency, handles and memory during a long session. Tune idle intervals and bound image caches.

## Recognition and diagnostics
- [ ] Add confidence, alternatives, corrections and opt-in failure crops to a recognition inspector. Support local learning and replay of saved captures.
- [ ] Add a diagnostics page for capture method, scaling, OCR and scan timings, price age, stalls and resource history. Include calibration reset and report export.
- [ ] Automate calibration across resolutions, monitor moves and UI scale changes. Extend low-resolution coverage.
- [ ] Improve Traditional Chinese Expedition matching and panel detection. Rank rewards.
- [ ] Show Souls ranges, confidence, recommended choices and missing modifier reports.

## Interface and controls
- [ ] Add a dashboard with connection, enabled features, recent results and price freshness. Use a collapsible sidebar and resizable layout.
- [ ] Fix clipped English search and flask labels. Standardize dark controls, button order, scaling, status messages, inline notifications and results tables.
- [ ] Add optional floating bar status, quick pause, price conversion, opacity, fade, scale, lock, click-through and per-monitor positions.
- [ ] Add custom shortcuts, character profiles and AutoPot threshold preview, flask history and pause reasons.
- [ ] Preview Army arrangements and allow configurable priorities.

## Economy and tracking
- [ ] Add Ritual overlay value filters, highlights and reroll history.
- [ ] Add Economy favorites, alerts, conversion calculator and market charts.
- [ ] Track stash snapshots, additional tabs, net worth, session profit per hour and farming comparisons.
- [ ] Prototype a local hybrid Tablet and Waystone estimator with confidence and rate-limited fallback. Benchmark before enabling.
- [ ] Explore build-specific modifier suggestions and an optional update checker.
