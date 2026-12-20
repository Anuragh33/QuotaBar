# Privacy

The app writes settings to user defaults and unencrypted SQLite data to ~/Library/Application Support/QuotaBar/usage.sqlite. Profile labels, email, provider IDs, notes, endpoints and model names can identify people or projects. Backups contain these fields. Protect exports and never enter secrets outside the secure key field. Use a payment label, never card details.

Manual profiles make no monitoring requests. Automatic profiles contact the selected service or server. Dashboard links open in your browser. Ollama inventory does not capture prompts. Generated-response JSON is selected explicitly and decoded locally. The Codex helper delegates authentication to the CLI. No telemetry or QuotaBar server. OS notifications and the optional widget can show usage on screen. The optional widget cache includes pinned product labels, numeric slots, percentages, observation times and reset times. Profile names, organizations, prompts and credentials are excluded.

Clear history removes readings and alert records. Delete all data removes library records and associated API keys. Preferences, external exports, OS caches, past notifications and system backups are separate. Database deletion is logical and does not guarantee forensic erasure.

## CLI and image tracking

When you add another login, QuotaBar can create a private configuration folder in ~/Library/Application Support/QuotaBar/Profiles. The selected CLI may store credentials and session files there or in Keychain. QuotaBar backups exclude the folder contents. Deleting a profile or clearing QuotaBar data leaves these CLI files in place. Sign out through the CLI to end a session.

When enabled, Codex and Antigravity commands may contact the provider using their own session. QuotaBar checks the Codex login email and stores normalized observations only. Claude Code and Gemini CLI send status or model events to the QuotaBar executable. Payloads may include paths or conversation text in memory. Only selected quota values, timestamps, model name and numeric usage fields are written to the account's Signals mailbox and database. No raw event file is written. Pausing a hook profile removes its mailbox. Remove external hook configuration yourself when retiring an integration.

Images are read from the selected directory using on-device Vision. Images, paths to individual images and recognized text are not copied into history. Folder paths and chosen CLI homes are part of account configuration. Restored paths are cleared for these integrations. Clearing history cannot remove user-owned source images. Monitoring can import them again while enabled.

## Organization reports and settings

Gemini Workspace sends the member email and time interval to the Google Admin Reports API with administrator authorization. Data stored consists of event counts, time and the account configuration. Claude Enterprise sends the selected member ID and previous UTC date to Anthropic, and stores message counts. Exports can identify members but omit OAuth and API credentials. The Google grant is separate from the web browser's active login.

Connect settings and Remove command require choosing a Claude Code configuration folder and approving the change. QuotaBar reads its settings.json locally to preserve existing fields and changes only the statusLine entry. Reformatting can change whitespace and field order. The settings file and external environment values are not copied into QuotaBar. CLI activity, granted permissions and credentials are not deleted at the provider when a local profile is removed.

## CLI profiles in 0.4

By default QuotaBar runs installed CLI status checks at launch and on returning to the dashboard. CLIs may use their existing sessions and contact providers. Detection results stay in memory until you choose to save a profile. Saved profiles may contain email, plan, organization identifier and local configuration path. Protect exported backups accordingly. Disable discovery in Settings to stop automatic scans. Saved automatic profiles still check identity as part of refresh.

## Installation and authentication

Install contacts Homebrew or the configured npm registry. The package manager may keep caches and logs. QuotaBar does not change shell startup files. For Codex, Claude Code and Antigravity, the CLI runs in the background and opens browser sign-in. For additional Codex logins, QuotaBar passes the app-server authorization URL to a private window and matches the completion event to the login ID. Claude and Antigravity receive a temporary browser launcher for the sign-in process only. Their output is discarded. The browser receives the sign-in URL as a launch argument. QuotaBar does not log it or change the system default browser. Private windows may share cookies with other private windows. The CLI controls its own credentials. QuotaBar does not collect browser responses, passwords or Terminal transcripts from these flows. Removing QuotaBar records leaves installed tools, provider sessions and external hook settings in place.

## Discovery and history in 0.6

Discovery checks default CLI locations, session-selected trusted profile folders and saved profiles. The optional discovery setting also enables a request to http://127.0.0.1:11434/api/tags for local Ollama inventory. Only the count is retained for an unsaved server. It does not scan other network addresses. Disable discovery under Settings to stop automatic checks for new accounts. Saved automatic sources keep refreshing independently. Use Pause monitoring on the source to stop usage refresh.

History is retained indefinitely by default. Choosing 30, 90, 180 or 365 days requires confirmation. Cleanup runs immediately, at app startup and daily while running. The latest sample for each account, source, metric, window and model survives. Older backup files are unchanged. Account reports include user-provided display names, groups and IDs. Keep sensitive data out of labels and protect all exports.

## Backup and reporting in 0.7

New Settings backups are encrypted locally. Plaintext CSV and JSON reports, older JSON backups and the working SQLite database remain separate and unencrypted. The app never puts Keychain secrets in the backup. Keep passwords and other secrets out of profile names, notes and other free-text fields. Organization reporting contacts the API host using its own configured admin key. Only the monthly total and reading metadata are retained as usage. The local organization ID is not sent as a filter.

When automatic GitHub Copilot billing is enabled the username and requested year and month go to api.github.com. Cursor sends the selected member email as a search term to api.cursor.com. The team key can grant wider access than this search. Only the selected member's spending observation is saved from the response. Temporary live mode increases how often eligible accounts are checked without adding new destinations.

In 0.10 the xAI team UUID is sent to management-api.x.ai and Mistral limit queries go to api.mistral.ai. QuotaBar discards invoice change details and stores only the xAI balance or Mistral status. Local token monitoring requests /metrics on the chosen loopback port without a key. Continuous live monitoring is opt-in and persists across launches. Usage exports stage plaintext in a temporary sibling file with owner-only permissions. A crash may leave that file behind.

Version 0.11 can invoke the local OpenCode CLI for daily statistics after an explicit connection. QuotaBar discards tool and model breakdowns. AWS monitoring delegates authentication to the AWS CLI. Profile names, model IDs, regions and AWS account IDs are saved locally and included in encrypted backups. Notification banners can display account names and monetary amounts. Scheduled summaries contain aggregate counts. Notification preferences such as snooze and provider mutes are local to this Mac.

Version 0.12 adds opt-in MiniMax and Hugging Face requests to api.minimax.io and huggingface.co with profile-specific Keychain credentials. Personal Hub reports check the token username. Organization requests include the selected organization in the path. Azure OpenAI checks pass the selected resource and subscription IDs to the installed Azure CLI, which manages authentication. These identifiers can appear in local process arguments. The local database and encrypted backups include profile identifiers and readings. Keep exported reports private.

Rapid local monitoring only queries configured loopback servers during live sessions. Remote Ollama origins remain subject to network availability and regular provider timing. Automatic checks after a quota reset use the existing connection.

Version 0.13 stores individual live selections as account UUIDs in local preferences. These preferences do not travel in the encrypted profile backup. The new automatic integrations read reports from api.tavily.com, api.firecrawl.dev and api.elevenlabs.io using the profile key from Keychain. No search query, crawl URL, script or audio is needed. Reports can cover a shared team or subscription.

QuotaBar stores Claude recovery timestamps keyed by local profile ID in preferences to reject earlier events after a detected login change. Codex manages session renewal within its own app server. QuotaBar does not read CLI token files. Reconnecting a profile can change the provider CLI login even if the selected email fails verification.

Version 0.21 removes subscription management. Existing billing records can remain in local storage and encrypted backups. The app no longer publishes plan prices to widgets or includes plan links in account exports.
