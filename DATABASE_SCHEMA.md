# Storage
GRDB DatabaseMigrator manages SQLite in Application Support/QuotaBar. UUID primary keys, seconds since Unix epoch, Codable configuration and measure payloads, separate append-only readings indexed by account and date. Plans are independent records referenced by account. Deleting an account cascades its history. Keychain service plus UUID identifies a credential. No secret column. This hybrid schema embeds model and window attributes rather than normalizing every metric.

Migration syncState adds one row per account in sync_state. A foreign key cascades deletion. The columns store successful check time, next due time, retry embargo, safe error and failure count. Reports and backups exclude operational state. Optional sharedAccount UUIDs in profile payloads point to the single reading owner. Reported plan and unlimited credit flags in observations are optional for 0.1 compatibility.

Version 0.3 adds optional sourceMode to the profile and reportDate to a reading. Legacy profiles without sourceMode retain their manual, linked or screenshot path. No credential values are embedded in those fields. A Workspace Keychain record contains its offline grant and desktop client fields. Daily Enterprise readings distinguish the UTC report day from retrieval time.

## CLI profiles in 0.4

Version 0.4 adds optional hookFolder, boundEmail and boundOrganization fields in the account payload. Existing records decode with missing fields. Recheck legacy Antigravity logins before polling.

Version 0.6 adds no database columns. Optional retention removes expired reading IDs transactionally. The latest observation per account, source, metric, window and model is retained. User defaults store the retention preference and menu and dashboard display choices.

Version 0.8 adds globalTimeline, a descending index on reading.time. The original per-account timeline remains. No archived payload fields change. Additive import reuses the existing transactional save and inserts only new reading UUIDs.

## 0.10 history migration

The seriesHeads migration replaces reading_time with an ascending chronological index. Scanning it backwards orders by descending timestamp and implicit rowid. The original account timeline supports the same operation for one source. Each next page uses a strict (time, rowid) boundary from the last displayed row. The cursor is transient and is discarded with the view.

series_head stores one reading ID and timestamp per account, source, metric, window and model. A foreign key cascades deletions. The migration streams existing rows in insertion order inside the migration transaction. Future inserts maintain the index in the same write transaction. Equal timestamps prefer the later insertion. Retention protects all heads. Disk databases use WAL and a separate read-only reporting connection. Do not copy a live SQLite file without its associated WAL. Use encrypted backups.

Account payloads add optional poolSource and poolModel. A manual member references one independent source. Missing fields preserve old profile behavior. Usage remains on the source, and removing it unlinks members.

## Recovery in 0.24

At startup QuotaBar checks that each account’s latest reading is indexed and verifies the owner and timestamp of each indexed reference. Missing tables, missing newest readings and dangling or mismatched references trigger a transactional rebuild in insertion order. The check uses the account timeline and derived index. A rebuild scans all readings and can delay launch. A missing older series within an otherwise healthy account can still require the manual check.

Manual maintenance runs SQLite quick_check, recreates the derived table, ensures the time indexes exist, compares decoded reading IDs, owners and timestamps with the stored columns and runs foreign_key_check. Failure rolls back the transaction. The app reloads its snapshot after commit. This operation cannot restore missing readings or repair arbitrary SQLite page damage. No new migration is required.

File-backed connections wait up to one second for ordinary SQLite lock contention. Retry first opens an existing file read-only and checks for account and reading tables.
