import 'package:easyedubd_app/features/presentation/screens/admin/public_lessons_repository.dart';
import 'package:easyedubd_app/shared/widgets/confirm_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

/// Admin: lessons whose YouTube video is public can open for everyone,
/// automatically. Shows exactly which ones before anything is opened.
class PublicLessonsScreen extends ConsumerStatefulWidget {
  const PublicLessonsScreen({super.key});

  @override
  ConsumerState<PublicLessonsScreen> createState() =>
      _PublicLessonsScreenState();
}

class _PublicLessonsScreenState extends ConsumerState<PublicLessonsScreen> {
  bool _busy = false;

  Future<void> _run(Future<void> Function(PublicLessonsRepository) job) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await job(ref.read(publicLessonsRepositoryProvider));
    } catch (e) {
      messenger.showSnackBar(SnackBar(
        content: Text(e is PublicLessonsException
            ? e.message
            : 'Something went wrong. Please try again.'),
      ));
    }
    if (!mounted) return;
    ref.invalidate(publicLessonsReportProvider);
    setState(() => _busy = false);
  }

  /// Goes to the lesson itself, to see it or put in another video.
  Future<void> _openLesson(LessonYoutubeStatus lesson) async {
    if (_busy) return;
    await _run((r) async {
      final page = await r.editPage(lesson.lessonId);
      if (page == null) {
        throw const PublicLessonsException('This lesson no longer exists.');
      }
      if (mounted) await context.push(page.path, extra: page.chapterTitle);
    });
  }

  /// Shows which video(s) a lesson is about, so an admin can compare them.
  Future<void> _showVideos(LessonYoutubeStatus lesson) async {
    final copyId = lesson.publicCopyId;
    final edit = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                lesson.lessonTitle,
                style: Theme.of(sheet).textTheme.titleMedium,
              ),
              Text(lesson.courseTitle),
              const SizedBox(height: 12),
              _VideoTile(
                label: 'Video in the app (${lesson.privacy})',
                videoId: lesson.videoId,
              ),
              if (copyId != null)
                _VideoTile(
                  label: 'Public video with the same name',
                  videoId: copyId,
                ),
              const SizedBox(height: 4),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(sheet, true),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Edit this lesson'),
              ),
            ],
          ),
        ),
      ),
    );
    if (edit == true && mounted) await _openLesson(lesson);
  }

  Future<void> _toggleAuto(PublicLessonsReport report, bool value) async {
    final n = report.opensInPaidCourses;
    final ok = await showConfirmDialog(
      context,
      title: value ? 'Open public lessons?' : 'Lock them again?',
      content: value
          ? '$n lessons of paid courses will be free for every student. '
              'A video you make public later opens by itself, and one you make '
              'unlisted locks again.'
          : 'Lessons that opened because their video is public will need an '
              'enrollment again.',
      confirmLabel: value ? 'Open' : 'Lock',
      isDestructive: !value,
    );
    if (ok && mounted) await _run((r) => r.setAutoUnlock(value));
  }

  @override
  Widget build(BuildContext context) {
    final report = ref.watch(publicLessonsReportProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Free YouTube Lessons'),
        bottom: _busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(publicLessonsReportProvider.future),
        child: report.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(
            padding: const EdgeInsets.fromLTRB(24, 120, 24, 24),
            children: [
              const Icon(Icons.cloud_off_outlined, size: 48, color: Colors.grey),
              const SizedBox(height: 12),
              Text(
                e is PublicLessonsException
                    ? e.message
                    : 'Couldn\'t load. Pull down to try again.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
          data: _buildReport,
        ),
      ),
    );
  }

  Widget _buildReport(PublicLessonsReport r) {
    final checked = r.lastRunAt;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Card(
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('Open public lessons automatically'),
                subtitle: const Text(
                  'Public on YouTube = free in the app. Unlisted = locked.',
                ),
                value: r.autoUnlock,
                // First look at the list, then switch on.
                onChanged: _busy || (checked == null && !r.autoUnlock)
                    ? null
                    : (v) => _toggleAuto(r, v),
              ),
              ListTile(
                title: Text(checked == null
                    ? 'Not checked yet'
                    : 'Checked ${_when(checked)}'),
                subtitle: r.lastError == null
                    ? null
                    : Text(
                        'Last check failed: ${r.lastError}',
                        style: const TextStyle(color: Colors.red),
                      ),
                trailing: FilledButton(
                  onPressed: _busy ? null : () => _run((x) => x.checkNow()),
                  child: const Text('Check now'),
                ),
              ),
            ],
          ),
        ),
        if (checked != null) ...[
          _Section(
            title: 'Public on YouTube',
            subtitle: r.autoUnlock
                ? 'These are open to every student.'
                : 'These will open when you turn the switch on.',
            lessons: r.public,
            onTap: _showVideos,
          ),
          _Section(
            title: 'Has a public copy',
            subtitle: 'The app uses an unlisted video, but a public one has the '
                'same name. Tap one to see both videos. Switch on the ones '
                'that should be free.',
            lessons: r.copies,
            onTap: _showVideos,
            trailing: (l) => Switch(
              value: l.isFreePreview,
              onChanged: _busy
                  ? null
                  : (v) => _run((x) => x.setFree(l.lessonId, v)),
            ),
          ),
          _Section(
            title: 'Video not found',
            subtitle: 'Deleted, private or a wrong link. Students can\'t play '
                'these. Tap one to open it and fix the video ID, then press '
                'Check now.',
            lessons: r.unavailable,
            onTap: _openLesson,
          ),
        ],
      ],
    );
  }

  static String _when(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.day)}/${two(t.month)}/${t.year} ${two(t.hour)}:${two(t.minute)}';
  }
}

/// One YouTube video: its picture and a tap that opens it on YouTube.
class _VideoTile extends StatelessWidget {
  const _VideoTile({required this.label, required this.videoId});

  final String label;
  final String videoId;

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.https('www.youtube.com', '/watch', {'v': videoId}),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}
    if (!opened) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Couldn\'t open YouTube.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _open(context),
        child: Row(
          children: [
            Image.network(
              'https://i.ytimg.com/vi/$videoId/mqdefault.jpg',
              width: 128,
              height: 72,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox(
                width: 128,
                height: 72,
                child: Icon(Icons.play_circle_outline),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label),
                  Text(
                    'Watch on YouTube',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.all(12),
              child: Icon(Icons.open_in_new, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.subtitle,
    required this.lessons,
    required this.onTap,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final List<LessonYoutubeStatus> lessons;
  final void Function(LessonYoutubeStatus) onTap;
  final Widget Function(LessonYoutubeStatus)? trailing;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        title: Text('$title (${lessons.length})'),
        subtitle: Text(subtitle),
        children: [
          // The list can hold hundreds of lessons; build only what shows.
          if (lessons.isNotEmpty)
            SizedBox(
              height: (lessons.length * 64.0).clamp(64.0, 420.0),
              child: ListView.builder(
                itemCount: lessons.length,
                itemExtent: 64,
                itemBuilder: (_, i) {
                  final l = lessons[i];
                  return ListTile(
                    title: Text(
                      l.lessonTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      l.courseIsFree
                          ? '${l.courseTitle} (free course)'
                          : l.courseTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing:
                        trailing?.call(l) ?? const Icon(Icons.chevron_right),
                    onTap: () => onTap(l),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
