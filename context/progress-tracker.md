# Progress Tracker

Update after every meaningful change. Newest notes on top.

## Current Phase
Stabilisation on branch `dev`: fixing cache freshness and admin-update bugs after the dashboard, offline mode, and search work.
App version `1.0.0+14`.

## Current Goal
Make cached content refresh reliably after admin edits, and make lesson completion per user, without breaking
startup or resume. Known bugs are still open (the user deferred fixing them, 2026-11-19).

## Completed (from git history)
- Auth: email + Google sign-in; onboarding + missing-profile onboarding (`723c9ce`, `5ecd86b`)
- Device fingerprint + approval, unsupported-device fix (`82dcbde`)
- Admin: users, devices, course enrollment (`37cc8dc`), course/chapter/lesson management, promotions (`c4d3d39`)
- Lesson progress UI (`c6ad8e2`), course loading optimisation (`2cb0288`), pagination fix (`51faac0`)
- Offline mode via Hive (`ecacaed`), search (`964caeb`), dashboard (`5190bb3`)
- Cache refresh on open, resume, tab change, and pull (`6c04005`), admin update bug fix (`9209ab7`)
- PostHog tracking (`1c2fa0a`), Windows release build, 32-bit ABI filter (`0685edf`)
- CI: main Play upload gated behind manual run; other branches auto-upload to internal (`14b1800`)

## In Progress (uncommitted, per `git status` on 2026-11-19)
- New: `supabase/migrations/0008_cache_version_mechanism.sql`, `0009_lesson_progress.sql`.
  **Unknown whether they've been applied to the live DB** (ask). `0010_bundles_and_watch_state.sql` is **not applied**.
- New: `lib/core/progress/lesson_progress.dart` (`LessonProgressRepository`, `completedLessonIdsProvider`)
- New tests: `test/cache_version_e2e_test.dart`, `test/cache_version_migration_test.dart`
- Modified (16 files, +214/−108): `main.dart`, `cache_service.dart`, `device_service.dart`, `auth_provider.dart`,
  `router_provider.dart`, `app_router.dart`, `app_lifecycle_handler.dart`, `startup_controller.dart` (`recheckOnResume`),
  `course.dart`, `courses/providers/course_provider.dart`, `course_details_screen.dart`, `course_list_provider.dart`,
  `course_list/repository/course_repository.dart`, `lesson_player.dart`, `course_card.dart`, `dashboard_tab_screen.dart`

## Known Bugs (deferred, not fixing now)
- Details TBD (ask). The user said "some bugs exist". The commit history points at:
  - Cache not invalidated by new data / stale lists after admin edits (`ecacaed`, `5190bb3`)
  - Admin update bugs (`5190bb3`, partly fixed in `9209ab7`)
- Observation: tab change doesn't call `RealtimeCacheInvalidator.checkNow()`; start, resume and pull-to-refresh do
  (see `features/cache-invalidation.md`).

## Next Up
0. Platform rollout steps 1–5 in `context/features/platform-rollout.md` (apply 0011, deploy edge fn, release, raise min build, move paid lessons to VdoCipher).
1. Get the bug list from the user, then reproduce each one.
2. Confirm 0008/0009 are applied, run `flutter analyze` + `flutter test`, then commit the uncommitted work.
3. TBD (ask): roadmap items (exam, live stream placeholders exist).

## Open Questions
- Which bugs exactly, and in what priority order?
- Are migrations 0008/0009 applied on the live Supabase project?
- Product goals, success metrics, and payment flow (enrollments are manual by admin today).
- Exam / live stream: planned, and when?
- iOS / web releases planned? Dark mode? Bangla localisation?
- Roles beyond admin/student?
- `.env` is tracked in git and bundled in the app. Intended? (OK for the publishable key; must never hold service-role keys.)
- Should video access also be protected server-side? (Yes, recommended: paid `video_id`s are readable by all users today. See session notes.)

## Architecture Decisions
- **2026-11 (0008):** server `cache_version` counter + statement triggers. Clients check on start/resume and wipe Hive
  when it changes. Why: content changes rarely, and idle users should make no background calls.
- **2026-11 (0009):** per-user `lesson_progress` (lesson_id as text, no FK). Why: `lesson."isComplete"` was shared
  across all students and bumped the cache for everyone.
- **2026-11:** `recheckOnResume()` never sets loading. Why: loading → router → `/splash` kicked users out of the lesson player.
- **Earlier:** device approval via a SECURITY DEFINER `verify_device` RPC; admin checks via `is_admin()` to avoid RLS recursion.

## Session Notes
- **2026-12-31 (phase 1 fixes, branch `local-dev`, uncommitted, not released):** plan in `AI Edit/EEB/app-redesign/PHASES.md`.
  - Live, downloads and payments are hidden until `app_config` has `feature_live` / `feature_downloads` / `feature_payments` = true
    (payments also need a number). Missing table = hidden. Admin screens for them show once 0011 is applied (`platformReady`).
    `0011` (still unapplied) now seeds these flags as false. Until then Enroll opens WhatsApp, like the released app.
  - Forgot password: `/forgot-password`, email code + new password. **Before release:** the Supabase "Reset password" template must
    contain `{{ .Token }}`, and custom SMTP must be set (the built-in sender is limited). Not tested with a real email.
  - Profile → "Delete my account" opens a WhatsApp request; nothing is deleted by the app.
  - Pull-to-refresh now calls `refreshFromServer`: version check + forced enrollment fetch. Before, it re-read the cached enrollments.
  - "Check Again" on the device screen no longer goes through `/splash`. Admin student page has paging for devices and enrollments.
  - Bell icon removed from the dashboard until notifications exist.
  - Lesson player: the seek bar's Slider had no height, so it filled the whole video; the line sat in the middle and tapping
    pause did a seek. Now 40 px high, with tests. Only in the new player (`15b9182`), never released.
  - Paused video keeps its picture (students copy the board); controls fade after 3 s, a tap brings them back.
  - Moving phone/email watermark removed from every player and from `vdocipher-otp` (user's decision). Don't add it back.
  - Debug builds allow screenshots (user's request, for checking); release builds always block them.
  - **Public YouTube lessons open for everyone** (2026-12-31, server part live, app part unreleased): migrations `0012` (columns, state) and `0013`
    (daily job, needs the project ref), edge function `youtube-public-sync` (needs `YOUTUBE_API_KEY`, deploy with
    `--no-verify-jwt`), admin page `/admin/public-lessons`. Off until an admin has seen the list and switches it on.
    `Lesson.isOpenToAll` is the one check; `LessonPlayer.hasFullAccess` stops a free lesson leading into locked ones.
    Rules test: `node --test supabase/functions/youtube-public-sync/logic.test.ts`. First live check: 202 public, 3 with a public copy, 30 not found. `0013` (daily) not applied.
    Students who haven't bought a course see what is free (`widgets/free_lessons.dart`). Admin list rows open the videos or the lesson form.
  - `0014` (students read and edit only their own profile and enrollments; only admins change `role`) applied on live 2026-12-31, all 11 checks passed.
  - Play refused the first production upload (2026-12-30): undeclared foreground service permission. The three download permissions are out of `AndroidManifest.xml`; put them back and declare them in Play Console **before** switching on `feature_downloads`.
  - Failed sign-in left the buttons on "Signing in..." until a restart (2026-12-31): the Riverpod observer invalidated the provider and `late final` fields in `build()` threw forever. Use getters in notifiers, never `late final` set in `build()`. Build 29978316 (published on Play 2026-12-31) still has it; the fix needs a new release.
  - R8 (Play wants it by Feb 2027) is on branch `r8-optimize`: 80% of classes renamed, main screens and playback checked on the emulator; Google sign-in still needs a real account.
  - "Forgot password?" is hidden until `feature_password_reset` is on in `app_config` (user's decision, 2026-12-31).
  - `0012` column names checked against the live schema in the backup.
  - **Before raising `min_supported_build`:** Android builds are numbered in the millions, Windows is 14, and both read the
    same value, so Windows users would be locked out. Split it first.
  - Untouched, need the user's decision: `price * 0.8`, expired enrollments still give access.
- **2026-11-19 (platform foundation, branch `local-dev`, uncommitted):** this session researched Shikho-style features,
  YouTube policy, VdoCipher, BD payments and session limits, then built levels, DRM lessons + offline downloads, free and paid
  live classes, manual bKash/Nagad checkout + admin approval, force update, 1 phone + 1 PC device policy, one-device
  playback and a moving watermark. Full list + **rollout order**: `context/features/platform-rollout.md`.
  - Migration `0011_platform_foundation.sql` (additive; **not applied**) + edge function `supabase/functions/vdocipher-otp`
    (**not deployed**; needs `VDOCIPHER_API_SECRET`).
  - New dep `vdocipher_flutter ^2.8.6` (user chose VdoCipher). Android: FlutterFragmentActivity, AppCompat theme, minSdk 24.
  - 136/136 tests pass (12 new in `test/platform_foundation_test.dart`); `lib/` has no analyzer errors or warnings.
  - Not run on a device yet. Windows DRM (VdoCipher web player in WebView2) is untested.
- **2026-11-19 (bundles + continue watching, branch `local-dev`, uncommitted):** 124/124 tests pass, analyzer unchanged (29 pre-existing).
  - **New migration `0010_bundles_and_watch_state.sql`, NOT applied.** Adds `bundle.price`, RLS on `bundle`/`bundle_courses`
    (read all, admin write), and the `lesson_watch_state` table. Without it: bundle prices can't be saved (admin gets a
    warning, the rest saves), and watch positions stay on the device only.
  - Student: dashboard "Course Bundles" row (`courses/widgets/bundle_card.dart`), `/bundle/:id` details page with WhatsApp
    enroll (`pages/bundle_details_screen.dart`, PostHog `bundle_enroll_button_clicked`), "Also in bundle" on course details.
    Bundle access still comes from `EnrollmentRepository` (bundle enrollments → bundle_courses → course ids).
  - Admin: drawer → Bundles (`admin/bundle_management_screen.dart`): create/edit/hide/delete (delete refused while students
    are enrolled), add/remove courses. User detail → Enroll → "Add to Bundle"; enrollment rows show the bundle title.
  - Continue watching: `core/progress/watch_history.dart` (`watchHistoryProvider`). The player saves position locally every 10s,
    syncs on pause/end/lesson switch/exit and every 30s. Any lesson reopens at its saved spot. Dashboard row
    (`dashboard/widgets/continue_watching_section.dart`): one card per course, finished lesson → next lesson with a video.
  - Not run on a device. Noticed, not changed: `EnrollmentRepository` ignores `expires_at`, so expired enrollments
    (course or bundle) still grant access although the admin UI shows "Expired".
- **2026-11-19 (desktop player + anti-piracy, branch `local-dev`, uncommitted):** 113/113 tests pass, no new analyzer warnings.
  - Replaced `youtube_player_flutter` with `lib/shared/widgets/secure_youtube_player.dart` (on `flutter_inappwebview`, now a direct dep).
    Cause of the Windows failure: WebView2 ignores `initialData.baseUrl`, so the page had an `about:blank` origin and YouTube
    rejected the embed (error 152/153). Windows now serves the page from a 127.0.0.1 server. Also on Windows, an unhandled
    popup ("Watch on YouTube") loaded inside the player. Now blocked by a sandboxed iframe, `onCreateWindow`,
    `shouldOverrideUrlLoading` and Android `regexToCancelSubFramesLoading`. Inspector off, controls are Flutter-only,
    YouTube UI covered when not playing.
  - Verified on macOS (ad-hoc build) for both loading modes: plays, pause/seek/speed work, top and iframe redirects to
    youtube.com are blocked, `window.open` returns null, fullscreen keeps the same webview, `load()` switches video.
    **Windows not run** (no machine here). Needs a test on real Windows.
  - Desktop screenshot/recording block (`screen_protector` is mobile-only): macOS `sharingType = .none`, Windows
    `WDA_EXCLUDEFROMCAPTURE`, on from the first frame.
  - `LessonPlayer`: invalid video id crashed (`late` controller). Fullscreen now works on desktop (in-window), with back/Esc to exit.
  - `logout()` threw on Windows (and potentially for email users) before Supabase sign-out. Now always signs out.
    Google button hidden on Windows (no plugin). macOS got the Google URL scheme.
  - macOS fingerprint no longer includes the OS version (updates forced re-approval). macOS never shipped, so this is safe.
  - macOS signing: `DEVELOPMENT_TEAM = CD4R968297` added. **The Xcode Apple ID login is expired**, so re-login in Xcode → Settings → Accounts
    before `flutter run -d macos` works.
  - Removed dead `/youtubeplayer` route.
  - **Open, server side:** student queries select `chapter(*, lesson(*))`, so every paid `video_id` reaches every
    user and is cached in Hive. Needs an RLS/RPC change (not done; needs a migration on the live DB).
- **2026-11-19 (bug pass, branch `local-dev`, uncommitted):** `flutter test` went from 6 failing (one hung 10 min) to
  106/106 passing in ~3s. `lib/` has no analyzer warnings. Fixes:
  - Router built its own `RouteObserver`, separate from the one in `routeObserverProvider`, so `CourseListScreen.didPopNext` never fired.
  - `CourseListScreen.dispose` used `ref.read`, which throws in Riverpod 3. The observer is now cached in a field.
  - The `lesson_progress` upsert is now `ignoreDuplicates` (there's no UPDATE policy, so DO UPDATE was rejected by RLS on re-complete).
  - Admin "Add to Course" dialog: `enrollingId` was reset on every rebuild, so there was no spinner and a double tap could enroll twice.
  - Onboarding uses the computed `departmentValue`, so an empty value keeps the existing department.
  - `resolveAvatarUrl` is safe without Supabase init. Stale admin tests updated (confirm dialog, avatar finder, refresh deadlock).
- **2026-11-19:** Branch flow `local-dev` (no Play) → `dev` (Play alpha) → `main` (production, manual upload).
  Commit `d6d200e` (workflows only). Not pushed yet.
- **2026-11-19:** Created `CLAUDE.md` + `context/` docs. No code changes. Bugs left for later at the user's request.
