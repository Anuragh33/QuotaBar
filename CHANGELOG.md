# 1.0.0-rc.4

Export an encrypted backup before upgrading. Install this beta manually from the GitHub prerelease.

- QuotaBar rejects incomplete or ambiguous CLI email addresses and tolerates extra whitespace during Codex login and token renewal.
- Login discovery can run immediately after monitoring restarts.
- Menu bar and dashboard percentages distinguish tiny balances from empty or full quotas. Dashboard accessibility labels read these values in words.

# 1.0.0-rc.3

Export an encrypted backup before upgrading. Install this beta manually from the GitHub prerelease.

- QuotaBar waits for a clear Antigravity login when the CLI reports conflicting accounts.
- Codex usage keeps fractional percentages, including the last fraction of a percent before a reset.
- Replayed activity files and screenshots skip older readings for the same usage series.

# 1.0.0-rc.2

This candidate is for beta testing. Export an encrypted backup before upgrading. Install it manually from the GitHub prerelease.

- QuotaBar cancels pending usage checks before sleep and waits briefly after wake for the Mac to reconnect. Repeated wake notifications share one recovery pass.
- Sleep interrupts pending CLI and Google Workspace sign-in callbacks. Check the current login or reconnect to resume. A late callback cannot add another profile.
- Wake recovery respects manual refresh, paused accounts and provider retry deadlines. Temporary live monitoring expires on schedule.
- Release checks now compare the update feed’s build, macOS requirement and release channel with the packaged app.

# 1.0.0-rc.1

This release candidate is for beta testing. Export an encrypted backup before upgrading. For feedback, include your build number, macOS version, service and steps to reproduce. Leave out account identifiers, sign-in links and usage data.

- Track remaining usage and reset times from the macOS menu bar.
- Reconnecting now tolerates renaming or pinning the account during sign-in. Changing the login or pausing the profile still stops verification.
- Claude Code waits for a complete identity before offering a detected account.
- Release candidates use a separate GitHub prerelease tag. Install subsequent candidates manually.

# 0.25.0

- When you switch accounts, QuotaBar gives the CLI up to three additional checks to report your new login. It keeps tracking paused until the requested identity is verified.
- Cancelling before sign-in starts prevents the browser from opening. QuotaBar checks the CLI profile and email before accepting a login.
- The menu and dashboard now identify the account being reconnected. Sign-in progress respects Reduce Motion and the Cancel control names its target for VoiceOver.
- Release checks compare the installer, checksum, release notes and update feed before creating a GitHub draft.

# 0.24.0

- Overview retains the selected series while keeping other metrics available in the picker. Changing series reads the selected range from local history.
- QuotaBar checks for missing latest readings and broken index references at startup. It rebuilds the index from saved history when those checks fail.
- Release validation now tests interrupted database writes and checks the app inside the disk image against the packaged build.

# 0.23.0

- Filter services with a native selector that switches to a menu when the names need more room. Return from pinned profiles to all accounts in one click.
- Use ⌘1 for Live, ⌘2 for Overview and ⌘3 for Accounts. Escape closes the service catalog.
- See refresh progress in the menu and dashboard. Reduce Motion replaces the spinner with an hourglass.
- VoiceOver labels now include account names, remaining usage and reset dates. Account cards offer Edit and Pin actions.
- Clear an empty search without losing your sort order. Small amounts of usage no longer round up to a full allowance in usage bars.

# 0.22.0

- Switch to a saved Antigravity account or reconnect a waiting profile from the menu bar. Follow sign-in progress and cancel from the same menu.
- Starting sign-in cancels pending usage checks for that CLI profile. QuotaBar checks the returned profile and identity before resuming tracking.
- Inactive accounts keep their saved history. Menu bar percentages and widgets exclude accounts waiting for sign-in or reporting a sync error.
- Manual refresh settings and provider retry limits stay in effect when an account returns.

# 0.21.0

- QuotaBar starts in the menu bar by default. Click the three-bar icon to compare remaining usage, switch services and see reset countdowns at a limit.
- The dashboard now has four main destinations. Open Live for readings, Overview for reports, Accounts for profile management and Settings for preferences.
- Add accounts directly from the menu bar or the dashboard. Existing startup and display choices are preserved.
- Removed manual subscription management, renewal alerts and the monthly plan widget. Provider-reported API spending remains in Overview. Older backups and usage history remain compatible.

# 0.20.0

- Choose ChatGPT, Claude, Gemini, Codex, Claude Code or Antigravity directly from the welcome screen. **Browse all services** opens the full catalog.
- Choose **Review logins** to see detected connections immediately. You decide which accounts to track.
- Clear a service search with one click and see how many services match. Account status text is easier to read in both appearances.
- Screen reader users get a named action and a tracking description for each welcome option.

# 0.19 development

Google OAuth now reports declined access immediately after a valid callback. Reconnecting waits for cancelled account checks to finish before fetching fresh usage. Folder changes during a slow refresh are combined per account.

The provider HTTP client reuses an ephemeral session without cookies, credential storage or caching. It limits each successful response to 16 MiB and sets a 90-second resource timeout. Oversized reports show a sync error and preserve the last successful reading.

Added a manual extended monitoring workflow and a repeated eight-account test.

# 0.18 development

Added GitHub Actions preview builds and signed release drafts, universal DMG verification, SHA-256 checksums and a Sparkle feed generated from the final stapled image. Added tests for mismatched tags and modified downloads.

# 0.17 development

Added two discoverable App Shortcuts, launch readiness checks and clearer results for unavailable accounts. Screen reader labels identify account actions and monitoring state. Wake handling reconciles folder subscriptions and the scheduler checks for missed mailbox changes. Repeated network status events no longer trigger redundant checks.

Configured distribution builds initialize Sparkle at launch. Release tooling verifies shortcuts and updater settings before packaging and provides a separate check for the signed, notarized disk image.

# 0.16 development

Queued refreshes can start as soon as any of the five slots opens. Folder monitoring reattaches after directory replacement. Batch recording indexes accounts once and saving profiles skips unchanged database updates.

QuotaBar can rebuild a missing or empty usage index from history. Settings also offers a manual database check and index rebuild. If storage fails to open, the dashboard and menu offer Retry and Show in Finder.

# 0.15 development

Separated profile, connection and monitoring settings. The dashboard now exposes account search and provides keyboard and accessibility actions for reordering. Profile edits preserve the monitoring schedule. The remove dialog explains what happens to linked accounts. Account cards label their actions by name and provide higher contrast when requested by macOS.

# 0.14 development

Added verified reconnect and account switching, recovery checks for inactive sessions, and reading timestamps. Codex verifies the email after retrieving limits and attempts one managed token refresh on a structured 401 during a limits read. Claude profiles drop pending events from detected login changes. Timers can continue while previously launched checks finish.

# 0.13 development

Added Tavily, Firecrawl and ElevenLabs usage reports. Individual accounts can stay live across launches. Dashboard cards show when the next check becomes eligible. Optimized dashboard updates for large numbers of series and grouped analytics observations during background reads. Added four hosted UI interactions.

# 0.12 development

Added MiniMax quota windows, Hugging Face credits and Azure OpenAI resource usage. Added optional five-second local server monitoring, fewer repeated samples and automatic checks after quota resets. Tested the encrypted file size boundary and added hosted UI tests for the local setting, Hub organization selection and streamed restore.

# 0.11 development

OpenCode discovery and automatic local usage reports, scoped AWS Bedrock CloudWatch monitoring, streaming encrypted backup and merge, configurable notification quiet hours, snooze, sound, daily and weekly snapshots, USD thresholds and 15 hosted UI tests.

# 0.10 development

SQLite keyset pagination and latest snapshots, streamed usage exports, persistent live monitoring, user-defined quota pools, team prepaid credit reporting for xAI, Mistral limit status, local llama.cpp and vLLM metrics, additional hosted UI interactions and a million-reading disk benchmark.

# 0.9 development

Temporary live monitoring from the menu bar and dashboard, Copilot personal AI credits, Cursor team on-demand spend, nine hosted interaction tests, indexed history ranges, peak-preserving charts and faster heatmap grouping.

# 0.8 development

Additive backup merging with conflict previews, Together AI and Vercel AI Gateway reporting, six WidgetKit layouts, expanded UI interaction tests, indexed history lookups, a global SQLite time index and deferred dashboard creation on supported macOS versions.

# 0.7 development

Encrypted backups with legacy JSON restore, organization cost adapters for OpenAI and Anthropic, monthly spending projections, quota forecasts, weekday and hour heatmaps, calendar date presets and automated interactions in hosted macOS windows.

# 0.6 development

Added first-run guidance, provider search, separate login creation, periodic CLI and local Ollama discovery, and an account setup summary. Dashboard improvements include live connection states, pause and resume, circular capacity indicators, expanded quota rows, plan totals, reset filters, status filters, sorting and persistent layout selection. Added custom analytics dates, optional history retention, account and subscription report exports and a pinned-only menu option.

# 0.5 development

Added Install actions and Terminal sign-in from Providers. Claude Code, Codex and Antigravity recheck the chosen login. Gemini CLI setup can launch directly after approved hook installation. Per-profile change detection samples continuously active hooks without refreshing unrelated profiles.

# 0.4 development

CLI login discovery, bulk tracking, multiple trusted profile folders and shared account shortcuts. Adds identity checks for Antigravity and Claude Code, plus approved Gemini CLI hook installation and removal. Existing automatic Antigravity accounts need a one-time login check in Edit.

# 0.3 development

Direct ChatGPT and Claude shared-plan setup, Codex login verification, optional Claude Code status command setup/removal, Claude Enterprise user activity and Google Workspace Gemini audit events. Includes account-isolated offline Google OAuth, period labels, and a precision fix for remaining percentages.

# 0.2 development

Added scheduled Codex and Antigravity usage readers, Claude Code and Gemini CLI hook capture, shared subscription allowance views, local screenshot OCR, command detection, directory change monitoring, wake and battery options, persistent retry state and filtered usage exports. Backups remain compatible with 0.1.

# 0.1 development

Initial native macOS dashboard, menu bar, local multi-account library, manual quota records, shared recurring plans, four automatic sources, CLI and generation report imports, system alerts, history, CSV and JSON transfer, optional widget and build scripts.
