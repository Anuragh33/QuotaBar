# QuotaBar 1.0 Release Candidate 4

Build 29 targets macOS 14 or later on Apple Silicon and Intel. Test on a spare profile first. RC builds use the same local data as previous versions. Before upgrading, export an encrypted backup and keep the previous app.

## Installation

For a public beta, use the signed GitHub prerelease tagged `v1.0.0-rc.4`. Download the DMG and checksum together. Run `shasum -a 256 -c QuotaBar.dmg.sha256` in their folder. Continue only if the result is `QuotaBar.dmg: OK`. Quit the previous app, drag QuotaBar into Applications, launch it and check Settings for build 29.

Local development DMGs are ad-hoc signed and omit Sparkle and widgets. Gatekeeper may block them. Use a local source build or the signed prerelease in that case. Install later RC builds manually.

## Beta checklist

- [ ] Start with no accounts. Add a service from the menu and confirm the correct login and first reading.
- [ ] Upgrade a profile with pinned accounts. Check names, order, history and refresh settings.
- [ ] Compare usage with the same provider, model, quota window and observation time. Check again after a reset.
- [ ] Switch between two accounts. Cancel once and choose a different account once. Confirm the previous profile keeps its own history.
- [ ] Disconnect the network, reconnect and wake the Mac after sleep. Confirm stored readings remain visible and live usage resumes.
- [ ] Test keyboard navigation and VoiceOver. Check the selected account, remaining amount and reset time in light and dark appearances.
- [ ] Leave the app running for a workday. Record any repeated prompts, stalled refreshes, sustained memory growth or high CPU.

ChatGPT and Claude can share verified CLI allowances. Gemini CLI reports activity after setup. Antigravity only reports its active login. Compare like-for-like readings before reporting a discrepancy.

## RC4 account and usage checks

- [ ] Compare the menu and dashboard near 0% and 100%. Confirm VoiceOver reads “Less than one percent” and “More than 99 percent” for fractional balances.
- [ ] Reconnect Codex while the session renews. Confirm a different email never receives the previous account’s readings.
- [ ] Quit and relaunch, then confirm enabled CLI discovery updates the account list without waiting for the next periodic scan.

- [ ] Switch Antigravity accounts during a refresh. If the CLI reports multiple identities, confirm neither profile receives new usage until the login is clear.
- [ ] Compare a Codex reading near the quota limit with its exported percentage. Check the saved value separately from the rounded menu label.
- [ ] Restore an older activity file after a newer check. Confirm the latest reading and history count stay unchanged for that series.

## RC4 sleep and wake checks

1. Pin a scheduled account, a manual account and a paused account. Note the observation times.
2. Put the Mac to sleep during a refresh. Wake it offline, then reconnect. Confirm stale automatic readings refresh and the other two remain unchanged.
3. Start a CLI sign-in and sleep before finishing it. After wake, check the identity in QuotaBar before retrying. The interrupted attempt should not add a duplicate.
4. Repeat a short sleep after waking and confirm only one recovery pass runs. Check a local CLI signal after wake and verify the next new reading appears.
5. Repeat with **Refresh stale readings after wake** off. Normal scheduled checks and new local events can still run.

## Feedback and recovery

Use the release candidate feedback template in GitHub Issues. Include the exact build, macOS version, CPU family and reproducible steps. Omit private identifiers and credentials. Follow [security reporting guidance](SECURITY.md) for sensitive findings.

If storage fails to open, preserve the original database and backup. Quit the app before changing versions. Return to the previous build only with a compatible backup. See [backup and restore](BACKUPS.md).
