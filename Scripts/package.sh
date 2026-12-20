#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
mkdir -p .derived/home dist
mode=standalone
settings=()
if [[ "${QB_DISTRIBUTION:-0}" == 1 ]]; then
  : "${QB_UPDATE_FEED:?Set the HTTPS appcast URL}"
  : "${QB_UPDATE_KEY:?Set the Sparkle public key}"
  : "${SIGN_IDENTITY:?Set a Developer ID Application identity}"
  [[ "$SIGN_IDENTITY" != "-" ]] || exit 1
  mode=distribution
  settings=("QB_UPDATE_FEED=$QB_UPDATE_FEED" "QB_UPDATE_KEY=$QB_UPDATE_KEY")
  trap 'xcodegen generate --spec project.yml' EXIT
  xcodegen generate --spec distribution.yml
fi
bundle=.derived/Build/Products/Release/QuotaBar.app
if [ -e "$bundle" ]; then mv "$bundle" ".derived/built-$(date +%s).app"; fi
sign="${SIGN_IDENTITY:--}"
CFFIXED_USER_HOME="${XCODE_HOME:-$PWD/.derived/home}" xcodebuild -project QuotaBar.xcodeproj -scheme QuotaBar -configuration Release -destination 'generic/platform=macOS' -derivedDataPath .derived ONLY_ACTIVE_ARCH=NO "CODE_SIGN_IDENTITY=$sign" ${settings[@]+"${settings[@]}"} build
python3 Scripts/verify-bundle.py "$bundle" "$mode"
stage="$(mktemp -d)"
cleanup() {
  rm -rf "$stage"
  if [[ "$mode" == distribution ]]; then xcodegen generate --spec project.yml; fi
}
trap cleanup EXIT
ditto .derived/Build/Products/Release/QuotaBar.app "$stage/QuotaBar.app"
codesign --verify --deep --strict "$stage/QuotaBar.app"
if [ -e dist/QuotaBar.app ]; then mv dist/QuotaBar.app "$stage/previous.app"; fi
ditto "$stage/QuotaBar.app" dist/QuotaBar.app
if [ -e "$stage/previous.app" ]; then mv "$stage/previous.app" ".derived/previous-$(date +%s).app"; fi
ln -s /Applications "$stage/Applications"
hdiutil create -ov -format UDZO -volname QuotaBar -srcfolder "$stage" dist/QuotaBar.dmg
hdiutil verify dist/QuotaBar.dmg
lipo dist/QuotaBar.app/Contents/MacOS/QuotaBar -verify_arch arm64
lipo dist/QuotaBar.app/Contents/MacOS/QuotaBar -verify_arch x86_64
(cd dist && shasum -a 256 QuotaBar.dmg > QuotaBar.dmg.sha256 && shasum -a 256 -c QuotaBar.dmg.sha256)
