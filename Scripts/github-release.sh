#!/bin/bash
# Only for an ephemeral GitHub-hosted runner.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted ]]
[[ "$GITHUB_REF_TYPE" == tag && "$GITHUB_REF_NAME" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-rc\.[1-9][0-9]*)?$ ]]
[[ "$SIGN_IDENTITY" == "Developer ID Application: "* ]]
: "${P12_BASE64:?}" "${P12_PASSWORD:?}" "${NOTARY_KEY_BASE64:?}" "${NOTARY_KEY_ID:?}" "${NOTARY_ISSUER:?}"
umask 077
tmp=$(mktemp -d)
chain="$tmp/build.keychain-db"
cleanup() {
  security delete-keychain "$chain" >/dev/null 2>&1 || true
  rm -rf "$tmp"
}
trap cleanup EXIT
password=$(openssl rand -hex 32)
security create-keychain -p "$password" "$chain"
security set-keychain-settings -lut 7200 "$chain"
security unlock-keychain -p "$password" "$chain"
security list-keychains -d user -s "$chain" "$HOME/Library/Keychains/login.keychain-db"
printf %s "$P12_BASE64" | base64 -D > "$tmp/id.p12"
printf %s "$NOTARY_KEY_BASE64" | base64 -D > "$tmp/key.p8"
security import "$tmp/id.p12" -k "$chain" -P "$P12_PASSWORD" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$chain" >/dev/null
unset P12_PASSWORD P12_BASE64 NOTARY_KEY_BASE64
export QB_UPDATE_FEED="https://github.com/$GITHUB_REPOSITORY/releases/latest/download/appcast.xml"
XCODE_HOME="$HOME" QB_DISTRIBUTION=1 Scripts/package.sh
[[ "$(python3 Scripts/release_version.py dist/QuotaBar.app/Contents/Info.plist)" == "$GITHUB_REF_NAME" ]]
image=dist/QuotaBar.dmg
codesign --timestamp --sign "$SIGN_IDENTITY" "$image"
xcrun notarytool submit "$image" --key "$tmp/key.p8" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER" --wait
xcrun stapler staple "$image"
(cd dist && shasum -a 256 QuotaBar.dmg > QuotaBar.dmg.sha256 && shasum -a 256 -c QuotaBar.dmg.sha256)
Scripts/check-release.sh
