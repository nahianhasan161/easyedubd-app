import 'package:easyedubd_app/features/presentation/screens/admin/bundle_management_repository.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/course_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/bundle.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/course.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/providers/course_provider.dart';
import 'package:easyedubd_app/shared/widgets/App_cached_image.dart';
import 'package:easyedubd_app/shared/widgets/confirm_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

void _snack(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(text), backgroundColor: error ? Colors.red : null),
  );
}

String _errorText(Object e) => e is StateError ? e.message : '$e';

/// Admin list of bundles: create, edit, hide, delete, manage courses.
class AdminBundleManagementScreen extends ConsumerWidget {
  const AdminBundleManagementScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(adminBundlesProvider);
    await ref.read(adminBundlesProvider.future);
  }

  Future<void> _showBundleDialog(
    BuildContext context,
    WidgetRef ref, [
    Bundle? bundle,
  ]) async {
    final title = TextEditingController(text: bundle?.title ?? '');
    final description = TextEditingController(text: bundle?.description ?? '');
    final imageUrl = TextEditingController(text: bundle?.imageUrl ?? '');
    final price = TextEditingController(
      text: bundle?.price == null ? '' : bundle!.price!.toStringAsFixed(0),
    );
    var isActive = bundle?.isActive ?? true;
    var saving = false;
    String? error;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> save() async {
            final priceText = price.text.trim();
            final parsedPrice =
                priceText.isEmpty ? null : double.tryParse(priceText);
            if (title.text.trim().isEmpty) {
              setDialogState(() => error = 'Title is required');
              return;
            }
            if (priceText.isNotEmpty && (parsedPrice == null || parsedPrice < 0)) {
              setDialogState(() => error = 'Price must be a positive number');
              return;
            }
            setDialogState(() {
              saving = true;
              error = null;
            });
            try {
              final priceSaved =
                  await ref.read(adminBundleRepositoryProvider).saveBundle(
                        id: bundle?.id,
                        title: title.text.trim(),
                        description: description.text.trim(),
                        imageUrl: imageUrl.text.trim(),
                        isActive: isActive,
                        price: parsedPrice,
                      );
              await refreshStudentCourseCaches(ref);
              ref.invalidate(adminBundlesProvider);
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
              if (context.mounted) {
                _snack(
                  context,
                  priceSaved
                      ? (bundle == null ? 'Bundle created' : 'Bundle updated')
                      : 'Saved, but the price needs migration 0010 on the database',
                  error: !priceSaved,
                );
              }
            } catch (e) {
              setDialogState(() {
                saving = false;
                error = _errorText(e);
              });
            }
          }

          return AlertDialog(
            title: Text(bundle == null ? 'Create Bundle' : 'Edit Bundle'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: title,
                    decoration: const InputDecoration(labelText: 'Title'),
                  ),
                  TextField(
                    controller: description,
                    decoration: const InputDecoration(labelText: 'Description'),
                    maxLines: 3,
                    minLines: 1,
                  ),
                  TextField(
                    controller: imageUrl,
                    decoration: const InputDecoration(labelText: 'Image URL'),
                  ),
                  TextField(
                    controller: price,
                    decoration: const InputDecoration(
                      labelText: 'Price (৳)',
                      helperText: 'Leave empty to hide the price',
                    ),
                    keyboardType: TextInputType.number,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Active'),
                    subtitle: const Text('Shown to students on the dashboard'),
                    value: isActive,
                    onChanged: (v) => setDialogState(() => isActive = v),
                  ),
                  if (error != null)
                    Text(error!, style: const TextStyle(color: Colors.red)),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: saving ? null : save,
                child: saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, Bundle bundle) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Delete Bundle',
      content: 'Delete "${bundle.title}"? The courses themselves are not deleted.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!ok) return;
    try {
      await ref.read(adminBundleRepositoryProvider).deleteBundle(bundle.id);
      await refreshStudentCourseCaches(ref);
      ref.invalidate(adminBundlesProvider);
      if (context.mounted) _snack(context, 'Bundle deleted');
    } catch (e) {
      if (context.mounted) _snack(context, _errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bundlesAsync = ref.watch(adminBundlesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Bundles')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showBundleDialog(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('New Bundle'),
      ),
      body: RefreshIndicator(
        onRefresh: () => _refresh(ref),
        child: bundlesAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(
            children: [
              const SizedBox(height: 80),
              const Icon(Icons.error_outline, size: 48, color: Colors.grey),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Could not load bundles: $e', textAlign: TextAlign.center),
              ),
              Center(
                child: FilledButton.icon(
                  onPressed: () => _refresh(ref),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
              ),
            ],
          ),
          data: (bundles) {
            if (bundles.isEmpty) {
              return ListView(
                children: const [
                  SizedBox(height: 120),
                  Center(child: Text('No bundles yet. Tap "New Bundle" to create one.')),
                ],
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
              itemCount: bundles.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final b = bundles[index];
                final count = b.courseIds.length;
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: b.isActive
                          ? Colors.indigo.shade50
                          : Colors.grey.shade200,
                      child: Icon(
                        Icons.collections_bookmark_rounded,
                        color: b.isActive ? Colors.indigo : Colors.grey,
                      ),
                    ),
                    title: Text(b.title.isEmpty ? 'Untitled bundle' : b.title),
                    subtitle: Text([
                      '$count ${count == 1 ? 'course' : 'courses'}',
                      if (b.price != null) '৳${b.price!.toStringAsFixed(0)}',
                      b.isActive ? 'Active' : 'Hidden',
                    ].join(' • ')),
                    onTap: () => context.push(
                      '/admin/bundles/${b.id}/courses',
                      extra: b.title,
                    ),
                    trailing: PopupMenuButton<String>(
                      onSelected: (action) {
                        switch (action) {
                          case 'courses':
                            context.push('/admin/bundles/${b.id}/courses', extra: b.title);
                          case 'edit':
                            _showBundleDialog(context, ref, b);
                          case 'delete':
                            _delete(context, ref, b);
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'courses', child: Text('Manage courses')),
                        PopupMenuItem(value: 'edit', child: Text('Edit')),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text('Delete', style: TextStyle(color: Colors.red)),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// Courses inside one bundle: add and remove.
class AdminBundleCoursesScreen extends ConsumerWidget {
  const AdminBundleCoursesScreen({
    super.key,
    required this.bundleId,
    required this.bundleTitle,
  });

  final int bundleId;
  final String bundleTitle;

  Future<void> _afterWrite(WidgetRef ref) async {
    await refreshStudentCourseCaches(ref);
    ref.invalidate(adminBundleCoursesProvider(bundleId));
    ref.invalidate(adminBundlesProvider);
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, Course course) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Remove Course',
      content:
          'Remove "${course.title}" from this bundle? Students enrolled through the bundle lose access to it.',
      confirmLabel: 'Remove',
      isDestructive: true,
    );
    if (!ok) return;
    try {
      await ref
          .read(adminBundleRepositoryProvider)
          .removeCourse(bundleId: bundleId, courseId: course.id);
      await _afterWrite(ref);
    } catch (e) {
      if (context.mounted) _snack(context, 'Could not remove: $e', error: true);
    }
  }

  Future<void> _showAddDialog(
    BuildContext context,
    WidgetRef ref,
    Set<int> alreadyAdded,
  ) async {
    final search = TextEditingController();
    final added = {...alreadyAdded};
    var results = <Course>[];
    var loading = false;
    var started = false;
    int? addingId;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> runSearch(String term) async {
            setDialogState(() => loading = true);
            try {
              final page = await ref.read(
                coursesProvider(
                  CoursesQuery(page: 1, search: term.trim().isEmpty ? null : term.trim()),
                ).future,
              );
              if (search.text == term) {
                setDialogState(() {
                  results = page.items;
                  loading = false;
                });
              }
            } catch (_) {
              setDialogState(() => loading = false);
            }
          }

          if (!started) {
            // First open: show the latest courses.
            started = true;
            loading = true;
            Future.microtask(() => runSearch(''));
          }

          return AlertDialog(
            title: const Text('Add Course to Bundle'),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: search,
                    decoration: const InputDecoration(
                      hintText: 'Search courses...',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                    ),
                    onChanged: (value) => Future.delayed(
                      const Duration(milliseconds: 400),
                      () {
                        if (search.text == value) runSearch(value);
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (loading) const LinearProgressIndicator(minHeight: 2),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: results.length,
                      itemBuilder: (context, i) {
                        final course = results[i];
                        final isAdded = added.contains(course.id);
                        return ListTile(
                          title: Text(course.title),
                          subtitle: Text(
                            course.is_free
                                ? 'Free'
                                : '৳${(course.price ?? 0).toStringAsFixed(0)}',
                          ),
                          trailing: addingId == course.id
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : Icon(
                                  isAdded ? Icons.check_circle : Icons.add_circle_outline,
                                  color: isAdded ? Colors.green : null,
                                ),
                          onTap: isAdded || addingId != null
                              ? null
                              : () async {
                                  setDialogState(() => addingId = course.id);
                                  try {
                                    await ref
                                        .read(adminBundleRepositoryProvider)
                                        .addCourse(bundleId: bundleId, courseId: course.id);
                                    added.add(course.id);
                                    await _afterWrite(ref);
                                  } catch (e) {
                                    if (dialogContext.mounted) {
                                      _snack(dialogContext, 'Could not add: $e', error: true);
                                    }
                                  }
                                  setDialogState(() => addingId = null);
                                },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Done'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final coursesAsync = ref.watch(adminBundleCoursesProvider(bundleId));
    final current = coursesAsync.value ?? const <Course>[];
    final total = current.fold<double>(
      0,
      (s, c) => s + (c.is_free ? 0 : (c.price ?? 0)),
    );

    return Scaffold(
      appBar: AppBar(title: Text(bundleTitle)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: coursesAsync.hasValue
            ? () => _showAddDialog(context, ref, {for (final c in current) c.id})
            : null,
        icon: const Icon(Icons.add),
        label: const Text('Add Course'),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(adminBundleCoursesProvider(bundleId));
          await ref.read(adminBundleCoursesProvider(bundleId).future);
        },
        child: coursesAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(
            children: [
              const SizedBox(height: 80),
              Center(child: Text('Could not load courses: $e')),
            ],
          ),
          data: (courses) {
            if (courses.isEmpty) {
              return ListView(
                children: const [
                  SizedBox(height: 120),
                  Center(child: Text('No courses in this bundle yet.')),
                ],
              );
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                  child: Text(
                    '${courses.length} courses • ৳${total.toStringAsFixed(0)} if bought separately',
                    style: TextStyle(color: Colors.grey.shade700),
                  ),
                ),
                for (final course in courses)
                  Card(
                    child: ListTile(
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: 56,
                          height: 40,
                          child: course.imageUrl.isEmpty
                              ? ColoredBox(color: Colors.grey.shade200)
                              : AppCachedImage(url: course.imageUrl),
                        ),
                      ),
                      title: Text(course.title),
                      subtitle: Text(
                        course.is_free
                            ? 'Free'
                            : '৳${(course.price ?? 0).toStringAsFixed(0)}',
                      ),
                      trailing: IconButton(
                        tooltip: 'Remove from bundle',
                        icon: const Icon(Icons.remove_circle_outline, color: Colors.red),
                        onPressed: () => _remove(context, ref, course),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
