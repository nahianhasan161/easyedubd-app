import 'dart:async';

import 'package:easyedubd_app/core/providers/supabase_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// What YouTube said about one lesson's video at the last check.
class LessonYoutubeStatus {
  final String lessonId;
  final String videoId;

  /// 'public', 'unlisted', 'private' or 'missing' (deleted, private or a
  /// bad link).
  final String privacy;
  final String lessonTitle;
  final String courseTitle;
  final bool courseIsFree;

  /// Public video on the channel with the same title as this lesson's
  /// unlisted one.
  final String? publicCopyId;

  /// An admin already made this lesson free by hand.
  final bool isFreePreview;

  const LessonYoutubeStatus({
    required this.lessonId,
    required this.videoId,
    required this.privacy,
    required this.lessonTitle,
    required this.courseTitle,
    this.courseIsFree = false,
    this.publicCopyId,
    this.isFreePreview = false,
  });

  factory LessonYoutubeStatus.fromJson(
    Map<String, dynamic> json, {
    bool isFreePreview = false,
  }) =>
      LessonYoutubeStatus(
        lessonId: json['lesson_id'].toString(),
        videoId: (json['video_id'] ?? '').toString(),
        privacy: (json['privacy'] ?? 'missing').toString(),
        lessonTitle: (json['lesson_title'] ?? '').toString(),
        courseTitle: (json['course_title'] ?? '').toString(),
        courseIsFree: json['course_is_free'] == true,
        publicCopyId: json['public_copy_id'] as String?,
        isFreePreview: isFreePreview,
      );

  bool get isPublic => privacy == 'public';
  bool get isUnavailable => privacy == 'missing' || privacy == 'private';
}

class PublicLessonsReport {
  final bool autoUnlock;
  final DateTime? lastRunAt;
  final String? lastError;
  final List<LessonYoutubeStatus> lessons;

  const PublicLessonsReport({
    required this.autoUnlock,
    this.lastRunAt,
    this.lastError,
    this.lessons = const [],
  });

  List<LessonYoutubeStatus> get public =>
      lessons.where((l) => l.isPublic).toList();

  /// Public lessons of paid courses: the ones the switch really changes.
  int get opensInPaidCourses =>
      lessons.where((l) => l.isPublic && !l.courseIsFree).length;

  /// Paid lessons an admin could open because the same class is public
  /// under another link.
  List<LessonYoutubeStatus> get copies => lessons
      .where((l) => l.publicCopyId != null && !l.courseIsFree)
      .toList();

  List<LessonYoutubeStatus> get unavailable =>
      lessons.where((l) => l.isUnavailable).toList();
}

/// The feature isn't installed on the server yet (migration 0012 or the
/// youtube-public-sync function is missing), or the check failed.
class PublicLessonsException implements Exception {
  final String message;
  const PublicLessonsException(this.message);

  static const notSetUp = PublicLessonsException(
    'This feature is not set up on the server yet.',
  );

  @override
  String toString() => message;
}

class PublicLessonsRepository {
  PublicLessonsRepository(this._supabase);
  final SupabaseClient _supabase;

  static const _pageSize = 1000;

  Future<PublicLessonsReport> load() async {
    try {
      // Not maybeSingle(): it hides the real error code of a missing table.
      final states = await _supabase
          .from('youtube_sync_state')
          .select('auto_unlock, last_run_at, last_error')
          .eq('id', 1)
          .timeout(const Duration(seconds: 10));
      if (states.isEmpty) throw PublicLessonsException.notSetUp;
      final state = states.first;

      final rows = <Map<String, dynamic>>[];
      while (true) {
        final page = await _supabase
            .from('lesson_youtube_status')
            .select()
            .order('course_title', ascending: true)
            .order('lesson_id', ascending: true)
            .range(rows.length, rows.length + _pageSize - 1)
            .timeout(const Duration(seconds: 10));
        rows.addAll(page);
        if (page.length < _pageSize) break;
      }
      final free = await _supabase
          .from('lesson')
          .select('id')
          .eq('is_free_preview', true)
          .timeout(const Duration(seconds: 10));
      final freeIds = {for (final r in free) r['id'].toString()};

      return PublicLessonsReport(
        autoUnlock: state['auto_unlock'] == true,
        lastRunAt:
            DateTime.tryParse(state['last_run_at']?.toString() ?? '')?.toLocal(),
        lastError: state['last_error'] as String?,
        lessons: [
          for (final r in rows)
            LessonYoutubeStatus.fromJson(
              r,
              isFreePreview: freeIds.contains(r['lesson_id'].toString()),
            ),
        ],
      );
    } on PostgrestException catch (e) {
      // Unknown table: the migration isn't applied.
      if (e.code == '42P01' || e.code == 'PGRST205') {
        throw PublicLessonsException.notSetUp;
      }
      rethrow;
    }
  }

  /// The admin page that edits this lesson: its chapter's lesson list, with
  /// the lesson opened. Null if the lesson was deleted meanwhile.
  Future<({String path, String chapterTitle})?> editPage(
      String lessonId) async {
    final lesson = await _supabase
        .from('lesson')
        .select('chapter_id')
        .eq('id', int.parse(lessonId))
        .maybeSingle()
        .timeout(const Duration(seconds: 10));
    final chapterId = lesson?['chapter_id'];
    if (chapterId == null) return null;
    final chapter = await _supabase
        .from('chapter')
        .select('title, course_id')
        .eq('id', chapterId as Object)
        .maybeSingle()
        .timeout(const Duration(seconds: 10));
    if (chapter == null) return null;
    return (
      path: '/admin/courses/${chapter['course_id']}/chapters/$chapterId'
          '/lessons?lesson=$lessonId',
      chapterTitle: (chapter['title'] ?? 'Chapter').toString(),
    );
  }

  /// Asks YouTube again now.
  Future<void> checkNow() => _invoke({'action': 'check'});

  /// Turns automatic unlocking on or off (off locks those lessons again).
  Future<void> setAutoUnlock(bool value) =>
      _invoke({'action': 'set_auto', 'value': value});

  Future<void> _invoke(Map<String, dynamic> body) async {
    try {
      await _supabase.functions
          .invoke('youtube-public-sync', body: body)
          .timeout(const Duration(seconds: 90));
    } on FunctionException catch (e) {
      final details = e.details;
      final code = details is Map ? '${details['error']}' : '';
      throw switch (code) {
        'youtube_error' =>
          PublicLessonsException('YouTube refused: ${(details as Map)['message']}'),
        'server_not_configured' => const PublicLessonsException(
            'The YouTube API key is missing on the server.'),
        'not_admin' => const PublicLessonsException('Only an admin can do this.'),
        _ when e.status == 404 => PublicLessonsException.notSetUp,
        _ => const PublicLessonsException('The check failed. Please try again.'),
      };
    } on TimeoutException {
      throw const PublicLessonsException(
          'This is taking long. Pull down to refresh in a minute.');
    }
  }

  /// Opens or locks one lesson by hand. The daily check never undoes this.
  Future<void> setFree(String lessonId, bool free) async {
    await _supabase
        .from('lesson')
        .update({'is_free_preview': free}).eq('id', int.parse(lessonId));
  }
}

final publicLessonsRepositoryProvider = Provider<PublicLessonsRepository>(
  (ref) => PublicLessonsRepository(ref.read(supabaseProvider)),
);

final publicLessonsReportProvider =
    FutureProvider.autoDispose<PublicLessonsReport>(
  (ref) => ref.watch(publicLessonsRepositoryProvider).load(),
  // Show the reason at once instead of a spinner while Riverpod retries.
  retry: (_, _) => null,
);
