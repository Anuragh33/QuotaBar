#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
mkdir -p .derived/home
trap 'xcodegen generate --spec project.yml' EXIT
xcodegen generate --spec widgets.yml
CFFIXED_USER_HOME="$PWD/.derived/home" xcodebuild -project QuotaBar.xcodeproj -scheme QuotaBar -derivedDataPath .derived -destination 'platform=macOS' ONLY_ACTIVE_ARCH=NO CONFIGURATION_BUILD_DIR="$PWD/.derived/widgetBuild" CODE_SIGNING_ALLOWED=NO build
extension=".derived/widgetBuild/QuotaBar.app/Contents/PlugIns/QuotaWidget.appex"
plutil -lint "$extension/Contents/Info.plist"
for binary in QuotaWidget QuotaWidget.debug.dylib; do
  path="$extension/Contents/MacOS/$binary"
  if [[ "$binary" == *.dylib && ! -f "$path" ]]; then continue; fi
  architectures=$(lipo -archs "$path")
  echo "$binary $architectures"
  [[ " $architectures " == *" arm64 "* && " $architectures " == *" x86_64 "* ]]
done
