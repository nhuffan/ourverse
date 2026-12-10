# Stage output log

## Stage 5 — Daily questions, concurrency/security tests, catalog v1 (2026-12-10)

### What changed
- **Migration `20261211120000_daily_questions.sql`:** `questions`, `question_translations` (vi/en), `daily_questions` (unique couple + local date, frozen `prompt_snapshot`, `revealed_at`), `private.question_answers`, `private.question_clock` (kept in sync by a trigger on `couples`). RPCs `get_daily_question`, `submit_answer` (operation-id receipts, `expected_version`, `QUESTION_LOCKED`), `list_question_history` (date cursor). No table is readable by `anon`/`authenticated` directly (D-010).
- **Migration `20261211120100_question_catalog_v1.sql`:** 365 questions, 12 categories, vi + en, generated from `supabase/catalog/questions_v1.tsv` by `scripts/gen-question-catalog.py` (idempotent upsert by `stable_key`).
- **Tests:** `supabase/tests/030_questions.test.sql` (67 pgTAP tests: privileges, no direct access, identical id for both members, lazy assignment of missed days, date bounds, outsider/pending/disconnected → FORBIDDEN, validation, versions, idempotent replay, no leak before reveal, atomic reveal + lock, paging, balanced repeats, timezone change). `scripts/concurrency-questions.sh`: two real sessions racing on the first fetch and on both answers (local stack only).
- **Shared:** `Questions.sq` + SQLDelight migration `1.sqm` (schema v2), `QuestionCache` in `SqlCache` (scoped purge like the diary), `SupabaseQuestionRepository`, `QuestionController` (cached days, refresh/paging, submit with one operation id per question + body, CONFLICT/QUESTION_LOCKED → reload with the message kept, 30 s foreground throttle), wired in `Ourverse`.
- **iOS:** Câu hỏi tab (today card, answer/edit, partner status, reveal of both answers, history with paging, detail for missed days), Home "Câu hỏi hôm nay" card, `ourverse://questions` route, new error texts.
- **Android:** `QuestionsScreen`, `QuestionDetailScreen`, Home card, vi/en strings, error mapping.
- **Also fixed this stage (from the hosted Stage 4 E2E):** Android `PhotoProcessor` failed every photo (bounds-only `decodeStream` returns null by design and was treated as an error); the diary timeline did not refresh when the app returned to the foreground (`DiaryController.bind` on the same scope now refreshes at most every 30 s; regression test added).

### Commands and results
| Command | Result |
|---|---|
| `supabase db reset && supabase test db` | ✅ 4 files, 200 tests |
| `scripts/concurrency-questions.sh` | ✅ concurrent fetch: one row, same id; concurrent answers: revealed once with both answers |
| `./gradlew :shared:testAndroidHostTest` | ✅ QuestionController 13, DiaryController 17, AppController 12, WidgetBridge 6 |
| `./gradlew :androidApp:assembleDebug :androidApp:lintDebug` | ✅ lint 0 errors, same 4 warnings as Stage 4 |
| `./gradlew :shared:iosSimulatorArm64Test :androidApp:assembleRelease` | ✅ shared tests pass on iOS simulator; release build (R8) OK |
| `xcodegen generate && xcodebuild test` (iPhone 17 Pro sim) | ✅ TEST SUCCEEDED |

### Hosted E2E of Stage 4 (2026-12-10, `ourverse-dev`)
- Android emulator (Pixel 8, API 36, image ≈ 4.3 GB on disk, more than the 1–2 GB first estimated) as Lan, iOS simulator as Minh.
- Android: sign-in, Home, draft kept across process restart, post with photo (1 entry, 1 media row, 1 object, 0 pending; ~10–15 s), edit (version 2), delete (0 live rows/objects, 1 `media_cleanup` row), session kept across reinstall. Photo re-encode verified: 4288×2848 → 1600×1063, 172 KB, no EXIF.
- iOS: sees Lan's entry with photo, no edit menu on the partner's entry; widgets show hosted data; deleted entry disappears on relaunch; new partner entry appears after background → foreground (after the fix above).
- Left on hosted: one text entry by Lan ("Foreground test from Lan").

### Runtime verification of Stage 5 (local stack, iOS Minh + Android Lan)
- Couple backdated 3 days: both see today + 3 missed days, same prompts (iOS vi, Android en from the same frozen snapshot).
- Minh answers → "Chờ Lan"; Lan sees "Minh answered" without Minh's text; Lan answers → revealed and locked on Android at once, on iOS after returning to the foreground.
- Lan answers a missed day from history → "Waiting for Minh". DB: today revealed with 2 answers, the missed day 1 answer.

### Bugs found and fixed
- History cursor returned a next page when the last page was exactly full: now fetches limit + 1 (pgTAP).
- After a CONFLICT/QUESTION_LOCKED the controller's reload cleared the message it was meant to explain (unit test).
- iOS asked for English prompts on an English device although its UI is Vietnamese-only: iOS now requests `vi` until it has English strings.

### Not verified / skipped
- Stage 5 migrations applied to hosted `ourverse-dev` on 2026-12-10 (owner approved) with `supabase db push`: 365 questions / 730 translations, clock backfilled for the existing couple, RLS on, 0 direct table grants to anon/authenticated, the 3 RPCs authenticated-only, no `private` function executable by anon, Stage 4 helper grants intact. API smoke test as the hosted Minh account: `get_daily_question` returns today (vi + en, unrevealed, no partner answer); anon gets 401 on the table and the RPC. Advisors: only the known items (RPC-only tables without policies, SECURITY DEFINER RPCs by design, leaked-password protection off). The app flows were not re-run on hosted.
- The catalog was written by Claude and **needs owner review** before release (spec requires reviewed questions).
- iOS pull-to-refresh could not be triggered with simulated swipes (foreground refresh verified instead); editing an answer and a real two-device version conflict were covered by unit/pgTAP tests only.
- Calling an RPC without EXECUTE crashes the local Postgres image, so `anon` is checked with `has_function_privilege` instead of a call.

### Remaining risks
- No push/realtime: the partner's answer/reveal shows on refresh or foreground only.
- iOS has no English localization yet (D-010).
- Leaked-password protection on hosted is still off (owner's choice).

### Next: Stage 6 — settings, localization, accessibility, disconnect, reliability

## Stage 4 — Diary, private media, local drafts (2026-12-10)

### What changed
- **Migration `20261210120000_diary.sql`:** `diary_entries` (soft delete, `version`), `diary_media`, `private.pending_media` (upload slots), `private.media_cleanup` (queue). Private bucket `diary-media` (2 MB, JPEG/PNG) with Storage policies through `private.can_upload_media / can_read_media / can_delete_media`. RPCs `list_diary` (stable cursor), `prepare_diary_media`, `publish_diary`, `update_diary`, `delete_diary`: all SECURITY DEFINER, typed errors, operation-id receipts, and `expected_version` on update/delete.
- **Shared:** SQLDelight cache (`Cache.sq`, entries + drafts + cursor, purged by user/couple scope), `DiaryController` (drafts survive restart; prepare → upload → publish pipeline that reuses ids/operation ids on retry; backoff for transient errors; conflict state with keep-mine/reload; signed-URL cache refreshed before expiry), and the `Ourverse` composition root that binds the diary scope to the auth/couple state (sign-out purges local private content).
- **iOS:** Diary tab (drafts + timeline, pull-to-refresh, paging), detail (paged photos, edit/delete for the author), editor sheet (autosave, PhotosPicker ≤ 9, `PhotoProcessor`: ≤ 1600 px, orientation baked in, JPEG without metadata, ≤ 1 MB target / 2 MB cap), Home "Kỷ niệm gần nhất" card.
- **Android:** same features in Compose: `DiaryListScreen` (PullToRefreshBox, FAB), `DiaryDetailScreen` (HorizontalPager), `DiaryEditorScreen` (Photo Picker `PickMultipleVisualMedia`, M3 date picker ≤ couple's today), `PhotoProcessor` (BitmapFactory sampling + ExifInterface rotation, JPEG via `Bitmap.compress` = no EXIF), Coil 3 for signed URLs, Home latest-memory card, vi/en strings. Draft photos in `noBackupFilesDir`.

### Commands and results
| Command | Result |
|---|---|
| `supabase db reset && supabase test db` | ✅ 3 files, 133 tests |
| `./gradlew :shared:testAndroidHostTest :shared:iosSimulatorArm64Test` | ✅ per target: DiaryController 16, AppController 12, WidgetBridge 6 |
| `./gradlew :androidApp:assembleDebug :androidApp:assembleRelease :androidApp:lintDebug` | ✅ builds (R8 OK); lint 0 errors, 4 warnings (OldTargetApi, MissingApplicationIcon, UseKtx ×2) |
| `xcodebuild test` (iPhone 17 Pro sim) | ✅ TEST SUCCEEDED |

### iOS runtime verification (simulator, local stack)
- Draft kept after swiping the sheet away ("Chưa đăng"); empty draft → EMPTY_ENTRY message.
- Publish with 2 photos → 1 entry, 2 `diary_media`, 2 Storage objects, pending slots cleared; photos load through signed URLs in list and detail; Home card shows the latest entry and opens the Diary tab.
- Edit: remove 1 photo → version 2, 1 media row, the removed Storage object **is deleted** (2 → 1).
- Delete: entry gone from the list, media rows and all objects removed (0 objects).

### Bugs found and fixed
- `attach_media` ran `DELETE FROM pg_temp.next_media;`. PostgREST sessions load **pg_safeupdate**, so publish failed with UNKNOWN. Fixed with `WHERE true`; pgTAP now scans function sources for unguarded DELETEs (pgTAP cannot load pg_safeupdate itself).
- Removed photos were never deleted from Storage: Storage **selects** rows before deleting, and `can_read_media` hid queued objects. Queued objects now stay visible to their requester; pgTAP covers it.
- iOS created several `AppModel`s (`@State` initializer in a View re-runs on every init), each with its own controllers → duplicate uploads and bootstrap calls. The model now lives in the `App` struct.
- iOS 26 `LazyVStack` mixing conditional sections and `ForEach` kept the "Đang đăng…" row on screen after publish. Only the entry rows are lazy now.
- Vietnamese Telex/VNI marked text was not in the binding at publish ("Fourth" → "Fou"). The editor ends editing (commits marked text) before saving.

### Not verified
- **Android runtime** (no system image/AVD on this machine): build + lint only.
- Partner view as the second member in the UI (read access is covered by pgTAP RLS tests), real conflicts between two devices, offline publish/retry on a device.
- Stage 4 flows against the hosted stack (migration applied to `ourverse-dev` 2026-12-10: private bucket, 3 storage policies, RLS on, diary RPCs authenticated-only, no `private` function executable by anon; app E2E not re-run on hosted).

### Remaining risks
- `private.media_cleanup` rows stay after the client deletes the object; there is no operator/scheduled job yet to drain the queue or expired `pending_media` uploads (spec allows an operator job; no DB/Storage atomicity claimed).
- No realtime: the partner's new entries appear on refresh/foreground only.
- Kong logs show each upload twice even with a single pipeline (handled idempotently; cause not investigated).

## Stage 3 — Home/counter + native widgets (2026-12-10)

### What changed
- New network-free KMP module `:core` (D-008): `LoveCalendar`, `LoveCounterFacade` moved here (packages unchanged); new `app.ourverse.core.widget` with the spec §9 snapshot (`WidgetSnapshot` + codec, schema 1), `WidgetPresenter.displayAt` (placeholder on invalid/missing snapshot or clock before start) and `nextMidnights` (couple-timezone midnights, DST-safe). `:shared` re-exports it (`api` + `export`).
- `:shared` `WidgetBridge`: Ready + active couple → write; SignedOut/Unpaired/WaitingPartner/disconnected → clear; Loading → keep; unchanged content → no rewrite/reload.
- **iOS:** WidgetKit extension `OurverseWidget` (small/medium, concept C gradient, static) linking only `OurverseCore`; App Group `group.com.ourverse.app` snapshot (atomic, `completeFileProtectionUntilFirstUserAuthentication`); timeline of 7 couple-local midnights; `ourverse://home` deep link → Home tab. Home: pair header, celebration banner, "Từ dd/MM/yyyy", next anniversary + next day-milestone cards, date subtitle, pull-to-refresh, recompute on foreground/time change. Us: edit start date (LOVE-01, graphical picker in couple timezone, ≤ today), "Ẩn tên trên widget" toggle.
- **Android:** Glance widget (responsive small/medium, Material You dynamic color), snapshot in `noBackupFilesDir` via `AtomicFile`, WorkManager unique one-shot refresh at next couple-local midnight + 1 min, tap → `ourverse://home` (singleTop). Home/Us have the same features as iOS (M3 `DatePickerDialog` with `SelectableDates` ≤ today in couple timezone; hide-names `Switch`). English widget/celebration strings use plurals.
- CI runs `:core` tests on JVM and iOS simulator.

### Commands and results
| Command | Result |
|---|---|
| `./gradlew :core:allTests :shared:allTests` | ✅ core 17/17, shared 16/16 + bridge tests, per target (JVM + iosSimulatorArm64) |
| `./gradlew :androidApp:assembleDebug :androidApp:assembleRelease :androidApp:lintDebug` | ✅ builds (R8 OK); lint 0 errors, 3 warnings (OldTargetApi, MissingApplicationIcon, one UseKtx) |
| `xcodegen generate && xcodebuild test` (iPhone 17 Pro sim) | ✅ TEST SUCCEEDED |

### iOS runtime verification (simulator, local stack)
- Snapshot file has exactly the 7 contract keys (no tokens, no answers).
- Widget gallery shows sample data without names; small + medium widgets show real data (9 days, 01/12/2027, 356 days left).
- Hide-names toggle updates both widgets immediately; widget tap switches Us → Home.
- Editing the start date to 01/09/2026 → banner "Hôm nay là ngày thứ 100 🎉", next milestone 200; widgets show 100 / "Tròn 100 ngày 🎉".
- Sign out → both widgets show the "Mở ứng dụng để đồng bộ" placeholder.

### Not verified
- **Android runtime** (no system image/AVD on this machine): Glance widget rendering, midnight worker, deep link and date picker are build/lint-checked only.
- Real midnight rollover on device (OS-scheduled; no SLA per spec §9).
- Hosted stack for Stage 3 flows (verified on local only).

### Next
Stage 4.

## Stage 2.1 — Remote setup and email + password auth (2026-12-09)

### What changed
- Git: private `github.com/nhuffan/ourverse`; Stage 2 fast-forwarded into `main`; owner works on `main` directly (no PRs).
- Auth switched from email OTP to email + password without confirmation emails (D-007). Shared `AccountRepository.signIn/signUp`, `AppController.signIn/signUp` (email + ≥ 8-char password validation), new auth error mapping (`CREDENTIALS`, `EMAIL_TAKEN`, `PASSWORD_SHORT`, `PASSWORD_WEAK`). OTP screen, `otpEmail` state and `supabase/templates/otp.html` removed.
- iOS/Android sign-in screen: segmented Sign in / Create account, email + secure password field (iOS `.password`/`.newPassword` content types → Keychain autofill and strong-password suggestions; Android `OutlinedSecureTextField`).
- Hosted `ourverse-dev`: `supabase config push` applied `enable_confirmations = false`, `minimum_password_length = 8` (no template change needed, so no SMTP).
- `scripts/e2e-partner.sh [--remote] <email> <password> <name> <code>` now uses password sign-up/sign-in.

### Commands and results
| Command | Result |
|---|---|
| `./gradlew :shared:testAndroidHostTest :shared:iosSimulatorArm64Test` | ✅ 18/18 per target (new: wrong password keeps SignedOut + error) |
| `./gradlew :androidApp:assembleDebug :androidApp:assembleRelease :androidApp:lintDebug` | ✅ builds OK; lint 0 errors, 2 known warnings |
| `xcodebuild build` (iPhone 17 Pro sim) | ✅ BUILD SUCCEEDED |
| `supabase test db` / `join_race.sh` (local) | ✅ 66/66, exactly one winner |
| `supabase config push` → second run | ✅ "Remote Auth config is up to date" |
| iOS E2E on **local** stack | ✅ create account (no email) → profile → create space (`U6ALPH`) → partner signs up + joins via script → date 2026-12-01 → Ready (8 days, 357 to 1st anniversary) → sign out → wrong password shows "Email hoặc mật khẩu không đúng." → correct password → Ready |

### Hosted E2E (2026-12-09, iOS simulator → `ourverse-dev`)
Two test accounts (`minh.e2e@…`, `lan.e2e@…`; password only in git-ignored `.env.e2e`), approved by the owner.
- App sign-up (Minh) → session saved in Keychain and restored on relaunch → sign out → sign in → profile → create space → Lan via `scripts/e2e-partner.sh --remote` → "Kiểm tra lại" → date 2026-12-01 → **Ready** (9 days, 356 to 1st anniversary).
- Server check (SQL): 1 couple `active`, 2 members, `started_on 2026-12-01`, `Asia/Ho_Chi_Minh`, version 3; 2 users, 2 profiles.

**Bug found and fixed:** on hosted, sign-up succeeded on the server but the app stayed on the sign-in screen (a second tap then returned EMAIL_TAKEN). supabase-kt publishes `SignedIn` *before* `signUpWith`/`signInWith` returns, so `refresh()` from the auth collector was dropped by the `busy` guard of the in-flight auth call; local latency hid the race. `AppController.authenticate` now loads bootstrap itself after the auth call. Regression test `signedInEmittedBeforeAuthCallReturnsStillLoadsBootstrap` (failed before the fix; 19/19 per target after). Re-verified on hosted via the sign-in path; the sign-up path shares the same code but was not re-run on hosted (account already existed).

### Not verified
- Android runtime (no AVD) — shared fix covered by `testAndroidHostTest`.
- Android runtime (no emulator).

### Gotcha found
After `supabase link`, the CLI caches the hosted service versions in `supabase/.temp/` (`*-version`, `storage-migration`) and `supabase start` then tries those images locally (`postgrest:v17.1` does not exist; storage migrations mismatch). Fix: `rm supabase/.temp/{gotrue,postgres,rest,storage}-version supabase/.temp/storage-migration && supabase stop --no-backup && supabase start` (local data is reset).

## Stage 2 — Auth, profile, pairing + RLS (2026-12-09)

### Changed files
- `supabase/migrations/20261209120000_auth_profile_pairing.sql`: `profiles`, `couples`, `couple_members`; `private.{app_secrets, couple_invites, invite_failures, mutation_receipts}`; RLS select-only; RPCs `get_bootstrap`, `upsert_profile`, `create_couple`, `rotate_invite`, `join_couple`, `update_relationship`, `disconnect`.
- `supabase/tests/010_pairing_security.test.sql` (65 pgTAP checks, users A–F + anon), `supabase/tests/concurrency/join_race.sh`, `supabase/templates/otp.html`, `supabase/config.toml` (ports 554xx, 6-digit email OTP).
- `shared/`: `core/AppError.kt`, `domain/model/Account.kt`, `domain/repository/AccountRepository.kt`, `data/remote/{Dto, SupabaseAccountRepository}.kt`, `platform/SecureStore.kt`, `androidMain/.../AndroidSecureStore.kt`, `presentation/AppController.kt`, `AppControllerTest.kt`.
- `iosApp/`: `AppModel`, `KeychainStore`, `Components`, `Features/Onboarding/OnboardingViews.swift`, `Features/Us/UsView.swift`, `RootView`, `HomeView`, `project.yml` (xcconfig, ad-hoc simulator signing, vi/en localizations), `Config/Base.xcconfig`.
- `androidApp/`: `OurverseViewModel`, `ui/{OurverseApp, OnboardingScreens, Components, OurverseIcons}.kt`, BuildConfig from `local.properties`, INTERNET permission, debug-only cleartext to `10.0.2.2`/localhost, data-extraction rules, vi/en strings.
- `scripts/local-config.sh` (writes local client config: URL + publishable key only), `scripts/e2e-partner.sh` (local-only partner bot for E2E).
- CI: release (R8) build, pinned Supabase CLI 2.95.4, concurrent-join step; iOS tests no longer disable signing.

### Migrations
`20261209120000_auth_profile_pairing.sql` (local only — **not** applied to any hosted project).

### Commands and results
| Command | Result |
|---|---|
| `supabase db reset && supabase test db` | ✅ Files=2, Tests=66, PASS |
| `bash supabase/tests/concurrency/join_race.sh` | ✅ `B: JOINED \| C: INVITE_INVALID \| live members: 2` → exactly one winner |
| `./gradlew :shared:testAndroidHostTest :shared:iosSimulatorArm64Test` | ✅ 17/17 on each target (LoveCalendar 9, AppController 8) |
| `./gradlew :androidApp:assembleDebug :androidApp:assembleRelease :androidApp:lintDebug` | ✅ builds OK (R8 included); lint 0 errors, 2 warnings (OldTargetApi — D-004; MissingApplicationIcon — no icon yet) |
| `xcodegen generate && xcodebuild build -scheme Ourverse -destination 'id=<iPhone 17 Pro>'` | ✅ BUILD SUCCEEDED (signed ad-hoc) |
| iOS simulator E2E vs local Supabase (partner via `scripts/e2e-partner.sh`) | ✅ email OTP (Mailpit) → profile → create space (code shown, 24h expiry) → partner joins → "Check again" → relationship date → Home Ready (152 days since 2026-07-10, 213 days to 1st anniversary — hand-checked) → relaunch keeps session → disconnect (server: couple `disconnected`, 0/2 live members) → sign out → relaunch stays signed out |

### Remote setup (same day)
| Step | Result |
|---|---|
| `gh repo create nhuffan/ourverse --private --source=.` + push `main`, `stage-2-auth-pairing` | ✅ |
| Supabase project `ourverse-dev` (ap-southeast-1, $0/month) + `supabase link` | ✅ ACTIVE_HEALTHY |
| `supabase db push` | ✅ local and remote migration history match (`20261209120000`) |
| Security advisor | 7× WARN `authenticated_security_definer_function_executable` — intentional public RPC surface (D-005); no RLS-disabled tables, no `private` exposure |
| Anonymous REST smoke test (publishable key) | ✅ RPCs → 42501, `profiles` → 42501, `private` schema → PGRST106 (not exposed) |
| `supabase config push` (auth) | ❌ **blocked**: free tier cannot change email templates while using Supabase's default email provider. Remote still sends 8-digit codes with a link-only template, so app sign-in against the hosted project does not work yet |

**Resolved by D-007 (Stage 2.1):** no SMTP needed. ~~Needed from the owner: configure custom SMTP for `ourverse-dev` (Dashboard → Authentication → SMTP; e.g. Resend/Postmark/SES), then run `supabase config push` (diff is limited to OTP length 6, expiry 10 min, no separate confirmation, OTP templates). The default provider also only delivers to org members, so SMTP is required for real testers anyway.~~

### Bugs found by tests / E2E and fixed
- **Security:** Supabase default grants let `anon`/`authenticated` execute `private.*` functions (e.g. `issue_invite`). Explicit revokes added; pgTAP asserts privileges.
- iOS session was not persisted: builds used `CODE_SIGNING_ALLOWED=NO`, so Keychain writes failed silently. Now ad-hoc signed; `KeychainStore` logs OSStatus codes (never values).
- No sign-out from onboarding steps (profile/pair/invite/setup) on iOS — added an overflow menu (Android has the same).
- OTP hidden field text showed through; disconnect dialog anchored to the wrong view; system date UI was English (no declared localizations).

### Skipped / not verified
- **Android runtime** (no emulator/AVD on this machine; creating one downloads ~1–2 GB). Android is build + lint verified only, including the Keystore-backed store and R8 release build.
- Verifying that iOS system date text is now Vietnamese after adding `CFBundleLocalizations` (built, not re-checked on screen).
- Rate-limit (5 wrong codes / 15 min) is covered by pgTAP, not exercised from the UI.
- CI has not run on GitHub (no remote).

### Remaining risks
- Local Postgres image crashed (segfault) whenever a role called a function it lacked EXECUTE on; pgTAP therefore checks privileges with `has_function_privilege` instead of calling. Re-check after upgrading the Supabase CLI (3.5.0 available; not upgraded because the CLI is shared with another local project).
- Vietnamese Telex keyboards rewrite ASCII in email fields (e.g. "test" → "tét"); the field disables autocorrect but input methods may still transform text. Consider trimming/normalizing and a hint in Stage 6 QA.
- The plaintext invite code is only visible right after create/rotate (D-005).
- R8 release build compiles, but serialization/Ktor at runtime under R8 is unverified.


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
