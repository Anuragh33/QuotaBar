# QuotaBar 1.0 Release Candidate 4

Check your AI usage from the macOS menu bar. See how much quota remains, when it resets and which account needs attention. Pin a work or personal account for a quick glance.

**macOS 14 or later** · Apple Silicon and Intel · No QuotaBar login required

**[Download QuotaBar RC4 for Mac](https://github.com/Anuragh33/QuotaBar/releases/download/standalone-1.0.0-rc.4/QuotaBar.dmg)** · [SHA-256 checksum](https://github.com/Anuragh33/QuotaBar/releases/download/standalone-1.0.0-rc.4/QuotaBar.dmg.sha256)

This public beta is ad-hoc signed and unnotarized. macOS Gatekeeper may block it. Automatic updates and widgets are unavailable in this build.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/menu-dark.png">
  <img src="Docs/Images/menu.png" alt="Menu bar panel with service tabs, remaining capacity and reset times for two fictional accounts." width="372">
</picture>

## Dashboard

- **Live** shows current readings across accounts. Choose **Summary** for totals and filters.
- **Overview** groups usage analytics, history, upcoming resets and provider-reported API spending.
- **Accounts** lets you add, search, pin and manage profiles.
- **Settings** controls monitoring, alerts, backups and startup. Turn off **Start in the menu bar** to open the window at launch.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/accounts-dark.png">
  <img src="Docs/Images/accounts.png" alt="QuotaBar shows two example accounts. Studio has 68% remaining and Personal has 19% remaining, with separate reset times." width="814">
</picture>

*Example accounts with fictional readings. Each bar shows the percentage remaining.*

## Install

Build 29 is a release candidate. [Read the beta checklist](BETA.md) before upgrading. You can also [build locally](BUILD.md).

Download **QuotaBar.dmg** and **QuotaBar.dmg.sha256** from the same GitHub Release. In their folder, run `shasum -a 256 -c QuotaBar.dmg.sha256`. Continue only if the result is `QuotaBar.dmg: OK`. Open the DMG and drag QuotaBar to Applications.

## Connect your first account

Click the three-bar icon in the macOS menu bar, choose **Add account**, then select a service on the welcome screen. If QuotaBar detects a login, select **Review logins** to check the account before tracking it. **Browse all services** opens the full catalog. You can also [record usage manually](USER_GUIDE.md#first-run).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/welcome-dark.png">
  <img src="Docs/Images/welcome.png" alt="Welcome screen offering ChatGPT, Claude, Gemini, Codex, Claude Code and Antigravity, with links to all services, manual setup and privacy settings." width="814">
</picture>

| Service | What you can track |
| --- | --- |
| ChatGPT and Codex | Shared usage limits reported by Codex. Separate personal ChatGPT message caps are unavailable. |
| Claude and Claude Code | Shared limits reported through the Claude Code status line. Enterprise reporting is available for eligible accounts. |
| Gemini | Eligible CLI response tokens or managed Workspace activity. Personal Gemini app limits are unavailable. |
| Antigravity | Model group quotas for the active login. Other profiles keep their saved readings. |

[Check provider requirements](AUTOMATIC_TRACKING.md) · [View all integrations](PROVIDER_CAPABILITIES.md)

## Everyday controls

- **⌘N** adds an account. Use **… → Add another** to reuse a service.
- **⌘F** finds accounts or services. **⌘R** refreshes accounts.
- **Details** shows more readings. **Summary** shows totals across accounts.
- **⌘,** opens Settings for monitoring, alerts and [encrypted backups](BACKUPS.md).

Usage history stays on your Mac. Automatic checks contact the services you configure. Closing the dashboard leaves the menu bar app running. Use the power button in the menu to quit.

[User guide](USER_GUIDE.md) · [Privacy](PRIVACY.md) · [Security](SECURITY.md) · [Release notes](CHANGELOG.md) · [Build and release](BUILD.md) · [Testing](TESTING.md)
