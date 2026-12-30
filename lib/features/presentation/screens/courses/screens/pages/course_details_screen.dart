import 'package:easyedubd_app/core/progress/lesson_progress.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/lesson_player.dart';
import 'package:easyedubd_app/core/providers/course_provider.dart';
import 'package:easyedubd_app/core/config/app_config.dart';
import 'package:easyedubd_app/core/services/course_access_service.dart';
import 'package:easyedubd_app/core/services/support_contact.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/providers/bundle_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/providers/course_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/course.dart';
import 'package:easyedubd_app/shared/widgets/App_cached_image.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/drm_lesson_player.dart';
import 'package:easyedubd_app/features/presentation/screens/payments/checkout_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/widgets/free_lessons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:posthog_flutter/posthog_flutter.dart';

class CourseDetailsScreen extends ConsumerWidget {
  final int courseId;

  const CourseDetailsScreen({super.key, required this.courseId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final courseAsync = ref.watch(courseByIdProvider(courseId));
    final accessService = CourseAccessService();

    return courseAsync.when(
      // Don't block the whole page with a spinner — show a skeleton that
      // matches the real layout so the screen feels instant.
      loading: () => _CourseDetailsSkeleton(courseId: courseId),
      error: (e, _) => Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => context.pop(),
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off_outlined, size: 48, color: Colors.grey),
                const SizedBox(height: 12),
                const Text(
                  'Could not load this course.\nPlease check your connection and try again.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => refreshCourseById(ref, courseId),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
      data: (course) {
        if (course == null) {
          return Scaffold(
            appBar: AppBar(
              leading: IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => context.pop(),
              ),
            ),
            body: const Center(child: Text('Course not found')),
          );
        }

        // For enrolledCourseIds we don't block rendering. While the
        // provider is still resolving (or if it errors out) we just
        // assume the user is not enrolled, which is the safe default.
        final enrolledCourseIdsAsync = ref.watch(enrolledCourseIdsProvider);
        final Set<int> enrolledCourseIds = enrolledCourseIdsAsync.maybeWhen(
          data: (ids) => ids,
          orElse: () => <int>{},
        );

        final hasCourseEnrollment = enrolledCourseIds.contains(course.id);

        // Only once we know: a buyer must not see "not bought" for a moment.
        final notBought = !course.is_free &&
            enrolledCourseIdsAsync.hasValue &&
            !hasCourseEnrollment;
        final freeCount = notBought
            ? course.chapters.fold<int>(0, (n, c) => n + freeLessonCount(c))
            : 0;

        return Scaffold(
          appBar: AppBar(
            title: Text(course.title),
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () => context.pop(),
            ),
          ),
          body: RefreshIndicator(
            onRefresh: () async {
              // Also re-check access, so a course the admin just gave the
              // student unlocks on pull.
              await refreshFromServer(ref);
              if (context.mounted) await refreshCourseById(ref, courseId);
            },
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverAppBar(
                  expandedHeight: 200,
                  automaticallyImplyLeading: false,
                  pinned: true,
                  flexibleSpace: FlexibleSpaceBar(
                    background: AppCachedImage(
                      url: course.imageUrl,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          course.description,
                          style: const TextStyle(fontSize: 16),
                        ),
                        const SizedBox(height: 16),
                        _CourseProgressBar(course: course),
                        if (freeCount > 0) ...[
                          const SizedBox(height: 16),
                          FreeLessonsNotice.course(freeCount),
                        ],
                        if (!hasCourseEnrollment && !course.is_free)
                          _AvailableInBundles(courseId: course.id),
                      ],
                    ),
                  ),
                ),
                SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final chapter = course.chapters[index];

                    final totalMinutes = chapter.lessons.fold<int>(
                      0,
                      (sum, lesson) => sum + lesson.duration.inMinutes,
                    );

                    final freeInChapter =
                        notBought ? freeLessonCount(chapter) : 0;

                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Card(
                        elevation: 2,
                        shadowColor: Colors.black12,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: ExpansionTile(
                            tilePadding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 10,
                            ),
                            childrenPadding: const EdgeInsets.only(
                              left: 12,
                              right: 12,
                              bottom: 12,
                            ),
                            leading: CircleAvatar(
                              backgroundColor: Theme.of(
                                context,
                              ).colorScheme.primary,
                              child: Text(
                                "${index + 1}",
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            title: Text(
                              chapter.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 17,
                              ),
                            ),
                            subtitle: Text(
                              "${chapter.lessons.length} Lessons • $totalMinutes mins"
                              "${freeInChapter > 0 ? ' • $freeInChapter free' : ''}",
                            ),
                            children: chapter.lessons.map((lesson) {
                              final canWatch = lesson.isOpenToAll ||
                                  accessService.canWatchLesson(
                                    isFree: course.is_free,
                                    hasCourseEnrollment: hasCourseEnrollment,
                                    hasBundleEnrollment: false,
                                  );
                              final showFreeTag = notBought &&
                                  lesson.isOpenToAll &&
                                  lesson.hasVideo;

                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Material(
                                  color: Colors.grey.shade50,
                                  borderRadius: BorderRadius.circular(14),
                                  child: ListTile(
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    title: Text(
                                      lesson.title,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    subtitle: Row(
                                      children: [
                                        if (lesson.hasVideo) ...[
                                          Text(
                                            "${lesson.duration.inMinutes} min",
                                          ),
                                        ],
                                        if (showFreeTag) ...[
                                          const SizedBox(width: 8),
                                          const FreeTag(),
                                        ],
                                        if (lesson.canDownload) ...[
                                          const SizedBox(width: 8),
                                          Icon(Icons.download_for_offline_outlined,
                                              size: 14, color: Colors.grey.shade600),
                                        ],
                                        if (canWatch && !lesson.hasVideo) ...[
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Colors.orange.shade100,
                                              borderRadius: BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              'Coming Soon',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: Colors.orange.shade800,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    leading: CircleAvatar(
                                      radius: 18,
                                      backgroundColor: !canWatch
                                          ? Colors.red.shade100
                                          : !lesson.hasVideo
                                              ? Colors.orange.shade100
                                              : Colors.green.shade100,
                                      child: Icon(
                                        !canWatch
                                            ? Icons.lock_rounded
                                            : !lesson.hasVideo
                                                ? Icons.schedule_rounded
                                                : Icons.play_arrow_rounded,
                                        color: !canWatch
                                            ? Colors.red
                                            : !lesson.hasVideo
                                                ? Colors.orange
                                                : Colors.green,
                                      ),
                                    ),
                                    trailing: Icon(
                                      canWatch
                                          ? !lesson.hasVideo
                                              ? Icons.hourglass_empty_rounded
                                              : Icons.arrow_forward_ios_rounded
                                          : Icons.lock_outline_rounded,
                                      size: 18,
                                      color: Colors.grey,
                                    ),
                                    onTap: () {
                                      if (!canWatch) {
                                        showLockedLessonDialog(context);
                                        return;
                                      }

                                      final args = LessonPlayerArgs.forLesson(
                                        course: course,
                                        chapterIndex: index,
                                        lesson: lesson,
                                        hasFullAccess: course.is_free ||
                                            hasCourseEnrollment,
                                      );

                                      if (lesson.isDrm) {
                                        context.push(
                                          '/drm-lesson',
                                          extra: DrmLessonArgs(
                                            lessonId: lesson.id,
                                            title: lesson.title,
                                            courseId: course.id,
                                            courseTitle: course.title,
                                            allowDownload: lesson.canDownload,
                                          ),
                                        );
                                      } else if (!lesson.hasVideo) {
                                        context.push(
                                          '/lesson',
                                          extra: lesson.title,
                                        );
                                      } else {
                                        context.push(
                                          '/lesson/${lesson.videoId}',
                                          extra: args,
                                        );
                                      }

                                      Future.delayed(const Duration(milliseconds: 300), () async {
                                        if (context.mounted) {
                                          await refreshCourseById(ref, courseId);
                                        }
                                      });
                                    },
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                    );
                  }, childCount: course.chapters.length),
                ),
              ],
            ),
          ),

          floatingActionButton:
              !hasCourseEnrollment &&
                  !course.is_free &&
                  course.price != null
              ? FloatingActionButton.extended(
                  onPressed: () async {
                    // 1. Capture the event in PostHog
                    await Posthog().capture(
                      eventName: 'enroll_button_clicked',
                      properties: {
                        'course_title': course.title,
                        'original_price': course.price!.toStringAsFixed(0),
                        'offer_price': (course.price! * 0.8)
                            .toStringAsFixed(0),
                      },
                    );

                    // Same price the button shows.
                    final offerPrice = double.parse(
                      (course.price! * 0.8).toStringAsFixed(0),
                    );
                    final config = await ref.read(appConfigProvider.future);
                    if (!config.paymentsEnabled) {
                      final opened = await openWhatsApp(
                        config.supportWhatsapp,
                        'Hello, I want to enroll in ${course.title}. '
                        'Price: ৳${offerPrice.toStringAsFixed(0)}',
                      );
                      if (!opened && context.mounted) context.push('/contact');
                      return;
                    }
                    if (!context.mounted) return;
                    context.push(
                      '/checkout',
                      extra: CheckoutArgs(
                        courseId: course.id,
                        title: course.title,
                        amount: offerPrice,
                      ),
                    );
                  },
                  backgroundColor: const Color(0xFFE6A817),
                  icon: const Icon(Icons.shopping_cart_checkout, color: Colors.white),
                  label: Text(
                    'Enroll Now ৳${(course.price! * 0.8).toStringAsFixed(0)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                )
              : null,
        );
      },
    );
  }
}

/// Bundles that include this course, shown to users who don't own it yet.
class _AvailableInBundles extends ConsumerWidget {
  const _AvailableInBundles({required this.courseId});

  final int courseId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bundles = (ref.watch(activeBundlesProvider).value ?? const [])
        .where((b) => b.courseIds.contains(courseId))
        .toList();
    if (bundles.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        children: [
          for (final bundle in bundles)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              color: Colors.indigo.shade50,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              child: ListTile(
                leading: const Icon(
                  Icons.collections_bookmark_rounded,
                  color: Colors.indigo,
                ),
                title: Text(
                  'Also in bundle: ${bundle.title}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  bundle.price == null
                      ? '${bundle.courseIds.length} courses together'
                      : '${bundle.courseIds.length} courses for '
                          '৳${bundle.price!.toStringAsFixed(0)}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/bundle/${bundle.id}'),
              ),
            ),
        ],
      ),
    );
  }
}

/// Skeleton placeholder that mirrors the real course-details layout so the
/// page renders instantly instead of being blocked by a centred spinner.
class _CourseDetailsSkeleton extends StatelessWidget {
  final int courseId;
  const _CourseDetailsSkeleton({required this.courseId});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          // Image header placeholder
          Container(
            height: 200,
            color: Colors.grey.shade300,
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _skeletonLine(height: 18, width: double.infinity),
                const SizedBox(height: 8),
                _skeletonLine(height: 14, width: 240),
                const SizedBox(height: 16),
                _skeletonLine(height: 10, width: double.infinity),
                const SizedBox(height: 6),
                _skeletonLine(height: 10, width: 200),
              ],
            ),
          ),
          // 3 fake chapter cards
          for (int i = 0; i < 3; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Card(
                elevation: 2,
                shadowColor: Colors.black12,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _skeletonLine(height: 14, width: 180),
                            const SizedBox(height: 8),
                            _skeletonLine(height: 11, width: 120),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _skeletonLine({required double height, required double width}) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.grey.shade300,
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }
}

class _CourseProgressBar extends ConsumerWidget {
  final Course course;

  const _CourseProgressBar({required this.course});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final done =
        ref.watch(completedLessonIdsProvider).value ?? const <String>{};
    final total = course.totalLessons;
    final completed = course.completedLessonsIn(done);
    final percentage = course.completionPercentageIn(done);
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.play_circle_outline, size: 18, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Text(
              'Course Progress',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            Text(
              '$completed of $total lessons',
              style: theme.textTheme.bodySmall?.copyWith(
                color: Colors.grey.shade600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            minHeight: 8,
            value: percentage.clamp(0.0, 1.0),
            backgroundColor: Colors.grey.shade200,
            valueColor: AlwaysStoppedAnimation<Color>(
              percentage >= 1.0
                  ? Colors.green
                  : theme.colorScheme.primary,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${(percentage * 100).toStringAsFixed(0)}% completed',
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w600,
            color: percentage >= 1.0 ? Colors.green : theme.colorScheme.primary,
          ),
        ),
      ],
    );
  }
}
