# Decisions

## D-001 · One monorepo, independent release pipelines (2026-12-09)
**Decision:** iOS, Android, the Kotlin Multiplatform `shared` module and Supabase live in **one** git repository.

**Why:**
- The spec requires it (§0 "Use one repository; independent release pipelines").
- With KMP, both apps compile `shared` from source. Separate repos would force publishing `shared` as a versioned artifact (Maven + XCFramework/SPM) before either app can use a change, which slows every feature that touches domain logic.
- Database migrations, RPC contracts and the DTOs that map them change together in one PR.

**Consequences:** CI runs per-platform jobs; Android and iOS still release independently (separate store builds, version numbers and signing). If a separate iOS team ever needs its own repo, `shared` can be published as an XCFramework via SPM without restructuring.

## D-002 · iOS integration: direct framework integration, XcodeGen
- `:shared:embedAndSignAppleFrameworkForXcode` build phase, static `Shared.framework`, arm64 device + arm64 simulator only (no x64 Macs in use).
- The Xcode project is generated from `iosApp/project.yml` and not committed, to avoid pbxproj merge conflicts.

## D-003 · Design concept C "Hai vì sao"
Chosen by the owner from three prototypes (`docs/design/ourverse-prototypes.html`). Brand palette is locked (no Android dynamic color). Liquid Glass is used only for navigation chrome (tab bar, toolbars, floating buttons, sheets).

## D-004 · Android compileSdk 37.2 / targetSdk 36
Compose BOM 2026.12 requires compileSdk ≥ 37.1. targetSdk stays 36 until behavior changes in 37 are reviewed.

## D-005 · Pairing and writes go through SECURITY DEFINER RPCs (Stage 2)
- Tables in `public` are **select-only** under RLS; every mutation is an RPC with `search_path = ''`, typed errors (`SQLSTATE P0001`, message = error code) and an idempotency receipt keyed by `(user, operation_id)`.
- Invite codes are stored only as HMAC-SHA256 digests (server-side random key in schema `private`); plaintext is returned once by `create_couple` / `rotate_invite`. Consequence: after an app restart the inviter sees "create a new code" instead of the old code — accepted trade-off.
- Wrong/expired codes are *returned* (not raised) from `join_couple` so the failed attempt is committed and the 5-per-15-minutes limit is enforced.
- Supabase grants EXECUTE on new functions to `anon`/`authenticated` by default. All `private` functions are explicitly revoked (found by the pgTAP suite: `private.issue_invite` was callable).

## D-006 · Session storage
- supabase-kt uses a custom `SessionManager` backed by a synchronous `SecureStore` interface: iOS Keychain (`AfterFirstUnlockThisDeviceOnly`), Android AES-256-GCM with a non-exportable Android Keystore key (ciphertext in private SharedPreferences, backup/device-transfer excluded).
- iOS simulator builds must be ad-hoc signed (`CODE_SIGN_IDENTITY[sdk=iphonesimulator*] = -`); with `CODE_SIGNING_ALLOWED=NO` the Keychain silently rejects writes (errSecMissingEntitlement) and sessions are lost on relaunch.

## D-007 · Email + password instead of email OTP (2026-12-09, owner decision)
**Decision:** AUTH-01 uses email + password with email confirmations disabled. Sign-up returns a session immediately; no email is ever sent.

**Why:** the hosted free tier only allows custom email templates (needed for a 6-digit OTP email) with a custom SMTP provider, and Supabase's default provider only delivers to org members. The owner prefers the simplest setup for a new project over running an email service.

**Consequences / risks:**
- Email addresses are not verified: someone could register with an address they do not own. Acceptable for dev/beta; revisit before public launch.
- No password reset yet (it needs email). Users who forget their password need support until SMTP or Sign in with Apple/Google is added.
- Minimum password length 8 (`supabase/config.toml` and `AppController.MIN_PASSWORD`). Hosted keeps a 1-minute email throttle and TOTP MFA via `[remotes.ourverse-dev]`.
- Upgrade path: add Sign in with Apple / Google (`signInWithIdToken`) or OTP once SMTP exists; the shared `AccountRepository` hides the method from the UI state machine.

## D-008 · Network-free `:core` module for widgets; widget snapshot storage (Stage 3, 2026-12-10)
**Decision:** the love calendar, counter facade and widget snapshot/presenter live in a new KMP module `:core` with no network/auth dependencies. The iOS widget extension links only the `OurverseCore` framework; the app keeps `Shared` (which re-exports `:core`). Snapshot storage: iOS App Group file `widget-snapshot.json` (atomic write, `completeFileProtectionUntilFirstUserAuthentication`); Android app-private `noBackupFilesDir` file via `AtomicFile`.

**Why:** widget extensions have tight memory limits, and linking Supabase/Ktor into them is unnecessary (debug dylib ~7.6 MB vs ~23 MB). One Kotlin calculator still drives app and widgets, so the counts cannot drift. The snapshot holds only spec §9 fields (couple id, start date, timezone, optional names, updatedAt): no tokens, no diary content or answers. Android excludes it from backup.

**Consequences:** the widget counts offline from the last snapshot; it is cleared on sign-out, unpair or disconnect, which shows a generic placeholder. Refresh happens at OS discretion: iOS timeline entries at couple-local midnights, Android WorkManager one-shot + app sync.

## D-009 · Diary media: private bucket, two-step publish, local drafts (Stage 4, 2026-12-10)
**Decision:** photos go to the private Storage bucket `diary-media` at `couple_id/entry_id/media_id`, are only read through short-lived signed URLs, and are attached in two steps: `prepare_diary_media` reserves slots (mime/size/dimensions validated) → the client uploads → `publish_diary` / `update_diary` attach exactly the prepared slots in one transaction. Removed/deleted media is queued in `private.media_cleanup`; the requesting member deletes the object through the Storage API, and anything left is for an operator job. Drafts (text + processed photos) are stored on device only (SQLDelight + no-backup files) and are purged on sign-out or when leaving the couple.

**Why:** Storage and Postgres cannot share a transaction, so the database must never point at an object that was not uploaded, and a retried publish (same entry id + operation id) must not duplicate. Keeping drafts local matches spec DIA-03 (offline drafts, server authoritative after publish).

**Consequences:** abandoned uploads and queued cleanups need a scheduled/operator job (not built yet). Storage's delete selects rows first, so `can_read_media` keeps queued objects visible to their requester. Photos are re-encoded on device to JPEG ≤ 1600 px without metadata on both platforms; the server re-checks size/type/dimensions.

