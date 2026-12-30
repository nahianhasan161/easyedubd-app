import 'package:easyedubd_app/core/providers/supabase_provider.dart';
import 'package:easyedubd_app/core/security/playback_guard.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/drm_lesson_player.dart';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:easyedubd_app/shared/widgets/secure_youtube_player.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/lessons.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/chapter.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/widgets/free_lessons.dart';
import 'package:easyedubd_app/core/progress/lesson_progress.dart';
import 'package:easyedubd_app/core/progress/watch_history.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/course.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shown when a lesson needs an enrollment.
void showLockedLessonDialog(BuildContext context) {
  showDialog(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Locked Lesson'),
      content: const Text(
        'You have not bought this course. Please enroll in the course or '
        'bundle to open this lesson. Lessons marked FREE need no purchase.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

class LessonPlayerArgs {
  final String title;
  final int? courseId;
  final String? chapterId;
  final String? chapterTitle;
  final String? lessonId;
  final List<Lesson>? lessonsInChapter;
  final List<Chapter>? allChapters;
  final ChapterNav? previousChapter;
  final ChapterNav? nextChapter;

  /// Where playback starts (resume from "Continue watching").
  final Duration startAt;

  /// The viewer may open every lesson of the course (enrolled, or a free
  /// course). When false, only lessons that are open to all can be opened
  /// from inside the player.
  final bool hasFullAccess;

  const LessonPlayerArgs({
    required this.title,
    this.courseId,
    this.chapterId,
    this.chapterTitle,
    this.lessonId,
    this.lessonsInChapter,
    this.allChapters,
    this.previousChapter,
    this.nextChapter,
    this.startAt = Duration.zero,
    this.hasFullAccess = false,
  });

  /// Args for [lesson] in chapter [chapterIndex] of [course], with the
  /// previous/next chapter links filled in.
  factory LessonPlayerArgs.forLesson({
    required Course course,
    required int chapterIndex,
    required Lesson lesson,
    required bool hasFullAccess,
    Duration startAt = Duration.zero,
  }) {
    final chapters = course.chapters;
    final chapter = chapters[chapterIndex];
    ChapterNav? navAt(int i) => i >= 0 && i < chapters.length
        ? ChapterNav(id: chapters[i].id, title: chapters[i].title)
        : null;
    return LessonPlayerArgs(
      title: lesson.title,
      courseId: course.id,
      chapterId: chapter.id,
      chapterTitle: chapter.title,
      lessonId: lesson.id,
      lessonsInChapter: chapter.lessons,
      allChapters: chapters,
      previousChapter: navAt(chapterIndex - 1),
      nextChapter: navAt(chapterIndex + 1),
      startAt: startAt,
      hasFullAccess: hasFullAccess,
    );
  }
}

class ChapterNav {
  final String id;
  final String title;
  const ChapterNav({required this.id, required this.title});
}

class LessonPlayer extends ConsumerStatefulWidget {
  final String videoId;
  final String title;
  final int? courseId;
  final String? chapterId;
  final String? lessonId;
  final String? chapterTitle;
  final List<Lesson>? lessonsInChapter;
  final List<Chapter>? allChapters;
  final ChapterNav? previousChapter;
  final ChapterNav? nextChapter;
  final Duration startAt;
  final bool hasFullAccess;

  const LessonPlayer({
    super.key,
    required this.videoId,
    required this.title,
    this.courseId,
    this.chapterId,
    this.lessonId,
    this.chapterTitle,
    this.lessonsInChapter,
    this.allChapters,
    this.previousChapter,
    this.nextChapter,
    this.startAt = Duration.zero,
    this.hasFullAccess = false,
  });

  @override
  ConsumerState<LessonPlayer> createState() => _LessonPlayerState();
}

class _LessonPlayerState extends ConsumerState<LessonPlayer> {
  /// Null when the lesson's video id is invalid.
  SecureYoutubeController? _controller;
  double _currentSpeed = 1.0;
  String? _loadError;
  bool _fullscreen = false;
  final Map<String, bool> _completedLessons = {};

  static bool get _isMobile =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  bool get _isPlayerReady => _controller?.value.isReady ?? false;

  static const List<double> _speedOptions = [
    0.25,
    0.5,
    0.75,
    1.0,
    1.25,
    1.5,
    1.75,
    2.0,
  ];

  // ---- Watch position tracking ("Continue watching") ----
  // Cached so dispose() can save without touching `ref`.
  late final WatchHistoryNotifier _watch;
  // Set explicitly (not read from widget) so values from a newly loaded
  // video are never written to the previous lesson.
  String? _trackedLessonId;
  int? _trackedCourseId;
  Duration _lastSavedPosition = Duration.zero;
  DateTime _lastSyncedAt = DateTime.fromMillisecondsSinceEpoch(0);
  SecurePlayerState? _lastTrackedState;

  /// One device plays at a time (anti account-sharing).
  /// Null when Supabase isn't available (widget tests).
  PlaybackGuard? _guard;
  bool _takenOver = false;

  @override
  void initState() {
    super.initState();
    try {
      _guard = PlaybackGuard(
        supabase: ref.read(supabaseProvider),
        onTakenOver: () {
          _controller?.pause();
          if (mounted) setState(() => _takenOver = true);
        },
      );
    } catch (_) {
      _guard = null;
    }
    if (widget.lessonId != null && widget.lessonId!.isNotEmpty) {
      _guard?.start(lessonId: widget.lessonId!);
    }
    _loadError = null;
    _watch = ref.read(watchHistoryProvider.notifier);
    _trackedLessonId = widget.lessonId;
    _trackedCourseId = widget.courseId;
    // Opening a lesson the user already started resumes it, wherever it
    // was opened from.
    final lessonId = widget.lessonId;
    final startAt = widget.startAt > Duration.zero || lessonId == null
        ? widget.startAt
        : (_watch.entryFor(lessonId)?.resumeAt ?? Duration.zero);
    _lastSavedPosition = startAt;
    _initializePlayer(widget.videoId, startAt: startAt);
    _seedCompletedLessons();
  }

  void _seedCompletedLessons() {
    _completedLessons.clear();
    final done = ref.read(completedLessonIdsProvider).value ?? const {};
    for (final lesson in widget.lessonsInChapter ?? const <Lesson>[]) {
      if (done.contains(lesson.id)) {
        _completedLessons[lesson.id] = true;
      }
    }
  }

  @override
  void dispose() {
    _guard?.dispose();
    if (_fullscreen && _isMobile) _restoreSystemUi();
    final v = _controller?.value;
    if (v != null) {
      // Providers can't be modified during dispose, so save just after.
      final save = _pendingSave(v, sync: true);
      if (save != null) Future.microtask(save);
    }
    _controller?.dispose();
    super.dispose();
  }

  /// A closure that records [v] for the tracked lesson, or null when
  /// there's nothing worth saving.
  Future<void> Function()? _pendingSave(
    SecurePlayerValue v, {
    required bool sync,
  }) {
    final lessonId = _trackedLessonId;
    final courseId = _trackedCourseId;
    if (lessonId == null || lessonId.isEmpty || courseId == null) return null;
    if (!v.hasPlayed || v.duration <= Duration.zero) return null;
    final position = v.state == SecurePlayerState.ended ? v.duration : v.position;
    _lastSavedPosition = position;
    if (sync) _lastSyncedAt = DateTime.now();
    final watch = _watch;
    return () => watch.record(
          lessonId: lessonId,
          courseId: courseId,
          position: position,
          duration: v.duration,
          sync: sync,
        );
  }

  void _trackProgress(SecurePlayerValue v) {
    final previous = _lastTrackedState;
    _lastTrackedState = v.state;
    final stopped = v.state == SecurePlayerState.paused ||
        v.state == SecurePlayerState.ended;
    Future<void> Function()? save;
    if (stopped && previous != v.state) {
      save = _pendingSave(v, sync: true);
    } else if ((v.position - _lastSavedPosition).abs() >=
        const Duration(seconds: 10)) {
      final syncDue = DateTime.now().difference(_lastSyncedAt) >=
          const Duration(seconds: 30);
      save = _pendingSave(v, sync: syncDue);
    }
    if (save != null) save();
  }

  @override
  void didUpdateWidget(covariant LessonPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lessonId != widget.lessonId ||
        oldWidget.lessonsInChapter != widget.lessonsInChapter) {
      _seedCompletedLessons();
    }
  }

  void _initializePlayer(
    String rawVideoId, {
    Duration startAt = Duration.zero,
  }) {
    final videoId = parseYoutubeVideoId(rawVideoId);

    if (videoId == null) {
      // Called from initState, so no setState.
      _loadError = 'This lesson has an invalid video link.';
      return;
    }

    _controller = SecureYoutubeController(videoId: videoId, startAt: startAt)
      ..addListener(_onPlayerValue);
  }

  bool _wasReady = false;

  void _onPlayerValue() {
    final controller = _controller;
    if (controller != null) _trackProgress(controller.value);
    // Rebuild only when readiness flips (enables the buttons below the
    // player); the player widget rebuilds itself for everything else.
    final ready = _isPlayerReady;
    if (ready != _wasReady && mounted) {
      setState(() => _wasReady = ready);
    }
  }

  Future<void> _setFullscreen(bool value) async {
    if (value == _fullscreen) return;
    setState(() => _fullscreen = value);
    if (!_isMobile) return;
    if (value) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      await _restoreSystemUi();
    }
  }

  Future<void> _restoreSystemUi() async {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  }

  Chapter? _findChapterForLesson(Lesson lesson) {
    if (widget.allChapters == null) return null;
    for (final chapter in widget.allChapters!) {
      if (chapter.lessons.any((l) => l.id == lesson.id)) {
        return chapter;
      }
    }
    return null;
  }

  ({ChapterNav? previous, ChapterNav? next}) _chapterNavFor(
    Chapter targetChapter,
  ) {
    if (widget.allChapters == null || widget.allChapters!.isEmpty) {
      return (previous: widget.previousChapter, next: widget.nextChapter);
    }

    final index = widget.allChapters!.indexOf(targetChapter);
    if (index < 0) {
      return (previous: widget.previousChapter, next: widget.nextChapter);
    }

    final previous = index > 0
        ? ChapterNav(
            id: widget.allChapters![index - 1].id,
            title: widget.allChapters![index - 1].title,
          )
        : null;

    final next = index < widget.allChapters!.length - 1
        ? ChapterNav(
            id: widget.allChapters![index + 1].id,
            title: widget.allChapters![index + 1].title,
          )
        : null;

    return (previous: previous, next: next);
  }

  /// Playing only because the lesson is free, not because of an enrollment.
  bool get _isFreeWithoutBuying =>
      !widget.hasFullAccess &&
      (widget.lessonsInChapter ?? const <Lesson>[])
          .any((l) => l.id == widget.lessonId && l.isOpenToAll);

  bool _canOpen(Lesson lesson) => widget.hasFullAccess || lesson.isOpenToAll;

  void _switchToLesson(Lesson lesson) {
    if (!_canOpen(lesson)) {
      showLockedLessonDialog(context);
      return;
    }
    if (lesson.isDrm) {
      context.replace(
        '/drm-lesson',
        extra: DrmLessonArgs(
          lessonId: lesson.id,
          title: lesson.title,
          courseId: widget.courseId ?? 0,
          allowDownload: lesson.canDownload,
        ),
      );
      return;
    }
    if (!lesson.hasVideo) {
      context.push('/lesson', extra: lesson.title);
      return;
    }

    final videoId = parseYoutubeVideoId(lesson.videoId);
    final controller = _controller;
    if (videoId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This lesson has an invalid video link.')),
      );
      return;
    }

    final targetChapter = _findChapterForLesson(lesson);
    final chapterId = targetChapter?.id ?? widget.chapterId;
    final chapterTitle = targetChapter?.title ?? widget.chapterTitle;
    final lessonsInChapter = targetChapter?.lessons ?? widget.lessonsInChapter;
    final nav = _chapterNavFor(
      targetChapter ??
          widget.allChapters?.first ??
          const Chapter(id: '', title: '', description: '', lessons: []),
    );

    // Save where the user left the current lesson, then track the new one.
    if (controller != null) _pendingSave(controller.value, sync: true)?.call();
    final startAt = _watch.entryFor(lesson.id)?.resumeAt ?? Duration.zero;
    _trackedLessonId = lesson.id;
    _trackedCourseId = widget.courseId;
    _lastSavedPosition = startAt;
    _lastTrackedState = null;
    _guard?.start(lessonId: lesson.id);

    setState(() {
      _loadError = null;
      _currentSpeed = 1.0;
      // The previous lesson's link was invalid, so there's no player yet.
      if (controller == null) _initializePlayer(videoId, startAt: startAt);
    });

    // context.replace below keeps this State (go_router reuses the page key),
    // so the same player just loads the next video.
    controller?.load(videoId, startAt: startAt);

    final args = LessonPlayerArgs(
      title: lesson.title,
      courseId: widget.courseId,
      chapterId: chapterId,
      chapterTitle: chapterTitle,
      lessonId: lesson.id,
      lessonsInChapter: lessonsInChapter,
      allChapters: widget.allChapters,
      previousChapter: nav.previous,
      nextChapter: nav.next,
      startAt: startAt,
      hasFullAccess: widget.hasFullAccess,
    );

    if (mounted) {
      context.replace('/lesson/${lesson.videoId}', extra: args);
    }
  }

  void _goToChapter(ChapterNav chapter) {
    if (widget.allChapters == null || widget.allChapters!.isEmpty) return;

    final targetChapter = widget.allChapters!.firstWhere(
      (c) => c.id == chapter.id,
      orElse: () => widget.allChapters!.first,
    );

    if (targetChapter.lessons.isEmpty) return;

    // First lesson with a video that this viewer may open.
    final targetLesson = targetChapter.lessons.firstWhere(
      (l) => l.hasVideo && _canOpen(l),
      orElse: () => targetChapter.lessons.first,
    );

    _switchToLesson(targetLesson);
  }

  void _showSpeedPicker() {
    if (!_isPlayerReady) return;
    showModalBottomSheet(
      context: context,
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Playback Speed',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              ..._speedOptions.map((speed) {
                return ListTile(
                  title: Text('${speed}x'),
                  trailing: _currentSpeed == speed
                      ? const Icon(Icons.check, color: Colors.red)
                      : null,
                  onTap: () {
                    _controller?.setPlaybackRate(speed);
                    setState(() => _currentSpeed = speed);
                    Navigator.pop(context);
                  },
                );
              }),
            ],
          ),
        );
      },
    );
  }

  void _toggleComplete() async {
    final lessonId = widget.lessonId;
    if (lessonId == null || lessonId.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Cannot toggle completion for this lesson'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    final current =
        _completedLessons[lessonId] ??
        (ref.read(completedLessonIdsProvider).value?.contains(lessonId) ??
            false);
    final newValue = !current;

    final repository = ref.read(lessonProgressRepositoryProvider);
    try {
      await repository.setCompleted(lessonId, completed: newValue);
      ref.invalidate(completedLessonIdsProvider);
      if (mounted) {
        // Store false too, so an un-complete isn't overridden by the
        // (possibly stale) server set until it refetches.
        setState(() => _completedLessons[lessonId] = newValue);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              newValue
                  ? 'Lesson marked as complete'
                  : 'Lesson marked as incomplete',
            ),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to update completion: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lessons = widget.lessonsInChapter ?? const <Lesson>[];
    final currentLessonId = widget.lessonId;
    // Progress may still be loading when the player opens; merge it in
    // once it arrives (local toggles in _completedLessons win).
    final serverDone =
        ref.watch(completedLessonIdsProvider).value ?? const <String>{};
    bool isDone(String id) => _completedLessons[id] ?? serverDone.contains(id);
    final isCurrentLessonComplete = currentLessonId == null
        ? false
        : isDone(currentLessonId);

    final controller = _controller;
    // On phones, turning the device sideways also means fullscreen.
    final fullscreen =
        _fullscreen ||
        (_isMobile &&
            MediaQuery.orientationOf(context) == Orientation.landscape);

    final Widget playerArea = controller == null
        ? ColoredBox(
            color: Colors.black,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _loadError ?? 'Video unavailable',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ),
          )
        : _takenOver
            ? const ColoredBox(
                color: Colors.black,
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Your account started playing on another device, so '
                      'playback stopped here. One account can play on one '
                      'device at a time.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              )
            : SecureYoutubePlayer(
                controller: controller,
                isFullscreen: fullscreen,
                onToggleFullscreen: () => _setFullscreen(!fullscreen),
              );

    return PopScope(
      // Back leaves fullscreen first instead of closing the lesson.
      canPop: !_fullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _fullscreen) _setFullscreen(false);
      },
      child: Scaffold(
        backgroundColor: fullscreen
            ? Colors.black
            : Theme.of(context).scaffoldBackgroundColor,
        appBar: fullscreen
            ? null
            : AppBar(
                backgroundColor: theme.colorScheme.primary,
                foregroundColor: theme.colorScheme.onPrimary,
                centerTitle: true,
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (widget.chapterTitle != null)
                      Text(
                        widget.chapterTitle!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onPrimary.withValues(
                            alpha: 0.9,
                          ),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    Text(
                      widget.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: theme.colorScheme.onPrimary,
                      ),
                    ),
                  ],
                ),
                leading: IconButton(
                  icon: Icon(
                    Icons.arrow_back,
                    color: theme.colorScheme.onPrimary,
                  ),
                  onPressed: () => context.pop(),
                ),
              ),
        body: LayoutBuilder(
          builder: (context, constraints) {
            // The player stays the first child in both modes so its
            // webview isn't recreated when toggling fullscreen.
            final playerHeight = fullscreen
                ? constraints.maxHeight
                : min(
                    constraints.maxWidth * 9 / 16,
                    constraints.maxHeight * 0.6,
                  );
            return Column(
              children: [
                SizedBox(
                  width: double.infinity,
                  height: playerHeight,
                  child: playerArea,
                ),
                if (!fullscreen) ...[
                  if (_isFreeWithoutBuying)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: FreeLessonsNotice.lesson(),
                    ),
                  if (widget.chapterTitle != null)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      color: theme.colorScheme.surface,
                      child: Row(
                        children: [
                          Icon(
                            Icons.play_circle_outline,
                            size: 18,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Chapter: ${widget.chapterTitle}',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),

                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        if (controller != null)
                          ValueListenableBuilder<SecurePlayerValue>(
                            valueListenable: controller,
                            builder: (context, v, _) => IconButton(
                              tooltip: v.isPlaying ? 'Pause' : 'Play',
                              onPressed: v.isReady
                                  ? (v.isPlaying
                                        ? controller.pause
                                        : controller.play)
                                  : null,
                              icon: Icon(
                                v.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                              ),
                            ),
                          )
                        else
                          const SizedBox(width: 48),
                        TextButton.icon(
                          onPressed: _toggleComplete,
                          icon: Icon(
                            isCurrentLessonComplete
                                ? Icons.check_circle
                                : Icons.check_circle_outline,
                            color: isCurrentLessonComplete
                                ? Colors.green
                                : null,
                          ),
                          label: Text(
                            isCurrentLessonComplete
                                ? 'Completed'
                                : 'Mark as Complete',
                            style: TextStyle(
                              color: isCurrentLessonComplete
                                  ? Colors.green
                                  : null,
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            IconButton(
                              tooltip: 'Playback Speed',
                              onPressed: _isPlayerReady
                                  ? _showSpeedPicker
                                  : null,
                              icon: Text(
                                '${_currentSpeed}x',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Fullscreen',
                              onPressed: controller == null
                                  ? null
                                  : () => _setFullscreen(true),
                              icon: const Icon(Icons.fullscreen_rounded),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  if (currentLessonId != null && lessons.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                      child: Text(
                        'Other lessons in this chapter',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: lessons.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final lesson = lessons[index];
                          final isCurrent = lesson.id == currentLessonId;
                          final isComplete = isDone(lesson.id);
                          final effectiveComplete = isCurrent
                              ? isCurrentLessonComplete
                              : isComplete;
                          return Material(
                            color: isCurrent
                                ? isCurrentLessonComplete
                                      ? Colors.green.withValues(alpha: 0.12)
                                      : theme.colorScheme.primaryContainer
                                : isComplete
                                ? Colors.green.withValues(alpha: 0.08)
                                : Colors.grey.shade50,
                            borderRadius: BorderRadius.circular(14),
                            child: ListTile(
                              enabled: !isCurrent,
                              dense: true,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              leading: CircleAvatar(
                                radius: 16,
                                backgroundColor: isCurrent
                                    ? isCurrentLessonComplete
                                          ? Colors.green
                                          : theme.colorScheme.primary
                                    : isComplete
                                    ? Colors.green
                                    : Colors.grey.shade200,
                                child: Icon(
                                  effectiveComplete
                                      ? Icons.check
                                      : isCurrent
                                      ? Icons.volume_up
                                      : _canOpen(lesson)
                                      ? Icons.play_arrow
                                      : Icons.lock_rounded,
                                  size: 16,
                                  color: (isCurrent || effectiveComplete)
                                      ? Colors.white
                                      : Colors.black54,
                                ),
                              ),
                              title: Text(
                                lesson.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: isCurrent
                                      ? FontWeight.bold
                                      : FontWeight.w500,
                                  color: effectiveComplete
                                      ? Colors.green
                                      : null,
                                ),
                              ),
                              subtitle: Row(
                                children: [
                                  Text('${lesson.duration.inMinutes} min'),
                                  if (!widget.hasFullAccess &&
                                      lesson.isOpenToAll &&
                                      lesson.hasVideo) ...[
                                    const SizedBox(width: 8),
                                    const FreeTag(),
                                  ],
                                ],
                              ),
                              trailing: isCurrent
                                  ? Icon(
                                      Icons.equalizer,
                                      size: 18,
                                      color: isCurrentLessonComplete
                                          ? Colors.green
                                          : theme.colorScheme.primary,
                                    )
                                  : isComplete
                                  ? const Icon(
                                      Icons.check_circle,
                                      color: Colors.green,
                                      size: 18,
                                    )
                                  : const Icon(
                                      Icons.arrow_forward_ios,
                                      size: 16,
                                    ),
                              onTap: isCurrent
                                  ? null
                                  : () => _switchToLesson(lesson),
                            ),
                          );
                        },
                      ),
                    ),
                  ] else ...[
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.title,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'No other lessons available in this chapter.',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],

                  if (widget.previousChapter != null ||
                      widget.nextChapter != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: Row(
                        children: [
                          if (widget.previousChapter != null)
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () =>
                                    _goToChapter(widget.previousChapter!),
                                icon: const Icon(Icons.chevron_left),
                                label: Text(
                                  widget.previousChapter!.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          if (widget.previousChapter != null &&
                              widget.nextChapter != null)
                            const SizedBox(width: 12),
                          if (widget.nextChapter != null)
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () =>
                                    _goToChapter(widget.nextChapter!),
                                icon: const Icon(Icons.chevron_right),
                                label: Text(
                                  widget.nextChapter!.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ], // if (!fullscreen)
              ],
            );
          },
        ),
      ),
    );
  }
}
