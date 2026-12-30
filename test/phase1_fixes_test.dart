import 'package:easyedubd_app/core/config/app_config.dart';
import 'package:easyedubd_app/core/services/support_contact.dart';
import 'package:easyedubd_app/core/network/connectivity_provider.dart';
import 'package:easyedubd_app/core/startup/startup_controller.dart';
import 'package:easyedubd_app/core/startup/startup_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/user_detail_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/user_device.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/user_repository.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/providers/course_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/course_list/repository/enrollment_repository.dart';
import 'package:easyedubd_app/features/presentation/screens/device_status/device_pending_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/login/forgot_password_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/login/login_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/login/password_reset_repository.dart';
import 'package:easyedubd_app/features/presentation/screens/profile/profile_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final _client = SupabaseClient('https://x.supabase.co', 'k')
  ..auth.stopAutoRefresh();

class _FakeReset extends PasswordResetRepository {
  _FakeReset() : super(_client);
  final calls = <String>[];
  Object? verifyError;
  Object? saveError;

  @override
  Future<void> sendCode(String email) async => calls.add('send $email');
  @override
  Future<void> verifyCode(String email, String code) async {
    calls.add('verify $email $code');
    if (verifyError != null) throw verifyError!;
  }

  @override
  Future<void> setPassword(String password) async {
    calls.add('save');
    if (saveError != null) throw saveError!;
  }

  @override
  Future<void> cancel() async => calls.add('cancel');
}

class _FakeStartup extends StartupController {
  _FakeStartup(this.next);
  AppStartupState next;
  int initialized = 0;
  @override
  Future<AppStartupState> build() async => AppStartupState.pendingDevice;
  @override
  Future<AppStartupState> initialize() async {
    initialized++;
    return next;
  }

  @override
  Future<AppStartupState> recheckOnResume() async => next;
}

class _FakeEnrollments extends EnrollmentRepository {
  _FakeEnrollments() : super(_client);
  bool forced = false;
  @override
  Future<Set<int>> getEnrolledCourseIds({bool forceRefresh = false}) async {
    if (forceRefresh) forced = true;
    return forced ? {1, 2} : {1};
  }
}

class _FakeUsers extends UserRepository {
  _FakeUsers() : super(_client);
  @override
  Future<PaginatedDevices> getUserDevices(
    String userId, {
    required int page,
    int pageSize = 15,
  }) async {
    final n = page == 1 ? 15 : 2;
    return PaginatedDevices(
      items: [
        for (var i = 0; i < n; i++)
          UserDevice(
            id: 'p$page-$i',
            userId: userId,
            installationId: 'install-$page-$i',
            platform: 'android',
            deviceName: 'Phone p$page n$i',
            approved: true,
            firstSeenAt: DateTime(2026),
            lastSeenAt: DateTime(2026),
            createdAt: DateTime(2026),
          ),
      ],
      total: 17,
      page: page,
      pageSize: pageSize,
    );
  }
}

void main() {
  group('feature switches', () {
    test('everything is hidden before migration 0011', () {
      const c = AppConfig.defaults;
      expect(
        [c.liveEnabled, c.downloadsEnabled, c.paymentsEnabled, c.platformReady],
        everyElement(isFalse),
      );
    });

    test('the migration alone shows nothing to students', () {
      final c = AppConfig.fromMap({'min_supported_build': 0});
      expect(c.platformReady, isTrue);
      expect(c.liveEnabled || c.downloadsEnabled || c.paymentsEnabled, isFalse);
    });

    test('payments also need a number to send money to', () {
      expect(AppConfig.fromMap({'feature_payments': true}).paymentsEnabled,
          isFalse);
      final c = AppConfig.fromMap({
        'feature_payments': true,
        'payment_methods': [
          {'id': 'bkash', 'name': 'bKash', 'number': '017'},
        ],
      });
      expect(c.paymentsEnabled, isTrue);
    });
  });

  test('WhatsApp link keeps only digits and encodes the message', () {
    final uri = whatsappUri('+880 1628', 'Price: ৳80 & more');
    expect(uri.path, '/8801628');
    expect(uri.queryParameters, {'text': 'Price: ৳80 & more'});
  });

  testWidgets('pull-to-refresh asks the server for new enrollments',
      (tester) async {
    final repo = _FakeEnrollments();
    late WidgetRef ref;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        enrollmentRepositoryProvider.overrideWithValue(repo),
        isOfflineProvider.overrideWithValue(false),
      ],
      child: Consumer(builder: (_, r, _) {
        ref = r;
        r.watch(enrolledCourseIdsProvider);
        return const SizedBox();
      }),
    ));
    await tester.pumpAndSettle();
    expect(ref.read(enrolledCourseIdsProvider).value, {1});

    // Invalidating alone (the old behaviour) still gives the cached set.
    ref.invalidate(enrolledCourseIdsProvider);
    await tester.pumpAndSettle();
    expect(ref.read(enrolledCourseIdsProvider).value, {1});

    await refreshFromServer(ref);
    expect(ref.read(enrolledCourseIdsProvider).value, {1, 2});
  });

  group('forgot password link', () {
    Future<void> openLogin(WidgetTester tester, AppConfig config) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appConfigProvider.overrideWith((_) async => config),
          isOfflineProvider.overrideWithValue(false),
        ],
        child: const MaterialApp(home: LoginScreen()),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Password'), findsWidgets);
    }

    testWidgets('is hidden until the server turns it on', (tester) async {
      await openLogin(tester, AppConfig.defaults);
      expect(find.text('Forgot password?'), findsNothing);
    });

    testWidgets('shows once it is on', (tester) async {
      await openLogin(
          tester, AppConfig.fromMap({'feature_password_reset': true}));
      expect(find.text('Forgot password?'), findsOneWidget);
    });
  });

  group('forgot password', () {
    late _FakeReset repo;
    late _FakeStartup startup;

    Future<void> open(WidgetTester tester) async {
      repo = _FakeReset();
      startup = _FakeStartup(AppStartupState.authenticated);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          passwordResetRepositoryProvider.overrideWithValue(repo),
          startupProvider.overrideWith(() => startup),
          appConfigProvider.overrideWith((_) async => AppConfig.defaults),
        ],
        child: const MaterialApp(
          home: ForgotPasswordScreen(initialEmail: 'a@b.com'),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> toCodeStep(WidgetTester tester) async {
      await tester.tap(find.text('Send code'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('reset-code')), '123456');
      await tester.enterText(
          find.byKey(const Key('reset-password')), 'newpass12');
    }

    testWidgets('sends code, saves the password, then runs device check',
        (tester) async {
      await open(tester);
      await toCodeStep(tester);
      await tester.tap(find.text('Save new password'));
      await tester.pumpAndSettle();
      expect(repo.calls, ['send a@b.com', 'verify a@b.com 123456', 'save']);
      expect(startup.initialized, 1);

      await tester.pumpWidget(const SizedBox());
      expect(repo.calls, isNot(contains('cancel')));
    });

    testWidgets('wrong code shows a clear message and signs nobody in',
        (tester) async {
      await open(tester);
      await toCodeStep(tester);
      repo.verifyError =
          const AuthException('Token has expired or is invalid', code: 'otp_expired');
      await tester.tap(find.text('Save new password'));
      await tester.pumpAndSettle();
      expect(find.textContaining('wrong or has expired'), findsOneWidget);
      expect(repo.calls, isNot(contains('save')));
      expect(startup.initialized, 0);
    });

    testWidgets('a failed save retries without using the code again; '
        'leaving drops the session', (tester) async {
      await open(tester);
      await toCodeStep(tester);
      repo.saveError = const AuthException('weak', code: 'weak_password');
      await tester.tap(find.text('Save new password'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save new password'));
      await tester.pumpAndSettle();
      expect(repo.calls.where((c) => c.startsWith('verify')), hasLength(1));
      expect(repo.calls.where((c) => c == 'save'), hasLength(2));

      await tester.pumpWidget(const SizedBox());
      expect(repo.calls.last, 'cancel');
    });

    testWidgets('short password is refused before anything is sent',
        (tester) async {
      await open(tester);
      await toCodeStep(tester);
      await tester.enterText(find.byKey(const Key('reset-password')), 'short');
      await tester.tap(find.text('Save new password'));
      await tester.pumpAndSettle();
      expect(find.text('Use at least 8 characters'), findsOneWidget);
      expect(repo.calls, ['send a@b.com']);
    });
  });

  group('device waiting screen', () {
    Future<_FakeStartup> open(WidgetTester tester, AppStartupState next) async {
      final startup = _FakeStartup(next);
      final router = GoRouter(routes: [
        GoRoute(path: '/', builder: (_, _) => const DevicePendingScreen()),
        GoRoute(path: '/dashboard', builder: (_, _) => const Text('DASH')),
      ]);
      await tester.pumpWidget(ProviderScope(
        overrides: [startupProvider.overrideWith(() => startup)],
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check Again'));
      await tester.pumpAndSettle();
      return startup;
    }

    testWidgets('approved → dashboard, without the loading detour',
        (tester) async {
      final s = await open(tester, AppStartupState.authenticated);
      expect(find.text('DASH'), findsOneWidget);
      expect(s.initialized, 0);
    });

    testWidgets('still pending → stays and says so', (tester) async {
      await open(tester, AppStartupState.pendingDevice);
      expect(find.textContaining('still waiting'), findsOneWidget);
    });
  });

  testWidgets('admin can reach a student\'s 16th and 17th device',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        userRepositoryProvider.overrideWithValue(_FakeUsers()),
        isAdminProvider.overrideWithValue(true),
      ],
      child: const MaterialApp(
        home: UserDetailScreen(userId: 'u', userName: 'U'),
      ),
    ));
    await tester.tap(find.text('Devices'));
    await tester.pumpAndSettle();
    expect(find.text('1–15 of 17'), findsOneWidget);
    await tester.tap(find.byTooltip('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Phone p2 n1'), findsOneWidget);
    expect(find.text('16–17 of 17'), findsOneWidget);
  });
}
