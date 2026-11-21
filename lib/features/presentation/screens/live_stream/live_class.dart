import 'dart:async';

import 'package:easyedubd_app/core/device/device_service.dart';
import 'package:easyedubd_app/core/providers/supabase_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A scheduled live class (`live_class`, migration 0011).
///
/// Free classes are open to every signed-in student. Paid classes belong
/// to a course and only that course's enrolled students can join. The
/// stream id lives in the admin-only `live_class_media` table and is
/// handed out by `get_live_class_stream` after the server checks access
/// and device approval.
class LiveClass {
  final int id;
  final String title;
  final String? description;
  final String? teacherName;
  final int? courseId;
  final int? levelId;
  final bool isFree;
  final DateTime startsAt;
  final int durationMinutes;
  final String status; // scheduled | live | ended | cancelled
  final String? thumbnailUrl;

  const LiveClass({
    required this.id,
    required this.title,
    this.description,
    this.teacherName,
    this.courseId,
    this.levelId,
    required this.isFree,
    required this.startsAt,
    this.durationMinutes = 60,
    this.status = 'scheduled',
    this.thumbnailUrl,
  });

  factory LiveClass.fromJson(Map<String, dynamic> json) => LiveClass(
        id: (json['id'] as num).toInt(),
        title: (json['title'] ?? '').toString(),
        description: json['description'] as String?,
        teacherName: json['teacher_name'] as String?,
        courseId: (json['course_id'] as num?)?.toInt(),
        levelId: (json['level_id'] as num?)?.toInt(),
        isFree: json['is_free'] == true,
        startsAt: DateTime.parse(json['starts_at'] as String).toLocal(),
        durationMinutes: (json['duration_minutes'] as num?)?.toInt() ?? 60,
        status: (json['status'] ?? 'scheduled').toString(),
        thumbnailUrl: json['thumbnail_url'] as String?,
      );

  Map<String, dynamic> toInsert() => {
        'title': title,
        'description': description,
        'teacher_name': teacherName,
        'course_id': courseId,
        'level_id': levelId,
        'is_free': isFree,
        'starts_at': startsAt.toUtc().toIso8601String(),
        'duration_minutes': durationMinutes,
        'status': status,
        'thumbnail_url': thumbnailUrl,
      };

  DateTime get endsAt => startsAt.add(Duration(minutes: durationMinutes));

  bool get isCancelled => status == 'cancelled';

  /// Live now: marked live by the admin, or inside its time slot while
  /// still "scheduled" (the admin forgot to flip it).
  bool get isLiveNow {
    if (status == 'live') return true;
    if (status != 'scheduled') return false;
    final now = DateTime.now();
    return now.isAfter(startsAt) && now.isBefore(endsAt);
  }

  bool get isUpcoming =>
      status == 'scheduled' && DateTime.now().isBefore(startsAt);

  bool get isEnded =>
      status == 'ended' ||
      (status == 'scheduled' && DateTime.now().isAfter(endsAt));
}

class LiveClassRepository {
  LiveClassRepository(this._supabase, this._device);

  final SupabaseClient _supabase;
  final DeviceService _device;

  /// Classes from the last 30 days onward (recordings + schedule).
  Future<List<LiveClass>> fetchClasses() async {
    final since = DateTime.now()
        .subtract(const Duration(days: 30))
        .toUtc()
        .toIso8601String();
    final rows = await _supabase
        .from('live_class')
        .select()
        .gte('starts_at', since)
        .neq('status', 'cancelled')
        .order('starts_at', ascending: true)
        .timeout(const Duration(seconds: 8));
    return rows.map(LiveClass.fromJson).toList();
  }

  /// The YouTube id to play, or throws [LiveAccessException].
  Future<String> streamId(int liveClassId) async {
    final installationId = await _device.getInstallationId();
    try {
      final rows = await _supabase.rpc('get_live_class_stream', params: {
        'p_live_class_id': liveClassId,
        'p_installation_id': installationId,
      }).timeout(const Duration(seconds: 8));
      final list = rows as List;
      final id = list.isEmpty ? null : list.first['youtube_video_id'] as String?;
      if (id == null || id.isEmpty) {
        throw const LiveAccessException('not_started');
      }
      return id;
    } on PostgrestException catch (e) {
      if (e.message.contains('not_enrolled')) {
        throw const LiveAccessException('not_enrolled');
      }
      if (e.message.contains('device_not_approved')) {
        throw const LiveAccessException('device_not_approved');
      }
      throw const LiveAccessException('unknown');
    } on TimeoutException {
      throw const LiveAccessException('network');
    }
  }

  // ---- admin ----
  Future<List<LiveClass>> fetchAllForAdmin() async {
    final rows = await _supabase
        .from('live_class')
        .select()
        .order('starts_at', ascending: false)
        .limit(200)
        .timeout(const Duration(seconds: 8));
    return rows.map(LiveClass.fromJson).toList();
  }

  Future<String?> adminStreamId(int liveClassId) async {
    final row = await _supabase
        .from('live_class_media')
        .select('youtube_video_id')
        .eq('live_class_id', liveClassId)
        .maybeSingle();
    return row?['youtube_video_id'] as String?;
  }

  Future<void> save(LiveClass c, {int? id, String? youtubeId}) async {
    final data = c.toInsert()..['updated_at'] = DateTime.now().toUtc().toIso8601String();
    final int savedId;
    if (id == null) {
      final row = await _supabase.from('live_class').insert(data).select('id').single();
      savedId = (row['id'] as num).toInt();
    } else {
      await _supabase.from('live_class').update(data).eq('id', id);
      savedId = id;
    }
    await _supabase.from('live_class_media').upsert({
      'live_class_id': savedId,
      'youtube_video_id': (youtubeId ?? '').trim().isEmpty ? null : youtubeId!.trim(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<void> setStatus(int id, String status) => _supabase
      .from('live_class')
      .update({'status': status, 'updated_at': DateTime.now().toUtc().toIso8601String()})
      .eq('id', id);

  Future<void> delete(int id) => _supabase.from('live_class').delete().eq('id', id);
}

class LiveAccessException implements Exception {
  final String code;
  const LiveAccessException(this.code);

  String get message => switch (code) {
        'not_enrolled' =>
          'This live class is for enrolled students. Enroll in the course to join.',
        'device_not_approved' => 'This device is not approved for your account.',
        'not_started' => 'The class hasn\'t started yet. Please check back at class time.',
        'network' => 'No internet connection. Try again.',
        _ => 'Couldn\'t open the class. Try again.',
      };
}

final liveClassRepositoryProvider = Provider<LiveClassRepository>(
  (ref) => LiveClassRepository(ref.read(supabaseProvider), DeviceService()),
);

final liveClassesProvider = FutureProvider.autoDispose<List<LiveClass>>(
  (ref) => ref.read(liveClassRepositoryProvider).fetchClasses(),
);

final adminLiveClassesProvider = FutureProvider.autoDispose<List<LiveClass>>(
  (ref) => ref.read(liveClassRepositoryProvider).fetchAllForAdmin(),
);
