import 'dart:async';
import 'dart:developer' as developer;

import 'package:easyedubd_app/core/cache/cache_service.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/bundle.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Student-facing bundle reads. Cache-first, stored in the course box so a
/// `cache_version` bump (bundle and bundle_courses have triggers) wipes it.
class BundleRepository {
  BundleRepository(this._supabase);

  final SupabaseClient _supabase;

  static const _select = '*, bundle_courses(course_id)';
  static const activeKey = 'bundles_active';
  static String bundleKey(int id) => 'bundle_$id';

  /// Active bundles, oldest first.
  Future<List<Bundle>> getActiveBundles({bool forceRefresh = false}) async {
    if (!forceRefresh) {
      final cached = _readList(activeKey);
      if (cached != null) return cached;
    }

    final rows = await _supabase
        .from('bundle')
        .select(_select)
        .eq('is_active', true)
        .order('created_at', ascending: true)
        .timeout(
          const Duration(seconds: 8),
          onTimeout: () => throw TimeoutException('Bundles fetch timeout'),
        );

    await CacheService.putCourse(activeKey, {'data': rows});
    return (rows as List)
        .map((e) => Bundle.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// One bundle (active or not, so students enrolled in a bundle that was
  /// later hidden can still open it). Null if it doesn't exist.
  Future<Bundle?> getBundleById(int id, {bool forceRefresh = false}) async {
    final key = bundleKey(id);
    if (!forceRefresh) {
      final cached = CacheService.getCourse(key);
      if (cached != null) {
        try {
          return Bundle.fromJson(
            CacheService.normalize(cached) as Map<String, dynamic>,
          );
        } catch (e) {
          developer.log('Corrupt bundle cache $key, dropping: $e');
          await CacheService.deleteCourse(key);
        }
      }
    }

    final row = await _supabase
        .from('bundle')
        .select(_select)
        .eq('id', id)
        .maybeSingle()
        .timeout(
          const Duration(seconds: 8),
          onTimeout: () => throw TimeoutException('Bundle fetch timeout'),
        );
    if (row == null) return null;
    await CacheService.putCourse(key, row);
    return Bundle.fromJson(row);
  }

  List<Bundle>? _readList(String key) {
    final cached = CacheService.getCourse(key);
    if (cached == null) return null;
    try {
      final data = CacheService.normalize((cached as Map)['data']) as List;
      return data
          .map((e) => Bundle.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (e) {
      developer.log('Corrupt bundle cache $key, dropping: $e');
      unawaited(CacheService.deleteCourse(key));
      return null;
    }
  }
}
