# Validation

## 1.0.0-rc.4 candidate checks

Build 29 passed 158 Swift Testing and two XCTest cases in Xcode with 11 and two skips respectively. Integration passed 119 Swift Testing and four XCTest cases with nine conditional skips. The runs overlap.

- The baseline run started before the RC4 edits. It completed 160,000 simulated checks, 2,000 sleep/wake cycles, 4,000 outages and 60 scheduler checks over 300 seconds. The final integration run completed 80,000 simulated checks, 1,000 sleep/wake cycles, 2,000 outages and eight scheduler checks over 45 seconds. These measurements do not establish overnight reliability.
- The packaged upgrade from RC3 and clean launch passed. The first live rehearsal timed out because an HTTP 503 without a retry header defaults to a 300-second block. The revised server explicitly requests 65 seconds. The test checks the later of the saved block and the scheduler deadline. QuotaBar preserved both readings, suppressed duplicates, waited for the deadline and saved the new totals after one request. Live llama.cpp output rose from 8 to 14 tokens.
- Nine additional history and performance tests passed, including the million-reading fixture. The ad-hoc app averaged 76.08 MiB RSS over 100 idle samples with login discovery disabled. Mean RSS increased by 5.17 MiB between the first and last ten samples.
- The hosted percentage boundary and spoken label tests passed. The separate opt-in accessibility tree test failed to find the actions and quota labels. The hosting view exposed no children even with the window in front. Run again with VoiceOver active. This remains an open release check.
- Mounted DMG, ad-hoc signature, checksum, database recovery, hooks, widget and updater builds, temporary appcast, workflow lint and offline draft tests passed. The draft rehearsal rejected moved and malformed tags and changed artifacts. Production signing and publication remain untested.

See [RC4 beta checks](BETA.md) for real accounts, physical sleep and assistive technology checks.

## 1.0.0-rc.3 candidate checks

Build 28 passed 156 Swift Testing cases and two XCTest cases in Xcode, with 11 and two skips respectively. Integration passed 117 Swift Testing cases and four XCTest cases with ten conditional skips. These suites overlap.

- The integration run repeated the RC2 stress counts below. Live llama.cpp output advanced from 8 to 14 tokens. The 120-second scheduler test completed 25 checks and stopped cleanly. The standalone app averaged 70.12 MiB RSS over 40 idle samples with login detection disabled.
- Clean and RC2 upgrade rehearsals passed with isolated profiles. After a forced exit and HTTP outage, a restart respected the retry deadline. Fractional and duplicate token counters preserved both last good readings. Fresh totals and a reset to zero were then saved.
- CLI fixtures rejected conflicting Antigravity logins. Separate regression tests cover fractional Codex percentages and stale activity replay.
- Both architectures were present and the mounted DMG, checksum, hooks, database recovery, widget build, updater build, temporary appcast and offline GitHub draft checks passed. No public release was created.



## 1.0.0-rc.2 candidate checks

Build 27 passed 153 Swift Testing cases and two XCTest cases in Xcode. Eleven Swift Testing cases and two XCTest cases were skipped. Integration passed 114 Swift Testing cases and four XCTest cases, with ten conditional skips. The runs overlap.

- `QB_WAKE_ROUNDS=1000 QB_MONITOR_ROUNDS=10000 QB_OUTAGE_ROUNDS=2000 Scripts/integration.sh` exercised 1,000 simulated sleep and wake cycles, 80,000 monitoring checks and 2,000 outages. The wake test uses a private notification center and accelerated timing. Separate tests cancel active and queued requests, reject late replies, interrupt a pending CLI sign-in and stop the Google Workspace callback listener.
- A 210-second scheduler run during development completed 43 checks and shut down cleanly. The packaged candidate averaged 70.10 MiB resident memory across 45 idle samples with login discovery disabled. These short measurements cannot establish multi-day behavior.
- `Scripts/check-stability.sh` checks the actual completion counters. The manual GitHub job selects 15 minutes, one hour or four hours. For a short local rehearsal run `QB_SOAK_SECONDS=30 QB_WAKE_ROUNDS=50 QB_MONITOR_ROUNDS=250 QB_OUTAGE_ROUNDS=50 Scripts/check-stability.sh`.
- Both an RC1-to-RC2 upgrade and a clean RC2 rehearsal preserved identity, pins, history and retry deadlines across process interruption and a local HTTP outage. Live llama.cpp output rose from 8 to 14 tokens.
- The temporary update feed tests rejected a changed build, minimum macOS version, channel, repository, notes, tag and modified installer. The signed public distribution path remains untested.



## 1.0.0-rc.1 candidate checks

The Xcode suite passed 149 Swift Testing cases and two XCTest cases. Eleven Swift Testing cases and two XCTest cases were skipped. Integration passed 110 Swift Testing cases and four XCTest cases, with ten conditional skips. The runs overlap.

- The 150-second scheduler check completed 31 simulated checks and stopped cleanly. The isolated standalone build averaged 69.77 MiB resident memory over 40 idle samples with discovery disabled.
- The integration stress run used 10,000 monitoring cycles across eight profiles and 2,000 simulated outage cycles. It completed 80,000 checks and 8,000 outage requests.
- The local llama.cpp test generated a new completion and observed the output counter change from 8 to 14. This covers a local provider, not external account consent or consumer quotas.
- The packaged app rehearsal passed with both the prior standalone 0.25.0 build and the RC as the starting point. An isolated profile retained its identity, pin and history after forced termination. The app preserved its retry deadline across restart after an HTTP 503 and accepted fresh data after the test advanced the schedule.
- The updater rehearsal validated the candidate feed and a separate stable fixture. It rejected a stable tag for the candidate, mismatched release assets and a tampered DMG. Developer ID, notarization and production Sparkle keys were not used.

See [the beta checklist](BETA.md) for checks on physical Macs. Interactive provider login, VoiceOver traversal, sleep and wake, multi-day use, and upgrading between signed builds remain release checks.

## 0.25 sign-in, reliability and release rehearsal

The Xcode run reported 158 Swift Testing cases with 11 conditional skips and four XCTest cases with two skips. Sign-in fixtures cover delayed account switches, delayed discovery of an additional account, cancellation before opening a browser and rejection of a mismatched CLI tool, directory or email. The hosted reconnect action test uses a fictional account and verifies cancellation clears the session. VoiceOver traversal and actual browser consent still require interactive testing.

Run `QB_MONITOR_ROUNDS=5000 QB_OUTAGE_ROUNDS=1000 Scripts/integration.sh` with the local integration dependencies. The outage test simulates a rate limit, checks that the deadline is persisted and that a blocked request never reaches the transport, advances the deadline, injects malformed metrics and checks that the last good snapshot survives. A successful response must clear errors and retry state. The timed scheduler test uses `QB_SOAK_SECONDS=240 swift test --filter ServerTests.backgroundSoak`. The four-minute local baseline completed 49 checks and stopped cleanly. The updated code completed a separate 45-second check with eight requests and a clean shutdown. The manual GitHub workflow supports longer continuous runs.

The integration run passed 108 Swift Testing cases and four XCTest cases, with ten skips. It completed 40,000 simulated monitoring checks and 1,000 outage cycles using 4,000 additional requests. The packaged app averaged 70.37 MiB resident memory over 60 idle samples, peaking at 72.95 MiB in a clean profile with discovery disabled. These short runs cannot establish multi-day stability.

Use `Scripts/test-appcast.sh` after packaging and checking the updater build. It tests a temporary feed and rejects an unrelated repository, mismatched notes, an incorrect version and a modified disk image. No production signing key is used.

## 0.24 stability and release checks

The hosted Xcode run reported 152 Swift Testing cases including 11 conditional skips and four XCTest cases including two skips. Integration reported 113 Swift Testing cases including ten skips and four passing XCTest cases. Both runs passed. The eight optimized pagination and performance tests passed.

- `QB_MONITOR_ROUNDS=1000 Scripts/integration.sh` completed 8,000 simulated usage checks across eight profiles. Each round checked cancellation, snapshot size and worker shutdown.
- `QB_MILLION=1 QB_BENCHMARK=1 swift test -c release --filter 'PagingTests|PerformanceTests'` wrote one million readings in 23.87 seconds. Reopening SQLite and loading 50 current readings took 3.99 ms. The first 50 readings took 0.225 ms and a deep page took 0.215 ms with a known cursor. These are local measurements with a potentially warm filesystem cache.
- With 100 series and 10,000 observations the selected series retained 100 observations and all 100 names. This tests retained records. Peak memory also depends on the chosen series and the chart.
- `QB_IDLE_SECONDS=30 QB_IDLE_GROWTH_MIB=32 Scripts/measure-idle.sh` averaged 67.24 MiB resident memory in a clean profile with discovery disabled. The final ten samples averaged 0.14 MiB below the first ten. The optional CI growth threshold is a regression check for idle runs only.
- `Scripts/check-recovery.sh` verified committed data, rolled back a partial write spilled to WAL, and confirmed that an invalid database was preserved. Database tests covered incomplete heads, broken references and stale timestamps.
- `Scripts/check-updates.sh` tests the updater fixture and rejects mismatched feeds, placeholder credentials, invalid versions and missing shortcut authentication. `Scripts/test-appcast.sh` deliberately changes a temporary DMG and expects signature and checksum rejection.

Use the Extended monitoring workflow for 15-minute, one-hour or four-hour runs. The short local tests do not establish multi-day stability, sleep and wake behavior, or performance against live providers.

## 0.23 interface checks

The hosted interface run passed 38 tests and skipped the VoiceOver case. The integration run passed 102 Swift Testing cases and four XCTest cases, with ten conditional skips.

Run `Scripts/preview-ui.sh --test-all` after generating the Xcode project. This runs the hosted InterfaceTests suite with fictional profiles and requires all six preview images to be generated. The GitHub DMG workflow runs the same command and uploads the images as QuotaBar-interface-previews. Run without the flag for just the preview test.

Coverage includes keyboard refresh, leaving the service catalog with Escape, switching the service selector, clearing a search while retaining sort order, spoken quota values and a menu with 20 long account names. The tests host SwiftUI views in AppKit windows. Check actual menu bar placement, VoiceOver traversal and the Reduce Motion setting on an interactive desktop before release.

## 0.22 account switching

The hosted run reported 145 Swift Testing cases including 11 skips and four XCTest cases including two skips. Integration reported 112 Swift Testing cases including 10 skips and four passing XCTest cases. Both runs passed. The new fixtures check cancellation of an old refresh, suppression of discovery during browser sign-in, rejection of a different CLI home, manual schedules and removal of inactive readings from indicators and widget snapshots.

Before release, switch between two real Antigravity accounts, cancel midway and repeat with a different identity. Compare each fresh reading and reset time against the provider. Repeat reconnect and cancellation for separate Codex and Claude Code profiles. Confirm that Gemini CLI activity stays in its selected folder. These interactive checks require provider access.

## 0.21 menu and dashboard

The hosted suite reported 142 Swift Testing cases including 11 conditional skips. The integration suite reported 109 including 10 conditional skips, and all four integration XCTest cases passed. Checks cover service filtering with multiple accounts, fallback after a service disappears, exhausted limits and passed resets, and navigation to API spending. Account export and widget privacy tests check that legacy billing data stays out of these outputs.

Run `Scripts/preview-ui.sh` for the welcome, live dashboard and menu panel previews in light and dark mode. The fixture uses fictional accounts. Check pinned-only filtering, service switching and actual menu placement on a normal desktop before publishing.

## 0.20 onboarding and release previews

The hosted suite reported 141 Swift Testing cases with 11 conditional skips. The integration suite reported 109 with 10 conditional skips and all four XCTest cases passed. Hosted tests activate each of the six first-run service buttons, check the automatic draft and verify no account is saved prematurely. They also exercise manual setup, the full catalog and the discovery review state.

Run `Scripts/preview-ui.sh` to capture the welcome and populated detail panes in light and dark mode. The fixture uses memory-only profiles and verifies both sample accounts have monitoring readings. Inspect all six PNGs for contrast and clipping. The native sidebar is excluded because the offscreen window lacks the desktop backdrop. The automated captures do not validate spoken VoiceOver output.

Before release, use VoiceOver to navigate the welcome actions, check the descriptions for shared quotas, activate a service and cancel the setup sheet. Test the same steps with keyboard navigation and Increase Contrast enabled.

## 0.19 monitoring and authentication

Run `QB_MONITOR_ROUNDS=250 Scripts/integration.sh` for 2,000 simulated provider checks plus the local HTTP fixtures. The cycling test rapidly enables and clears live mode, forces a refresh across eight accounts, then checks snapshot sizes and task cleanup. HTTP tests cover redirects, declared and unknown response lengths, and session reuse after size failures. OAuth tests use a loopback listener with synthetic success and denial callbacks.

Use **Actions → Extended monitoring** to run 15 minutes, one hour or four hours of simulated polling, followed by a five-minute isolated idle measurement and database recovery checks. No provider secrets are used. On a dedicated awake Mac use `QB_SOAK_SECONDS=86400 swift test --filter ServerTests.backgroundSoak` for a full day. The progress assertion assumes the machine remains awake. Run sleep and wake checks independently.

Local v0.19 validation completed 250 cycles and 2,000 checks. The hosted suite reported 140 Swift Testing cases with 11 conditional skips. The local integration suite reported 109 Swift Testing cases with 10 conditional skips and all four XCTest cases passed. Both capture commands, crash recovery, the Sparkle fixture and appcast tamper checks passed.

In 65 idle samples the packaged app averaged 71.13 MiB RSS and 0.028% CPU, peaked at 71.28 MiB RSS and ended 0.03 MiB below the first sample. The database integrity check passed. These measurements cover an isolated empty profile with discovery disabled. They do not establish memory use over multiple days or with active provider accounts.

## 0.17 checks

Xcode reported 137 Swift Testing cases including 11 conditional skips. Two of the four XCTest cases ran in Xcode and all four ran with Scripts/integration.sh. The hosted tests invoked both shortcut actions, verified successful refresh and checked that missing accounts and blocked requests report failure. The packaged metadata includes both action phrases with local authentication required. The isolated Xcode host still logged error 4097 connecting to com.apple.linkd.autoShortcut. Check discovery, spoken phrases and unlock behavior on a normal signed installation. VoiceOver verification remains open.

Run `QB_SOAK_SECONDS=3600 swift test --filter ServerTests.backgroundSoak` for a one-hour simulated local counter run. The fixture checks progress every 15 seconds and verifies polling stops after deselection. Two shorter runs with requested durations of 150 and 90 seconds observed 31 and 17 checks respectively. Scripts/check-llama.sh also verified a live local change from 8 to 14 output tokens. Physical sleep, network transitions and multi-day sessions with provider accounts remain unverified.

Run `QB_IDLE_SECONDS=3600 Scripts/measure-idle.sh` for a longer packaged idle sample with an isolated home. It reports mean and peak CPU, mean and peak RSS, RSS change and SQLite integrity. Scripts/check-recovery.sh and Scripts/check-hooks.sh passed on the standalone app.

Scripts/check-updates.sh compiled a universal Sparkle fixture. The bundle verifier rejected its placeholder configuration in distribution mode. Scripts/check-release.sh rejected the local unsigned disk image as expected. No external update was published or installed.

## 0.16 checks

Xcode reported 133 Swift Testing cases including ten conditional skips, plus four XCTest cases with two skipped. The integration run covered all four XCTest cases with local servers. Hosted UI tests passed. The Xcode host logged an App Intents registration error. Interactive Shortcuts, VoiceOver and real provider sign-ins remain unverified.

Run Scripts/check-recovery.sh after packaging. It uses an isolated home and terminates its own launched process to verify committed WAL data survives relaunch. It also compares a malformed database byte for byte after launch. Unit tests cover missing and stale series indexes, rollback on invalid payloads, retry without creating missing files, unchanged account writes and cancellation while five refresh slots are occupied. Five repeated runs of the four selected concurrency and recovery tests passed.

Run the release stress tests with the following command.

```sh
QB_MILLION=1 QB_BENCHMARK=1 QB_LARGE_BACKUP=1 QB_BACKUP_LIMIT=1 swift test -c release --filter 'PagingTests|PerformanceTests|StreamTests|ServiceTests'
```

All 18 passed. The million-reading fixture reopened and loaded 50 heads in 4.41 ms. First and deep pages took 0.24 and 0.23 ms. The encrypted backup boundary test restored 2,048 padded records at exactly 2 GiB. A separate local llama.cpp test observed automatic output growth from 8 to 14 tokens. The packaged idle sample averaged 68.9 MiB RSS and 0.065% CPU across 20 samples with no configured accounts and login detection disabled. These single-host samples do not establish long-term resource use.

## 0.15 checks

Hosted tests exercise changes across Profile, Connection and Monitoring, save and cancel, and reordering without dragging. The profile storage test verifies persistence without an API key and checks that edits preserve retry deadlines. The dashboard, provider list and editor were rendered with demo data.

VoiceOver validation remains open. In the isolated host, NSHostingView exposed no child accessibility elements. To repeat the accessibility tree check with VoiceOver running, set QB_VOICEOVER=1 in the Xcode test scheme and run InterfaceTests.accountAccessibility. Independently verify account names, remaining quota, status, menu and move actions in VoiceOver, and check focus return after closing each sheet.

## 0.14 checks

The Xcode run reported 125 Swift Testing cases including nine conditional skips. All 26 hosted interface tests ran. Two of four XCTest cases were skipped. Scripts/integration.sh then ran all four XCTest cases with local Ollama and redirect fixtures. The separate local llama.cpp check observed an automatic update from 8 to 14 generated tokens. Simulated sessions cover mismatched emails, Claude organization switches and queued events, an expired Codex limits request followed by a successful retry, manual schedules, cooldowns and the Antigravity switch button. No live account sign-in or token renewal was exercised. The Xcode host still logs an App Intents registration error.

## Running tests

Use full Xcode and the Mac destination. Run Product → Test or `swift test`. Two integration tests skip unless configured. Run `Scripts/integration.sh` with ollama, python3 and free loopback ports 19047 and 19048. The script uses a temporary Ollama home with cloud disabled, starts a local redirect fixture and cleans up on exit. The Keychain test creates two random UUID entries with dummy values and removes them.

An earlier Apple Silicon integration run passed four XCTest cases and ten Swift Testing cases. These include real Keychain isolation, real local Ollama inventory from a temporary server, redirect rejection, native SwiftUI card and popover layout, generation content exclusion and Codex bucket selection. A fixture transport covers 50 Ollama profiles, paused scheduling when offline, 429-style retry deferral, OpenRouter failure isolation and replacement, and DeepSeek and Kimi decoding. ChatGPT profiles are manual. No hosted account, actual OAuth session or external billing endpoint was used. The UI smoke test is view-level only.

Release smoke checks included two launches of the packaged executable using a clean temporary preferences and Application Support home. Both processes remained alive through the sample and opened the same SQLite path. The universal binary contained arm64 and x86_64. Only arm64 ran. Code signature verification and DMG checksum verification passed.

During development a minimized two-profile demo Release run showed 0.0% CPU at ps precision and 69,936–70,016 KiB RSS across six samples spaced two seconds apart. A five-second Instruments Time Profiler trace was captured locally in .derived/Idle.trace. On the final empty-library release two individual samples after three seconds showed 99,760 and 98,224 KiB RSS. These short samples do not establish sustained targets. Energy, long-running sync, launch latency, large histories and Intel performance remain unmeasured.

## Manual release checks

- Add two profiles for one service, enter different limits, close the dashboard, reopen using the menu and verify the readings after restart. Repeat with independent live keys. Revoke one and check the other still updates. Reconnect, compare history and remove the revoked profile.
- Verify signed login, notification consent and revocation, quiet hours, sleep and wake, rate-limit headers and Keychain denial. Test VoiceOver, keyboard selection, dark appearance and increased contrast.
- Round trip an exported backup in a fresh test library. Check shared plans, reset dates, alert history boundaries and imported account suspension. Run extended Instruments energy, memory and responsiveness traces before release.

## 0.2 regression run

The integration script passed 26 tests (4 XCTest and 22 Swift Testing). New coverage includes synthetic Codex login matching and mismatch over a real subprocess, an installed Codex CLI with a temporary empty file-auth home, scope filtering for shared profiles, one Codex credit wallet across buckets, Antigravity JSON, CLI payload redaction, directory notification delivery, profile isolation, OCR ambiguity rejection, a synthetic usage image through Apple Vision, durable retry dates and usage export filters. No user credentials or authenticated provider sessions were used. The installed CLI test returns early on machines without codex.

Run `Scripts/check-hooks.sh` after packaging to exercise both CLI capture modes with a separate Application Support directory. Both passed on the packaged 0.2 app. The app launched against the earlier isolated smoke-test database. Both GRDB migrations were present and SQLite integrity_check returned ok. The universal release and disk image passed signature and checksum checks. The isolated Xcode host reported failures connecting to the App Intents registration service. Shortcuts discovery is unverified.

The first Vision run took about 24 seconds on this host. Subsequent runs with cached resources were faster. Unchanged successful image observations now skip OCR. No sustained production workload benchmarks have been completed for this release.

## 0.3 regression run

The full local run passed 4 XCTest and 28 Swift Testing cases. Xcode also passed with the two opt-in server tests skipped there. New tests exercise a loopback OAuth callback with a synthetic browser response, invalid state and host handling, a simulated token exchange, paginated activity filtering, repeated cursor rejection, Enterprise member matching, shared source filtering and status command installation and removal in a temporary folder. Real Google consent, organization permissions, and signed-in consumer sessions remain untested. The test host still reported an App Intents registration error. The packaged hook check passed for both supported commands.

## CLI profiles in 0.4

Run `QB_LIVE_LOGINS=1 Scripts/integration.sh` to include read-only installed CLI probes and provider reports using existing sessions. The default suite skips live login tests. The integration run passed 4 XCTest and 32 Swift Testing cases. Codex returned two quota windows and Antigravity returned four. Claude Code reported signed out. Gemini CLI was unavailable on the normal search path. Fixtures cover Claude organization mismatch, distinct Antigravity histories, unrecognized status, hook conflicts, duplicate installation and restoration of unrelated Gemini settings. No live Claude or Gemini model calls were made.

The in-memory ChatGPT link displayed both live Codex percentage windows and excluded the third reading. This verifies filtering only. The user must still confirm plan eligibility. The universal 0.4.0 app passed local launch, SQLite integrity, both executable capture commands, code signature verification and disk image verification. Shortcuts discovery remains unverified.

## 0.5 setup and streaming

Run `QB_TEST_INSTALL=1 QB_LIVE_LOGINS=1 Scripts/integration.sh` to add a temporary npm installation and existing session checks. This run passed 4 XCTest and 37 Swift Testing cases. The installer started Gemini CLI 0.74.1 with --version using temporary HOME and prefix directories. No persistent installation or browser sign-in was performed. Four mock sign-in executables verified arguments, profile isolation, quoting and removal of inherited test secrets. A completion test verified draft creation, a paused profile and changed Claude organization. A four-profile streaming test covered continuous events, independent activity, an idle profile and manual refresh. Live CLI checks again returned two Codex and four Antigravity quota windows. Xcode tests passed with optional integrations disabled.

Interactive checks remain for Homebrew installation, Terminal launching the command file, browser consent and a real model response on Claude Code and Gemini CLI. Verify a second trusted profile separately. Do not run a model request just to check login status.

## 0.6 onboarding and dashboard

The full integration command from 0.5 passed 4 XCTest and 44 Swift Testing cases. Xcode tests passed separately. The isolated Xcode host still reported a system registration error. Shortcuts discovery remains unverified. The installed Codex and Antigravity CLIs returned two and four percentage windows respectively. Claude Code was signed out. Gemini CLI 0.74.1 was installed and exercised only in the temporary installer test.

PortfolioTests exercises identity and key duplication, shared profile filtering and snapshot invalidation, distinct monthly subscription currency totals, repeated spend snapshots, local discovery and port separation, retention with SQLite reload, scoped exports and compact SwiftUI layout. Run `mkdir -p .derived/previews && QB_LAYOUT_DIR="$PWD/.derived/previews" swift test --filter PortfolioTests.dashboardViews` to render fixture-only previews. These are offscreen layout checks. Complete interactive UI automation and live multi-login consent remain outstanding.

## 0.7 verification

Run `QB_TEST_INSTALL=1 QB_LIVE_LOGINS=1 Scripts/integration.sh` for the optional CLI installer, existing session, redirect and local inventory tests. This run passed 4 XCTest and 50 Swift Testing cases. ReleaseTests covers password-protected backup round-trip, randomization, damage, wrong password, truncation, legacy JSON, pause on import, heatmap grouping, rate estimates, reset boundaries and a month-end projection. CostTests exercises paginated OpenAI replies, Anthropic fractional cents, authorization headers, unsupported currencies, empty reports and repeated data.

Xcode also passed with opt-in checks skipped. Three additional macOS app-host tests send events to transparent temporary windows backed by in-memory stores. They exercise manual onboarding, privacy settings navigation, dashboard filter buttons, spending navigation, saving an account and dismissing the setup summary. Run `xcodebuild -scheme QuotaBar -destination 'platform=macOS' test -only-testing:QuotaBarTests/InterfaceTests` in a graphical login session. These tests assume the current English layout and standard text sizes. System file panels, native sign-in, accessibility permissions and browser consent are outside this coverage.

## 0.8 verification

The integration command above passed 60 tests with the large archive benchmark run separately. Xcode passed all six hosted UI tests, adding merge confirmation, discovery review and dashboard layout switching. MergeTests covers repeat imports, conflicts, concurrent changes, widget privacy and resets, account index updates and fixture responses for Together AI and Vercel AI Gateway. Live billing requires provider credentials.

`Scripts/check-widgets.sh` built the unsigned widget host and extension for Apple silicon and Intel. The standalone release excludes the extension. Installation, sharing through an App Group and timeline refresh on the desktop still need a signed build.

Run `QB_BENCHMARK=1 swift test -c release --filter PerformanceTests` for the synthetic archive benchmark. Medians across three optimized runs with 50 profiles and 100,000 readings in memory-backed SQLite were 480.0 ms to save and 327.3 ms to load. A reference scan took 32.5 ms versus 10.37 ms for the cold index, with identical selected reading IDs. The reference scan is part of this benchmark. It does not measure the previous binary. One hundred cached near-limit filter passes took 15.93 ms, and 50 single updates with snapshot refresh took 24.65 ms. The app still holds the full retained history in memory.

`Scripts/measure-idle.sh` starts the packaged app minimized in a fresh home with login discovery disabled. After five seconds it collects 20 one-second samples. Mean resident memory fell from 103.9 MiB on 0.7 to 73.1 MiB on 0.8 on the same Mac. Both averaged 0% CPU at the precision reported by ps. These results describe an empty idle library only. `QB_TRACE=1 Scripts/measure-idle.sh` also recorded a five-second Time Profiler trace and SQLite integrity passed.

## 0.9 verification

Ran `Scripts/integration.sh` with the isolated Ollama server and redirect fixture. All four XCTest cases and 59 enabled Swift Testing cases passed. The Xcode test run also passed all nine hosted UI interactions, including starting and stopping live checks, refreshing a manual-schedule profile and resuming a paused profile. The CLI installation and existing user session probes were left off. The large archive test ran separately. LiveTests covers billing request formats, member matching, partial results, shared keys, duplicate and merge handling, scheduling, chart extrema, linked ranges and the repeated local hour at the November daylight-saving transition.

With 100,000 synthetic observations across 50 profiles, median timings over three optimized runs were 60.76 ms for the reference scans and 0.26 ms for the warm per-account index to select a one-hour range for every profile. Both returned the same 3,600 reading IDs in order. Preparing 1,200 chart points took 14.39 ms. Ten thousand nearest-date lookups took 3.27 ms total. Heatmap computation took 44.97 ms and daily grouping took 6.24 ms. These are in-memory operation timings, excluding SwiftUI rendering, cold index creation and network requests. Run the benchmark command above, then repeat with `--skip-build`.

The optional widget build, universal standalone app signature check, DMG verification and packaged capture command tests passed. GitHub and Cursor billing were exercised with fixtures only. No new live tenant access or signing credentials were used.

## 0.10 verification

The integration run passed four XCTest cases and 65 enabled Swift Testing cases using local Ollama and a redirect fixture. Xcode passed twelve hosted interactions including the continuous preference, pool sharing and history navigation. These exercise real SwiftUI controls in temporary test windows. The CLI install and signed-in user probes remained off. Provider checks cover mismatched teams, signed cents, binary status, local endpoint restrictions, Prometheus labels and malformed counters.

Run `QB_MILLION=1 QB_BENCHMARK=1 swift test -c release --filter 'PagingTests|PerformanceTests'` for both large-history checks. The on-disk test creates one million synthetic readings across 50 profiles in a temporary database and removes it afterward. One optimized run wrote the data in 24.69 seconds. Reopening the database and decoding 50 latest readings took 3.82 ms. Reading 50 records at the start and close to the end took 0.24 and 0.21 ms respectively. These are database operations with a potentially warm OS cache. They exclude UI rendering, the first migration, profile discovery and provider calls. The deep query starts with a known cursor. The existing 100,000-reading benchmark still exercises full decoding and in-memory analytics.

Migration testing recreated the previous database schema with 1,003 readings, reopened it, compared the latest record and verified streamed CSV bytes and decoded JSON IDs across three batches. Other tests cover same-time pagination while inserting, retention, deletion, clearing, model scope, cyclic pool rejection and backup merge. Encrypted backup and full-range charts can still use substantial memory.

With llama-server installed, run `Scripts/check-llama.sh /absolute/path/to/model.gguf`. The script starts a temporary local CPU server, requests an eight-token completion and verifies the provider through HTTP. A run with the [small GGUF test model](https://huggingface.co/ggml-org/models/tree/main/tinyllamas) reported five input and eight output tokens. No model is bundled. The universal host signature, DMG checksum, optional unsigned widget build and packaged Claude and Gemini fixture commands passed.

The packaged release launched in an isolated, empty library. SQLite integrity returned ok. The 20 idle samples averaged 70.74 MiB resident memory and 0.05% reported CPU. No live accounts were active.

## 0.11 verification

The integration suite passed four XCTest cases and 70 enabled Swift Testing cases with an isolated OpenCode executable and the large backup check enabled. The Xcode suite passed with 15 hosted UI tests including OpenCode setup, provider muting and snooze/resume. Notification policy tests cover cross-midnight quiet hours, summary eligibility, global snooze, provider mutes, USD scope and exhaustion. Actual notification banners and sounds still require a permitted app session.

OpenCode 2.6.4 returned eight zero-valued measurements for a new temporary home. To repeat using an installed, trusted binary, set `QB_OPENCODE` to its absolute path and run `swift test --filter MonitoringTests.installedOpenCode`. Nonempty user activity was not tested. The AWS test used a simulated CLI for model scoping, account mismatches and argument validation. No AWS session was used.

Run `QB_LARGE_BACKUP=1 swift test -c release --filter StreamTests` to test a file over 256 MiB. A 285,900,864-byte archive with 34,000 synthetic readings restored successfully and all IDs were skipped on a second preview. Tests also cover ciphertext modification, a missing terminator, trailing bytes, wrong passwords and replacing a valid file between preview and confirmation. The destination transaction rolled back on failed verification. The 2 GiB maximum has not been exercised.

The optimized million-reading disk test passed. Reopen and snapshot loading took 3.87 ms, the first 50 records took 0.23 ms and a deep 50-record query took 0.21 ms in this run. The universal app, optional widget build, signature, DMG verification, isolated packaged capture commands and SQLite integrity check passed. The empty, minimized app averaged 68.41 MiB resident memory over 20 samples with discovery disabled. This excludes active sync.

## 0.12 verification

The Xcode macOS test run succeeded. Swift Testing reported 99 cases including eight conditional skips. All 18 hosted UI interactions passed, including toggling rapid local checks and verifying persistence, selecting organization billing and confirming an encrypted restore of 301 observations into a paged store. The confirmation test starts after file selection and preview. Native panels, OS consent and browser sign-in still need interactive verification.

`Scripts/integration.sh` ran four XCTest cases with zero failures, including the local Ollama and redirect checks. Swift Testing reported 81 cases including eight conditional skips. Synthetic reports covered MiniMax quota parsing, separate personal and organization Hub balances, Azure CLI arguments, resource identity, duplicate points and live timing. No live cloud credentials were used. The optional installer, existing-login and OpenCode checks were skipped in this release run.

`Scripts/check-llama.sh /absolute/path/to/model.gguf` now requests a second completion on its isolated loopback server. The output counter advanced from 8 to 14 through the automatic scheduler in about five seconds. The packaged Claude Code and Gemini CLI hook tests also passed with synthetic inputs.

Run the separate optimized suite with several GiB of temporary space available.

```sh
QB_MILLION=1 QB_BENCHMARK=1 QB_LARGE_BACKUP=1 QB_BACKUP_LIMIT=1 swift test -c release --filter 'PagingTests|PerformanceTests|StreamTests|CloudReportTests'
```

All 13 cases passed. One run reopened a million-reading database and loaded its snapshot in 4.37 ms. A deep page of 50 took 0.22 ms. The backup tests exercised 34,000 readings in 285,900,849 bytes and 2,048 padded readings in exactly 2,147,483,648 bytes. The latter confirmed the restored count and latest reading, preserved the original archive digest after an oversized export and rejected import after one extra byte. These checks exercise file size and row count separately.

The standalone ad hoc Release build passed strict signature verification and disk image verification. Both the app and separately compiled unsigned widget included arm64 and x86_64. The standalone installer excludes the widget.

## 0.13 verification

The Xcode macOS suite passed. Swift Testing listed 110 cases with nine conditional skips. All 22 hosted UI interactions passed. New interactions cover enabling and disabling one live profile, preserving a manual schedule, clearing individual settings while global monitoring stays active and refreshing a Firecrawl profile using a synthetic response. The account toggle is tested in a hosted window. Opening its menu is still a manual check.

`Scripts/integration.sh` passed all four XCTest cases and listed 88 Swift Testing cases with nine conditional skips. Provider fixtures verify request destinations, credential headers, credit scopes, overage behavior and reset parsing. This release did not exercise authenticated cloud reports, user login sessions, the optional installer or an installed OpenCode executable. The isolated llama.cpp test observed output increasing from 8 to 14 in about five seconds with only individual monitoring enabled.

For the separate optimized suite, set aside several GiB of temporary space and run the following command.

```sh
QB_MILLION=1 QB_BENCHMARK=1 QB_LARGE_BACKUP=1 QB_BACKUP_LIMIT=1 swift test -c release --filter 'PagingTests|PerformanceTests|StreamTests|ServiceTests'
```

The million-reading run reopened the snapshot in 4.30 ms and fetched a deep page of 50 in 0.22 ms. The exact 2 GiB encrypted archive restored 2,048 padded records. The 10,000-series synthetic benchmark compared 100 single-record updates across 100 accounts. In one optimized run the previous in-memory merge took 326 ms, and the incremental implementation including SQLite writes took 78 ms. The test compares the complete ordered result. Additional tests check late observations and duplicate timestamps against the SQLite snapshot and verify linked analytics filtering. Timings depend on hardware and concurrent activity.
