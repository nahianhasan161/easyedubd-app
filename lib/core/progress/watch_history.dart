import 'dart:async';

import 'package:easyedubd_app/core/cache/cache_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Where the user stopped in one lesson.
@immutable
class WatchEntry {
  const WatchEntry({
    required this.lessonId,
    required this.courseId,
    required this.position,
    required this.duration,
    required this.updatedAt,
  });

  final String lessonId;
  final int courseId;
  final Duration position;
  final Duration duration;
  final DateTime updatedAt;

  /// 0..1, or 0 when the duration isn't known yet.
  double get fraction {
    final d = duration.inSeconds;
    if (d <= 0) return 0;
    return (position.inSeconds / d).clamp(0.0, 1.0);
  }

  /// Watched to (almost) the end. Resuming such a lesson starts over, and
  /// "Continue watching" moves on to the next lesson instead.
  bool get isFinished {
    final d = duration.inSeconds;
    if (d <= 0) return false;
    return fraction >= 0.95 || d - position.inSeconds <= 15;
  }

  /// Where to start playback when reopening this lesson.
  Duration get resumeAt {
    if (isFinished || position.inSeconds < 5) return Duration.zero;
    // Back up a few seconds so the user gets some context.
    final s = position.inSeconds - 3;
    return Duration(seconds: s < 0 ? 0 : s);
  }

  Map<String, dynamic> toJson() => {
        'lesson_id': lessonId,
        'course_id': courseId,
        'position_seconds': position.inSeconds,
        'duration_seconds': duration.inSeconds,
        'updated_at': updatedAt.toUtc().toIso8601String(),
      };

  static WatchEntry? tryParse(dynamic raw) {
    if (raw is! Map) return null;
    try {
      final courseId = raw['course_id'];
      final updated = raw['updated_at'];
      if (raw['lesson_id'] == null || courseId == null || updated == null) {
        return null;
      }
      return WatchEntry(
        lessonId: raw['lesson_id'].toString(),
        courseId: (courseId as num).toInt(),
        position: Duration(seconds: (raw['position_seconds'] as num? ?? 0).toInt()),
        duration: Duration(seconds: (raw['duration_seconds'] as num? ?? 0).toInt()),
        updatedAt: DateTime.parse(updated.toString()),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Keeps the newest entry per lesson, newest first, at most [limit].
@visibleForTesting
List<WatchEntry> mergeWatchEntries(
  Iterable<WatchEntry> a,
  Iterable<WatchEntry> b, {
  int limit = WatchHistoryRepository.maxEntries,
}) {
  final byLesson = <String, WatchEntry>{};
  for (final e in [...a, ...b]) {
    final existing = byLesson[e.lessonId];
    if (existing == null || e.updatedAt.isAfter(existing.updatedAt)) {
      byLesson[e.lessonId] = e;
    }
  }
  final list = byLesson.values.toList()
    ..sort((x, y) => y.updatedAt.compareTo(x.updatedAt));
  return list.take(limit).toList();
}

/// Playback positions, stored locally (Hive meta box, survives cache
/// wipes and works offline) and synced to `public.lesson_watch_state`
/// (migration 0010) when the network allows. Server errors are swallowed,
/// so the feature still works locally if the migration isn't applied.
class WatchHistoryRepository {
  WatchHistoryRepository(this._supabase);

  final SupabaseClient? _supabase;

  static const int maxEntries = 30;
  static String _key(String userId) => 'watch_history_$userId';

  String? get currentUserId {
    try {
      return _supabase?.auth.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  List<WatchEntry> readLocal(String userId) {
    final raw = CacheService.getMeta(_key(userId));
    if (raw is! List) return const [];
    return raw.map(WatchEntry.tryParse).whereType<WatchEntry>().toList();
  }

  Future<void> writeLocal(String userId, List<WatchEntry> entries) =>
      CacheService.putMeta(
        _key(userId),
        entries.map((e) => e.toJson()).toList(),
      );

  Future<List<WatchEntry>> fetchRemote(String userId) async {
    final client = _supabase;
    if (client == null) return const [];
    final rows = await client
        .from('lesson_watch_state')
        .select(
          'lesson_id, course_id, position_seconds, duration_seconds, updated_at',
        )
        .eq('profile_id', userId)
        .order('updated_at', ascending: false)
        .limit(maxEntries)
        .timeout(const Duration(seconds: 8));
    return (rows as List)
        .map(WatchEntry.tryParse)
        .whereType<WatchEntry>()
        .toList();
  }

  Future<void> push(String userId, WatchEntry entry) async {
    final client = _supabase;
    if (client == null) return;
    await client
        .from('lesson_watch_state')
        .upsert(
          {'profile_id': userId, ...entry.toJson()},
          onConflict: 'profile_id,lesson_id',
        )
        .timeout(const Duration(seconds: 5));
  }
}

final watchHistoryRepositoryProvider = Provider<WatchHistoryRepository>((ref) {
  SupabaseClient? client;
  try {
    client = Supabase.instance.client;
  } catch (_) {
    client = null; // tests without Supabase.initialize
  }
  return WatchHistoryRepository(client);
});

/// The signed-in user's recent lessons, newest first. Never errors.
///
/// Rebuilt on sign-in/out by `authResetProvider`.
final watchHistoryProvider =
    NotifierProvider<WatchHistoryNotifier, List<WatchEntry>>(
  WatchHistoryNotifier.new,
);

class WatchHistoryNotifier extends Notifier<List<WatchEntry>> {
  late WatchHistoryRepository _repo;
  String? _userId;

  @override
  List<WatchEntry> build() {
    _repo = ref.watch(watchHistoryRepositoryProvider);
    _userId = _repo.currentUserId;
    final userId = _userId;
    if (userId == null) return const [];
    final local = mergeWatchEntries(_repo.readLocal(userId), const []);
    // Pull other devices' progress in the background.
    unawaited(Future(() => _syncFromServer(userId)));
    return local;
  }

  Future<void> _syncFromServer(String userId) async {
    try {
      final remote = await _repo.fetchRemote(userId);
      // Rebuilt (e.g. signed out) while the request was in flight.
      if (!ref.mounted || _userId != userId) return;
      final merged = mergeWatchEntries(state, remote);
      state = merged;
      await _repo.writeLocal(userId, merged);
    } catch (e) {
      debugPrint('Watch history sync skipped: $e');
    }
  }

  /// Pull-to-refresh hook.
  Future<void> refresh() async {
    final userId = _userId;
    if (userId != null) await _syncFromServer(userId);
  }

  /// The saved entry for [lessonId], if any.
  WatchEntry? entryFor(String lessonId) {
    for (final e in state) {
      if (e.lessonId == lessonId) return e;
    }
    return null;
  }

  /// Records a position. Always saved locally; sent to the server only
  /// when [sync] is true (pause, lesson switch, exit, or every ~30s).
  Future<void> record({
    required String lessonId,
    required int courseId,
    required Duration position,
    required Duration duration,
    bool sync = false,
  }) async {
    final userId = _userId;
    if (!ref.mounted || userId == null || lessonId.isEmpty) return;
    // Don't overwrite a real position with the 0:00 the player reports
    // before it has loaded.
    if (position <= Duration.zero && duration <= Duration.zero) return;

    final entry = WatchEntry(
      lessonId: lessonId,
      courseId: courseId,
      position: position,
      duration: duration,
      updatedAt: DateTime.now(),
    );
    final merged = mergeWatchEntries([entry], state);
    state = merged;
    await _repo.writeLocal(userId, merged);
    if (!sync) return;
    try {
      await _repo.push(userId, entry);
    } catch (e) {
      debugPrint('Watch position not synced: $e');
    }
  }
}
