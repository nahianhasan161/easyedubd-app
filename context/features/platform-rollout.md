# Platform rollout: course-selling, live, offline, anti-piracy (2026-11-19)

The goal is an ed-tech app like Shikho, covering SSC → HSC → Admission → National University: paid courses,
free and paid live classes, offline downloads, and no piracy or account sharing.
**The app is live, so everything here is additive.** Old installed versions keep working until the force update is raised.

## Research findings that shaped the design
- **YouTube can't be downloaded offline.** YouTube's developer policy forbids offline download outside Premium.
  It also forbids blocking or changing the standard player controls, which `SecureYoutubePlayer` already does,
  so YouTube may block our embeds. Paid lessons therefore move to **VdoCipher** (Widevine DRM). It has an
  official Flutter SDK `vdocipher_flutter`, offline download on Android/iOS with an expiring licence (`rentalDuration`),
  a user-based watermark (`annotate`), and it blocks rooted / ADB-debugging devices.
- **The OTP must come from a server.** VdoCipher's API secret can't ship in the app, so the `vdocipher-otp` Edge Function issues it.
- **Payments:** the user chose manual bKash/Nagad for now (Send Money + TrxID, then admin approval). A gateway
  (SSLCommerz, or bKash tokenized) would also need an Edge Function, because SSLCommerz requires server-side calls.
- **Live:** an unlisted YouTube Live is played in the secure player. It's free; Agora/100ms cost about $4–6 per 1k participant-minutes.
- **Account sharing:** Supabase's built-in "single session" setting (Pro) only applies when the JWT expires, so the app
  enforces its own limit with `claim_playback` / `playback_heartbeat`.

## What was built (uncommitted, branch `local-dev`)
| Area | Server (0011 / edge fn) | App |
|---|---|---|
| Force update | `app_config.min_supported_build` | `core/config/app_config.dart`, `/update-required`, router redirect |
| Levels | `academic_level` (seeded), `course.level_id` | `screens/levels/`, dashboard "Browse by class", admin course picker |
| DRM video | `lesson.video_provider/allow_download/is_free_preview`, `lesson_media` (admin-only), `can_access_lesson`, `is_device_approved` | `core/video/drm_playback_repository.dart`, `pages/drm_lesson_player.dart`, `/drm-lesson` |
| Offline | `lesson_download` audit, `offline_rental_days` | `core/downloads/offline_downloads.dart`, `/downloads`, purge on logout |
| Live classes | `live_class`, `live_class_media` (admin-only), `get_live_class_stream` | `screens/live_stream/`, `/live`, `/live/:id`, admin `/admin/live-classes` |
| Payments | `payment_request`, `approve_/reject_payment_request` (creates enrollment) | `screens/payments/`, `/checkout`, `/payments`, admin `/admin/payments` |
| Devices | `verify_device` (same signature): 1 mobile + 1 desktop auto-approved, more need admin; reinstall on the same hardware inherits approval/revocation | none |
| One device plays | `active_playback`, `claim_playback`, `playback_heartbeat` | `core/security/playback_guard.dart` in all three players |
| Watermark | VdoCipher `annotate` (phone + email) | `shared/widgets/user_watermark.dart` over every player |

Android: `MainActivity` → `FlutterFragmentActivity`, AppCompat themes, `minSdk ≥ 24`, foreground-service permissions (VdoCipher requirements).
Desktop: VdoCipher has no desktop SDK, so DRM lessons use VdoCipher's web player in a WebView (**untested on Windows**;
WebView2 may lack Widevine, so test it before uploading DRM-only lessons for PC users). Desktop has no downloads.

## Rollout order (do not skip)
1. **Review + apply `0011_platform_foundation.sql`** in the SQL editor. Safe for old clients. Then fill in `app_config`:
   `payment_methods` numbers, `support_whatsapp`.
2. **VdoCipher account** → `supabase secrets set VDOCIPHER_API_SECRET=...` → `supabase functions deploy vdocipher-otp`.
3. Bump `version:` (e.g. `1.1.0+15`), release via `dev` (Play alpha), test on a real Android phone: DRM play,
   download → airplane mode → play, second phone gets "pending", phone + PC playing at once → one stops, checkout → admin approve → unlock.
4. After the new build reaches most users, set `app_config.min_supported_build` to that build number. Older apps get the update screen.
5. Only then move paid lessons from YouTube to VdoCipher (admin lesson form → "VdoCipher"). The legacy `videoId` is left empty,
   so even an old client can't read a paid id.
6. Optional hardening, later and with approval: once no build below the minimum is used, empty the remaining paid YouTube
   `videoId`s. That's a value change, so it needs the user's go-ahead.

## Known limits / next steps
- Paid **YouTube** lessons still expose `videoId` through `chapter(*, lesson(*))`. The fix is step 5 (move to DRM), not RLS
  (RLS would break old clients).
- No push notifications for live-class reminders yet (needs FCM + a dependency).
- Exams/MCQ (`screens/exam/` is empty), notes/PDFs, and a payment gateway are not built.
- Course price on the course screen still uses the existing hard-coded `price * 0.8` "offer". Checkout charges the
  same amount. Confirm this is intended (promotions exist in `effectivePrice`).
