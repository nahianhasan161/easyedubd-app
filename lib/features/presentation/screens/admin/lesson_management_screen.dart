import 'package:easyedubd_app/features/presentation/screens/admin/course_management_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/course_management_repository.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/lessons.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/providers/course_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/profile/profile_provider.dart';
import 'package:easyedubd_app/shared/widgets/confirm_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AdminLessonManagementScreen extends ConsumerStatefulWidget {
  const AdminLessonManagementScreen({
    super.key,
    required this.chapterId,
    required this.chapterTitle,
    required this.courseId,
    this.openLessonId,
  });

  final int chapterId;
  final String chapterTitle;
  final int courseId;

  /// Opens this lesson's edit form at once.
  final int? openLessonId;

  @override
  ConsumerState<AdminLessonManagementScreen> createState() =>
      _AdminLessonManagementScreenState();
}

class _AdminLessonManagementScreenState
    extends ConsumerState<AdminLessonManagementScreen> {
  int _page = 1;
  final TextEditingController _searchController = TextEditingController();

  AdminLessonsQuery get _query => AdminLessonsQuery(
        chapterId: widget.chapterId,
        page: _page,
        search: _searchController.text.trim().isEmpty
            ? null
            : _searchController.text.trim(),
      );

  @override
  void initState() {
    super.initState();
    final id = widget.openLessonId;
    if (id != null && ref.read(isAdminProvider)) _openLesson(id);
  }

  Future<void> _openLesson(int id) async {
    try {
      final lesson =
          await ref.read(adminCourseManagementRepositoryProvider).getLesson(id);
      if (lesson != null && mounted) await _showLessonDialog(lesson);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Couldn\'t open the lesson. Pick it from the list.'),
      ));
    }
  }

  Future<void> _refresh() async {
    ref.invalidate(adminLessonsProvider(_query));
    await ref.read(adminLessonsProvider(_query).future);
  }

  void _applyFilters() {
    setState(() => _page = 1);
    ref.invalidate(adminLessonsProvider(_query));
  }

  Future<void> _showLessonDialog([Lesson? lesson]) async {
    final isEdit = lesson != null;
    final titleController = TextEditingController(text: lesson?.title ?? '');
    final descController = TextEditingController(text: lesson?.description ?? '');
    final videoIdController = TextEditingController(text: lesson?.videoId ?? '');
    final durationController = TextEditingController(
      text: lesson?.duration.inMinutes.toString() ?? '0',
    );
    final positionController = TextEditingController(
      text: (lesson?.position ?? 0).toString(),
    );
    bool isLocked = lesson?.isLocked ?? true;
    bool isCompleted = lesson?.isCompleted ?? false;
    String provider = lesson?.videoProvider ?? 'youtube';
    bool allowDownload = lesson?.allowDownload ?? false;
    bool freePreview = lesson?.isFreePreview ?? false;
    final vdoIdController = TextEditingController();
    if (lesson != null && lesson.isDrm) {
      try {
        vdoIdController.text = await ref
                .read(adminCourseManagementRepositoryProvider)
                .getVdoCipherId(lesson.id) ??
            '';
      } catch (_) {}
    }
    if (!mounted) return;
    String? errorText;

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(isEdit ? 'Edit Lesson' : 'Create Lesson'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (errorText != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      errorText!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(labelText: 'Title'),
                ),
                TextField(
                  controller: descController,
                  decoration: const InputDecoration(labelText: 'Description'),
                  maxLines: 3,
                ),
                DropdownButtonFormField<String>(
                  initialValue: provider,
                  decoration: const InputDecoration(labelText: 'Video source'),
                  items: const [
                    DropdownMenuItem(value: 'youtube', child: Text('YouTube (legacy)')),
                    DropdownMenuItem(
                        value: 'vdocipher', child: Text('VdoCipher (DRM, downloadable)')),
                  ],
                  onChanged: (v) => setDialogState(() => provider = v ?? 'youtube'),
                ),
                if (provider == 'youtube')
                  TextField(
                    controller: videoIdController,
                    decoration: const InputDecoration(labelText: 'YouTube Video ID'),
                  )
                else ...[
                  TextField(
                    controller: vdoIdController,
                    decoration: const InputDecoration(
                      labelText: 'VdoCipher Video ID',
                      helperText: 'From the VdoCipher dashboard. Students never see it.',
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Allow offline download'),
                    value: allowDownload,
                    onChanged: (v) => setDialogState(() => allowDownload = v),
                  ),
                ],
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Free preview'),
                  subtitle: const Text('Anyone can watch this lesson of a paid course'),
                  value: freePreview,
                  onChanged: (v) => setDialogState(() => freePreview = v),
                ),
                TextField(
                  controller: durationController,
                  decoration: const InputDecoration(labelText: 'Duration (minutes)'),
                  keyboardType: TextInputType.number,
                ),
                TextField(
                  controller: positionController,
                  decoration: const InputDecoration(labelText: 'Position'),
                  keyboardType: TextInputType.number,
                ),
                Row(
                  children: [
                    Switch(
                      value: isLocked,
                      onChanged: (value) {
                        setDialogState(() => isLocked = value);
                      },
                    ),
                    const SizedBox(width: 8),
                    Text(isLocked ? 'Locked' : 'Unlocked'),
                  ],
                ),
                Row(
                  children: [
                    Switch(
                      value: isCompleted,
                      onChanged: (value) {
                        setDialogState(() => isCompleted = value);
                      },
                    ),
                    const SizedBox(width: 8),
                    Text(isCompleted ? 'Completed' : 'Not completed'),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final title = titleController.text.trim();
                if (title.isEmpty) {
                  setDialogState(() => errorText = 'Title is required');
                  return;
                }

                final isDrm = provider == 'vdocipher';
                final vdoId = vdoIdController.text.trim();
                if (isDrm && vdoId.isEmpty) {
                  setDialogState(() => errorText = 'VdoCipher Video ID is required');
                  return;
                }

                try {
                  final duration = int.tryParse(durationController.text.trim());
                  final position = int.tryParse(positionController.text.trim());
                  final payload = {
                    'title': title,
                    'description': descController.text.trim(),
                    // DRM lessons keep the legacy column empty: old app
                    // versions then show "coming soon" instead of failing.
                    'videoId': isDrm ? '' : videoIdController.text.trim(),
                    'duration': duration ?? 0,
                    'chapter_id': widget.chapterId,
                    'position': position ?? 0,
                    'isComplete': isCompleted,
                    'isLock': isLocked,
                  };
                  // New columns are only sent when used, so saving plain
                  // YouTube lessons works before 0011 is applied. The free
                  // flag comes from 0012, which is live without 0011.
                  if (isDrm ||
                      allowDownload ||
                      (lesson != null &&
                          (lesson.isDrm || lesson.allowDownload))) {
                    payload['video_provider'] = provider;
                    payload['allow_download'] = isDrm && allowDownload;
                  }
                  if (freePreview || (lesson?.isFreePreview ?? false)) {
                    payload['is_free_preview'] = freePreview;
                  }

                  final repo = ref.read(adminCourseManagementRepositoryProvider);
                  final String lessonId;
                  if (isEdit) {
                    await repo.updateLesson(int.parse(lesson.id), payload);
                    lessonId = lesson.id;
                  } else {
                    lessonId = await repo.createLesson(payload);
                  }
                  if (isDrm) await repo.setVdoCipherId(lessonId, vdoId);
                  if (dialogContext.mounted) Navigator.of(dialogContext).pop(true);
                  await refreshStudentCourseCaches(ref);
                } catch (e) {
                  if (dialogContext.mounted) {
                    setDialogState(() => errorText = 'Error: $e');
                  }
                }
              },
              child: Text(isEdit ? 'Save' : 'Create'),
            ),
          ],
        ),
      ),
    );

    if (result == true && mounted) {
      _refresh();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(isEdit ? 'Lesson updated' : 'Lesson created')),
      );
    }
  }

  Future<void> _deleteLesson(int lessonId) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete Lesson',
      content: 'Are you sure you want to delete this lesson?',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (confirmed != true || !mounted) return;

    try {
      await ref
          .read(adminCourseManagementRepositoryProvider)
          .deleteLesson(lessonId);
      ref.invalidate(adminLessonsProvider(_query));
      await refreshStudentCourseCaches(ref);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Lesson deleted')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = ref.watch(isAdminProvider);
    final lessonsAsync = ref.watch(adminLessonsProvider(_query));

    return Scaffold(
      appBar: AppBar(title: Text('Lessons · ${widget.chapterTitle}')),
      body: !isAdmin
          ? const Center(
              child: Text(
                'You do not have permission to view this page.',
                style: TextStyle(fontSize: 16),
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          decoration: InputDecoration(
                            hintText: 'Search by lesson title',
                            prefixIcon: const Icon(Icons.search),
                            isDense: true,
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 12),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          textInputAction: TextInputAction.search,
                          onChanged: (value) {
                            Future.delayed(
                              const Duration(milliseconds: 400),
                              () {
                                if (mounted &&
                                    _searchController.text == value) {
                                  _applyFilters();
                                }
                              },
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        onPressed: _showLessonDialog,
                        icon: const Icon(Icons.add),
                        tooltip: 'Create Lesson',
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _refresh,
                    child: lessonsAsync.when(
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                       error: (e, _) => ListView(
                         children: [
                           const SizedBox(height: 40),
                           Center(
                             child: Padding(
                               padding: const EdgeInsets.all(16),
                               child: Column(
                                 children: [
                                   const Icon(Icons.wifi_off_rounded, size: 48, color: Colors.grey),
                                   const SizedBox(height: 16),
                                   Text('Error: $e'),
                                   const SizedBox(height: 20),
                                   FilledButton.icon(
                                     onPressed: _refresh,
                                     icon: const Icon(Icons.refresh),
                                     label: const Text('Retry'),
                                   ),
                                 ],
                               ),
                             ),
                           ),
                         ],
                       ),
                      data: (page) {
                        if (page.items.isEmpty) {
                          return const Center(
                            child: Text('No lessons found.'),
                          );
                        }

                        return Column(
                          children: [
                            Expanded(
                              child: ListView.separated(
                                padding: const EdgeInsets.all(12),
                                itemCount: page.items.length,
                                separatorBuilder: (_, _) =>
                                    const Divider(height: 1),
                                itemBuilder: (context, index) {
                                  final lesson = page.items[index];
                                  return ListTile(
                                    leading: CircleAvatar(
                                      backgroundColor: lesson.isLocked
                                          ? Colors.grey
                                          : !lesson.hasVideo
                                              ? Colors.orange
                                              : Colors.green,
                                      child: Icon(
                                        lesson.isLocked
                                            ? Icons.lock
                                            : !lesson.hasVideo
                                                ? Icons.schedule_rounded
                                                : Icons.play_arrow,
                                        color: Colors.white,
                                      ),
                                    ),
                                    title: Text(
                                      lesson.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    subtitle: Row(
                                      children: [
                                        if (lesson.hasVideo)
                                          Text(
                                            '${lesson.duration.inMinutes} min',
                                          ),
                                        if (lesson.hasVideo)
                                          const SizedBox(width: 6),
                                        if (lesson.isDrm)
                                          const Padding(
                                            padding: EdgeInsets.only(right: 6),
                                            child: Text('DRM',
                                                style: TextStyle(
                                                    fontWeight: FontWeight.w700,
                                                    color: Colors.deepPurple)),
                                          ),
                                        if (lesson.isFreePreview)
                                          const Padding(
                                            padding: EdgeInsets.only(right: 6),
                                            child: Text('Preview',
                                                style: TextStyle(
                                                    fontWeight: FontWeight.w700,
                                                    color: Colors.green)),
                                          ),
                                        Text(
                                          lesson.isCompleted ? 'Completed' : 'Not completed',
                                        ),
                                        if (!lesson.hasVideo) ...[
                                          const SizedBox(width: 8),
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
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          onPressed: () => _showLessonDialog(lesson),
                                          icon: const Icon(Icons.edit_outlined,
                                              color: Colors.blue),
                                          tooltip: 'Edit',
                                        ),
                                        IconButton(
                                          onPressed: () =>
                                              _deleteLesson(int.parse(lesson.id)),
                                          icon: const Icon(Icons.delete_outline,
                                              color: Colors.red),
                                          tooltip: 'Delete',
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                            _AdminLessonPaginationBar(
                              page: page,
                              onPrevious: _page > 1
                                  ? () => setState(() => _page--)
                                  : null,
                              onNext: _page < page.totalPages
                                  ? () => setState(() => _page++)
                                  : null,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _AdminLessonPaginationBar extends StatelessWidget {
  const _AdminLessonPaginationBar({
    required this.page,
    required this.onPrevious,
    required this.onNext,
  });

  final PaginatedAdminLessons page;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final totalPages = page.totalPages;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Colors.grey[300]!)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            '${page.start}–${page.end} of ${page.total}',
            style: const TextStyle(fontSize: 13),
          ),
          Row(
            children: [
              IconButton(
                onPressed: onPrevious,
                icon: const Icon(Icons.chevron_left),
                tooltip: 'Previous',
              ),
              Text('Page ${page.page} of ${totalPages == 0 ? 1 : totalPages}'),
              IconButton(
                onPressed: onNext,
                icon: const Icon(Icons.chevron_right),
                tooltip: 'Next',
              ),
            ],
          ),
        ],
      ),
    );
  }
}
