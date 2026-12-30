import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/drm_lesson_player.dart';
import 'package:easyedubd_app/core/progress/watch_history.dart';
import 'package:easyedubd_app/core/providers/course_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/course.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/lessons.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/providers/course_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/lesson_player.dart';
import 'package:easyedubd_app/shared/widgets/App_cached_image.dart';
import 'package:easyedubd_app/shared/widgets/dashboard_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// One "Continue watching" card: the lesson to open and where to start.
@immutable
class ContinueItem {
  const ContinueItem({
    required this.course,
    required this.chapterIndex,
    required this.lesson,
    required this.startAt,
    required this.fraction,
    required this.remaining,
    required this.isUpNext,
    required this.hasFullAccess,
  });

  final Course course;
  final bool hasFullAccess;
  final int chapterIndex;
  final Lesson lesson;
  final Duration startAt;

  /// How much of [lesson] was watched (0..1).
  final double fraction;

  /// Time left in [lesson], or zero when unknown.
  final Duration remaining;

  /// The last lesson was finished, so this is the following one.
  final bool isUpNext;

  String get chapterTitle => course.chapters[chapterIndex].title;
}

/// Turns watch history (newest first) into at most [limit] cards, one per
/// course. Courses the user can no longer open are skipped. A finished
/// lesson is replaced by the next lesson with a video; a finished course
/// is dropped.
@visibleForTesting
List<ContinueItem> resolveContinueItems({
  required List<WatchEntry> history,
  required Map<int, Course> coursesById,
  required Set<int> enrolledCourseIds,
  int limit = 5,
}) {
  final items = <ContinueItem>[];
  final seenCourses = <int>{};
  final byLesson = {for (final e in history) e.lessonId: e};

  for (final entry in history) {
    if (items.length >= limit) break;
    if (seenCourses.contains(entry.courseId)) continue;
    final course = coursesById[entry.courseId];
    if (course == null) continue;
    seenCourses.add(entry.courseId);
    // Without an enrollment only lessons that are open to all continue.
    final hasFullAccess =
        course.is_free || enrolledCourseIds.contains(course.id);
    bool canOpen(Lesson l) => hasFullAccess || l.isOpenToAll;

    // Flatten the course into (chapterIndex, lesson) in display order.
    final flat = <(int, Lesson)>[
      for (var c = 0; c < course.chapters.length; c++)
        for (final l in course.chapters[c].lessons) (c, l),
    ];
    final index = flat.indexWhere((p) => p.$2.id == entry.lessonId);
    if (index < 0) continue; // lesson was removed
    if (!canOpen(flat[index].$2)) continue;

    if (!entry.isFinished) {
      final (chapterIndex, lesson) = flat[index];
      items.add(ContinueItem(
        course: course,
        hasFullAccess: hasFullAccess,
        chapterIndex: chapterIndex,
        lesson: lesson,
        startAt: entry.resumeAt,
        fraction: entry.fraction,
        remaining: entry.duration - entry.position,
        isUpNext: false,
      ));
      continue;
    }

    for (var i = index + 1; i < flat.length; i++) {
      final (chapterIndex, lesson) = flat[i];
      if (!lesson.hasVideo || !canOpen(lesson)) continue;
      final saved = byLesson[lesson.id];
      items.add(ContinueItem(
        course: course,
        hasFullAccess: hasFullAccess,
        chapterIndex: chapterIndex,
        lesson: lesson,
        startAt: saved?.resumeAt ?? Duration.zero,
        fraction: saved?.fraction ?? 0,
        remaining: saved == null ? lesson.duration : saved.duration - saved.position,
        isUpNext: true,
      ));
      break;
    }
  }
  return items;
}

/// Resolved "Continue watching" cards. Never errors.
final continueWatchingProvider = FutureProvider<List<ContinueItem>>((ref) async {
  final history = ref.watch(watchHistoryProvider);
  if (history.isEmpty) return const [];
  final enrolled = ref.watch(enrolledCourseIdsProvider).value ?? const <int>{};

  // Load the courses of the most recent entries (cache-first).
  final courseIds = <int>[];
  for (final e in history) {
    if (!courseIds.contains(e.courseId)) courseIds.add(e.courseId);
    if (courseIds.length >= 8) break;
  }
  // Subscribe synchronously (before any await), then wait.
  final pending = [
    for (final id in courseIds) ref.watch(courseByIdProvider(id).future),
  ];
  final courses = await Future.wait(pending.map((f) async {
    try {
      return await f;
    } catch (_) {
      return null; // offline and not cached
    }
  }));

  return resolveContinueItems(
    history: history,
    coursesById: {for (final c in courses.whereType<Course>()) c.id: c},
    enrolledCourseIds: enrolled,
  );
});

/// Opens the player for [item] at its saved position.
void openContinueItem(BuildContext context, ContinueItem item) {
  if (item.lesson.isDrm) {
    context.push(
      '/drm-lesson',
      extra: DrmLessonArgs(
        lessonId: item.lesson.id,
        title: item.lesson.title,
        courseId: item.course.id,
        courseTitle: item.course.title,
        allowDownload: item.lesson.canDownload,
        startAt: item.startAt,
      ),
    );
    return;
  }
  final args = LessonPlayerArgs.forLesson(
    course: item.course,
    chapterIndex: item.chapterIndex,
    lesson: item.lesson,
    hasFullAccess: item.hasFullAccess,
    startAt: item.startAt,
  );
  context.push('/lesson/${item.lesson.videoId}', extra: args);
}

/// Dashboard row. Renders nothing until there's something to continue.
class ContinueWatchingSection extends ConsumerWidget {
  const ContinueWatchingSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(continueWatchingProvider).value ?? const [];
    if (items.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: DashboardSection(
        title: 'Continue watching',
        subtitle: 'Pick up where you left off',
        icon: Icons.play_circle_fill_rounded,
        accentColor: Colors.redAccent,
        child: items.length == 1
            ? Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _ContinueCard(item: items.first),
              )
            : SizedBox(
                height: 96,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (context, i) => SizedBox(
                    width: MediaQuery.sizeOf(context).width * 0.8,
                    child: _ContinueCard(item: items[i]),
                  ),
                ),
              ),
      ),
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.item});

  final ContinueItem item;

  String get _status {
    if (item.isUpNext && item.fraction == 0) return 'Up next';
    final mins = (item.remaining.inSeconds / 60).ceil();
    if (mins <= 0) return item.isUpNext ? 'Up next' : 'Resume';
    return '$mins min left';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: Colors.grey.shade50,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openContinueItem(context, item),
        child: SizedBox(
          height: 96,
          child: Row(
            children: [
              SizedBox(
                width: 128,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (item.course.imageUrl.isNotEmpty)
                      AppCachedImage(url: item.course.imageUrl)
                    else
                      ColoredBox(color: Colors.grey.shade300),
                    ColoredBox(color: Colors.black.withValues(alpha: 0.25)),
                    const Center(
                      child: Icon(
                        Icons.play_circle_fill_rounded,
                        color: Colors.white,
                        size: 36,
                      ),
                    ),
                    if (item.fraction > 0)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: LinearProgressIndicator(
                          value: item.fraction,
                          minHeight: 4,
                          color: Colors.redAccent,
                          backgroundColor: Colors.white54,
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        item.lesson.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.course.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _status,
                        style: TextStyle(
                          color: item.isUpNext ? Colors.deepPurple : Colors.redAccent,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
