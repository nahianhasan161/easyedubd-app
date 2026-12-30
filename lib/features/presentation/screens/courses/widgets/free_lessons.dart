import 'package:easyedubd_app/features/presentation/screens/courses/models/chapter.dart';
import 'package:flutter/material.dart';

/// Lessons of [chapter] a student can play without buying the course.
int freeLessonCount(Chapter chapter) =>
    chapter.lessons.where((l) => l.isOpenToAll && l.hasVideo).length;

/// Marks one lesson that needs no purchase.
class FreeTag extends StatelessWidget {
  const FreeTag({super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.green.shade600,
          borderRadius: BorderRadius.circular(6),
        ),
        child: const Text(
          'FREE',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      );
}

/// Tells a student who hasn't bought the course what is open and why.
class FreeLessonsNotice extends StatelessWidget {
  const FreeLessonsNotice({
    super.key,
    required this.title,
    required this.message,
  });

  /// On the course page.
  FreeLessonsNotice.course(int count, {super.key})
      : title = count == 1
            ? '1 free class in this course'
            : '$count free classes in this course',
        message = 'You have not bought this course yet. Classes marked FREE '
            'are open to you. Enroll to unlock the rest.';

  /// Under the player.
  const FreeLessonsNotice.lesson({super.key})
      : title = 'This class is free',
        message = 'You can watch it without buying the course. '
            'Enroll to unlock all classes.';

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.green.shade50,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.green.shade200),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.lock_open_rounded, color: Colors.green.shade700),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Colors.green.shade900,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    message,
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.green.shade900,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}
