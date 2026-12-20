#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
exe="${1:-dist/QuotaBar.app/Contents/MacOS/QuotaBar}"
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export CFFIXED_USER_HOME="$root"
folder="$root/Library/Application Support/QuotaBar/Signals"
mkdir -p "$folder"
claude=$(uuidgen)
gemini=$(uuidgen)
echo '[]' > "$folder/$claude.json"
echo '[]' > "$folder/$gemini.json"
printf '%s' '{"rate_limits":{"five_hour":{"used_percentage":23}},"transcript_path":"private-text"}' | "$exe" --claude-status "$claude" | grep '77% left'
printf '%s' '{"llm_request":{"model":"example","messages":["private-text"]},"llm_response":{"usageMetadata":{"totalTokenCount":111}}}' | "$exe" --gemini-after-model "$gemini" | grep '^{}$'
grep -q 'Claude Code status' "$folder/$claude.json"
grep -q 'Gemini CLI hook' "$folder/$gemini.json"
if grep -q 'private-text' "$folder"/*.json; then exit 1; fi
echo "Both capture commands passed."
