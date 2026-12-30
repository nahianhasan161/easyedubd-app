
import 'package:easyedubd_app/core/cache/cache_service.dart';
import 'package:easyedubd_app/core/providers/supabase_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// A number students send money to (manual bKash / Nagad payment).
class PaymentMethodInfo {
  final String id;
  final String name;
  final String number;
  final String type;

  const PaymentMethodInfo({
    required this.id,
    required this.name,
    required this.number,
    this.type = 'Personal',
  });

  factory PaymentMethodInfo.fromJson(Map<String, dynamic> json) =>
      PaymentMethodInfo(
        id: (json['id'] ?? '').toString(),
        name: (json['name'] ?? '').toString(),
        number: (json['number'] ?? '').toString(),
        type: (json['type'] ?? 'Personal').toString(),
      );
}

/// Server-driven settings from the `app_config` table (migration 0011).
/// Every field has a safe default, so the app works before the migration
/// is applied and when offline.
class AppConfig {
  final int minSupportedBuild;
  final int latestBuild;
  final String updateUrl;
  final List<PaymentMethodInfo> paymentMethods;
  final String supportWhatsapp;
  final bool singlePlayback;
  final int offlineRentalDays;

  /// Student-facing features stay hidden until the server turns them on
  /// (`feature_*` rows). Missing table or row = off.
  final bool liveEnabled;
  final bool downloadsEnabled;

  /// Needs the code in Supabase's "Reset password" email template first.
  final bool passwordResetEnabled;
  final bool _paymentsFlag;

  /// True once migration 0011 is applied (its config rows exist). Admins
  /// then see the management screens, even before students get the feature.
  final bool platformReady;

  /// In-app checkout needs the flag and a number to send money to;
  /// otherwise enrolling goes through WhatsApp.
  bool get paymentsEnabled => _paymentsFlag && paymentMethods.isNotEmpty;

  const AppConfig({
    this.minSupportedBuild = 0,
    this.latestBuild = 0,
    this.updateUrl =
        'https://play.google.com/store/apps/details?id=com.easyeducationbd.app',
    this.paymentMethods = const [],
    this.supportWhatsapp = '8801628424161',
    this.singlePlayback = true,
    this.offlineRentalDays = 7,
    this.liveEnabled = false,
    this.downloadsEnabled = false,
    this.passwordResetEnabled = false,
    bool paymentsEnabled = false,
    this.platformReady = false,
  }) : _paymentsFlag = paymentsEnabled;

  static const defaults = AppConfig();

  /// Builds a config from `key -> value` rows.
  factory AppConfig.fromMap(Map<String, dynamic> m) {
    int asInt(Object? v, int fallback) =>
        v is num ? v.toInt() : int.tryParse('$v') ?? fallback;
    bool asBool(Object? v, bool fallback) =>
        v is bool ? v : (v is num ? v != 0 : fallback);
    final methods = m['payment_methods'];
    return AppConfig(
      minSupportedBuild: asInt(m['min_supported_build'], 0),
      latestBuild: asInt(m['latest_build'], 0),
      updateUrl: (m['update_url'] as String?)?.trim().isNotEmpty == true
          ? m['update_url'] as String
          : defaults.updateUrl,
      paymentMethods: methods is List
          ? methods
              .whereType<Map>()
              .map((e) => PaymentMethodInfo.fromJson(
                  Map<String, dynamic>.from(e)))
              .where((p) => p.number.trim().isNotEmpty)
              .toList()
          : const [],
      supportWhatsapp: (m['support_whatsapp'] as String?) ??
          defaults.supportWhatsapp,
      singlePlayback: asBool(m['single_playback'], true),
      offlineRentalDays: asInt(m['offline_rental_days'], 7),
      liveEnabled: asBool(m['feature_live'], false),
      downloadsEnabled: asBool(m['feature_downloads'], false),
      passwordResetEnabled: asBool(m['feature_password_reset'], false),
      paymentsEnabled: asBool(m['feature_payments'], false),
      platformReady: m.isNotEmpty,
    );
  }
}

const _cacheKey = 'app_config_v1';

/// Loads `app_config`. Falls back to the last cached copy, then defaults;
/// never throws (a missing table before the migration is not an error).
final appConfigProvider = FutureProvider<AppConfig>((ref) async {
  final supabase = ref.read(supabaseProvider);
  try {
    final rows = await supabase
        .from('app_config')
        .select('key, value')
        .timeout(const Duration(seconds: 5));
    final map = <String, dynamic>{
      for (final r in rows) r['key'] as String: r['value'],
    };
    await CacheService.putMeta(_cacheKey, map);
    return AppConfig.fromMap(map);
  } catch (e) {
    debugPrint('app_config fetch failed, using cache/defaults: $e');
    final cached = CacheService.getMeta(_cacheKey);
    if (cached is Map) {
      return AppConfig.fromMap(
          Map<String, dynamic>.from(CacheService.normalize(cached) as Map));
    }
    return AppConfig.defaults;
  }
});

/// This install's build number (`version: x.y.z+BUILD` in pubspec).
final appBuildNumberProvider = FutureProvider<int>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform()
        .timeout(const Duration(seconds: 5));
    return int.tryParse(info.buildNumber) ?? 0;
  } catch (_) {
    return 0;
  }
});

/// True when the server says this build is too old to run. Old builds
/// can't be forced to stop otherwise, and new security features
/// (DRM, single playback) only protect content once old builds are gone.
final forceUpdateProvider = FutureProvider<bool>((ref) async {
  final config = await ref.watch(appConfigProvider.future);
  final build = await ref.watch(appBuildNumberProvider.future);
  if (build <= 0) return false; // unknown → never lock the user out
  return build < config.minSupportedBuild;
});
