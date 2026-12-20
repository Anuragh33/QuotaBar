#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist .derived
temp="$(mktemp -d "$PWD/.derived/source.XXXXXX")"
trap 'rmdir "$temp" 2>/dev/null || true' EXIT
zip -qr "$temp/QuotaBar-source.zip" .github Docs QuotaBar QuotaBar.xcodeproj Tests Scripts Config Widgets Resources *.md *.yml Package.swift Package.resolved .gitignore -x '*/xcuserdata/*' '*/.DS_Store' '*/__pycache__/*' '*.pyc'
unzip -tq "$temp/QuotaBar-source.zip"
mv "$temp/QuotaBar-source.zip" dist/QuotaBar-source.zip
