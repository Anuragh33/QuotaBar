# Automatic tracking in QuotaBar 1.0 Release Candidate 4

Move the app to a stable location before connecting a CLI. Open **Add account → Logins and CLI tools**. Choose the product and verify the monitoring source before saving. Existing manual and screenshot profiles retain their original method. To migrate one, open Edit, enable automatic monitoring and select the new source. Historical observations keep their provenance.

## Switching accounts

Open the menu bar and choose **Switch to this account** on a waiting Antigravity profile. For Codex and Claude Code, use **Reconnect**. A linked ChatGPT or Claude account uses its source login. The provider may ask you to confirm the account in a browser. QuotaBar keeps the saved identity and history separate if another account returns.

After browser sign-in, QuotaBar checks the selected CLI profile up to four times, waiting two seconds between attempts when the CLI still reports the previous login. A different CLI tool or profile directory ends verification immediately. If the browser keeps returning an account you already track, close existing private windows and try again.

Only the active Antigravity login reports usage. After cancellation or a browser error, automatic login discovery rechecks the saved CLI profile. With discovery off, use **Check logins** or refresh the account. A manual refresh schedule stays manual. Gemini CLI profiles still use separate activity folders because the CLI has no verified identity check.

## Live monitoring

To watch selected accounts, open **Accounts → … → Keep this account live** on each scheduled automatic source. The app remembers the selection on this Mac. Pausing an account suspends checks, and manual schedules stay manual. For a shared quota choose its source account. Expanded cards show when a check becomes eligible. A check can occur later if the app is asleep, the network is unavailable or other checks are running.

Temporary and continuous global monitoring also cover unselected profiles. Stopping global monitoring preserves the individual choices. To return every account to its usual schedule, stop global live monitoring and choose **Settings → Clear individual live settings**. Removing a profile removes its live preference.

Enable **Settings → Continuous live monitoring** for ongoing checks. This preference persists across app restarts. The menu bar and dashboard offer **Stop continuous live**, which clears the preference and resumes normal scheduling. The app must stay running. A sleeping or offline Mac can delay checks. Local CLI events continue independently. Credentials, onboarding and provider visibility stay unchanged.

For a temporary session, choose **Live for 30 min** on the dashboard or in the menu bar. **Stop live** ends acceleration immediately. In-flight reads can finish. The temporary session is local to the running app and expires after 30 minutes. Saved schedules stay intact.

During a session the scheduler checks eligibility about every 15 seconds after the last batch finishes. This is a local timer. It does not send a request every 15 seconds. Only enabled automatic accounts with a nonzero interval participate. Linked cards reuse their source. Paused, disconnected and rate-limited accounts retain their normal restrictions. Low Power Mode with battery saving enabled suppresses acceleration of remote checks. Network latency, sleep and the five-job limit can delay results.

Enable **Check local servers every 5 seconds during live monitoring** in Settings to run a separate timer for loopback servers. It checks Ollama model lists and llama.cpp or vLLM token totals. The setting persists and applies during both temporary and continuous monitoring. A change saves the entire batch. Stable readings are sampled about every five minutes while the last successful check continues to advance. Manual refreshes still save a sample. Remote Ollama origins follow remote scheduling and connectivity rules.

Even outside a live session, a reported quota reset after the last successful poll makes a healthy scheduled source eligible for another check once the provider minimum has passed. This uses the next scheduler pass. Errors and retry delays take precedence. A reset never substitutes an assumed zero for provider data. Screenshot and hook sources wait for new input.

Outside rapid local checks, QuotaBar aims for at least one minute between successful scheduled polls for most balances and Ollama, five minutes for Codex, Antigravity, MiniMax, Tavily, Firecrawl, ElevenLabs and Vercel, 15 minutes for Azure OpenAI, Hugging Face, AWS Bedrock, GitHub, Cursor, xAI, Mistral and Workspace, and one hour for organization costs and Claude Enterprise. Local hook and file events can update sooner. Manual refresh is separate. Providers determine when new data is available. Personal web usage is only represented where the connected source supplies a shared limit. This mode does not sign in to websites, collect screenshots or enable a new source.

## Automatic CLI reports

OpenCode discovery looks for an executable when login discovery runs. This does not read usage or start monitoring. Select **Set up OpenCode** and save an enabled profile for scheduled local-day stats. The fastest scheduled interval is one minute. Bedrock requires an explicitly selected AWS CLI profile, region, account ID and ModelId. See [provider setup](PROVIDER_INTEGRATION_GUIDE.md).

## Install and connect

1. In **Add account → Logins and CLI tools**, press **Install** on a missing tool. If automatic discovery is off, press **Check logins** first. Existing installations are reused. Claude Code, Codex and Antigravity require [Homebrew](https://brew.sh/). Gemini CLI requires [Node.js](https://nodejs.org/) 20 or newer with npm. Install these prerequisites separately if needed. No administrator password is collected. If installation fails, open the guide beside the tool.
2. For ChatGPT, Codex, Claude, Claude Code or Antigravity, choose **Sign in**. The provider opens your browser. QuotaBar waits up to five minutes, verifies the returned profile and starts setup automatically. Cancel stops the local sign-in process. The browser tab may stay open.
3. For Claude Code, save with the settings connection enabled, confirm the file path and start a new CLI session. Shared limits appear when supplied by the status line.
4. For an eligible Gemini CLI account, enable reporting and approve settings. This requires an interactive Gemini CLI login. Use /auth in your CLI session to choose the account. QuotaBar cannot verify that identity. Look for the token timestamp after the first response with usage metadata.
5. For personal Google accounts, [Google ended Gemini CLI consumer access](https://developers.google.com/gemini-code-assist/docs/deprecations/code-assist-individuals) for individual, AI Pro and AI Ultra tiers on June 18, 2026. Use Antigravity for its own quota groups. Personal Gemini Apps limits are separate. Workspace audit reporting is available through **App accounts → Gemini** with administrator access.

QuotaBar installs Gemini CLI in ~/Library/Application Support/QuotaBar/Tools using a private npm prefix. Launch it from QuotaBar or use the absolute bin/gemini path there. Your shell PATH is unchanged. Remove reporting commands before uninstalling a tool. To remove this private install, run `npm uninstall --global --prefix "$HOME/Library/Application Support/QuotaBar/Tools" @google/gemini-cli`. Homebrew installations are managed separately. Removing a profile does not remove CLI software or sign you out.

## Discover existing logins

QuotaBar checks on launch, when returning to the dashboard after two minutes and every 15 minutes in the background outside Low Power Mode. It also checks for a local Ollama server at 127.0.0.1 on port 11434. No server login or account is created by detection. Turn off automatic discovery in Settings if preferred. **Check logins** runs a fresh scan after signing into a CLI. Discovery does not create saved profiles. **Track** saves an identified Codex or Antigravity login and starts refreshing. The bulk button saves all newly detected eligible logins. **Set Up** lets you review names and settings first.

To create another login choose **New login** and use a separate empty private directory for each Codex, Claude Code or eligible Gemini CLI profile. QuotaBar launches the CLI with its selected configuration home. The provider controls credential storage. Verify the identity and workspace before you save. For multiple existing profiles select **Add profile folders** and choose one or more trusted Codex homes, Claude configuration directories or Gemini .gemini directories. Saved profiles remember their paths. Unsaved choices last for this session. Use separate folders for independent logins. A CLI launched from Finder may not see your shell's environment variables. QuotaBar does not search your disk for credentials.

## ChatGPT

- **Already monitoring Codex?** Choose Link and the matching Codex profile. This reuses its readings and alerts.
- **Starting with ChatGPT?** Choose Shared plan via Codex. Use the default ~/.codex or select the trusted CLI home for that login. Click Check CLI login to fill the email from the app server. Check that the workspace and plan match, then Save. A saved email mismatch stops polling. Each additional login requires a separate CLI home.

Only choose this source after confirming [shared usage](https://help.openai.com/en/articles/20001625-understanding-chatgpt-and-codex-shared-usage-limits). QuotaBar reads the Codex percentage windows through the app server, with a five-minute background minimum. It cannot attribute individual messages or infer independent file, voice or image limits. It never uses an OpenAI developer key to represent a ChatGPT plan.

## Claude

- **Already monitoring Claude Code?** Choose Link and the matching Claude Code profile.
- **Starting with Claude?** Choose Shared plan via Claude Code. Check CLI login, select **Connect settings.json when saving**, save and confirm the path (normally ~/.claude/settings.json). Restart Claude Code. The status line supplies shared limits when Claude Code receives activity. The direct Claude card only consumes five-hour and weekly windows. It does not independently refresh while the CLI is idle. Verify that the profiles [share an allowance](https://support.claude.com/en/articles/11647753-how-do-usage-and-length-limits-work).
- **Disconnecting?** While the profile and app are still in place, choose Edit → Remove command and select the same folder. Removing the QuotaBar profile alone does not edit external configuration.

Connect settings edits only statusLine in a standard JSON settings.json, reformatting that file. It refuses to replace a different command. If a custom status line already exists, use Copy setup JSON to integrate the command into a wrapper instead. QuotaBar checks [Claude auth status](https://code.claude.com/docs/en/cli-reference) for bound profiles before ingesting snapshots. The status command itself does not identify the sender. Use separate CLI configuration folders for independent profiles, and avoid repurposing the same folder across accounts.

### Claude Enterprise

Choose Enterprise member activity. Enter the tagged member ID (user_…) and [Enterprise Analytics key](https://platform.claude.com/docs/en/manage-claude/analytics-api) with read:analytics. The app filters [daily user activity](https://platform.claude.com/docs/en/api/http/organization/analytics/users/list) to that member. It displays separate chat and unified chat counts when supplied, for the previous UTC day. Reports can be delayed or revised. A missing day or member does not become a zero. Minimum scheduled interval is 60 minutes. This key and scope are distinct from a personal login or an inference API key.

## Gemini app with Google Workspace

1. An authorized administrator must enable the Admin SDK Reports API and create an OAuth client of type Desktop app in a Google Cloud project. Use your organization's consent configuration and grant the minimum audit access. Download the client JSON and protect the original file.
2. Choose Gemini → Google Workspace activity. Supply a profile name and the Workspace member's email. Click Authorize Google Workspace, select the Desktop client JSON and sign in to an administrator account that can read this domain’s reports. Approve the audit read-only scope. No usage values are entered.
3. Return to QuotaBar and Save. The offline grant is stored in this profile’s Keychain item. Reconnect if consent is revoked or a test grant expires. Reauthorize after restoring a backup.

The [Reports API](https://developers.google.com/workspace/admin/reports/reference/rest/v1/activities/list) is queried for the member over a trailing 24-hour interval. QuotaBar counts [Gemini app events](https://developers.google.com/workspace/admin/reports/v1/appendix/activity/gemini-in-workspace-apps) and separately displays the conversation-event subset. Do not add these numbers together. Audit ingestion may lag. Counts do not measure unique chats, tokens, or remaining capacity. Background minimum is 15 minutes. Failure to finish pagination discards the partial result.

For a personal Google account, I could not verify a public interface to retrieve the remaining [Gemini Apps allowance](https://support.google.com/gemini/answer/16275805). QuotaBar does not claim a personal allowance from Workspace, CLI, API billing or Antigravity data. Optional fallbacks remain available for these profiles.

## Companion CLI profiles

The app searches /opt/homebrew/bin, /usr/local/bin, ~/.local/bin, /usr/bin and /bin. Found confirms an executable is present. It does not imply an authenticated login.

## Codex and ChatGPT

1. Select Codex, give the account a name, and enter the login email you expect the CLI to report. The internal identity is a UUID. Email is an extra check against recording a different login.
2. Leave Codex home blank for ~/.codex or choose a trusted, already configured CODEX_HOME. Only use a profile whose configuration and CLI you trust. Use a separate home for each login. Save and check the card for a provider timestamp. Login errors and mismatches stop collection.
3. For an eligible ChatGPT account verify the same shared allowance under **Settings → Usage**. Add ChatGPT, enable Automatic monitoring, then choose **Link** the matching Codex card. Only the Codex allowance appears. Independent model or review buckets, message counts, files and Instant usage do not transfer. If no shared allowance is confirmed, use a dedicated screenshot folder or manual entries.

The app requests account metadata and rate limits over the [Codex app server](https://developers.openai.com/codex/app-server) protocol. It does not send prompts. [OpenAI’s shared usage article](https://help.openai.com/en/articles/20001625-understanding-chatgpt-and-codex-shared-usage-limits) explains eligibility. Distinct workspaces can share an email, so verify the active workspace yourself.

## Claude Code and Claude

1. Add Claude Code with Automatic monitoring enabled. Use Connect settings.json when saving as above. For custom setups save first, then edit and click **Copy setup JSON** for a manual configuration merge.
2. Merge the statusLine entry into the intended Claude Code settings.json, normally ~/.claude/settings.json. A status line is a single command. If you have one already, integrate QuotaBar into your own wrapper that gives each command the same stdin. Do not blindly replace existing settings.
3. Restart Claude Code. The [status line](https://code.claude.com/docs/en/statusline) reports available five-hour and seven-day usage windows after activity. Current-context token counts can decrease after compaction. No background model requests are made. Idle periods do not create new observations.
4. Only if [Claude shares that allowance](https://support.claude.com/en/articles/11647753-how-do-usage-and-length-limits-work), add Claude and select the matching Claude Code source. This excludes context tokens and gateway spend.

For both shared integrations, refresh and thresholds belong to the source. The consumer card references those readings, including their original timestamps. Export under the source account. Removing a source removes its readings and returns the linked consumer to manual mode.

## Antigravity

Choose Track on the detected Antigravity login. For older profiles open Edit → Check current login and save after verifying the account. QuotaBar runs [agy usage --json](https://antigravity.google/docs/cli/commands/usage/) against the active signed-in CLI. Use an eligible account and CLI 1.5.22 or later. A Gemini API key alone cannot supply this data. Missing values stay unavailable. A zero Unix timestamp is ignored. The CLI does not reliably identify the active account in its quota report. QuotaBar checks [agy login --status](https://antigravity.google/docs/install/) before and after a report. When switching logins, use Check logins and Track to keep separate histories. Only the active matching login can refresh. The CLI readers use a five-minute background floor, with longer waits in the background or Low Power Mode.

## Gemini Apps and Gemini CLI

For personal accounts there is no verified public quota reader here. Open [Gemini Settings → Usage Limits](https://support.google.com/gemini/answer/16275805) and use the screenshot workflow below or record a manual value. Do not substitute Gemini API or Antigravity usage.

For CLI token snapshots add the separate Gemini CLI product. Detection verifies installation only. Choose the matching .gemini folder, enable Connect settings.json when saving and approve the file path. Restart the CLI. Existing hooks are preserved. For a custom installation use Copy setup JSON instead. The [AfterModel event](https://geminicli.com/docs/hooks/reference/) can fire for every response chunk. Only available usageMetadata and the model name are retained. Empty chunks are ignored. Values are snapshots and may repeat, so QuotaBar never sums them. The helper returns an empty JSON object to leave the model response unchanged.

For either hook, use distinct CLI configuration directories and matching snippets for different accounts. The event does not prove the login. Pause the old profile before reusing a configuration. The app watches a local mailbox per UUID and also checks on schedule. Rapid events can coalesce into the last available snapshot. Manual-only refresh disables directory watching. Moving the app requires updating the snippets. Remove the command from external settings when disconnecting or uninstalling, using Remove command for Claude Code or Gemini CLI.

## Usage screenshots for Gemini Apps, ChatGPT or Claude

Choose a dedicated folder per account. Place a cropped PNG or JPEG there containing only the usage panel for that profile. The newest image is read locally by Apple Vision. Include an English label such as “Weekly limit”, “Current session” or “5-hour” with an explicit percentage and direction on the same or next line. A bare percentage is insufficient. Avoid multiple allowances with the same window label.

QuotaBar does not capture your screen. It only updates after you supply an image. The observation time comes from file modification time. OCR is an estimate and may misread labels. It cannot establish the login, reset time or freshness of the original page. Results are excluded from threshold notifications and recommendations. Screenshots remain in your chosen folder until you remove them.

## Recovery in 0.14

On the normal minute timer, discovery checks the shared Antigravity login and enabled scheduled profiles with a detected login problem. Recovery checks require an online connection, discovery enabled and Low Power Mode off. Other schedules and the normal discovery scan remain in effect. When the expected login returns, QuotaBar can retry a failed check before the normal backoff expires. Explicit server retry deadlines still apply. Manual and paused profiles do not auto-resume.

[Codex app-server authentication](https://learn.chatgpt.com/docs/app-server) supports managed refresh through account/read. QuotaBar requests it once when the limits call returns a structured 401. It verifies the login again after refreshing and after reading limits. General RPC errors do not trigger forced token rotation. Matching relies on email and cannot distinguish multiple Codex workspaces with the same login.

Claude status events lack verified identity. QuotaBar checks the current CLI identity for bound profiles and ignores queued events from before a detected return to the saved login. A switch and return entirely between checks can go undetected. Use a separate configuration folder for each login.
