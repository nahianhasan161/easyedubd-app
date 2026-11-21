import 'chapter.dart';
import 'promotion.dart';

class Course {
  final int id;
  final String title;
  final String description;
  final String imageUrl;
  final double progress;
  final bool is_free;
  final String status;
  final String year;
  final String subject;
  final List<Chapter> chapters;
  List<Promotion> promotions;
  final double? price;
  final int? position;

  /// `academic_level.id` (SSC, HSC, NU...). Null until an admin assigns it.
  final int? levelId;

  Course({
    required this.id,
    required this.title,
    required this.description,
    required this.imageUrl,
    required this.progress,
    required this.is_free,
    required this.status,
    required this.year,
    required this.subject,
    required this.chapters,
    this.promotions = const [],
    this.price,
    this.position,
    this.levelId,
  });

  factory Course.fromJson(Map<String, dynamic> json) {
    final promotionsJson = json['promotions'] as List<dynamic>? ?? const [];
    final promotions = promotionsJson
        .map((e) => Promotion.fromJson(e as Map<String, dynamic>))
        .toList();

    return Course(
      id: (json['id'] as num).toInt(),
      title: json['title'] ?? '',
      description: json['description'] ?? '',
      imageUrl: json['imageUrl'] ?? '',
      progress: (json['progress'] ?? 0.0).toDouble(),
      status: json['status'] ?? 'published',
      year: json['year'] ?? '',
      subject: json['subject'] ?? '',
      is_free: (json['is_free'] ?? true),
      chapters: (json['chapter'] as List? ?? [])
          .map((e) => Chapter.fromJson(e as Map<String, dynamic>))
          .toList(),
      promotions: promotions,
      price: json['price'] == null
          ? null
          : ((json['price'] as num).toDouble() / 100),
      position: json['position'] == null
          ? null
          : (json['position'] as num).toInt(),
      levelId: json['level_id'] == null
          ? null
          : (json['level_id'] as num).toInt(),
    );
  }

  double? get effectivePrice {
    if (is_free || price == null) return price;
    Promotion? best;
    for (final p in promotions) {
      if (best == null) {
        best = p;
        continue;
      }
      final bestDiscounted = best.discountedPrice(price!);
      final pDiscounted = p.discountedPrice(price!);
      if (pDiscounted != null &&
          (bestDiscounted == null || pDiscounted < bestDiscounted)) {
        best = p;
      }
    }
    return best?.discountedPrice(price!) ?? price;
  }

  Promotion? get appliedPromotion {
    if (is_free || price == null) return null;
    Promotion? best;
    for (final p in promotions) {
      if (best == null) {
        best = p;
        continue;
      }
      final bestDiscounted = best.discountedPrice(price!);
      final pDiscounted = p.discountedPrice(price!);
      if (pDiscounted != null &&
          (bestDiscounted == null || pDiscounted < bestDiscounted)) {
        best = p;
      }
    }
    final finalPrice = best?.discountedPrice(price!);
    if (finalPrice == null || finalPrice >= price!) return null;
    return best;
  }

  double? get savedAmount {
    if (is_free || price == null) return null;
    final effective = effectivePrice;
    if (effective == null || effective >= price!) return null;
    return price! - effective;
  }

  double? get bestDiscountPercentage {
    if (is_free || price == null || price == 0) return null;
    final saved = savedAmount;
    if (saved == null || saved <= 0) return null;
    return (saved / price!) * 100;
  }

  int get totalLessons {
    return chapters.fold<int>(0, (sum, chapter) => sum + chapter.lessons.length);
  }

  /// Number of this course's lessons in [completedLessonIds] (the
  /// signed-in user's progress from `completedLessonIdsProvider`).
  int completedLessonsIn(Set<String> completedLessonIds) {
    return chapters.fold<int>(0, (sum, chapter) {
      return sum +
          chapter.lessons
              .where((lesson) => completedLessonIds.contains(lesson.id))
              .length;
    });
  }

  double completionPercentageIn(Set<String> completedLessonIds) {
    if (totalLessons == 0) return 0.0;
    return completedLessonsIn(completedLessonIds) / totalLessons;
  }
}
