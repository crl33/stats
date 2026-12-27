# Startup SSD endurance

This feature branch extends Stats 3.1.6 with a local NVMe host I/O budget. It uses the existing SMARTReader (no added commands, helper, network requests, or hardware polling loop). Reads and writes use decimal GB (1 GB = 1,000,000,000 bytes).

## Use
1. Build the branch in Xcode, run Stats, enable Disk and SMART.
2. Open the Disk popup for today's reads and writes, daily budget, observed 7/30-day write totals, history chart, and a 30-day average, today’s percent difference from that average, and annual projection once full days are available.
3. In Disk settings choose a daily write budget (default 100 GB). The budget label changes color at 75% and 100%.
4. Enable the Disk Text widget and enter `↓ $endurance.read ↑ $endurance.written ($endurance.percent)`. You can also use `$endurance.average` and `$endurance.delta` for comparison against complete observed days. Select the startup disk. The current live Speed widget and top processes remain available.

The budget is a configurable operational anomaly indicator, not a manufacturer endurance rating. No notification or automatic shutdown is enabled. The existing live process list helps investigate activity but is not a historical per-process ledger; process counters are system-wide, not necessarily scoped to a particular drive.

## Accuracy
- One startup NVMe drive is sampled to avoid double-counting APFS volumes. Unsupported SMART data is shown unavailable. Non-NVMe drives are not tracked.
- First run establishes a baseline (no lifetime bytes are falsely counted as today's). Same-day deltas survive sleep/restart when the previous sample was saved.
- Consecutive samples within five minutes across adjacent local days are divided proportionally at midnight, an estimate. Longer cross-day gaps are retained as unassigned bytes, shown in the status tooltip, rather than invented as daily totals.
- The first day and interrupted cross-day periods are partial. Seven- and thirty-day totals are observed lower bounds where coverage is missing. The 30-day average excludes today and partial days. Missing days are not treated as zero.
- A new drive identity starts a fresh ledger; counter regressions rebaseline. The most recent 365 days are retained in the JSON ledger.
- SMART counters measure host I/O, not internal NAND writes. Annual host write projection is not an SSD lifespan forecast.
- History is stored locally in ~/Library/Application Support/Stats/ssd-endurance-v1.json and atomically checkpointed at most every five minutes plus day/drive changes. No monitoring telemetry is added. Upstream Stats features retain their own settings.
- Changes in system time zone can affect calendar-day attribution. For the most consistent history, keep the system time zone stable.

## Development
Open Stats.xcodeproj and use the Stats build scheme. The upstream minimum deployment target is macOS 12; verify an x86_64 build on Intel hardware before installation. Tests/Disk.swift adds deterministic tests for baseline, deltas, midnight conservation, unassigned gaps, replacement, persistence, and invalid samples. The upstream test scheme requires Xcode. The fork PR build archives both architectures, runs the Foundation-only ledger tests against actual production source, verifies x86_64 and arm64 and publishes an unsigned universal development ZIP for inspection (not a notarized release). The dedicated Intel job can also be run manually. To run the ledger tests locally without launching Stats, use `python3 Kit/scripts/run-endurance-tests.py` with Xcode selected. Do not replace a working installation until the Intel build and SMART display have been verified. Disable upstream automatic updates if needed to keep a custom build.

## Follow-up
Historical per-process attribution and user-configurable notifications remain follow-up features. Accurate attribution of short-lived jobs or per-drive I/O requires separate validation; the existing top processes view is live only.
