#!/bin/bash
# Make an empty Swift Testing selection or a shortened run fail the job.
set -euo pipefail
cd "$(dirname "$0")/.."
export QB_MONITOR_ROUNDS="${QB_MONITOR_ROUNDS:-5000}"
export QB_OUTAGE_ROUNDS="${QB_OUTAGE_ROUNDS:-1000}"
export QB_WAKE_ROUNDS="${QB_WAKE_ROUNDS:-1000}"
export QB_SOAK_SECONDS="${QB_SOAK_SECONDS:-900}"
for n in "$QB_MONITOR_ROUNDS" "$QB_OUTAGE_ROUNDS" "$QB_WAKE_ROUNDS" "$QB_SOAK_SECONDS"; do
  [[ "$n" =~ ^[1-9][0-9]{0,5}$ ]] || { echo "Invalid stability test count" >&2; exit 2; }
done
(( QB_MONITOR_ROUNDS >= 4 && QB_OUTAGE_ROUNDS >= 3 && QB_WAKE_ROUNDS >= 3 &&
   QB_SOAK_SECONDS >= 30 && QB_SOAK_SECONDS % 15 == 0 )) || exit 2
log=$(mktemp)
trap 'rm -f "$log"' EXIT
swift test --filter 'ServerTests.repeatedMonitoringCycles|ServerTests.repeatedOutageRecovery|ServerTests.repeatedSleepWake|ServerTests.sleepCancelsQueuedAndRunningChecks|ServerTests.sleepInterruptsSignIn' 2>&1 | tee "$log"
grep -Fq "Completed $QB_MONITOR_ROUNDS monitoring cycles with $((QB_MONITOR_ROUNDS * 8)) checks" "$log"
grep -Fq "Recovered from $QB_OUTAGE_ROUNDS outages with $((QB_OUTAGE_ROUNDS * 4)) requests" "$log"
grep -Eq "Verified sleep/wake rounds $QB_WAKE_ROUNDS([[:space:]]|$)" "$log"
grep -Fq "Test sleepCancelsQueuedAndRunningChecks() passed" "$log"
grep -Fq "Test sleepInterruptsSignIn() passed" "$log"
swift test --skip-build --filter ServerTests.backgroundSoak 2>&1 | tee "$log"
grep -Eq "SOAK checks [1-9][0-9]* seconds $QB_SOAK_SECONDS([[:space:]]|$)" "$log"
