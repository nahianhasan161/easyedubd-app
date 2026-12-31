import 'package:easyedubd_app/core/providers/auth_notifier.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Logs Riverpod provider errors and auto-recovers errored providers.
///
/// Without this observer, a provider that throws during `build()` (e.g. a
/// `FutureProvider` whose async fetch fails once and never gets invalidated)
/// stays in error state. The next `ref.watch` on it re-throws the cached
/// error, which crashes the widget tree with
/// "ProviderException: tried to use a provider that is in error state".
///
/// We log the error so it's visible in `flutter logs`, and we invalidate
/// the provider so the next access rebuilds it from scratch.
base class RiverpodErrorObserver extends ProviderObserver {
  @override
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) {
    final name = context.provider.name ?? context.provider.runtimeType;
    debugPrint('Riverpod provider "$name" failed: $error');
    if (kDebugMode) {
      debugPrintStack(stackTrace: stackTrace);
    }
    // A failed sign-in is an answer for the login screen, not a broken
    // provider. Rebuilding it would wipe the message.
    if (context.provider == authControllerProvider) return;
    // Invalidate so the next access rebuilds instead of re-throwing the
    // cached error.
    try {
      context.container.invalidate(context.provider);
    } catch (_) {
      // Some providers can't be invalidated (e.g. scoped ones). Swallow.
    }
  }
}
