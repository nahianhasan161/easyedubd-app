import 'package:easyedubd_app/core/downloads/offline_downloads.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/drm_lesson_player.dart';
import 'package:easyedubd_app/shared/widgets/confirm_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Downloaded lessons. Works without internet.
class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!OfflineDownloads.isSupported) {
      return Scaffold(
        appBar: AppBar(title: const Text('Downloads')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Offline downloads are available in the Android app.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final items = ref.watch(offlineDownloadsProvider);
    final notifier = ref.read(offlineDownloadsProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Downloads'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: notifier.refresh,
          ),
        ],
      ),
      body: items.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.download_outlined, size: 48, color: Colors.grey),
                    SizedBox(height: 12),
                    Text(
                      'No downloads yet.\nOpen a lesson and tap Download to '
                      'watch it later without internet.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: items.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final item = items[i];
                final r = item.record;
                return ListTile(
                  leading: _StateIcon(item: item),
                  title: Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text(_subtitle(item)),
                  onTap: item.isPlayable
                      ? () => context.push(
                            '/drm-lesson',
                            extra: DrmLessonArgs(
                              lessonId: r.lessonId,
                              title: r.title,
                              courseId: r.courseId,
                              courseTitle: r.courseTitle,
                              allowDownload: true,
                              offlineMediaId: r.mediaId,
                            ),
                          )
                      : null,
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) async {
                      switch (v) {
                        case 'pause':
                          notifier.pause(r.lessonId);
                        case 'resume':
                          notifier.resume(r.lessonId);
                        case 'delete':
                          final ok = await showConfirmDialog(
                            context,
                            title: 'Delete download?',
                            content: r.title,
                            confirmLabel: 'Delete',
                            isDestructive: true,
                          );
                          if (ok) await notifier.remove(r.lessonId);
                      }
                    },
                    itemBuilder: (_) => [
                      if (item.state == DownloadState.downloading)
                        const PopupMenuItem(value: 'pause', child: Text('Pause')),
                      if (item.state == DownloadState.paused)
                        const PopupMenuItem(value: 'resume', child: Text('Resume')),
                      const PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ],
                  ),
                );
              },
            ),
    );
  }

  static String _subtitle(DownloadItem item) {
    final course = item.record.courseTitle;
    final prefix = course.isEmpty ? '' : '$course · ';
    final exp = item.record.expiresAt;
    return switch (item.state) {
      DownloadState.completed => exp == null
          ? '${prefix}Ready offline'
          : '${prefix}Ready offline · expires ${_date(exp)}',
      DownloadState.downloading => '${prefix}Downloading ${item.percent}%',
      DownloadState.paused => '${prefix}Paused at ${item.percent}%',
      DownloadState.queued => '${prefix}Waiting…',
      DownloadState.failed => '${prefix}Failed. Delete and download again.',
      DownloadState.expired =>
        '${prefix}Expired. Go online and download again.',
    };
  }

  static String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

class _StateIcon extends StatelessWidget {
  const _StateIcon({required this.item});
  final DownloadItem item;

  @override
  Widget build(BuildContext context) {
    switch (item.state) {
      case DownloadState.completed:
        return const Icon(Icons.play_circle_fill, color: Colors.deepPurple, size: 36);
      case DownloadState.downloading:
      case DownloadState.queued:
        return SizedBox(
          width: 36,
          height: 36,
          child: CircularProgressIndicator(
            value: item.percent > 0 ? item.percent / 100 : null,
            strokeWidth: 3,
          ),
        );
      case DownloadState.paused:
        return const Icon(Icons.pause_circle_outline, size: 36);
      case DownloadState.failed:
      case DownloadState.expired:
        return const Icon(Icons.error_outline, color: Colors.redAccent, size: 36);
    }
  }
}
