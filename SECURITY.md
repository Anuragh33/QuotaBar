# Security boundaries

Each API key uses a generic password item identified by service and account UUID. Only Gemini Workspace uses app-managed OAuth. There is no browser session extraction. Avoid giving organization admin keys to this build. Cloud readers send Authorization only to their fixed provider URL. Ephemeral URLSession disables credential and cookie storage, rejects redirects and allows HTTP only on explicitly selected loopback origins for Ollama. No insecure LAN HTTP. Only connect trusted servers. Login item, local network and notifications may require system authorization.

The app is intended for direct distribution. Local builds are ad hoc signed and lack a stable developer identity. Rebuilding can cause Keychain prompts. Use test keys with narrow scope until a team-signed build and security review. GRDB (MIT) and Sparkle (permissive license with bundled notices) have license texts under Resources. No automatic updates are enabled in the base build.

Before deployment test Keychain denial and changes of signing identity, undo failed deletes, audit dependencies, test restore with adversarial files and exercise OS notification revocation. SQLite and Keychain writes do not form one atomic transaction. Never import untrusted backups. Source exports, notes and endpoints are user-controlled.

## Automatic sources

Installed CLI executables are trusted software. QuotaBar searches fixed locations and passes fixed commands, a small environment and the selected Codex home. No shell command is interpolated by the monitor. Trust the home configuration as executable code. The CLI can use its own existing authentication and may update provider-managed state. QuotaBar does not read authentication files or access private web APIs. CLI stderr is discarded. Codex compares the reported login email. Do not assume this distinguishes workspaces.

Only install the generated status or hook commands in trusted configuration files. Hooks receive structured input which can contain sensitive fields. Decoders use a fixed allowlist. The app never needs Full Disk Access, Accessibility access or screen recording for these integrations. Treat OCR and externally provided usage events as untrusted measurements.

## Google Workspace authorization

QuotaBar accepts a user-selected Desktop OAuth client JSON file. Only the client identifier and optional secret are read. The executable fixes the authorization, token and Reports API hosts. It opens the default browser using an S256 challenge, fresh verifier and state, and requests offline audit read access. A temporary TCP callback binds to IPv4 loopback on an ephemeral port. The callback checks the host, path, state and code, rejects duplicates, and expires after three minutes. No browser cookies or passwords are handled. Tokens are requested in POST bodies. Only the profile Keychain item retains the client details and refresh grant. Access tokens are transient. Removing the local profile does not revoke Google consent. Revoke the grant in Google account settings as needed.

The Workspace audit scope can authorize broader domain access than the UI displays. Only use an account authorized to read audit records. QuotaBar queries a single selected member and limits returned fields to event metadata and pagination. Claude Enterprise requests use an analytics key and a server-side user filter. Responses containing unexpected members are rejected.

## CLI profiles in 0.4

Only choose trusted profile folders. The CLI can load its own configuration when launched. QuotaBar verifies available email and Claude organization identifiers for detected accounts. An email alone cannot distinguish all workspaces. Gemini CLI hooks have no verified user identifier. Separate profile directories are essential. The optional settings installer requests confirmation, rewrites standard JSON and refuses conflicting QuotaBar commands. Remove the command before deleting its profile.

## CLI setup in 0.5

The Install action runs a fixed package manager command for the named tool. Use trusted Homebrew and npm installations and registries. The npm invocation disables lifecycle scripts. Browser sign-in uses a background CLI process with a minimal environment. QuotaBar verifies identity separately. For additional Codex logins, it validates the app-server authorization URL and matches the login completion ID. For additional Claude and Antigravity logins it sets BROWSER and prepends a private directory to PATH for that process only. The temporary launcher passes an HTTPS URL as a quoted argument to the private browser. A missing launch marker blocks automatic enrollment. This confirms launcher invocation only, not how a browser or enterprise browser policy handled it. Only the explicit Open in Terminal action creates a private temporary command file. The script quotes the profile path, deletes itself and starts the CLI in your home directory.


The new login picker accepts an empty directory chosen by the user. Use a private directory outside shared or synced folders. CLI credential storage remains controlled by the provider. Verify the active organization as well as the email before connecting. Saved API key duplicates are checked against readable Keychain entries for the same product. A missing or inaccessible entry cannot be compared. Account and subscription reports use allowlisted fields. Legacy JSON backups contain private metadata and are unencrypted.

## Encrypted backups in 0.7

Version 0.7 wrote .qbar files using [CryptoKit AES-GCM](https://developer.apple.com/documentation/cryptokit/aes/gcm) and a 256-bit key. The version 1 file begins with QBAR01 and a fresh 16-byte random salt. This header is authenticated. The remainder is the combined CryptoKit nonce, ciphertext and tag. CommonCrypto PBKDF2 uses NFC-normalized UTF-8 password bytes, HMAC-SHA256 and 600,000 iterations, following the [OWASP PBKDF2 work factor guidance](https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html). The backup contains the archive only. Passwords are not persisted or recoverable. Choose a unique passphrase and protect it separately.

Encryption and decryption run outside the main actor. QBAR01 and legacy JSON files are limited to 256 MiB. Restore authenticates encrypted backups before decoding, checks archive references and shows a preview. Legacy JSON backups use the same structural validation without authentication. Import only trusted files. Restored profiles start paused and CLI and screenshot paths require reconfiguration. A populated library uses an additive merge. Review [conflict handling](BACKUPS.md) before confirming.

## Encrypted backups in 0.11

QBAR02 uses a new random 16-byte salt per file and the same PBKDF2 parameters as version 1. Each AES-GCM frame uses a CryptoKit-generated nonce. The header, sequential frame number and frame type are authenticated. A metadata frame precedes reading batches. The reader requires a sealed final frame and rejects trailing bytes. A SHA-256 digest over the file binds the reviewed file to the confirmation pass. AES-GCM authentication runs on both passes. New archives are staged with owner-only permissions and installed after closing the file. This implementation has not had an independent security audit.

## Reporting a security issue

Use the repository’s private vulnerability reporting option if enabled. If no private reporting method is available, ask the maintainer for a confidential contact channel without sharing details publicly. Include the build number, macOS version, impact and reproduction steps using fictional accounts. Remove credentials, login links, identifiers, private paths and usage data from all attachments.
