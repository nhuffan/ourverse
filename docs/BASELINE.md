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
| Supabase CLI | 2.95.4 (3.5.0 available) | |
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

Not yet added (later stages): Ktor, kotlinx-serialization, SQLDelight, Supabase Kotlin client. Their versions must be re-verified when they are introduced.

## Platform minimums
- iOS 17.0 (Liquid Glass used on 26+, material fallback below).
- Android API 26.

## Compatibility matrix
| Surface | Shared Kotlin | Verified |
|---|---|---|
| Android app | `:shared` JVM/Android artifact | build + lint ✅, runtime UI ❌ (no emulator) |
| iOS app | `Shared.framework` (static, iosArm64 + iosSimulatorArm64) via `embedAndSignAppleFrameworkForXcode` | build + XCTest ✅, simulator launch ✅ |
| Supabase | — | `supabase init` ✅, `db reset` / `test db` not run yet |
