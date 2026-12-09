# Baseline (Stage 0) — 2026-12-09

## Existing iOS base
No existing Ourverse iOS repository was found on this machine (searched `~/Documents`, `~/Desktop`, `~/Developer`, `~/Projects`, `~/code`, `~/src` for `*.xcodeproj` / `*.xcworkspace` / `*ourverse*`). The owner confirmed there is no existing code, so this is a **greenfield** project:
- No signing, bundle ID or user data to preserve.
- UI framework: **SwiftUI** (no UIKit base to respect).
- Bundle ID / applicationId: `com.ourverse.app` (provisional, change before release).

## Toolchain (installed on dev machine)
| Tool | Version | Notes |
|---|---|---|
| macOS | 26.6.2 (arm64) | |
| Xcode | 26.4 (17E192) | iOS 26.4 simulator runtime |
| JDK | Temurin 17.0.20 | Gradle daemon JVM |
| Android SDK | platforms 36, 36.1, 37.0, 37.2 · build-tools 36.1.0, 37.0.0 | 37.x auto-installed by AGP |
| Gradle | 9.9.3 (wrapper) | |
| XcodeGen | 2.49.0 (Homebrew) | generates `iosApp/Ourverse.xcodeproj` |
| Supabase CLI | 2.95.4 (3.5.0 available) | local stack on ports 55420–55429 (API 55421, DB 55422, Studio 55423, Mailpit 55424) to avoid another local project |
| Docker | 29.7.2 | needed by `supabase start` |
| Android emulator | **no AVD configured** | Android UI not yet verified on device/emulator |

## Library versions (verified against Maven Central / Google Maven, 2026-12-09)
| Library | Version | Compatibility note |
|---|---|---|
| Kotlin (KMP, Compose compiler plugin) | 2.5.0 | |
| Android Gradle Plugin | 9.5.3 | AGP 9 built-in Kotlin; KMP library uses `com.android.kotlin.multiplatform.library` |
| kotlinx-datetime | 0.8.0 | `Instant`/`Clock` come from `kotlin.time` |
| kotlinx-coroutines | 1.11.0 | |
| Compose BOM | 2026.12.00 | requires **compileSdk ≥ 37.1** → app uses 37.2, targetSdk 36 |
| activity-compose | 1.13.0 | |
| lifecycle (viewmodel-compose, runtime-compose) | 2.11.1 | Stage 2 |
| supabase-kt (BOM: auth, postgrest) | 3.9.0 | Stage 2; custom `SessionManager` → platform secure storage |
| Ktor client (okhttp / darwin) | 3.6.2 | Stage 2, engine for supabase-kt |
| kotlinx-serialization-json | 1.13.0 | Stage 2 |

Not yet added (later stages): SQLDelight. Its version must be re-verified when introduced.

## Remote environments (2026-12-09)
| What | Where | Notes |
|---|---|---|
| Git | `github.com/nhuffan/ourverse` (private) | `main` + `stage-2-auth-pairing` pushed, upstream tracking set |
| Supabase dev | project `ourverse-dev`, ref `fosfocygposikswshpfy`, ap-southeast-1, free tier | linked locally (`supabase link`); migration `20261209120000` applied via `supabase db push`; auth overrides in `[remotes.ourverse-dev]` of `supabase/config.toml` |

No production project exists. If `supabase start` fails after `supabase link`, see the `.temp` gotcha in STAGE_OUTPUT (Stage 2.1). Client config for the hosted project: `scripts/local-config.sh --remote` (publishable key only).

## Platform minimums
- iOS 17.0 (Liquid Glass used on 26+, material fallback below).
- Android API 26.

## Compatibility matrix
| Surface | Shared Kotlin | Verified |
|---|---|---|
| Android app | `:shared` JVM/Android artifact | debug + release (R8) build, lint ✅; runtime UI ❌ (no emulator) |
| iOS app | `Shared.framework` (static, iosArm64 + iosSimulatorArm64) via `embedAndSignAppleFrameworkForXcode` | build ✅, Stage 2 E2E on simulator against local Supabase ✅ |
| Supabase | — | `db reset` ✅, `test db` 66/66 ✅, concurrent-join script ✅ (Stage 2) |
