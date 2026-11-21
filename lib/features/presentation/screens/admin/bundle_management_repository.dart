import 'dart:async';

import 'package:easyedubd_app/core/providers/supabase_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/bundle.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/course.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Admin writes for `bundle`, `bundle_courses` and bundle enrollments.
/// RLS (`public.is_admin()`, migration 0010) is the real guard. Every
/// write here bumps `cache_version` through the table triggers.
class AdminBundleRepository {
  AdminBundleRepository(this._supabase);

  final SupabaseClient _supabase;

  static const _timeout = Duration(seconds: 10);

  /// All bundles (active and hidden), newest first.
  Future<List<Bundle>> getBundles() async {
    final rows = await _supabase
        .from('bundle')
        .select('*, bundle_courses(course_id)')
        .order('created_at', ascending: false)
        .timeout(_timeout);
    return (rows as List)
        .map((e) => Bundle.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Creates ([id] null) or updates a bundle. [price] is in taka.
  ///
  /// Returns false when the price couldn't be stored because the
  /// `bundle.price` column doesn't exist yet (migration 0010 not applied);
  /// the rest of the bundle is still saved.
  Future<bool> saveBundle({
    int? id,
    required String title,
    required String description,
    required String imageUrl,
    required bool isActive,
    double? price,
  }) async {
    final data = <String, dynamic>{
      'title': title,
      'description': description,
      'image_url': imageUrl.isEmpty ? null : imageUrl,
      'is_active': isActive,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      'price': price == null ? null : (price * 100).round(),
    };

    Future<void> write(Map<String, dynamic> values) {
      final table = _supabase.from('bundle');
      return (id == null ? table.insert(values) : table.update(values).eq('id', id))
          .timeout(_timeout);
    }

    try {
      await write(data);
      return true;
    } on PostgrestException catch (e) {
      final missingPrice = e.code == 'PGRST204' && e.message.contains('price');
      if (!missingPrice) rethrow;
      await write(Map.of(data)..remove('price'));
      return false;
    }
  }

  /// Deletes a bundle and its course links. Refuses when students are
  /// enrolled in it (hide it instead, so they keep access).
  Future<void> deleteBundle(int id) async {
    final enrolled = await _supabase
        .from('enrollments')
        .select('id')
        .eq('bundle_id', id)
        .limit(1)
        .timeout(_timeout);
    if ((enrolled as List).isNotEmpty) {
      throw StateError(
        'Students are enrolled in this bundle. Turn off "Active" to hide it instead.',
      );
    }
    await _supabase
        .from('bundle_courses')
        .delete()
        .eq('bundle_id', id)
        .timeout(_timeout);
    await _supabase.from('bundle').delete().eq('id', id).timeout(_timeout);
  }

  /// The bundle's courses, in the order they were added.
  Future<List<Course>> getBundleCourses(int bundleId) async {
    final rows = await _supabase
        .from('bundle_courses')
        .select('course_id, course(*)')
        .eq('bundle_id', bundleId)
        .order('created_at', ascending: true)
        .timeout(_timeout);
    final seen = <int>{};
    final courses = <Course>[];
    for (final row in rows as List) {
      final course = (row as Map<String, dynamic>)['course'];
      if (course is Map<String, dynamic>) {
        final c = Course.fromJson(course);
        if (seen.add(c.id)) courses.add(c);
      }
    }
    return courses;
  }

  /// Adds a course to a bundle. No-op if it's already there.
  Future<void> addCourse({required int bundleId, required int courseId}) async {
    final existing = await _supabase
        .from('bundle_courses')
        .select('id')
        .eq('bundle_id', bundleId)
        .eq('course_id', courseId)
        .limit(1)
        .timeout(_timeout);
    if ((existing as List).isNotEmpty) return;
    await _supabase
        .from('bundle_courses')
        .insert({'bundle_id': bundleId, 'course_id': courseId})
        .timeout(_timeout);
  }

  Future<void> removeCourse({required int bundleId, required int courseId}) {
    return _supabase
        .from('bundle_courses')
        .delete()
        .eq('bundle_id', bundleId)
        .eq('course_id', courseId)
        .timeout(_timeout);
  }

  /// Enrolls a user in a bundle for a year (same term as course enrollments).
  Future<void> enrollUser({
    required String profileId,
    required int bundleId,
  }) async {
    final existing = await _supabase
        .from('enrollments')
        .select('id')
        .eq('profile_id', profileId)
        .eq('bundle_id', bundleId)
        .eq('status', 'active')
        .limit(1)
        .timeout(_timeout);
    if ((existing as List).isNotEmpty) {
      throw StateError('This user is already enrolled in this bundle.');
    }
    await _supabase.from('enrollments').insert({
      'profile_id': profileId,
      'bundle_id': bundleId,
      'status': 'active',
      'expires_at':
          DateTime.now().add(const Duration(days: 365)).toUtc().toIso8601String(),
    }).timeout(_timeout);
  }
}

final adminBundleRepositoryProvider = Provider<AdminBundleRepository>((ref) {
  return AdminBundleRepository(ref.read(supabaseProvider));
});

final adminBundlesProvider = FutureProvider<List<Bundle>>((ref) {
  return ref.read(adminBundleRepositoryProvider).getBundles();
});

final adminBundleCoursesProvider =
    FutureProvider.family<List<Course>, int>((ref, bundleId) {
  return ref.read(adminBundleRepositoryProvider).getBundleCourses(bundleId);
});
