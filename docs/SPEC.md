# Ourverse — BRD / SRS / Technical implementation contract
Version 1.0 • Proposed MVP • Working title

## 0. Agent instructions
Inspect existing iOS repository first. Preserve existing signing, bundle ID, UI conventions and user data. Do not assume SwiftUI if the actual base uses UIKit. Record findings and compatibility matrix in docs/BASELINE.md. Do not deploy or change production secrets without explicit approval. Build in vertical slices, with tests and migration files. Never claim completion without actual build/test evidence. Use one repository; independent release pipelines. Scope changes require a documented decision.

## 1. Product
Private space for exactly two people at most, with independent identities. Free, no ads or subscription. Vietnamese and English, default device language with Vietnamese fallback if unsupported. MVP: authentication, profile, pairing, day counter, home screen widgets, shared photo diary, daily questions, settings, privacy, sync. P1: local daily reminders, reaction, filters, extra widget styles/lock screen. Exclude chat, location, games, AI, payments, video, public sharing.

## 2. User stories and acceptance
| ID | Story | Acceptance |
|---|---|---|
| AUTH-01 | Sign in and restore my identity | ~~Verified email OTP~~ Email + password (owner decision D-007, 2026-12-09); session restored securely; sign-out purges local private content; revoked session requires sign-in. |
| AUTH-02 | Edit profile | Display name 1–50 chars; optional private avatar; own profile only. |
| PAIR-01 | Create or join space | One pending/active membership per user; at most two members; random six-character invite expires 24h, single use, throttled, no self-join; concurrent claims yield one winner. |
| PAIR-02 | Disconnect | Confirm destructive action; server revokes access atomically; archive old space, no automatic reuse; clear local cache on detection. |
| LOVE-01 | Set start date | Either active member can update; no future date; DATE and IANA couple timezone; optimistic version check. |
| LOVE-02 | View days and milestones | Elapsed calendar days, zero on start; same result on both platforms; leap-day anniversaries observed Feb 28 in non-leap years; milestones 30/100/200/365/500/1000. |
| WID-01 | Add love counter and anniversary widget | Native home widgets, small/medium; local snapshot; tap opens matching route; OS-scheduled refresh, no midnight SLA. |
| WID-02 | Protect privacy | Generic placeholder when signed out, disconnected or never synced; optional hide names; no diary answers or tokens in widget storage. |
| DIA-01 | Create shared diary | Text <=5000 chars, optional title <=120, <=9 images; text or image required; past/current memory date; server derives author; both members see published entry. |
| DIA-02 | Edit/delete my entry | Only author; version conflict surfaced; deleted entry absent after refresh; media cleanup retryable. |
| DIA-03 | Save drafts and view timeline | Draft survives process restart; failure preserves draft; cursor pagination ordered by memory_date, created_at, id descending; offline cached reads. |
| Q-01 | Receive daily question | One assignment per couple and date; server selects from versioned localized catalog without repeat until exhausted; both get identical ID. |
| Q-02 | Submit private answer | 1–2000 trimmed chars, one per member; can edit before reveal; partner sees only answered flag; server rejects direct reads before reveal. |
| Q-03 | Reveal and history | Second answer atomically locks both; both see both answers; missed days answerable from history; no push content leakage. |
| SET-01 | Manage privacy/settings | Language, widget privacy, relationship timezone, logout, disconnect, account deletion workflow with explicit consequences. |

## 3. UX and state
Tabs Home / Diary / Daily Q / Us. Root states Loading / SignedOut / NeedsProfile / Unpaired / WaitingPartner / NeedsRelationshipSetup / Ready. Home summary: avatars, elapsed days, next anniversary, latest diary and daily question status. Diary list/detail/editor; question today/history/reveal; settings/profile/pair/widget help. Every screen has loading, empty, cached/stale, error/retry states. Accessible dynamic type, contrast, screen-reader labels, native navigation, light/dark mode. No real private data in previews/logs.

## 4. Architecture
Monorepo with existing iosApp, androidApp, shared, supabase/migrations, supabase/tests, docs, .github/workflows. Native SwiftUI (or existing UIKit) and Compose; KMP shared domain/data/presentation state. Use Gradle wrapper and version catalog; pin compatible stable Kotlin, AGP, JDK, Ktor, serialization, datetime, coroutines, SQLDelight, Supabase Kotlin client. Verify against installed Xcode/Android SDK and official compatibility docs before locking. Suggested minimum iOS 17 / Android API 26 subject to existing base/device support. No Compose Multiplatform UI for MVP. Direct framework integration via :shared:embedAndSignAppleFrameworkForXcode, iOS arm64 and simulator arm64, x64 if required. Swift adapter on MainActor handles cancellation and maps Kotlin Flow to Swift observable state; Android ViewModel collects lifecycle-aware. Use shared interfaces and constructor injection, no large DI framework initially.

shared/src/commonMain/kotlin/.../{domain/model,domain/repository,domain/usecase,data/remote,data/local,data/sync,presentation,platform}; androidMain and iosMain for secure storage, photo processing, platform lifecycle and widget bridge; commonTest for pure logic and fake repositories. Supabase PostgreSQL/Auth/private Storage/Realtime; SQLDelight local cache. Backend authoritative; client never ships service-role key. Realtime is invalidation, not durable event delivery. No backend subscription required for users; hosting quotas and store fees separate.

## 5. Data model (migration contract)
All IDs UUID, timestamps timestamptz server-owned. SQL migrations are source of truth; enforce foreign keys and indexes. Suggested tables:
- profiles(id FK auth.users, display_name, avatar_path, locale, created_at, updated_at).
- couples(id, status pending/active/disconnected, started_on DATE nullable until setup, timezone IANA, version, created_at, disconnected_at).
- couple_members(couple_id, user_id, joined_at, ended_at, PK couple_id/user_id); partial unique user_id WHERE ended_at IS NULL. Server locks couple row before join; max two enforced by transactional mutation, no direct client insert.
- couple_invites(id, couple_id, code_digest, expires_at, consumed_at, revoked_at, created_by); protected server-only; one live invite per couple via transaction; keyed digest and rate limit at trusted backend.
- diary_entries(id, couple_id, author_id, title, content, memory_date, status, version, created_at, updated_at, deleted_at); indexed (couple_id, memory_date DESC, created_at DESC, id DESC).
- diary_media(id, entry_id, object_path UNIQUE, sort_order, width, height, byte_size, mime_type); maximum 9; validate path and author. Pending media metadata tracked server-side with expiry.
- questions(id, stable_key UNIQUE, category, active, catalog_order); question_translations(question_id, locale, text, PK question_id/locale); seed 365 reviewed questions before release, no AI generation at runtime.
- daily_questions(id, couple_id, local_date, question_id, prompt_snapshot jsonb, revealed_at, created_at, UNIQUE couple_id/local_date); freeze prompt translation at assignment. History begins when couple is active and setup complete; missed questions assigned lazily in date order, no future questions.
- question_answers(id, daily_question_id, author_id, body, version, created_at, updated_at, UNIQUE daily_question_id/author_id).
- mutation_receipts(user_id, operation_id, result, created_at, PK user_id/operation_id) for idempotent retry where needed.
- diary_reactions(entry_id,user_id,created_at) P1.

## 6. API contracts
Use authenticated Supabase RPC for compound writes and sensitive reads, typed DTOs mapped to domain models. Each mutation accepts operation_id UUID; replay returns same result, rejects mismatched payload. Errors typed: UNAUTHENTICATED, FORBIDDEN, INVALID_INPUT, INVITE_EXPIRED, INVITE_INVALID, COUPLE_FULL, ALREADY_PAIRED, CONFLICT, QUESTION_LOCKED, RATE_LIMITED, NETWORK, UNKNOWN. No private data in error logs.
| Operation | Input | Output / notes |
|---|---|---|
| get_bootstrap | none | own profile, active/pending couple, partner safe profile, setup state |
| create_couple | operation_id | couple and invite; no direct writes |
| rotate_invite | couple_id, operation_id | new code, expiry; revoke prior |
| join_couple | code, operation_id | active couple; lock + verify membership |
| update_relationship | started_on, timezone, expected_version, operation_id | couple/version; timezone change effective next local day for questions, preserve assigned dates |
| disconnect | couple_id, operation_id | archived state, end both memberships, revoke invites |
| list_diary | cursor, limit<=30 | published entries and media metadata, next cursor |
| prepare_diary_media | entry_id, file metadata, operation_id | authorized private upload paths; pending record |
| publish_diary | entry_id, title, content, memory_date, media IDs, operation_id | published entry; validate ownership and uploaded objects |
| update_diary | entry_id, fields, expected_version, operation_id | updated entry; author only |
| delete_diary | entry_id, expected_version, operation_id | tombstone; cleanup scheduled |
| get_daily_question | local_date optional | prompt, own answer, partnerHasAnswered, revealed flag, partner body only after reveal |
| submit_answer | daily_question_id, body, expected_version, operation_id | sanitized question state; lock daily row, reveal atomically if both answered |
| list_question_history | cursor, limit | same sanitized shape; no premature answers |

## 7. Security
Enable RLS on every exposed table. No anonymous reads except auth flow; own profile write, partner safe profile read through constrained RPC. Membership predicate requires active couple and live membership; pending users only see own pending space. Revoke direct writes for pairing, answer, invite and assignment tables; deny direct reads of raw answer rows except own or revealed via vetted path. Prefer no direct answer-table client access at all; sanitized RPC only. SECURITY DEFINER functions use fixed empty search_path, qualified names, explicit auth.uid() and membership checks; revoke PUBLIC execute, grant only intended roles. Server validates all inputs. Realtime subscribe only to safe status/invalidation, never raw answers or invite codes. Private buckets; path couple_id/entry_id/media_id; upload only authorized pending paths, read only active members. Short-lived signed URLs (e.g. 5 min), no public URLs, no GPS EXIF. Signed URLs already issued may remain valid until expiry; downloaded copies cannot be remotely recalled. Use Keychain/Keystore-backed session storage. Cache scoped to user and couple; purge on logout or observed revocation. Offline device cannot know about revocation immediately; disclose limitation. Account deletion must be implemented before public release; for MVP disconnect archives space, no client access, no automatic restoration. Define actual retention/export policy before external launch; do not promise E2EE (not implemented).

## 8. Sync and media
Server authoritative. Bootstrap on launch/foreground/reconnect; realtime triggers refetch; periodic foreground refresh fallback. Cache reads work offline, marked stale; only diary drafts editable offline in MVP, other writes require network. Pending publish retry uses same IDs and operation ID; never retry validation/permission/conflict errors blindly. Exponential backoff with jitter for transient errors; show manual retry. Optimistic edits use expected_version; conflicting local draft preserved and user chooses reload or reapply. Photos compressed to <=1600 px longest edge, target <=1 MB, hard cap 2 MB each after conversion; accept JPEG/PNG only after validation; strip EXIF. Upload to private bucket then finalize server transaction; cleanup abandoned pending files via scheduled or operator job; no storage/database atomicity claim. Pagination stable cursor, tombstone or full invalidation on delete. Store no sensitive content in analytics.

## 9. Date and widget contract
Clock injected; shared calendar math uses couple timezone and date values, not duration/86400. Server assigns daily dates using trusted clock; local clock for widget estimate. Day 0 at start. Anniversary strictly after today for next upcoming; show today celebration separately. Tests include DST, timezone difference, leap date, year boundary, future invalid. Snapshot schema version, couple_id, started_on, timezone, safe display names optional, theme, updated_at; no tokens/answers. iOS App Group JSON via atomic replace, WidgetKit timeline upcoming days, WidgetCenter reload on changes; Android Glance reads snapshot, WorkManager best effort plus update after app sync. Widgets deep link to home/counter, OS controls scheduling; user manually adds widgets. Generic placeholder when absent/revoked, cache age handling; widget count can keep calculating offline from known dates. No promise of precise midnight/background remote updates.

## 10. Testing and delivery gates
Unit: shared date logic, state reducer, repository mappings, validation, retries, cache scoping. DB integration: A/B same couple, C outsider, anonymous; try direct REST and RPC, raw answers before/after reveal, concurrent join and submit, expired invites, duplicate operation IDs, signed storage path access, disconnect. UI tests on both platforms: onboard, pair, date, diary, question, widget deep link, airplane mode, signout. Cross-platform end-to-end on two real devices before acceptance. CI: shared tests, Android debug build/test/lint, macOS Xcode simulator build/test with known scheme, migration reset and DB tests; secrets injected only in protected CI. Report exact commands, outcomes, skipped tests and blockers. No fabricated evidence.

## 11. Implementation stages
0 Audit existing base and toolchain; document decisions and build baseline. 1 Scaffold shared module, Android app, CI, local Supabase migration harness; prove both clients call same calculator. 2 Auth/profile/pairing and RLS tests. 3 Home/counter and native widgets. 4 Diary and private media, local draft/sync. 5 Daily questions and concurrency/security tests; seed reviewed catalog. 6 Settings, localization, accessibility, disconnect, reliability. 7 Two-device QA, release build, distribution and privacy checklist. P1 only after P0 gates pass. Each stage outputs docs/STAGE_OUTPUT.md entry with changed files, migrations, commands, results, remaining risks and next stage; no next stage if critical gate fails.

## 12. Definition of Done
Both apps build from clean clone with documented prerequisites; all P0 stories meet acceptance; shared logic genuinely shared; no cross-couple data leaks or premature answer access; widget works offline; diary drafts survive restart; retry doesn't duplicate; no production secrets committed; migrations reproducible; README and architecture docs complete; real device verification recorded. Existing iOS source has not been inspected for this specification; versions, bundle identifiers and migration strategy must be verified by agent. This document is requirements, not implementation.

## References
- https://kotlinlang.org/docs/multiplatform/multiplatform-direct-integration.html
- https://kotlinlang.org/docs/multiplatform/multiplatform-ios-integration-overview.html
- https://developer.apple.com/documentation/widgetkit/
- https://developer.android.com/develop/ui/compose/glance/glance-app-widget
- https://supabase.com/docs/guides/storage/security/access-control
- https://supabase.com/docs/guides/getting-started/quickstarts/kotlin
