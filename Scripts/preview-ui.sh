#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
mkdir -p .derived/home Docs/Images
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
case "${1:-}" in
  "") scope='-only-testing:QuotaBarTests/InterfaceTests/releasePreviews()' ;;
  --test-all) scope='-only-testing:QuotaBarTests/InterfaceTests' ;;
  *) echo "Usage: Scripts/preview-ui.sh [--test-all]" >&2; exit 2 ;;
esac
TEST_RUNNER_QB_PREVIEWS="$tmp" CFFIXED_USER_HOME="$PWD/.derived/home" \
  xcodebuild -project QuotaBar.xcodeproj -scheme QuotaBar -derivedDataPath .derived \
  -destination 'platform=macOS' test "$scope"
for image in menu menu-dark welcome accounts welcome-dark accounts-dark; do
  test -s "$tmp/$image.png"
done
cp "$tmp"/*.png Docs/Images/
