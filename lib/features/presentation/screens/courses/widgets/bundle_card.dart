import 'package:easyedubd_app/features/presentation/screens/courses/models/bundle.dart';
import 'package:easyedubd_app/shared/widgets/App_cached_image.dart';
import 'package:easyedubd_app/shared/widgets/dashboard_section.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

String formatTaka(double value) => '৳${value.toStringAsFixed(0)}';

/// A bundle in a horizontal list: cover, course count, title, price.
class BundleCard extends StatelessWidget {
  const BundleCard({
    super.key,
    required this.bundle,
    required this.onTap,
    this.coursesTotal,
    this.isOwned = false,
  });

  final Bundle bundle;
  final VoidCallback onTap;

  /// Sum of the included courses' prices, shown struck through when it's
  /// higher than the bundle price.
  final double? coursesTotal;
  final bool isOwned;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final price = bundle.price;
    final total = coursesTotal;
    final showSaving = price != null && total != null && total > price;
    final count = bundle.courseIds.length;

    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      elevation: 1,
      shadowColor: Colors.black12,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 112,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (bundle.imageUrl.isNotEmpty)
                    AppCachedImage(url: bundle.imageUrl)
                  else
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.deepPurple.shade400,
                            Colors.indigo.shade300,
                          ],
                        ),
                      ),
                      child: const Icon(
                        Icons.collections_bookmark_rounded,
                        color: Colors.white70,
                        size: 40,
                      ),
                    ),
                  Positioned(
                    left: 8,
                    top: 8,
                    child: _Badge(
                      icon: Icons.layers_rounded,
                      label: '$count ${count == 1 ? 'course' : 'courses'}',
                      color: Colors.black.withValues(alpha: 0.6),
                    ),
                  ),
                  if (isOwned)
                    const Positioned(
                      right: 8,
                      top: 8,
                      child: _Badge(
                        icon: Icons.check_circle_rounded,
                        label: 'Enrolled',
                        color: Colors.green,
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
                  children: [
                    Text(
                      bundle.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        if (price != null)
                          Text(
                            formatTaka(price),
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: Colors.deepPurple,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        if (showSaving) ...[
                          const SizedBox(width: 6),
                          Text(
                            formatTaka(total),
                            style: TextStyle(
                              color: Colors.grey.shade500,
                              fontSize: 12,
                              decoration: TextDecoration.lineThrough,
                            ),
                          ),
                        ],
                        const Spacer(),
                        Icon(
                          Icons.arrow_forward_rounded,
                          size: 18,
                          color: Colors.grey.shade500,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.label, required this.color});

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: Colors.white),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Dashboard row of active bundles. Renders nothing when there are none.
class BundlesSection extends StatelessWidget {
  const BundlesSection({
    super.key,
    required this.bundles,
    required this.coursePrices,
    required this.enrolledCourseIds,
  });

  final List<Bundle> bundles;

  /// Course id → regular price, for the struck-through total.
  final Map<int, double> coursePrices;
  final Set<int> enrolledCourseIds;

  @override
  Widget build(BuildContext context) {
    if (bundles.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: DashboardSection(
        title: 'Course Bundles',
        subtitle: 'Get several courses together for less',
        icon: Icons.collections_bookmark_rounded,
        accentColor: Colors.indigo,
        child: SizedBox(
          height: 200,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: bundles.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final bundle = bundles[index];
              final known = bundle.courseIds.where(coursePrices.containsKey);
              final total = known.length == bundle.courseIds.length
                  ? known.fold<double>(0, (s, id) => s + coursePrices[id]!)
                  : null;
              return SizedBox(
                width: 240,
                child: BundleCard(
                  bundle: bundle,
                  coursesTotal: total,
                  isOwned: bundle.isOwnedBy(enrolledCourseIds),
                  onTap: () => context.push('/bundle/${bundle.id}'),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
