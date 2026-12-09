# Stage output log

## Stage 0 + 1 — Baseline, scaffold, shared calculator (2026-12-09)

### Changed files
- Gradle: `settings.gradle.kts`, `build.gradle.kts`, `gradle.properties`, `gradle/libs.versions.toml`, wrapper (9.9.3)
- `shared/`: `LoveCalendar.kt` (date math), `LoveCounterFacade.kt` (Swift/Android-friendly API), `LoveCalendarTest.kt`
- `androidApp/`: Compose shell (4 tabs), Home with ring counter, concept C theme (dark + light), vi/en strings
- `iosApp/`: `project.yml`, SwiftUI shell (4 tabs), Home with orbit counter, `LoveCounterStore` adapter, XCTest
- `supabase/`: `config.toml`, `tests/000_rls_guard.test.sql`
- `.github/workflows/ci.yml`, `docs/*`

### Migrations
None yet (Stage 2 starts the schema).

### Commands and results
| Command | Result |
|---|---|
| `./gradlew :shared:allTests` | ✅ 9/9 on Android host (JVM), 9/9 on iosSimulatorArm64 |
| `./gradlew :androidApp:assembleDebug :androidApp:lintDebug` | ✅ build OK; lint 0 errors, 6 warnings (no launcher icon, plurals candidates ×2, data extraction rules, resource shrinking, OldTargetApi) |
| `cd iosApp && xcodegen generate && xcodebuild test -scheme Ourverse -destination 'platform=iOS Simulator,name=iPhone 17 Pro' CODE_SIGNING_ALLOWED=NO` | ✅ TEST SUCCEEDED (1 XCTest calling Kotlin) |
| Launch on iPhone 17 Pro simulator (iOS 26.4) | ✅ shows 1.248 days, next anniversary 213 days, Liquid Glass tab bar |

### Stage 1 gate: "both clients call the same calculator"
- Android: `OurverseApp.kt` → `LoveCounterFacade().summary(...)`.
- iOS: `LoveCounterStore.swift` → `LoveCounterFacade().summary(...)`, covered by `SharedCalculatorTests`.

### Skipped / not verified
- Android UI on an emulator or device (no AVD on this machine).
- `supabase start` / `db reset` / `test db` (not run locally; wired in CI).
- CI workflow has not run on GitHub yet (no remote).
- Real-device testing, signing (none configured).

### Remaining risks
- Swift 6 strict concurrency with Kotlin-exported types: only sync calls so far; Flow → Swift bridging arrives in Stage 2.
- Dates are shown as ISO strings; localized formatting comes in Stage 6.

### Next: Stage 2 — Auth, profile, pairing + RLS tests
Supabase schema (`profiles`, `couples`, `couple_members`, `couple_invites`, `mutation_receipts`), RPCs (`get_bootstrap`, `create_couple`, `rotate_invite`, `join_couple`), pgTAP tests (A/B/C/anonymous, concurrent join), Supabase Kotlin client + secure session storage, onboarding screens from concept C.
