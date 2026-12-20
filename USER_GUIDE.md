# QuotaBar user guide

[Welcome and installation](README.md) · [Tracking setup](AUTOMATIC_TRACKING.md) · [Backups](BACKUPS.md)

## Keyboard navigation

Use the Navigate menu or press ⌘1 for Live, ⌘2 for Overview and ⌘3 for Accounts. Press ⌘N to add an account, ⌘R to refresh and ⌘, for Settings. Escape returns from the service catalog to Accounts. In the menu bar panel, ⌘D opens Live.

The service selector switches to a pop-up menu when the names need more room. Choose All to see every service. If you see Pinned only, choose Show all accounts to include unpinned profiles.

## After the Mac wakes

QuotaBar waits two seconds after wake before reopening local file monitors. With **Refresh stale readings after wake** enabled, it checks due accounts. A provider’s retry deadline still applies. Offline cloud accounts wait for connectivity. A paused or manually refreshed account keeps its schedule.

If the Mac sleeps during browser sign-in, return to QuotaBar and check the current login. A provider may have finished signing in while QuotaBar was asleep. Reconnect if necessary. For Google Workspace, restart authorization if the callback was interrupted.

## Reconnecting an account

Check the service and account shown above the sign-in message. If the CLI still reports your old account, QuotaBar waits briefly and checks again. Choose Cancel to stop verification or Dismiss to close a completed message. Cancelling in QuotaBar does not sign you out of the provider. With Reduce Motion enabled, an hourglass indicates that a check is in progress.

## Shortcuts and updates

In Shortcuts, look for **Refresh QuotaBar Usage** and **Show Pinned Quota**. Both require local device authentication. Pinned results include the observation time and any account issue so you can tell when the app is showing a saved reading. Refresh reports an error when no automatic account completes a check.

The local DMG uses manual updates. Distribution builds configured with a signed Sparkle feed offer automatic update checks and a manual check in Settings.

## Recovering usage history

If recent readings look wrong, wait for refreshes to finish and open **Settings → Backups, export and storage → Check and rebuild usage index**. Tracking pauses during the check. Large histories can take time.

If storage fails to open, use **Show in Finder** to locate the QuotaBar folder. Quit QuotaBar before copying the entire folder, including SQLite companion files. Check available space and file permissions, then reopen the app or use **Retry** for a temporary lock. Keep the original files if recovery fails. A damaged SQLite file may require a known-good backup.

## Managing accounts

Use **⌘F** to focus search in Accounts or Add account. Escape clears the search, then releases focus. **⌘N** opens Add account. **⌘R** refreshes accounts and **⌘,** opens Settings.

Choose **… → Edit account** on a card. Changes across tabs are saved together.

- **Profile** holds the display name, menu bar pin, color, group and service tier. These changes leave your credentials and refresh schedule alone.
- **Connection** holds provider-specific settings and sign-in details.
- **Monitoring** controls the schedule and alerts. Linked accounts identify the source that manages these settings.

Use **… → Add another** to skip the service list. To reorder accounts without dragging, clear filters, select **Custom order**, then choose **… → Move account**. Removing an account deletes its local history and switches linked accounts to manual tracking. It leaves your subscription and CLI login in place.

## Reconnect or switch an account

Open **…** on a saved account and choose **Reconnect** for Codex or Claude Code, or **Switch to this account** for Antigravity. Shared ChatGPT and Claude profiles use their linked source. Select the saved email in the browser. If it differs, QuotaBar keeps the existing history and rejects the mismatch. A browser sign-in can change the active CLI session even if QuotaBar rejects it.

With login discovery on, QuotaBar checks for returning sessions and resumes scheduled usage checks when the expected identity returns. It never opens a browser automatically. Antigravity has one active login. The other profiles show saved readings. After a detected Claude identity change, start a fresh session to supply new readings. **Usage as of** shows the newest reading on the card.

## Quick sign-in

Choose **Add account** and select your service. Use a detected login, link a shared allowance or sign in through your default browser. The installed provider CLI runs in the background for up to five minutes. For another account, QuotaBar requests a private window in Chrome, Brave or Edge, in that order. Close any existing private windows first if you want a fresh session. Google Workspace also requests an account chooser. Providers control which login screen appears. When adding another account, confirm the returned email in QuotaBar. If a CLI opens an ordinary browser window, cancel and check for a CLI update. Reopen a saved profile from the account’s **…** menu with **Open in Terminal**.

- **ChatGPT and Codex** use Codex sign-in. QuotaBar checks the available Codex limits automatically. Personal ChatGPT message caps are separate.
- **Claude and Claude Code** use Claude sign-in. Approve the status line and start a new Claude Code session. Claude shows the shared usage windows the CLI reports.
- **Gemini and Gemini CLI** offer response token tracking for eligible CLI accounts. Approve reporting for a signed-in CLI profile. New Gemini CLI logins require an interactive session. Workspace administrators can authorize reporting in the browser with a Desktop OAuth client. Tracking starts with the first reported response. QuotaBar cannot check Gemini CLI identity, so each account needs a separate folder. Workspace administrators can choose Workspace reporting instead. Neither method reports personal Gemini app limits.

**Other options** opens the full setup form. For additional sign-ins, QuotaBar can create private folders under Application Support/QuotaBar/Profiles. The CLI manages its login there. Removing a QuotaBar account does not sign out the CLI or delete its files.

## Adding another Antigravity account

Select **Add account → Antigravity**. If a new login is active, choose **Add this account**. Otherwise choose **Sign in with another Google account** and confirm the new email with **Add this account** after browser sign-in. QuotaBar checks for a new verified email for up to five minutes. Only the active login reports usage. Use **Edit account** for names, colors, schedules and alerts.

## Finding your way around

Click the three-bar menu icon. Choose **All** or a service tab. The bars show remaining capacity. When a quota is exhausted and the reset time is known, a countdown replaces the relative time. The waveform menu controls live polling and pinned-only mode. Use **…** for account actions. Choose **Dashboard** to open the window.

**Overview** contains the usage, history, resets and API spending reports. **Settings → Start in the menu bar** is enabled by default. Existing explicit startup preferences carry over.


- **Accounts** shows two readings per account. Choose **Details** or **All readings** for more. The **…** menu holds editing, pinning and monitoring controls.
- Choose **Add account** in the menu bar panel or the dashboard. Search for a service or expand **Logins and CLI tools** for CLI setup.
- **Live → Summary** opens account totals. Use **Accounts** for search, filtering, sorting and layout.
- **Settings** contains shared quotas, models and notifications. Expand **Usage checks and login discovery** for monitoring or **Backups, export and storage** for data controls.

## Backup and analytics

- **Settings → Backups, export and storage** saves your library as a password-protected .qbar file. Choose a unique passphrase of at least 12 characters and store it separately. A lost password cannot be recovered. Review the proposed import and reconnect new profiles. Legacy JSON backups remain readable.
- **Overview → Usage** shows estimated usage by weekday and hour. Select one account and a comparable metric for projections. [How estimates work](ANALYTICS.md) explains coverage, missing values and reset boundaries.
- **Add account → OpenAI API or Anthropic API** enables [organization cost reports](PROVIDER_INTEGRATION_GUIDE.md) with authorized admin credentials. Personal subscription allowances remain separate.

## Additional profiles

Choose a detected login, browse providers by name or start a manual account. **Add account** opens the provider picker. Existing profile names appear alongside each product. **New login** starts an independent profile using an empty folder you choose. **Add profile folders** checks one or more existing trusted folders. Confirm the account and organization before saving. The setup summary shows the result of the initial check. CLI hook accounts wait for activity.

## Dashboard

Live counts near-limit accounts and upcoming resets at the source. Linked cards still show up in filtered results. A reset within 24 hours counts once per enabled source account. API spending covers available OpenRouter, OpenAI API, Together AI and Anthropic API monthly USD values sampled in the current UTC month. Missing reports appear as a dash. Use the status filter to investigate issues.

Search by account, group, product, service tier or model. Filter by product, exact profile, group, model, recent reading, connection status or pinned state. Filters select cards and do not change the global totals. Choose Custom order to rearrange cards. Settings can restrict the popover to pinned accounts. Usage Analytics offers custom calendar dates in addition to rolling periods.

## Install and sign in

Open **Add account → Logins and CLI tools** and choose **Install** for missing tools. QuotaBar uses existing Homebrew or npm installations. Authentication stays in the official CLI and browser. Read the [setup guide](AUTOMATIC_TRACKING.md) for prerequisites, Google account eligibility and removing a tool.

## Existing CLI logins

Open **Add account → Logins and CLI tools** to track detected Codex and Antigravity accounts individually or together. Use **Add profile folders** for additional trusted profiles. Claude Code can identify a subscription login and connect a status command with approval. Gemini CLI detection confirms installation only. Its optional hook records response token snapshots. You can disable discovery in Settings.

## Automatic sources

[Set up automatic reporting](AUTOMATIC_TRACKING.md) from Add account. ChatGPT can check an eligible shared allowance through Codex. Claude can receive shared limits from Claude Code. Claude Enterprise and Gemini Workspace have organization reporting options. Personal Gemini quota polling is unverified. No screenshots are required for the supported integrations.

## First run

1. Open the locally built dist/QuotaBar.app or follow [Build](BUILD.md). To explore without creating persistent accounts run `open -n dist/QuotaBar.app --args --demo`. The demo uses fictional in-memory accounts. Application preferences are shared with normal launches.
2. Choose **Add account**, select a product and give the profile a recognizable name. For automatic sources turn on monitoring and select the appropriate login, CLI, key or server. Save starts the first sync. Look for a timestamp or error on the card. Provider links open your default browser, whose current login may differ.
3. Choose the same product again to add another profile. Use the optional provider ID for duplicate detection. Each saved profile has its own UUID. Edit a profile to rotate its key without losing readings. Drag cards to reorder, pin accounts, then choose a display in Settings.
4. On manual cards choose **Record usage**. Enter a cumulative amount or a remaining amount. Supply a limit only when known. Include a reset date for distinct threshold alerts. An expired snapshot remains historical until replaced. Percentage bars show remaining capacity.
5. Choose **Overview → Usage**, then a series and an account or Compare all. Drag across the chart to inspect points. Day, week and month views take the last observation in each period. These are snapshots, never sums. Enable notifications in Notifications and configure thresholds in each profile.
6. Closing the dashboard leaves the menu extra active. Use Quit in the menu to stop monitoring. Settings offers password-protected .qbar backups plus CSV and JSON reports for usage and accounts. Restore can merge into a populated library and pauses newly imported accounts. Re-enter keys using Edit.

See [provider setup](PROVIDER_INTEGRATION_GUIDE.md), [evidence](PROVIDER_CAPABILITIES.md), [implementation status](IMPLEMENTATION_STATUS.md), [tests](TESTING.md), [privacy](PRIVACY.md) and [security](SECURITY.md). The standalone development build has no production signing or update feed.
