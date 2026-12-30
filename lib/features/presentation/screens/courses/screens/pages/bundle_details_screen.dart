import 'package:easyedubd_app/core/config/app_config.dart';
import 'package:easyedubd_app/core/services/support_contact.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/course.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/providers/bundle_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/providers/course_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/widgets/bundle_card.dart';
import 'package:easyedubd_app/shared/widgets/App_cached_image.dart';
import 'package:easyedubd_app/features/presentation/screens/payments/checkout_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:posthog_flutter/posthog_flutter.dart';

class BundleDetailsScreen extends ConsumerWidget {
  const BundleDetailsScreen({super.key, required this.bundleId});

  final int bundleId;

  Future<void> _enroll(
    BuildContext context,
    WidgetRef ref,
    BundleDetails details,
  ) async {
    final bundle = details.bundle;
    final price = bundle.price;
    await Posthog().capture(
      eventName: 'bundle_enroll_button_clicked',
      properties: {
        'bundle_id': bundle.id,
        'bundle_title': bundle.title,
        'price': ?price?.toStringAsFixed(0),
        'course_count': details.courses.length,
      },
    );
    final config = await ref.read(appConfigProvider.future);
    // Priced bundles go through manual checkout (bKash/Nagad + TrxID)
    // once payments are switched on; until then, WhatsApp.
    if (price != null && config.paymentsEnabled) {
      if (!context.mounted) return;
      context.push(
        '/checkout',
        extra: CheckoutArgs(bundleId: bundle.id, title: bundle.title, amount: price),
      );
      return;
    }
    final priceText = price == null ? '' : ' Price: ${formatTaka(price)}';
    final opened = await openWhatsApp(
      config.supportWhatsapp,
      'Hello, I want to enroll in the bundle "${bundle.title}".$priceText',
    );
    if (!opened && context.mounted) context.push('/contact');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailsAsync = ref.watch(bundleDetailsProvider(bundleId));
    final enrolledIds =
        ref.watch(enrolledCourseIdsProvider).value ?? const <int>{};

    Future<void> refresh() => refreshBundles(ref, bundleId: bundleId);

    return detailsAsync.when(
      loading: () => Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off_outlined, size: 48, color: Colors.grey),
                const SizedBox(height: 12),
                const Text(
                  'Could not load this bundle.\nPlease check your connection and try again.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: refresh,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
      data: (details) {
        if (details == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('Bundle not found')),
          );
        }
        final bundle = details.bundle;
        final owned = bundle.isOwnedBy(enrolledIds);
        final price = bundle.price;
        final total = details.coursesTotal;
        final saving = price != null && total > price ? total - price : null;
        final theme = Theme.of(context);

        return Scaffold(
          body: RefreshIndicator(
            onRefresh: refresh,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverAppBar(
                  pinned: true,
                  expandedHeight: 200,
                  title: Text(bundle.title),
                  flexibleSpace: FlexibleSpaceBar(
                    background: bundle.imageUrl.isNotEmpty
                        ? AppCachedImage(url: bundle.imageUrl)
                        : DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  Colors.deepPurple.shade400,
                                  Colors.indigo.shade300,
                                ],
                              ),
                            ),
                          ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (owned)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.green.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Row(
                              children: [
                                Icon(Icons.check_circle, color: Colors.green),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'You have access to every course in this bundle.',
                                    style: TextStyle(
                                      color: Colors.green,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (bundle.description.isNotEmpty)
                          Text(
                            bundle.description,
                            style: const TextStyle(fontSize: 16),
                          ),
                        if (price != null) ...[
                          const SizedBox(height: 12),
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.end,
                            spacing: 8,
                            children: [
                              Text(
                                formatTaka(price),
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  color: Colors.deepPurple,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              if (saving != null) ...[
                                Text(
                                  formatTaka(total),
                                  style: TextStyle(
                                    color: Colors.grey.shade500,
                                    decoration: TextDecoration.lineThrough,
                                  ),
                                ),
                                Text(
                                  'Save ${formatTaka(saving)}',
                                  style: const TextStyle(
                                    color: Colors.green,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                        const SizedBox(height: 20),
                        Text(
                          '${details.courses.length} courses included',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (details.courses.isEmpty)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'No courses have been added to this bundle yet.',
                        style: TextStyle(color: Colors.grey),
                      ),
                    ),
                  ),
                SliverList.separated(
                  itemCount: details.courses.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final course = details.courses[index];
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: _BundleCourseTile(
                        course: course,
                        unlocked: course.is_free || enrolledIds.contains(course.id),
                      ),
                    );
                  },
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 96)),
              ],
            ),
          ),
          floatingActionButton: owned || details.courses.isEmpty
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => _enroll(context, ref, details),
                  backgroundColor: const Color(0xFFE6A817),
                  icon: const Icon(Icons.shopping_cart_checkout, color: Colors.white),
                  label: Text(
                    price == null
                        ? 'Enroll in Bundle'
                        : 'Enroll Now ${formatTaka(price)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ),
        );
      },
    );
  }
}

class _BundleCourseTile extends StatelessWidget {
  const _BundleCourseTile({required this.course, required this.unlocked});

  final Course course;
  final bool unlocked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meta = [
      if (course.subject.isNotEmpty) course.subject,
      if (course.year.isNotEmpty) course.year,
    ].join(' • ');
    return Material(
      color: Colors.grey.shade50,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/course/${course.id}'),
        child: Row(
          children: [
            SizedBox(
              width: 104,
              height: 72,
              child: course.imageUrl.isNotEmpty
                  ? AppCachedImage(url: course.imageUrl)
                  : ColoredBox(
                      color: Colors.grey.shade200,
                      child: const Icon(Icons.menu_book_rounded),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    course.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Icon(
                unlocked ? Icons.play_circle_fill_rounded : Icons.lock_outline_rounded,
                color: unlocked ? Colors.green : Colors.grey,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
