#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
samples=${QB_IDLE_SECONDS:-20}
[[ "$samples" =~ ^[1-9][0-9]*$ ]] || { echo "Expected a positive sample count" >&2; exit 2; }
mkdir -p .derived
root=$(mktemp -d "$PWD/.derived/idle.XXXXXXXX")
CFFIXED_USER_HOME="$root" dist/QuotaBar.app/Contents/MacOS/QuotaBar -mini YES -detectLogins NO >"$root/app.log" 2>&1 &
app=$!
cleanup() {
  kill "$app" 2>/dev/null || true
  wait "$app" 2>/dev/null || true
}
trap cleanup EXIT
sleep 5
for ((i=0; i<samples; i++)); do
  ps -p "$app" -o rss=,pcpu= >> "$root/samples"
  sleep 1
done
awk '{mem+=$1;cpu+=$2;if(NR==1)first=$1;if($1>peak)peak=$1;if($2>maxCPU)maxCPU=$2}END{print "samples",NR,"rssMiB",mem/1024/NR,"cpu",cpu/NR,"peakMiB",peak/1024,"deltaMiB",($1-first)/1024,"peakCPU",maxCPU+0}' "$root/samples"
if [[ -n "${QB_IDLE_GROWTH_MIB:-}" ]]; then
  [[ "$QB_IDLE_GROWTH_MIB" =~ ^[0-9]+$ && "$samples" -ge 20 ]] || exit 2
  # Compare the first and final ten samples to smooth short-lived spikes.
  awk -v budget="$QB_IDLE_GROWTH_MIB" -v n="$samples" '
    NR<=10 {start+=$1} NR>n-10 {finish+=$1}
    END {growth=(finish-start)/10240; print "Mean RSS change (MiB)",growth,"budget",budget;
         if(NR!=n || growth>budget) exit 1}' "$root/samples"
fi
if [[ "${QB_TRACE:-0}" == 1 ]]; then
  xcrun xctrace record --template "Time Profiler" --attach "$app" --time-limit 5s --output "$root/Time.trace"
fi
echo "$root"
cleanup
trap - EXIT
result=$(sqlite3 -readonly "$root/Library/Application Support/QuotaBar/usage.sqlite" 'pragma integrity_check; pragma foreign_key_check;')
echo "$result"
[[ "$result" == ok ]]
