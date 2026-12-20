#!/bin/bash
# Defaults to full distribution validation. --standalone tests a local DMG without publishing.
set -euo pipefail
cd "$(dirname "$0")/.."
image=dist/QuotaBar.dmg
case "${1:-}" in
  "") mode=distribution ;;
  --standalone) mode=standalone ;;
  *) echo "Usage: Scripts/check-release.sh [--standalone]" >&2; exit 2 ;;
esac
hdiutil verify "$image" >/dev/null
(cd dist && shasum -a 256 -c QuotaBar.dmg.sha256)
if [[ "$mode" == distribution ]]; then
  codesign --verify --strict "$image"
  xcrun stapler validate "$image"
  spctl --assess --type open --context context:primary-signature --verbose "$image"
fi
mount=$(mktemp -d)
cleanup() {
  hdiutil detach "$mount" >/dev/null 2>&1 || true
  rmdir "$mount" 2>/dev/null || true
}
trap cleanup EXIT
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount" "$image" >/dev/null
app="$mount/QuotaBar.app"
[[ -d "$app" && ! -L "$app" && "$(readlink "$mount/Applications")" == /Applications ]]
python3 Scripts/verify-bundle.py "$app" "$mode"
cmp "$app/Contents/Info.plist" dist/QuotaBar.app/Contents/Info.plist
cmp "$app/Contents/MacOS/QuotaBar" dist/QuotaBar.app/Contents/MacOS/QuotaBar
lipo "$app/Contents/MacOS/QuotaBar" -verify_arch arm64
lipo "$app/Contents/MacOS/QuotaBar" -verify_arch x86_64
codesign --verify --deep --strict "$app"
if [[ "$mode" == standalone ]]; then
  echo "Standalone DMG verified. Public signing and notarization were not tested."
  exit 0
fi
details=$(codesign --display --verbose=4 "$app" 2>&1)
grep -q '^Authority=Developer ID Application:' <<<"$details"
grep -q 'flags=.*runtime' <<<"$details"
grep -q '^Timestamp=' <<<"$details"
spctl --assess --type execute --verbose "$app"
echo "Public release checks passed"
