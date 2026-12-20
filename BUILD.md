# Build and distribution

Install full Xcode with the macOS SDK and a Swift 6 toolchain. Set the shell environment if Command Line Tools are selected.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
open QuotaBar.xcodeproj
```

Select QuotaBar and My Mac, let Swift Package Manager resolve the pinned dependencies, then Run. The checked-in project needs no generator. After adding files, run `xcodegen generate` from the project root with XcodeGen installed. SwiftPM alone supports `swift build` and `swift test` for development. Use the app bundle for notifications, ServiceManagement and Sparkle. The standalone package excludes Sparkle.

Run `Scripts/package.sh` for the Release app and compressed DMG under dist. It uses a private resolver home to avoid a host cache conflict. Set XCODE_HOME to your actual home when using configured signing identities. The default is ad hoc signing. Rebuild the icon with `swift Scripts/icon.swift && iconutil -c icns .derived/AppIcon.iconset -o Resources/AppIcon.icns`.

For the optional extension run `xcodegen generate --spec widgets.yml`. Set your team and a registered QB_GROUP shared by both targets. Check entitlements, profiles, group name and unique bundle IDs in Xcode. Build and run, then add Pinned capacity from Edit Widgets. Regenerate from project.yml for the standalone version.

## Public releases

Use your own identifiers and Developer ID Application identity. Keep hardened runtime enabled. Check nested Sparkle helpers and extension signatures. Use `Scripts/check-updates.sh` to compile both architectures against Sparkle with an invalid example hostname and a dummy public key. This unsigned fixture must never be published. The script restores the standalone project when it exits.

For a distribution build, export QB_UPDATE_FEED with the HTTPS appcast URL, QB_UPDATE_KEY with the Base64 Sparkle public key, SIGN_IDENTITY with the Developer ID Application identity and XCODE_HOME with the configured home. Run `QB_DISTRIBUTION=1 Scripts/package.sh`. The build injects the feed and public key into the distribution Info.plist and verifies the packaged shortcut metadata and updater configuration. Keep the signing private key outside the repository. The app initializes Sparkle at launch and leaves update checks under the user's control. The standard standalone build contains no updater.

Sign the disk image, submit with `xcrun notarytool submit dist/QuotaBar.dmg --keychain-profile QuotaBar --wait` after creating your own profile, then run `xcrun stapler staple dist/QuotaBar.dmg`. Run `Scripts/check-release.sh` on the final image to check signatures, stapling, Gatekeeper, both architectures and the embedded configuration. This check makes no submission. Generate the signed appcast from the final artifacts and test upgrading from an earlier signed build on a clean Mac before publishing. Copy the app to Applications before enabling launch at login.

Use `Scripts/source-archive.sh` to rebuild and verify dist/QuotaBar-source.zip from the source tree. It excludes derived builds, test previews and per-user Xcode settings.

## Optional widget build in 0.11

Run `Scripts/check-widgets.sh` from a clean project configuration to generate the widget project, compile an unsigned host and extension for Apple Silicon and Intel, validate the extension plist and architectures, and regenerate the default project. It uses .derived/widgetBuild to keep unsigned products separate. The script regenerates the Xcode project, so preserve custom changes in the YAML specs.

Use widgets.yml with your signing team and App Group for installation. The default app and DMG do not embed an extension. Five panels cover the first pin, multiple pins, lowest remaining percentage, upcoming resets and a favorite pinned provider. In a widget-enabled host, select the favorite provider under Settings. Widget slots follow eligible pins in dashboard order and linked allowances appear once. The system decides when to refresh timelines.

## GitHub Releases

Use a public GitHub repository. The workflow in `.github/workflows/release.yml` runs on pull requests, manual dispatch and version tags. Use **Actions → QuotaBar DMG → Run workflow** for a credential-free rehearsal. Download the local-test artifact to inspect the universal installer and checksum. This artifact uses ad hoc app signing and omits Sparkle. Never publish it as the stable release.

Before pushing the first stable tag, protect the production environment with reviewer approval and restrict deployment to trusted version tags. Protect tag creation too. Choose the permanent bundle identifier before the first public build. Configure these production environment values.

|Kind|Name|Value|
|---|---|---|
|Variable|SIGN_IDENTITY|Full Developer ID Application certificate name including team ID|
|Variable|QB_UPDATE_KEY|Sparkle Base64 public key|
|Secret|P12_BASE64|Base64 Developer ID Application certificate and private key exported as PKCS#12|
|Secret|P12_PASSWORD|Export password|
|Secret|NOTARY_KEY_BASE64|Base64 contents of the App Store Connect team API key file for notarization|
|Secret|NOTARY_KEY_ID|API key ID|
|Secret|NOTARY_ISSUER|Team issuer UUID|
|Secret|SPARKLE_PRIVATE_KEY|Exported Sparkle private key text, already Base64|

Keep an offline backup of the Sparkle key pair. The Sparkle tools are available under `.derived/SourcePackages/artifacts/sparkle/Sparkle/bin` after running `Scripts/check-updates.sh`. Use generate_keys for initial setup and its export option to store the private key outside this project. Reuse the same keys across releases.

1. Increase MARKETING_VERSION and CURRENT_PROJECT_VERSION in project.yml and widgets.yml. Update the Codex client version, regenerate the project and commit the changes. Confirm the build number exceeds the last published build.
2. Push a matching tag such as `v1.0.0-rc.4`. The workflow runs tests and preview packaging, then signs and notarizes on a separate hosted Mac. It computes SHA-256 and signs the DMG for Sparkle after stapling. A separate job with write access creates a draft. Missing credentials stop the release.
3. Download the draft assets. Run `shasum -a 256 -c QuotaBar.dmg.sha256` in their directory. Verify installation on a clean Mac. Review the notes. For RC tags, keep the prerelease flag and leave Latest disabled. Keep all three filenames unchanged.
4. For a stable release, confirm `https://github.com/OWNER/REPO/releases/latest/download/appcast.xml` resolves publicly. Its single entry points to the version-specific DMG and carries the verified EdDSA signature. Test Check for Updates from a previous signed build. Keep previous assets available. For a fix, ship a higher build number.

For a local rehearsal run Scripts/package.sh, Scripts/check-updates.sh and Scripts/test-appcast.sh in order. The last script uses an ephemeral test key, tests a modified copy and leaves the installer untouched.

## Preparing the GitHub listing

Run `Scripts/preview-ui.sh` to regenerate light and dark screenshots from the native dashboard with synthetic accounts. Review the six files in Docs/Images and commit them with README.md. This script captures only the hosted test view.

Start CHANGELOG.md with a heading containing the exact release version, including any candidate suffix, such as `# 1.0.0-rc.4`, followed by user-facing changes. Run `python3 Scripts/release-notes.py v1.0.0-rc.4 > dist/release-notes.md` after packaging. The release workflow verifies the version and checksum and regenerates the draft text from the final stapled image. The local checksum applies only to the local build.

## Validate a local installer

Run `Scripts/package.sh` and then `Scripts/check-release.sh --standalone`. Keep the app, DMG and checksum together in dist. The check mounts the image read-only, verifies the Applications link and app signature, compares the executable and Info.plist with the packaged app, and checks both CPU architectures. Run `Scripts/check-recovery.sh` for the isolated database crash test.

For public distribution, `Scripts/github-release.sh` calculates the checksum after stapling, then runs `Scripts/check-release.sh` without flags. That path also verifies Developer ID, hardened runtime, timestamp, notarization and Gatekeeper acceptance. The GitHub workflow checks that the embedded update feed points at the release repository.

## Release file handoff

After generating the update feed, run `python3 Scripts/check-assets.py dist OWNER/REPOSITORY v1.0.0-rc.4` with the release repository and tag. Keep the packaged app alongside the files for this check. It compares the bundle version, build number, minimum macOS version and feed URL with the release metadata. It also checks the release notes, update channel, installer checksum, enclosure URL, file size and signature format. The appcast generator verifies the actual signature using the public key in the app. The workflow checks all four files again by SHA-256 after transfer to the draft job. The transfer manifest stays in the workflow artifact.

To rehearse without production keys, run `Scripts/check-updates.sh` and `Scripts/test-appcast.sh` after packaging. The rehearsal uses a temporary signing key and expects the wrong repository, incorrect notes, modified installer and wrong version to fail.

## Candidate and stable tags

Build 29 uses numeric marketing version `1.0.0` and the custom Info.plist property `QBReleaseSuffix` set to `-rc.4` in project.yml. The resulting tag is `v1.0.0-rc.4`. Both the preview and signing jobs require the tag to match the packaged metadata. The draft job marks RC tags as prereleases with Latest disabled. Candidate appcasts include the beta channel. The embedded feed continues to point at the latest stable release. Install new candidates manually.

For another candidate, increment both the suffix and the app and widget build numbers. To promote to stable, remove the suffix property from project.yml, increment both build numbers, update the changelog heading and regenerate the project. Rebuild and rerun all checks before using `v1.0.0`. Never retag a candidate binary as stable.

Run `python3 Scripts/beta-rehearsal.py` to exercise the standalone installer build with isolated storage. Pass a previous trusted standalone .app path to exercise an upgrade. It starts only the specified test builds, uses a temporary home directory and a local HTTP fixture, then deletes the test data.

Run `Scripts/test-draft.sh` to check the draft step offline. It substitutes a local GitHub CLI stub and checks stable and prerelease flags. The signing job supplies the transfer manifest digest separately through its job output. The draft step checks that digest before trusting the list of files. The rehearsal changes the notes and then replaces the manifest to confirm both attempts stop before draft creation.

The draft job resolves the release tag immediately before draft creation and compares it with the commit checked out by the signing job. If the tag has moved or the lookup fails, draft creation stops. Investigate the tag history before retrying. The offline draft rehearsal also checks a moved tag and an invalid candidate number.

The preview job enables `QB_LIVE_RECOVERY=1` for the packaged rehearsal. To repeat the upgrade locally, run `QB_LIVE_RECOVERY=1 python3 Scripts/beta-rehearsal.py /path/to/previous/QuotaBar.app`. Allow time for a full one-minute retry delay. The fixture runs on loopback and uses disposable preferences and SQLite storage.
