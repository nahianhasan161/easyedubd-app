import 'package:easyedubd_app/core/providers/course_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/bundle.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/course.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/repository/bundle_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final bundleRepositoryProvider = Provider<BundleRepository>((ref) {
  return BundleRepository(Supabase.instance.client);
});

/// Active bundles for the dashboard. Never errors (empty list instead), so
/// the dashboard keeps rendering offline or before the tables are readable.
final activeBundlesProvider = FutureProvider<List<Bundle>>((ref) async {
  try {
    return await ref.read(bundleRepositoryProvider).getActiveBundles();
  } catch (_) {
    return const <Bundle>[];
  }
});

class BundleDetails {
  const BundleDetails({required this.bundle, required this.courses});

  final Bundle bundle;

  /// The bundle's courses, in the bundle's order.
  final List<Course> courses;

  /// Sum of the courses' regular prices, for the "you save" line.
  double get coursesTotal =>
      courses.fold(0, (sum, c) => sum + (c.is_free ? 0 : (c.price ?? 0)));
}

final bundleDetailsProvider =
    FutureProvider.family<BundleDetails?, int>((ref, id) async {
  final bundle = await ref.read(bundleRepositoryProvider).getBundleById(id);
  if (bundle == null) return null;
  final fetched = await ref
      .read(courseRepositoryProvider)
      .getCoursesByIds(bundle.courseIds);
  final byId = {for (final c in fetched) c.id: c};
  return BundleDetails(
    bundle: bundle,
    courses: [
      for (final id in bundle.courseIds)
        if (byId[id] != null) byId[id]!,
    ],
  );
});

/// Pull-to-refresh for the bundle screens.
Future<void> refreshBundles(WidgetRef ref, {int? bundleId}) async {
  final repo = ref.read(bundleRepositoryProvider);
  try {
    await repo.getActiveBundles(forceRefresh: true);
    if (bundleId != null) await repo.getBundleById(bundleId, forceRefresh: true);
  } catch (_) {
    // Offline: keep showing cached data.
  }
  ref.invalidate(activeBundlesProvider);
  if (bundleId != null) ref.invalidate(bundleDetailsProvider(bundleId));
}
