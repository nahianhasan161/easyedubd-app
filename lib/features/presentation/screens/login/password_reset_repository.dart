import 'package:easyedubd_app/core/providers/supabase_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final passwordResetRepositoryProvider = Provider<PasswordResetRepository>(
  (ref) => PasswordResetRepository(ref.read(supabaseProvider)),
);

/// Password reset with a code from the email (no deep link needed).
///
/// Needs the Supabase "Reset password" email template to contain
/// `{{ .Token }}`; the default template only has a link.
class PasswordResetRepository {
  PasswordResetRepository(this._supabase);

  final SupabaseClient _supabase;
  static const _timeout = Duration(seconds: 15);

  Future<void> sendCode(String email) =>
      _supabase.auth.resetPasswordForEmail(email).timeout(_timeout);

  /// Signs the user in with the code. A code works only once.
  Future<void> verifyCode(String email, String code) async {
    await _supabase.auth
        .verifyOTP(type: OtpType.recovery, email: email, token: code)
        .timeout(_timeout);
  }

  Future<void> setPassword(String password) async {
    await _supabase.auth
        .updateUser(UserAttributes(password: password))
        .timeout(_timeout);
  }

  /// Drops the session [verifyCode] made when the user leaves half way.
  Future<void> cancel() => _supabase.auth.signOut(scope: SignOutScope.local);
}
