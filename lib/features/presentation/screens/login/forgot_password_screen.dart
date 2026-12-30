import 'dart:async';

import 'package:easyedubd_app/core/config/app_config.dart';
import 'package:easyedubd_app/core/services/support_contact.dart';
import 'package:easyedubd_app/core/startup/startup_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/login/password_reset_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Step 1: email → code by email. Step 2: code + new password.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail = ''});

  final String initialEmail;

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  final _code = TextEditingController();
  final _password = TextEditingController();
  // Kept for dispose(), where `ref` can no longer be used.
  late final PasswordResetRepository _repo;

  bool _codeStep = false;
  bool _busy = false;
  bool _showPassword = false;
  bool _verified = false;
  bool _done = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(passwordResetRepositoryProvider);
  }

  @override
  void dispose() {
    // The code signs the user in. Leaving without a new password must not
    // leave that session behind.
    if (_verified && !_done) unawaited(_repo.cancel().catchError((_) {}));
    _email.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  String _friendlyError(Object e) {
    if (e is AuthException) {
      final code = e.code ?? '';
      final text = e.message.toLowerCase();
      if (code == 'otp_expired' ||
          text.contains('expired') ||
          text.contains('invalid')) {
        return 'This code is wrong or has expired. Check it, or ask for a new one.';
      }
      if (e.statusCode == '429' || code.contains('rate_limit')) {
        return 'Too many attempts. Please wait a few minutes and try again.';
      }
      if (code == 'same_password') {
        return 'This is your old password. Please choose a new one.';
      }
      if (code == 'weak_password') {
        return 'This password is too weak. Use a longer one with letters and numbers.';
      }
      if (e is! AuthRetryableFetchException) {
        return 'Something went wrong. Please try again.';
      }
    }
    return 'Could not connect. Please check your internet and try again.';
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      debugPrint('Password reset failed: $e');
      if (mounted) setState(() => _error = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendCode() async {
    if (!_formKey.currentState!.validate()) return;
    await _run(() async {
      await _repo.sendCode(_email.text.trim());
      if (mounted) setState(() => _codeStep = true);
    });
  }

  Future<void> _savePassword() async {
    if (!_formKey.currentState!.validate()) return;
    final messenger = ScaffoldMessenger.of(context);
    final startup = ref.read(startupProvider.notifier);
    await _run(() async {
      // A code works once: if only saving the password failed, the retry
      // must not send it again.
      if (!_verified) {
        await _repo.verifyCode(_email.text.trim(), _code.text.trim());
        _verified = true;
        if (!mounted) {
          await _repo.cancel();
          return;
        }
      }
      await _repo.setPassword(_password.text);
      _done = true;
      messenger.showSnackBar(
        const SnackBar(content: Text('Your password has been changed.')),
      );
      // Runs the normal device check; the router then opens the right page.
      await startup.initialize();
    });
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider).value ?? AppConfig.defaults;

    return Scaffold(
      appBar: AppBar(title: const Text('Reset password')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _codeStep
                          ? 'If ${_email.text.trim()} has an account, we sent a code to it. '
                              'Enter the code and choose a new password.'
                          : 'Enter your account email. We will send you a code.',
                    ),
                    const SizedBox(height: 20),
                    if (_error != null) ...[
                      Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (!_codeStep)
                      TextFormField(
                        key: const Key('reset-email'),
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          prefixIcon: Icon(Icons.email_outlined),
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) =>
                            RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                    .hasMatch((v ?? '').trim())
                                ? null
                                : 'Please enter a valid email',
                      )
                    else ...[
                      TextFormField(
                        key: const Key('reset-code'),
                        controller: _code,
                        enabled: !_verified,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(10),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Code from the email',
                          prefixIcon: Icon(Icons.pin_outlined),
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) => (v ?? '').trim().length < 6
                            ? 'Please enter the full code'
                            : null,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        key: const Key('reset-password'),
                        controller: _password,
                        obscureText: !_showPassword,
                        decoration: InputDecoration(
                          labelText: 'New password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            tooltip:
                                _showPassword ? 'Hide password' : 'Show password',
                            onPressed: () => setState(
                              () => _showPassword = !_showPassword,
                            ),
                            icon: Icon(
                              _showPassword
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                            ),
                          ),
                        ),
                        validator: (v) {
                          final value = v ?? '';
                          if (value.length < 8) return 'Use at least 8 characters';
                          // The login form trims what is typed.
                          if (value != value.trim()) {
                            return 'No space at the start or end';
                          }
                          return null;
                        },
                      ),
                    ],
                    const SizedBox(height: 20),
                    SizedBox(
                      height: 48,
                      child: FilledButton(
                        onPressed: _busy
                            ? null
                            : (_codeStep ? _savePassword : _sendCode),
                        child: _busy
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(strokeWidth: 2.5),
                              )
                            : Text(_codeStep ? 'Save new password' : 'Send code'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (!_codeStep)
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () {
                                if (_formKey.currentState!.validate()) {
                                  setState(() => _codeStep = true);
                                }
                              },
                        child: const Text('I already have a code'),
                      )
                    else if (!_verified)
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                  _codeStep = false;
                                  _error = null;
                                }),
                        child: const Text('Change email or send again'),
                      ),
                    const Divider(height: 32),
                    TextButton.icon(
                      onPressed: () async {
                        final opened = await openWhatsApp(
                          config.supportWhatsapp,
                          'Hello, I forgot my app password and need help.',
                        );
                        if (!opened && context.mounted) context.push('/contact');
                      },
                      icon: const Icon(Icons.headset_mic_rounded),
                      label: const Text('No code? Get help on WhatsApp'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
