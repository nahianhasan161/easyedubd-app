import 'package:easyedubd_app/core/downloads/offline_downloads.dart';
import 'dart:async';
import 'dart:io';

import 'package:easyedubd_app/core/device/device_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/foundation.dart';
import 'supabase_provider.dart';

final authControllerProvider = AsyncNotifierProvider<AuthController, Session?>(
  AuthController.new,
);

class AuthController extends AsyncNotifier<Session?> {
  // A getter, not `late final`: build() runs again after an invalidation,
  // and assigning a `late final` twice throws.
  SupabaseClient get supabase => ref.read(supabaseProvider);

  /// google_sign_in has no Windows (or Linux) implementation.
  static bool get googleSignInSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS);

  @override
  Future<Session?> build() async {
    return supabase.auth.currentSession;
  }

  Future<void> signInWithEmail(String email, String password) async {
    state = const AsyncLoading();

    try {
      final response = await supabase.auth
          .signInWithPassword(email: email, password: password)
          .timeout(
            const Duration(seconds: 10),
            onTimeout: () => throw TimeoutException(
              'Login timed out. Please check your connection.',
            ),
          );

      state = AsyncData(response.session);
    } catch (e, st) {
      debugPrint("========== LOGIN ERROR ==========");
      debugPrint(e.toString());
      debugPrintStack(stackTrace: st);

      state = AsyncError(e, st);
    }
  }

  Future<void> signInWithGoogle() async {
    state = const AsyncLoading();

    try {
      final webClientId = dotenv.env['WEBCLIENTID'];
      final iosClientId = dotenv.env['IOSCLIENTID'];

      final googleSignIn = GoogleSignIn.instance;

      await googleSignIn.initialize(
        clientId: iosClientId,
        serverClientId: webClientId,
      );

      final googleUser = await googleSignIn.authenticate();
      final auth = googleUser.authentication;

      final idToken = auth.idToken;

      if (idToken == null) {
        throw Exception("Missing ID token");
      }

      final response = await supabase.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
      );
      final installationId = await ref
          .read(deviceServiceProvider)
          .getInstallationId();

      debugPrint("Installation ID: $installationId");

      state = AsyncData(response.session);
    } catch (e, st) {
      state = AsyncError(e, st);
    }
  }

  Future<void> logout() async {
    state = const AsyncLoading();

    // Downloaded DRM lessons + their licences belong to this account;
    // delete them so the next person on this device can't play them.
    await OfflineDownloads.purgeAll();

    // Google sign-out can throw (no plugin on Windows, or GoogleSignIn was
    // never initialised for email users). It must never stop the Supabase
    // sign-out, or the user stays logged in.
    if (googleSignInSupported) {
      try {
        await GoogleSignIn.instance.signOut().timeout(
          const Duration(seconds: 5),
        );
      } catch (e) {
        debugPrint('Google sign-out skipped: $e');
      }
    }
    try {
      await supabase.auth.signOut().timeout(const Duration(seconds: 10));
    } catch (e, st) {
      // signOut clears the local session even when the network call fails,
      // so the user is still logged out locally.
      debugPrint('Supabase sign-out error: $e');
      debugPrintStack(stackTrace: st);
    }

    state = const AsyncData(null);
  }
}
