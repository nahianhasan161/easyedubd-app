import 'package:easyedubd_app/features/presentation/screens/courses/providers/bundle_provider.dart';
import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:easyedubd_app/core/cache/realtime_cache_invalidator.dart';
import 'package:easyedubd_app/core/config/app_config.dart';
import 'package:easyedubd_app/core/network/connectivity_provider.dart';
import 'package:easyedubd_app/core/network/retry.dart';
import 'package:easyedubd_app/core/services/screen_security_service.dart';
import 'package:easyedubd_app/core/startup/startup_controller.dart';
import 'package:easyedubd_app/core/startup/startup_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:easyedubd_app/core/router/app_router.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/providers/course_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/course_list/providers/course_list_provider.dart';
import 'package:posthog_flutter/posthog_flutter.dart';

class AppLifecycleHandler extends ConsumerStatefulWidget {
  final Widget child;

  const AppLifecycleHandler({super.key, required this.child});

  @override
  ConsumerState<AppLifecycleHandler> createState() =>
      _AppLifecycleHandlerState();
}

class _AppLifecycleHandlerState extends ConsumerState<AppLifecycleHandler>
    with WidgetsBindingObserver {
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  StreamSubscription<void>? _invalidationSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _connectivitySubscription = Connectivity()
        .onConnectivityChanged
        .listen((List<ConnectivityResult> result) {
      final isOffline = result.every((r) => r == ConnectivityResult.none);
      if (isOffline) {
        try {
          Posthog().disable();
        } catch (_) {}
      } else {
        try {
          Posthog().enable();
        } catch (_) {}
        // We just came back online. If the course list is currently in an
        // error state (e.g. from a DNS lookup failure that happened right
        // when the network came up), auto-retry with backoff so the user
        // doesn't have to tap Retry manually.
        _retryIfErrored();
      }
    });

    // React to realtime cache invalidations by re-fetching from Supabase.
    _invalidationSubscription =
        RealtimeCacheInvalidator.invalidations.listen((_) {
      if (!mounted) return;
      _onCacheInvalidated();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connectivitySubscription?.cancel();
    _invalidationSubscription?.cancel();
    super.dispose();
  }

  void _onCacheInvalidated() {
    final isOffline = ref.read(isOfflineProvider);
    if (isOffline) return; // wait until we have connectivity to refresh
    ref.invalidate(enrolledCourseIdsProvider);
    ref.invalidate(activeBundlesProvider);
    ref.invalidate(bundleDetailsProvider);
    ref.read(courseListProvider(false).notifier).loadInitial();
    ref.read(courseListProvider(true).notifier).loadInitial();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    debugPrint("LIFECYCLE: $state");
    if (state != AppLifecycleState.resumed) return;
    debugPrint("RESUMED");
    // Some Android OEMs reset the secure flag once the app is backgrounded,
    // so re-apply screenshot / data-leakage protection on every resume.
    await ScreenSecurityService.reapply();

    // Kick the cache-version poller immediately on resume. It self-skips
    // when offline and is debounced internally, so this is safe.
    unawaited(RealtimeCacheInvalidator.checkNow());

    // If we're offline, don't try to re-verify the device or refetch data -
    // the cache is still valid. Just stay on the current screen.
    final isOffline = ref.read(isOfflineProvider);
    if (isOffline) return;

    // Pick up a raised min_supported_build (force update) and new
    // payment numbers / flags.
    ref.invalidate(appConfigProvider);

    final result = await ref.read(startupProvider.notifier).recheckOnResume();
    debugPrint("INITIALIZE RESULT: $result");
    if (!mounted) return;
    final router = ref.read(appRouterProvider);
    switch (result) {
      case AppStartupState.profileIncomplete:
        if (router.state.uri.path != '/profile-onboarding') {
          router.go('/profile-onboarding');
        }
        break;

      case AppStartupState.authenticated:
        // Nothing to do: `RealtimeCacheInvalidator.checkNow()` above
        // already compares the server cache_version and, if anything
        // changed while we were backgrounded, wipes the cache and emits
        // on `invalidations` → `_onCacheInvalidated` reloads the lists.
        // Reloading here as well raced with that reload (and only read
        // the still-stale cache anyway).
        break;

      case AppStartupState.pendingDevice:
        if (router.state.uri.path != '/device-pending') {
          router.go('/device-pending');
        }

        break;

      case AppStartupState.blockedDevice:
        router.go('/device-blocked');

        break;

      case AppStartupState.unauthenticated:
        // Someone resetting their password leaves the app to read the
        // code in their email; don't throw the form away on return.
        if (router.state.uri.path != '/forgot-password') router.go('/');
        break;

      case AppStartupState.loading:
        break;
    }
  }

  /// If the course list providers are currently in an error state, retry
  /// the fetch with backoff. This handles the case where the user was
  /// offline, turned on the internet, and the first network call failed
  /// transiently (e.g. DNS not yet ready).
  Future<void> _retryIfErrored() async {
    if (!mounted) return;
    final allState = ref.read(courseListProvider(false));
    final myState = ref.read(courseListProvider(true));
    final hasError =
        allState.error != null || myState.error != null;
    if (!hasError) return;

    ref.invalidate(enrolledCourseIdsProvider);
    try {
      await retryTransient(
        () async {
          await ref
              .read(courseListProvider(false).notifier)
              .loadInitial(forceRefresh: true);
          await ref
              .read(courseListProvider(true).notifier)
              .loadInitial(forceRefresh: true);
        },
        maxAttempts: 3,
        initialDelay: const Duration(seconds: 1),
      );
    } catch (_) {
      // The error view will show the error and the user can tap Retry.
    }
  }

  @override
  Widget build(BuildContext context) {
    // The offline banner is rendered inside each screen (e.g. below the
    // filter row / below the AppBar in CourseListScreen) rather than as a
    // global overlay here, so it can be placed contextually and so it does
    // not affect the bottom navigation bar's layout.
    return widget.child;
  }
}
