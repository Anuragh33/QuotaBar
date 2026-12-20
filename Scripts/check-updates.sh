#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
mkdir -p .derived/home
trap 'xcodegen generate --spec project.yml' EXIT
xcodegen generate --spec distribution.yml
CFFIXED_USER_HOME="$PWD/.derived/home" xcodebuild -project QuotaBar.xcodeproj -scheme QuotaBar \
  -derivedDataPath .derived -destination 'platform=macOS' ONLY_ACTIVE_ARCH=NO \
  CONFIGURATION_BUILD_DIR="$PWD/.derived/updateBuild" CODE_SIGNING_ALLOWED=NO \
  QB_UPDATE_FEED=https://updates.example.invalid/appcast.xml \
  QB_UPDATE_KEY=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA= build
python3 Scripts/verify-bundle.py .derived/updateBuild/QuotaBar.app fixture
python3 Scripts/test-release-config.py
