#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .derived
root=$(mktemp -d "$PWD/.derived/recovery.XXXXXXXX")
database="$root/Library/Application Support/QuotaBar/usage.sqlite"
pid=""
stop() {
  if [[ -n "$pid" ]]; then
    kill -"$1" "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    pid=""
  fi
}
trap 'stop TERM; rm -rf "$root"' EXIT
launch() {
  CFFIXED_USER_HOME="$root" dist/QuotaBar.app/Contents/MacOS/QuotaBar -mini YES -detectLogins NO >"$root/log" 2>&1 &
  pid=$!
}
ready() {
  for n in {1..50}; do
    kill -0 "$pid"
    if [[ -f "$database" ]] && lsof -a -p "$pid" "$database" >/dev/null 2>&1 &&
      [[ "$(sqlite3 -readonly "$database" "SELECT count(*) FROM grdb_migrations WHERE identifier='seriesHeads'" 2>/dev/null)" == 1 ]]; then
      return
    fi
    sleep 0.2
  done
  echo "Timed out waiting for the isolated database" >&2
  return 1
}
launch
ready
sqlite3 "$database" 'CREATE TABLE sentinel(value INTEGER); INSERT INTO sentinel VALUES(42);'
[[ -s "$database-wal" ]]
# Force uncommitted pages into the WAL, then exit the writer without SQLite cleanup.
python3 - "$database" <<'WRITER'
import os, sqlite3, sys
db = sqlite3.connect(sys.argv[1])
assert db.execute("PRAGMA journal_mode").fetchone()[0] == "wal"
before = os.path.getsize(sys.argv[1] + "-wal")
db.execute("PRAGMA cache_size=8")
db.execute("BEGIN IMMEDIATE")
db.execute("UPDATE sentinel SET value=99")
db.execute("CREATE TABLE interrupted(payload BLOB)")
db.executemany("INSERT INTO interrupted VALUES(zeroblob(8192))", [()] * 256)
assert os.path.getsize(sys.argv[1] + "-wal") > before
os._exit(0)
WRITER
stop KILL
launch
ready
[[ "$(sqlite3 -readonly "$database" "PRAGMA integrity_check; PRAGMA foreign_key_check; SELECT value FROM sentinel; SELECT count(*) FROM sqlite_master WHERE name='interrupted';")" == "$(printf 'ok\n42\n0')" ]]
stop TERM
mv "$(dirname "$database")" "$root/healthy"
mkdir -p "$(dirname "$database")"
printf 'Fixture with invalid SQLite header and no account data\n' > "$database"
cp "$database" "$root/original"
launch
sleep 3
kill -0 "$pid"
stop TERM
cmp "$database" "$root/original"
echo "Committed WAL data survived forced exit and the incomplete transaction rolled back. Invalid database preserved."
