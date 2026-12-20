# Combining QuotaBar libraries

1. In Settings, save an encrypted backup of the current library before merging. Keep the passphrase separately.
2. Choose **Merge backup** or **Restore** for an empty library. Select a trusted .qbar file and enter its password. Trusted older .json archives also work. Plaintext JSON does not authenticate the file.
3. Select **Preview**. Check the counts, skipped records, and incoming account names. Older backups can include billing records. These are retained for compatibility and no longer trigger reminders.
4. Choose **Merge** to add the reviewed records. No change is possible if the entire file is already present.
5. Open new profiles in Edit, check the login, verify any local folders, reconnect credentials and enable monitoring.

## Conflict rules

- The local library keeps its existing account configuration, plan prices, credentials, alert history and synchronization state. Matching profile UUIDs can acquire missing readings. Product, provider ID, bound identity, shared owner and monitoring source must agree. A conflict excludes that incoming profile and its readings.
- A new profile with a different UUID and an already-used explicit provider identifier is skipped. Some CLI identity conflicts and duplicate links are also rejected. Email alone never joins accounts. An imported CLI home or screenshot folder cannot start monitoring automatically.
- A linked allowance needs a compatible owner in the import. The merge resolves owners first. A second built-in consumer link to an occupied CLI source is skipped. Explicit Quota Pools allow multiple manual members. Their source and optional model filter must agree for matching profiles. Cycles and missing sources are rejected.
- Plans and readings use their UUIDs. Equal IDs keep the local record. New plans linked only to skipped or existing accounts are skipped. Unlinked plans and plans needed by new profiles are included. Different IDs may still represent the same payment or observation. QuotaBar cannot infer that from labels or amounts.
- The merge rechecks proposed additions against the current library on confirmation. A conflicting change requires another preview. Unrelated readings that arrived during review are retained. Database writes use a single transaction.
- New accounts start paused. Existing retention preferences apply to merged history. No backup contains Keychain credentials. Protect user-entered notes, account labels and folder paths as private information.

## Size and compatibility since 0.11

The current app writes QBAR02 files up to 2 GiB. App versions before 0.11 cannot open these files. The previous QBAR01 and legacy JSON readers keep their 256 MiB limit. Leave space for the encrypted staging file on the destination volume and for database growth during restore.

Backup creation reads a single SQLite snapshot. Preview verifies the entire file before enabling merge. Confirmation reads it again and rolls back changes if authentication fails, the file changes or the proposed additions differ. During import the app pauses refresh jobs. Profiles and plans must fit together within one 16 MiB frame including authentication overhead. Readings stream in smaller batches. Import memory still grows with the number of distinct reading IDs. No plaintext archive is staged. CSV and JSON reports remain unencrypted exports and cannot replace a restorable backup.
