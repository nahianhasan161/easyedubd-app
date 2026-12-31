import 'package:easyedubd_app/core/config/app_config.dart';
import 'package:easyedubd_app/core/network/connectivity_provider.dart';
import 'package:easyedubd_app/core/providers/auth_notifier.dart';
import 'package:easyedubd_app/core/providers/riverpod_error_observer.dart';
import 'package:easyedubd_app/core/providers/supabase_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/course_list/providers/course_list_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/login/login_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/profile/profile_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late int attempts;
  SupabaseClient wrongPassword() {
    attempts = 0;
    return SupabaseClient(
      'https://x.supabase.co',
      'k',
      httpClient: MockClient((_) async {
        attempts++;
        return http.Response(
          '{"error_code":"invalid_credentials","msg":"Invalid login"}',
          400,
          headers: {'content-type': 'application/json'},
        );
      }),
    )..auth.stopAutoRefresh();
  }

  testWidgets('after a wrong password the student can try again',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      observers: [RiverpodErrorObserver()],
      overrides: [
        supabaseProvider.overrideWithValue(wrongPassword()),
        appConfigProvider.overrideWith((_) async => AppConfig.defaults),
        isOfflineProvider.overrideWithValue(false),
      ],
      child: const MaterialApp(home: LoginScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'a@b.com');
    await tester.enterText(find.byType(TextFormField).last, 'wrong-pass');

    for (var i = 1; i <= 2; i++) {
      await tester.tap(find.text('Sign In'));
      for (var f = 0; f < 20; f++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(attempts, i);
      expect(find.byIcon(Icons.error_outline), findsWidgets);
      expect(find.text('Signing in...'), findsNothing);
      expect(find.text('Sign In'), findsOneWidget);
    }
  });

  test('providers can be rebuilt', () async {
    final c = ProviderContainer(overrides: [
      supabaseProvider.overrideWithValue(wrongPassword()),
      currentUserIdProvider.overrideWithValue(null),
    ]);
    addTearDown(c.dispose);
    for (var i = 0; i < 2; i++) {
      expect(await c.read(authControllerProvider.future), isNull);
      expect(await c.read(profileControllerProvider.future), isNull);
      expect(c.read(courseListProvider(false)).isInitialLoading, isTrue);
      c.invalidate(authControllerProvider);
      c.invalidate(profileControllerProvider);
      c.invalidate(courseListProvider(false));
    }
  });
}
