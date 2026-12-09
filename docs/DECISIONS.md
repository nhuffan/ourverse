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
