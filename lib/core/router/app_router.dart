import 'package:easyedubd_app/core/providers/router_provider.dart';
import 'package:easyedubd_app/core/providers/supabase_provider.dart';
import 'package:easyedubd_app/core/startup/startup_controller.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/course_list/course_list_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/promotion_management_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/promotion_course_assignment_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/course_details_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/bundle_details_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/lesson_player.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/lesson_coming_soon_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/dashboard/dashboard_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/device_status/device_blocked_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/device_status/device_pending_screen.dart';

import 'package:easyedubd_app/features/presentation/screens/login/forgot_password_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/login/login_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/onboarding/onboarding_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/onboarding/onboarding_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/onboarding/missing_profile_onboarding_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/profile.dart';
import 'package:easyedubd_app/features/presentation/screens/profile/profile_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/profile/profile_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/user_devices_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/user_management_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/course_management_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/user_detail_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/course_enrollment_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/chapter_management_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/bundle_management_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/lesson_management_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/splash/splash_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/settings/security_test_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/settings/notifications_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/settings/contact_screen.dart';

import 'package:easyedubd_app/core/config/app_config.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/live_class_management_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/payment_requests_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/public_lessons_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/drm_lesson_player.dart';
import 'package:easyedubd_app/features/presentation/screens/downloads/downloads_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/levels/level_courses_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/live_stream/live_class.dart';
import 'package:easyedubd_app/features/presentation/screens/live_stream/live_classes_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/payments/checkout_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/payments/my_payments_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/update/update_required_screen.dart';
import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:easyedubd_app/core/startup/startup_provider.dart';
import 'package:posthog_flutter/posthog_flutter.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  debugPrint("🔥 NEW GOROUTER CREATED");
  final listenable = ref.watch(authListenable);

  final supabase = ref.read(supabaseProvider);

  // Must be the same instance screens subscribe to (routeObserverProvider),
  // otherwise RouteAware.didPopNext never fires.
  final routeObserver = ref.read(routeObserverProvider);

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: listenable,
    redirect: (context, state) {
      final startupState = ref.read(startupProvider);
      debugPrint(
        'REDIRECT: location=${state.matchedLocation}, '
        'startup=${startupState.value}',
      );
      // Diagnostic screen is reachable at any auth state for testing.
      if (state.matchedLocation == '/security-test') return null;

      // Builds below app_config.min_supported_build can't be used.
      final mustUpdate = ref.read(forceUpdateProvider).value == true;
      if (mustUpdate) {
        return state.matchedLocation == '/update-required'
            ? null
            : '/update-required';
      }
      if (state.matchedLocation == '/update-required') return '/splash';

      final session = supabase.auth.currentSession;

      // Enforce admin-only access to /admin/* routes. While the UI menus
      // already hide these entries, this guard prevents a non-admin from
      // reaching them via deep links. Only acts once the profile is loaded
      // to avoid bouncing admins during the initial load.
      if (state.matchedLocation.startsWith('/admin')) {
        final profileState = ref.read(currentProfileProvider);
        // While the profile is still loading we can't tell yet, so let the
        // navigation through; `authListenable` re-runs this redirect when
        // the profile resolves and a non-admin is bounced then. (Admin data
        // itself is protected by RLS, so the brief window is harmless.)
        if (profileState.hasValue || profileState.hasError) {
          final isAdmin =
              profileState.value?.role?.toLowerCase() == 'admin';
          if (!isAdmin) return '/dashboard';
        }
      }

      // Diagnostic / utility screens that should remain reachable even when
      // the device is pending or blocked.
      final publicRoutes = {'/security-test', '/notifications', '/contact'};

      // Startup drives the auth/device decision. It reads the (persisted)
      // session itself, so we rely on it instead of reading currentSession
      // directly here — that avoids a brief window on cold start where the
      // session hasn't finished restoring and the login screen flashes.
      //
      // While startup is still resolving (loading, or no value yet), keep the
      // user on /splash regardless of the target location so the login screen
      // never flashes. `value == null` covers the very first frames before the
      // AsyncNotifier has produced any data.
      if (startupState.isLoading || !startupState.hasValue) {
        if (state.matchedLocation == '/dashboard') return null;
        return state.matchedLocation == '/splash' ? null : '/splash';
      }

      // If startup failed, fall back to the login screen rather than getting
      // stuck on the splash spinner.
      if (startupState.hasError) {
        return state.matchedLocation != '/' ? '/' : null;
      }

      final status = startupState.value!;

      // If startup resolved to unauthenticated, run the onboarding/login flow.
      if (status == AppStartupState.unauthenticated || session == null) {
        final onboarding = ref.read(onboardingCompletedProvider);

        return onboarding.when(
          // Still reading onboarding flag: wait on splash, don't flash login.
          loading: () => state.matchedLocation == '/splash' ? null : '/splash',
          error: (_, _) => state.matchedLocation != '/' ? '/' : null,
          data: (done) {
            if (!done) {
              return state.matchedLocation == '/onboarding'
                  ? null
                  : '/onboarding';
            }
            if (state.matchedLocation == '/forgot-password') return null;
            return state.matchedLocation != '/' ? '/' : null;
          },
        );
      }

      switch (status) {
        case AppStartupState.profileIncomplete:
          final profileState = ref.read(currentProfileProvider);
          if (!profileState.isLoading && profileState.value != null && ref.read(profileCompleteProvider)) {
            if (state.matchedLocation == '/dashboard') return null;
            if (state.matchedLocation == '/profile') return null;
            return '/dashboard';
          }
          if (state.matchedLocation == '/profile-onboarding') return null;
          if (state.matchedLocation == '/dashboard') return null;
          if (state.matchedLocation == '/profile') return null;
          return '/profile-onboarding';

        case AppStartupState.authenticated:
          final publicAuthRoutes = {
            '/',
            '/splash',
            '/onboarding',
            '/profile-onboarding',
            '/forgot-password',
          };

          if (publicAuthRoutes.contains(state.matchedLocation)) {
            return '/dashboard';
          }

          return null;

        case AppStartupState.pendingDevice:
          if (publicRoutes.contains(state.matchedLocation) ||
              state.matchedLocation == '/device-pending') {
            return null;
          }
          return '/device-pending';

        case AppStartupState.blockedDevice:
          if (publicRoutes.contains(state.matchedLocation) ||
              state.matchedLocation == '/device-blocked') {
            return null;
          }
          return '/device-blocked';

        case AppStartupState.unauthenticated:
          // Handled above.
          return '/';

        case AppStartupState.loading:
          return '/splash';
      }
    },
    observers: [PosthogObserver(), routeObserver],
    routes: [
      GoRoute(
        name: 'splash',
        path: '/splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(path: '/', builder: (context, state) => const LoginScreen()),

      GoRoute(
        name: 'forgot-password',
        path: '/forgot-password',
        builder: (context, state) => ForgotPasswordScreen(
          initialEmail: state.extra is String ? state.extra as String : '',
        ),
      ),

      /// Pending device approval
      GoRoute(
        name: 'device-pending',
        path: '/device-pending',

        builder: (_, _) => const DevicePendingScreen(),
      ),

      /// Blocked device
      GoRoute(
        path: '/device-blocked',

        builder: (_, _) => const DeviceBlockedScreen(),
      ),
      GoRoute(
        name: 'dashboard',
        path: '/dashboard',

        builder: (context, state) => const DashboardScreen(),
      ),

      GoRoute(
        name: 'courses',
        path: '/courses',

        builder: (context, state) => const CourseListScreen(),
      ),

      // ✅ Course details
      GoRoute(
        name: 'course-details',
        path: '/course/:courseId',

        builder: (context, state) {
          final courseId = int.parse(state.pathParameters['courseId']!);

          return CourseDetailsScreen(courseId: courseId);
        },
      ),

      GoRoute(
        name: 'bundle-details',
        path: '/bundle/:bundleId',
        builder: (context, state) {
          final bundleId = int.parse(state.pathParameters['bundleId']!);
          return BundleDetailsScreen(bundleId: bundleId);
        },
      ),

      // ✅ Lesson player (IMPORTANT FIXED DESIGN)
      GoRoute(
        name: 'lesson-player',
        path: '/lesson/:videoId',

        builder: (context, state) {
          final videoId = state.pathParameters['videoId'] ?? '';
          final extra = state.extra;
          if (extra is LessonPlayerArgs) {
            return LessonPlayer(
              videoId: videoId,
              title: extra.title,
              courseId: extra.courseId,
              chapterId: extra.chapterId,
              chapterTitle: extra.chapterTitle,
              lessonId: extra.lessonId,
              lessonsInChapter: extra.lessonsInChapter,
              allChapters: extra.allChapters,
              previousChapter: extra.previousChapter,
              nextChapter: extra.nextChapter,
              startAt: extra.startAt,
              hasFullAccess: extra.hasFullAccess,
            );
          }
          final title = extra as String?;
          return LessonPlayer(videoId: videoId, title: title ?? '');
        },
      ),

      // ✅ Lesson coming soon (no video available)
      GoRoute(
        name: 'lesson-coming-soon',
        path: '/lesson',

        builder: (context, state) {
          // The "extra" can be either a plain String title (when called
          // from inside the player) or a full LessonPlayerArgs (when
          // called from the course details screen). Handle both so the
          // cast doesn't blow up.
          final extra = state.extra;
          String title;
          if (extra is LessonPlayerArgs) {
            title = extra.title;
          } else if (extra is String) {
            title = extra;
          } else {
            title = '';
          }
          return LessonComingSoonScreen(title: title);
        },
      ),

      GoRoute(
        name: 'update-required',
        path: '/update-required',
        builder: (context, state) => const UpdateRequiredScreen(),
      ),

      // DRM (VdoCipher) lesson, streaming or downloaded.
      GoRoute(
        name: 'drm-lesson',
        path: '/drm-lesson',
        redirect: (context, state) =>
            state.extra is DrmLessonArgs ? null : '/dashboard',
        builder: (context, state) =>
            DrmLessonPlayer(args: state.extra as DrmLessonArgs),
      ),

      GoRoute(
        name: 'downloads',
        path: '/downloads',
        builder: (context, state) => const DownloadsScreen(),
      ),

      GoRoute(
        name: 'live-classes',
        path: '/live',
        builder: (context, state) => const LiveClassesScreen(),
      ),

      GoRoute(
        name: 'live-class',
        path: '/live/:liveClassId',
        builder: (context, state) => LiveClassPlayerScreen(
          liveClassId: int.parse(state.pathParameters['liveClassId']!),
          liveClass: state.extra is LiveClass ? state.extra as LiveClass : null,
        ),
      ),

      GoRoute(
        name: 'level-courses',
        path: '/level/:levelId',
        builder: (context, state) => LevelCoursesScreen(
          levelId: int.parse(state.pathParameters['levelId']!),
          title: state.extra as String?,
        ),
      ),

      GoRoute(
        name: 'checkout',
        path: '/checkout',
        redirect: (context, state) =>
            state.extra is CheckoutArgs ? null : '/dashboard',
        builder: (context, state) =>
            CheckoutScreen(args: state.extra as CheckoutArgs),
      ),

      GoRoute(
        name: 'my-payments',
        path: '/payments',
        builder: (context, state) => const MyPaymentsScreen(),
      ),

      GoRoute(
        name: 'admin-payments',
        path: '/admin/payments',
        builder: (context, state) => const AdminPaymentRequestsScreen(),
      ),

      GoRoute(
        name: 'admin-live-classes',
        path: '/admin/live-classes',
        builder: (context, state) => const AdminLiveClassManagementScreen(),
      ),

      GoRoute(
        name: 'admin-public-lessons',
        path: '/admin/public-lessons',
        builder: (context, state) => const PublicLessonsScreen(),
      ),

      GoRoute(
        name: 'profile',
        path: '/profile',

        builder: (context, state) => const ProfileScreen(),
      ),

      GoRoute(
        name: 'user-management',
        path: '/admin/users',

        builder: (context, state) => const UserManagementScreen(),
      ),

      GoRoute(
        name: 'user-detail',
        path: '/admin/users/:userId',
        builder: (context, state) {
          final userId = state.pathParameters['userId']!;
          final profile = state.extra as Profile?;
          final userName = profile?.fullName ?? 'User';

          return UserDetailScreen(
            userId: userId,
            userName: userName,
            profile: profile,
          );
        },
      ),

      GoRoute(
        name: 'user-devices',
        path: '/admin/users/:userId/devices',

        builder: (context, state) {
          final userId = state.pathParameters['userId']!;
          final userName = state.extra as String? ?? 'User';

          return UserDevicesScreen(userId: userId, userName: userName);
        },
      ),

      GoRoute(
        name: 'course-enrollment',
        path: '/admin/courses',
        builder: (context, state) => const CourseEnrollmentScreen(courseId: 0, courseTitle: ''),
      ),

      GoRoute(
        name: 'course-enrollments',
        path: '/admin/courses/:courseId/enrollments',
        builder: (context, state) {
          final courseId = int.parse(state.pathParameters['courseId']!);
          final courseTitle = state.extra as String? ?? 'Course';

          return CourseEnrollmentScreen(
            courseId: courseId,
            courseTitle: courseTitle,
          );
        },
      ),

      GoRoute(
        name: 'admin-course-management',
        path: '/admin/course-management',
        builder: (context, state) => const AdminCourseManagementScreen(),
      ),

      GoRoute(
        name: 'promotion-management',
        path: '/admin/promotions',
        builder: (context, state) => const PromotionManagementScreen(),
      ),

      GoRoute(
        name: 'promotion-course-assignment',
        path: '/admin/promotions/:promotionId/courses',
        builder: (context, state) {
          final promotionId = int.parse(state.pathParameters['promotionId']!);
          final promotionName = state.extra as String? ?? 'Promotion';

          return PromotionCourseAssignmentScreen(
            promotionId: promotionId,
            promotionName: promotionName,
          );
        },
      ),

      GoRoute(
        name: 'admin-bundles',
        path: '/admin/bundles',
        builder: (context, state) => const AdminBundleManagementScreen(),
      ),

      GoRoute(
        name: 'admin-bundle-courses',
        path: '/admin/bundles/:bundleId/courses',
        builder: (context, state) {
          final bundleId = int.parse(state.pathParameters['bundleId']!);
          final bundleTitle = state.extra as String? ?? 'Bundle';
          return AdminBundleCoursesScreen(
            bundleId: bundleId,
            bundleTitle: bundleTitle,
          );
        },
      ),

      GoRoute(
        name: 'admin-chapters',
        path: '/admin/courses/:courseId/chapters',
        builder: (context, state) {
          final courseId = int.parse(state.pathParameters['courseId']!);
          final courseTitle = state.extra as String? ?? 'Course';

          return AdminChapterManagementScreen(
            courseId: courseId,
            courseTitle: courseTitle,
          );
        },
      ),

      GoRoute(
        name: 'admin-lessons',
        path: '/admin/courses/:courseId/chapters/:chapterId/lessons',
        builder: (context, state) {
          final courseId = int.parse(state.pathParameters['courseId']!);
          final chapterId = int.parse(state.pathParameters['chapterId']!);
          final chapterTitle = state.extra as String? ?? 'Chapter';

          return AdminLessonManagementScreen(
            courseId: courseId,
            chapterId: chapterId,
            chapterTitle: chapterTitle,
            openLessonId:
                int.tryParse(state.uri.queryParameters['lesson'] ?? ''),
          );
        },
      ),

      GoRoute(
        name: 'onboarding',
        path: '/onboarding',

        builder: (context, state) => const OnboardingScreen(),
      ),

      GoRoute(
        name: 'profile-onboarding',
        path: '/profile-onboarding',

        builder: (context, state) => const MissingProfileOnboardingScreen(),
      ),

      GoRoute(
        name: 'security-test',
        path: '/security-test',
        builder: (context, state) => const SecurityTestScreen(),
      ),

      GoRoute(
        name: 'notifications',
        path: '/notifications',
        builder: (context, state) => const NotificationsScreen(),
      ),

      GoRoute(
        name: 'contact',
        path: '/contact',
        builder: (context, state) => const ContactScreen(),
      ),
    ],
  );
});

final routeObserverProvider = Provider<RouteObserver<PageRoute<dynamic>>>((ref) {
  return RouteObserver<PageRoute<dynamic>>();
});
