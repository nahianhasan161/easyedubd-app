import 'dart:async';

import 'package:easyedubd_app/core/cache/cache_service.dart';
import 'package:easyedubd_app/core/providers/supabase_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/course.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// SSC, HSC, Admission, National University... (`academic_level`, 0011).
class AcademicLevel {
  final int id;
  final String slug;
  final String name;
  final String? nameBn;
  final String? groupName;
  final int sortOrder;

  const AcademicLevel({
    required this.id,
    required this.slug,
    required this.name,
    this.nameBn,
    this.groupName,
    this.sortOrder = 0,
  });

  factory AcademicLevel.fromJson(Map<String, dynamic> json) => AcademicLevel(
        id: (json['id'] as num).toInt(),
        slug: (json['slug'] ?? '').toString(),
        name: (json['name'] ?? '').toString(),
        nameBn: json['name_bn'] as String?,
        groupName: json['group_name'] as String?,
        sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'slug': slug,
        'name': name,
        'name_bn': nameBn,
        'group_name': groupName,
        'sort_order': sortOrder,
      };
}

class AcademicLevelRepository {
  AcademicLevelRepository(this._supabase);
  final SupabaseClient _supabase;

  static const _levelsKey = 'academic_levels_v1';

  /// Active levels in display order. Empty (not an error) before the
  /// 0011 migration is applied, so the dashboard just hides the section.
  Future<List<AcademicLevel>> fetchLevels() async {
    try {
      final rows = await _supabase
          .from('academic_level')
          .select()
          .eq('is_active', true)
          .order('sort_order')
          .timeout(const Duration(seconds: 8));
      await CacheService.putMeta(_levelsKey, rows);
      return rows.map(AcademicLevel.fromJson).toList();
    } catch (e) {
      debugPrint('academic_level fetch failed: $e');
      final cached = CacheService.getMeta(_levelsKey);
      if (cached is List) {
        return (CacheService.normalize(cached) as List)
            .map((e) => AcademicLevel.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      return const [];
    }
  }

  /// Courses of one level, with chapters + lessons (for progress/lock UI).
  Future<List<Course>> fetchCoursesForLevel(int levelId) async {
    final key = CacheService.courseKey(levelId: levelId);
    try {
      final rows = await _supabase
          .from('course')
          .select('*, chapter ( *, lesson (*))')
          .eq('level_id', levelId)
          .order('position', ascending: true)
          .order('created_at', ascending: true)
          .order('position', referencedTable: 'chapter', ascending: true)
          .order('position', referencedTable: 'chapter.lesson', ascending: true)
          .timeout(const Duration(seconds: 10));
      await CacheService.putCourse(key, {
        'data': rows,
        'cachedAt': DateTime.now().millisecondsSinceEpoch,
      });
      return rows.map(Course.fromJson).toList();
    } catch (e) {
      final cached = CacheService.getCourse(key);
      if (cached is Map && cached['data'] is List) {
        final data = CacheService.normalize(cached['data']) as List;
        return data
            .map((e) => Course.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      rethrow;
    }
  }
}

final academicLevelRepositoryProvider = Provider<AcademicLevelRepository>(
  (ref) => AcademicLevelRepository(ref.read(supabaseProvider)),
);

final academicLevelsProvider = FutureProvider<List<AcademicLevel>>(
  (ref) => ref.read(academicLevelRepositoryProvider).fetchLevels(),
);

final levelCoursesProvider =
    FutureProvider.family<List<Course>, int>((ref, levelId) {
  return ref.read(academicLevelRepositoryProvider).fetchCoursesForLevel(levelId);
});
