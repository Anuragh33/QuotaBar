# QuotaBar
Build sequence: verify public data sources, persist isolated user profiles and readings, connect the scheduler, share one observable store across menu and windows, add reporting and distribution checks.

SwiftUI observes a main actor view model. Each refresh captures an account UUID and configuration. Only current requests may commit. Structured tasks bound parallelism. Providers return point-in-time observations, never additive transactions. Missing fields stay nil. An account represents one product and scope. Sharing a plan does not imply sharing all usage. Separate OS services handle Keychain, network state, login and delivery.

The registry dispatches to a fixed-host API, bounded CLI subprocess, local hook mailbox or Vision screenshot reader. File-system change events coalesce for 750 ms. Manual-only profiles bypass the watcher. A separate workspace observer checks due accounts after wake. Shared accounts filter existing source rows instead of making requests. The app entry point routes capture commands before SwiftUI initialization. There is no incoming network listener.

Explicit consumer integrations are selected by ConsumerSource. Profiles can use a direct CLI source, an existing owner, organization reports, or the prior fallback. ProviderRegistry enforces product/source pairing. Direct shared modes filter out unrelated CLI telemetry. The Workspace OAuth grant is obtained interactively, saved through the existing UUID vault, and exchanged at refresh time. Enterprise member activity is a separate report with its own UTC date.

CLISetup coordinates explicit installation and sign-in separately from LoginMonitor discovery. CLIInstaller selects a fixed package command. CLIHandoff selects the provider login command and scoped profile variables. CLI runs it without a shell, discards output and waits for a successful exit before probing identity. Only an explicit Open in Terminal action creates a command file. A successful login check opens a new draft or revalidates a saved identity before requesting refresh. Gemini CLI uses event timestamps in place of a login claim. SourceMonitor batches folder events for 750 ms and compares mailbox file identifiers and modification dates before scheduling individual account refreshes. The periodic scheduler remains a fallback.

The main actor caches per-account snapshots until the archive changes. Shared views resolve their owner's snapshot before applying their own metric restrictions. Dashboard filters are independent of refresh scheduling. Discovery can signal a newly restored login to refresh the matching enabled profile. Normal retry deadlines still apply. API spend and recurring subscriptions have separate aggregation rules. Optional retention runs as a single SQLite transaction followed by invalidation of in-memory history.

Version 0.8 uses reverse offsets grouped by account to find current readings. New batches at the front preserve existing offsets and invalidate just the affected snapshots. Older imports and complete archive changes invalidate all offsets. The SQLite loader decodes blobs with a cursor and batch inserts reuse a prepared statement. Historical rows are still kept in memory. On macOS 15 and newer a minimized launch suppresses the initial dashboard window. macOS 14 retains the window hiding fallback.

WidgetSnapshot is shared by the app and optional extension. The app writes a property list to its configured App Group. The extension performs no network calls and reads no credentials. Data-driven timeline reloads coalesce over 15 minutes. Preference and profile changes can refresh immediately. The extension requests a new timeline after 30 minutes and schedules entries at known resets within the timeline.

Version 0.9 uses binary search on descending timestamps in the archive and per-profile offsets for half-open date ranges. Linked selections combine the profile's own history with eligible source rows. Analytics keeps up to roughly 1,200 marks across the chart, with a minimum budget of four per account. It keeps both endpoints and block extrema per account. The cursor reads the full filtered series by binary search, independent of the chart's sampled marks. Activity and period grouping reuse calendar intervals across adjacent observations. SQLite storage and exports retain all readings subject to the configured retention policy.

## 0.10

The production store holds a latest-reading snapshot instead of retaining history at launch. History navigation queries SQLite in pages of 50. Report work has a separate read-only connection. The Analytics view loads its selected time range off the main actor and cancels obsolete queries. Usage exports read one consistent snapshot and encode 500 records per batch. Encrypted backups and merge validation still materialize whole archives.

A manual quota member has a single independent source with an optional model filter. It projects limited readings without creating a new reading, refresh job or quota alert. One source can support many manual profiles. Automatic CLI consumer links retain their stricter provider-specific rules. Continuous monitoring persists only the preference and uses the same scheduler, provider minimums and retry state as temporary live mode.

## 0.11

QBAR02 creation reads rows in SQLite insertion order in a single read transaction and seals batches on a background task. Preview and commit verify the file separately. Only new profiles, plans and readings are inserted. Existing keys, usage and sync records remain untouched. Import maintains a set of reading IDs and checks for existing IDs in groups of 500. A transaction rolls back partial writes if final verification fails.

AlertPolicy applies account and provider settings, global snooze and local quiet hours. Current readings less than 24 hours old are rechecked on the reminder cycle. Account cooldowns are in memory. Existing per-window claims remain in SQLite. USD low balances are claimed once per UTC day per series, and spend alerts once per UTC month. Daily and Monday snapshots run after the selected local hour while the app is open and combine when both are due. The summaries describe current eligible sources. They are not historical consumption totals.

## Incremental dashboard updates in 0.13

A paged store keeps the latest observation per account, source, metric, window and model. Each successful insert selects batch winners by timestamp and insertion order, checks existing positions for the affected accounts and merges the winners into the ordered dashboard snapshot. Unrelated account snapshots stay cached. Positional offsets are invalidated after the merge. Full archive replacement still clears all cached snapshots. History retains late observations even if they do not update a dashboard value.

The regular scheduler and the live workers consult the same eligibility calculation. Live workers restrict checks to selected or globally active sources. Individual preferences are local UUIDs. The rapid worker starts only when an eligible loopback profile is present. Changes to account settings restart that timer.

## Monitoring resource limits

Each HTTP client owns one ephemeral session. The delegate rejects redirects, and shared cookie, credential and URL cache stores are disabled. QuotaBar checks the advertised length before reading a successful HTTP body and counts bytes during delivery for unknown lengths. The 16 MiB limit applies per response. Decoded objects, parsing and transport buffers consume additional memory. An oversized response fails the refresh without replacing the previous snapshot.

SourceMonitor coalesces filesystem events for 750 ms per directory. While an account refresh runs, subsequent events update one pending path per account. The monitor rechecks the current profile and folder before reading again. Reconnection waits for a cancelled job to relinquish its slot before checking eligibility again.
