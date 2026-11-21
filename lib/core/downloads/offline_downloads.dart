import 'dart:async';
import 'dart:io';

import 'package:easyedubd_app/core/video/drm_playback_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vdocipher_flutter/vdocipher_flutter.dart';

/// What we know about a downloaded lesson. The video itself is stored and
/// encrypted by VdoCipher (Widevine). It can only be played inside this
/// app on this device, and only until its licence expires.
class DownloadRecord {
  final String lessonId;
  final String mediaId;
  final String title;
  final int courseId;
  final String courseTitle;
  final String userId;
  final DateTime createdAt;
  final DateTime? expiresAt;

  const DownloadRecord({
    required this.lessonId,
    required this.mediaId,
    required this.title,
    required this.courseId,
    required this.courseTitle,
    required this.userId,
    required this.createdAt,
    this.expiresAt,
  });

  Map<String, dynamic> toMap() => {
        'lessonId': lessonId,
        'mediaId': mediaId,
        'title': title,
        'courseId': courseId,
        'courseTitle': courseTitle,
        'userId': userId,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'expiresAt': expiresAt?.millisecondsSinceEpoch,
      };

  factory DownloadRecord.fromMap(Map m) => DownloadRecord(
        lessonId: '${m['lessonId']}',
        mediaId: '${m['mediaId']}',
        title: '${m['title'] ?? ''}',
        courseId: (m['courseId'] as num?)?.toInt() ?? 0,
        courseTitle: '${m['courseTitle'] ?? ''}',
        userId: '${m['userId']}',
        createdAt: DateTime.fromMillisecondsSinceEpoch(
            (m['createdAt'] as num?)?.toInt() ?? 0),
        expiresAt: m['expiresAt'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                (m['expiresAt'] as num).toInt()),
      );

  bool get isExpired =>
      expiresAt != null && DateTime.now().isAfter(expiresAt!);
}

enum DownloadState { queued, downloading, paused, completed, failed, expired }

class DownloadItem {
  final DownloadRecord record;
  final DownloadState state;
  final int percent;

  const DownloadItem({
    required this.record,
    required this.state,
    this.percent = 0,
  });

  bool get isPlayable => state == DownloadState.completed;
}

/// Offline downloads of DRM lessons (Android / iOS only; VdoCipher has no
/// desktop download SDK).
class OfflineDownloads {
  OfflineDownloads._();

  static const _boxName = 'offline_downloads';

  static bool get isSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static Future<Box> _box() async => Hive.isBoxOpen(_boxName)
      ? Hive.box(_boxName)
      : await Hive.openBox(_boxName);

  static VdoDownloadManager get _manager =>
      VdoDownloadManager.getInstance() as VdoDownloadManager;

  static Future<List<DownloadRecord>> records({String? userId}) async {
    final box = await _box();
    return box.values
        .whereType<Map>()
        .map(DownloadRecord.fromMap)
        .where((r) => userId == null || r.userId == userId)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  static Future<void> _save(DownloadRecord r) async =>
      (await _box()).put(r.lessonId, r.toMap());

  static Future<void> _delete(String lessonId) async =>
      (await _box()).delete(lessonId);

  /// Deletes every downloaded video and its licence. Called on logout so
  /// the next account on this device can't play them.
  static Future<void> purgeAll() async {
    if (!isSupported) return;
    try {
      final all = await records();
      for (final r in all) {
        try {
          _manager.remove(r.mediaId);
        } catch (_) {}
      }
      await (await _box()).clear();
    } catch (e) {
      debugPrint('OfflineDownloads.purgeAll failed: $e');
    }
  }

  /// Picks a data-friendly quality: the best track at or below 480p, or
  /// the smallest one when nothing is that low.
  static int _pickVideoTrack(List<VideoTrack> tracks) {
    if (tracks.isEmpty) return 0;
    var best = -1;
    for (var i = 0; i < tracks.length; i++) {
      final h = tracks[i].height ?? 0;
      if (h <= 480 && (best == -1 || h > (tracks[best].height ?? 0))) {
        best = i;
      }
    }
    if (best != -1) return best;
    var smallest = 0;
    for (var i = 1; i < tracks.length; i++) {
      if ((tracks[i].height ?? 1 << 30) <
          (tracks[smallest].height ?? 1 << 30)) {
        smallest = i;
      }
    }
    return smallest;
  }

  static Future<DownloadOptions> _options(DrmOtp otp) {
    final completer = Completer<DownloadOptions>();
    OptionsDownloader().downloadOptionsWithOtp(
      otp.otp,
      otp.playbackInfo,
      null,
      (options) {
        if (!completer.isCompleted) completer.complete(options);
      },
      (error) {
        if (!completer.isCompleted) {
          completer.completeError(
              DrmPlaybackException('download_${error.code}'));
        }
      },
    );
    return completer.future.timeout(const Duration(seconds: 30));
  }

  static DownloadState _stateOf(DownloadStatus s, DownloadRecord r) {
    if (r.isExpired) return DownloadState.expired;
    return switch (s.status) {
      VdoDownloadManager.STATUS_COMPLETED => DownloadState.completed,
      VdoDownloadManager.STATUS_DOWNLOADING => DownloadState.downloading,
      VdoDownloadManager.STATUS_PAUSED => DownloadState.paused,
      VdoDownloadManager.STATUS_FAILED => DownloadState.failed,
      _ => DownloadState.queued,
    };
  }
}

/// The signed-in user's downloads with live progress.
final offlineDownloadsProvider =
    NotifierProvider<OfflineDownloadsNotifier, List<DownloadItem>>(
  OfflineDownloadsNotifier.new,
);

class OfflineDownloadsNotifier extends Notifier<List<DownloadItem>>
    implements EventListener {
  bool _listening = false;

  String? get _userId {
    try {
      return Supabase.instance.client.auth.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  @override
  List<DownloadItem> build() {
    if (!OfflineDownloads.isSupported) return const [];
    if (!_listening) {
      OfflineDownloads._manager.addDownloadEventListener(this);
      _listening = true;
    }
    ref.onDispose(() {
      if (_listening) {
        OfflineDownloads._manager.removeDownloadEventListener(this);
        _listening = false;
      }
    });
    Future.microtask(refresh);
    return const [];
  }

  /// Re-reads records and their status from the download manager.
  Future<void> refresh() async {
    final userId = _userId;
    if (userId == null || !OfflineDownloads.isSupported) {
      if (ref.mounted) state = const [];
      return;
    }
    final records = await OfflineDownloads.records(userId: userId);
    final statuses = <String, DownloadStatus>{};
    try {
      final list = await OfflineDownloads._manager.query(Query());
      for (final s in list) {
        statuses[s.mediaInfo.mediaId] = s;
      }
    } catch (e) {
      debugPrint('Download query failed: $e');
    }
    final items = <DownloadItem>[];
    for (final r in records) {
      final s = statuses[r.mediaId];
      if (s == null) {
        // Removed outside the app (storage cleared): forget it.
        await OfflineDownloads._delete(r.lessonId);
        continue;
      }
      items.add(DownloadItem(
        record: r,
        state: OfflineDownloads._stateOf(s, r),
        percent: s.downloadPercent ?? 0,
      ));
    }
    if (ref.mounted) state = items;
  }

  DownloadItem? itemFor(String lessonId) =>
      state.where((i) => i.record.lessonId == lessonId).firstOrNull;

  /// Downloads a DRM lesson. The server checks enrollment and that the
  /// admin allowed downloads before issuing an offline licence.
  Future<void> start({
    required String lessonId,
    required String title,
    required int courseId,
    required String courseTitle,
  }) async {
    final userId = _userId;
    if (userId == null) throw const DrmPlaybackException('unauthenticated');
    final otp = await ref
        .read(drmPlaybackRepositoryProvider)
        .fetchOtp(lessonId: lessonId, offline: true);
    final options = await OfflineDownloads._options(otp);
    final videoIndex = OfflineDownloads._pickVideoTrack(options.allVideo);
    final audioIndex = options.allAudio.isEmpty ? -1 : 0;
    final request =
        DownloadRequest(DownloadSelections(options, videoIndex, audioIndex));
    final mediaId = options.mediaId ?? options.mediaInfo.mediaId;
    await OfflineDownloads._save(DownloadRecord(
      lessonId: lessonId,
      mediaId: mediaId,
      title: title,
      courseId: courseId,
      courseTitle: courseTitle,
      userId: userId,
      createdAt: DateTime.now(),
      expiresAt: otp.rental == null ? null : DateTime.now().add(otp.rental!),
    ));
    OfflineDownloads._manager.enqueue(request);
    await refresh();
  }

  Future<void> remove(String lessonId) async {
    final item = itemFor(lessonId);
    if (item != null) {
      try {
        OfflineDownloads._manager.remove(item.record.mediaId);
      } catch (_) {}
    }
    await OfflineDownloads._delete(lessonId);
    await refresh();
  }

  void pause(String lessonId) {
    final item = itemFor(lessonId);
    if (item != null) OfflineDownloads._manager.stopDownload(item.record.mediaId);
  }

  void resume(String lessonId) {
    final item = itemFor(lessonId);
    if (item != null) {
      OfflineDownloads._manager.resumeDownload(item.record.mediaId);
    }
  }

  void _update(String mediaId, DownloadStatus status) {
    if (!ref.mounted) return;
    var found = false;
    final next = [
      for (final i in state)
        if (i.record.mediaId == mediaId)
          () {
            found = true;
            return DownloadItem(
              record: i.record,
              state: OfflineDownloads._stateOf(status, i.record),
              percent: status.downloadPercent ?? i.percent,
            );
          }()
        else
          i,
    ];
    if (found) {
      state = next;
    } else {
      refresh();
    }
  }

  @override
  void onQueued(String mediaId, DownloadStatus downloadStatus) =>
      _update(mediaId, downloadStatus);

  @override
  void onChanged(String mediaId, DownloadStatus downloadStatus) =>
      _update(mediaId, downloadStatus);

  @override
  void onCompleted(String mediaId, DownloadStatus downloadStatus) =>
      _update(mediaId, downloadStatus);

  @override
  void onFailed(String mediaId, DownloadStatus downloadStatus) =>
      _update(mediaId, downloadStatus);

  @override
  void onDeleted(String mediaId) => refresh();
}
