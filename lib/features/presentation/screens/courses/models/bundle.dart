class Bundle {
  final int id;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final String title;
  final String description;
  final String imageUrl;
  final bool isActive;

  /// In taka. Stored x100 in `bundle.price` (same as `course.price`).
  /// Null until migration 0010 is applied or when no price is set.
  final double? price;

  /// Ids of the courses in this bundle (from the embedded
  /// `bundle_courses(course_id)` relation; empty if not selected).
  final List<int> courseIds;

  const Bundle({
    required this.id,
    required this.createdAt,
    this.updatedAt,
    required this.title,
    required this.description,
    required this.imageUrl,
    required this.isActive,
    this.price,
    this.courseIds = const [],
  });

  factory Bundle.fromJson(Map<String, dynamic> json) {
    final links = json['bundle_courses'] as List? ?? const [];
    final courseIds = <int>[];
    for (final link in links) {
      final id = link is Map ? link['course_id'] : null;
      if (id is num && !courseIds.contains(id.toInt())) {
        courseIds.add(id.toInt());
      }
    }
    final rawPrice = json['price'];
    return Bundle(
      id: (json['id'] as num).toInt(),
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: json['updated_at'] != null
          ? DateTime.parse(json['updated_at'] as String)
          : null,
      title: json['title'] as String? ?? '',
      description: json['description'] as String? ?? '',
      imageUrl: json['image_url'] as String? ?? '',
      isActive: json['is_active'] as bool? ?? false,
      price: rawPrice is num ? rawPrice.toDouble() / 100 : null,
      courseIds: courseIds,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
      'title': title,
      'description': description,
      'image_url': imageUrl,
      'is_active': isActive,
      'price': price == null ? null : price! * 100,
      'bundle_courses': [
        for (final id in courseIds) {'course_id': id},
      ],
    };
  }

  /// True when every course in the bundle is in [enrolledCourseIds]
  /// (which already includes courses granted through bundle enrollments).
  bool isOwnedBy(Set<int> enrolledCourseIds) =>
      courseIds.isNotEmpty && courseIds.every(enrolledCourseIds.contains);
}
