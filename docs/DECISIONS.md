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
