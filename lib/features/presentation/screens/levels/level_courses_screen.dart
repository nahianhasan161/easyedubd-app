import 'package:easyedubd_app/features/presentation/screens/courses/providers/course_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/widgets/course_card.dart';
import 'package:easyedubd_app/features/presentation/screens/levels/academic_level.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// All courses of one academic level (e.g. every HSC course).
class LevelCoursesScreen extends ConsumerWidget {
  const LevelCoursesScreen({super.key, required this.levelId, this.title});

  final int levelId;
  final String? title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final courses = ref.watch(levelCoursesProvider(levelId));
    final enrolled = ref.watch(enrolledCourseIdsProvider).value ?? const {};
    final levels = ref.watch(academicLevelsProvider).value ?? const [];
    final name = title ??
        levels.where((l) => l.id == levelId).map((l) => l.name).firstOrNull ??
        'Courses';

    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(levelCoursesProvider(levelId).future),
        child: courses.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(
            children: [
              const SizedBox(height: 120),
              const Center(child: Text('Couldn\'t load courses.')),
              Center(
                child: TextButton(
                  onPressed: () => ref.invalidate(levelCoursesProvider(levelId)),
                  child: const Text('Retry'),
                ),
              ),
            ],
          ),
          data: (list) {
            if (list.isEmpty) {
              return ListView(
                children: const [
                  SizedBox(height: 120),
                  Center(child: Text('No courses here yet. Coming soon!')),
                ],
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, i) {
                final course = list[i];
                return CourseCard(
                  course: course,
                  isEnrolled: course.is_free || enrolled.contains(course.id),
                  onTap: () => context.push('/course/${course.id}'),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// Horizontal "Browse by class" chips for the dashboard. Hidden when no
/// levels exist (before migration 0011).
class LevelChipsSection extends ConsumerWidget {
  const LevelChipsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final levels = ref.watch(academicLevelsProvider).value ?? const [];
    if (levels.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            'Browse by class',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: levels.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final level = levels[i];
              return ActionChip(
                avatar: const Icon(Icons.school_outlined, size: 18),
                label: Text(level.nameBn?.isNotEmpty == true
                    ? '${level.name} · ${level.nameBn}'
                    : level.name),
                onPressed: () => context.push(
                  '/level/${level.id}',
                  extra: level.name,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
