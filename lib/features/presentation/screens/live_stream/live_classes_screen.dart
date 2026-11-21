import 'package:easyedubd_app/core/providers/supabase_provider.dart';
import 'package:easyedubd_app/core/security/playback_guard.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/providers/course_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/live_stream/live_class.dart';
import 'package:easyedubd_app/shared/widgets/secure_youtube_player.dart';
import 'package:easyedubd_app/shared/widgets/user_watermark.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

String _when(DateTime d) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  return '${d.day} ${months[d.month - 1]}, $h:$m ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// Live now / upcoming / recorded classes.
class LiveClassesScreen extends ConsumerWidget {
  const LiveClassesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final classes = ref.watch(liveClassesProvider);
    final enrolled = ref.watch(enrolledCourseIdsProvider).value ?? const {};

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Live Classes'),
          bottom: const TabBar(tabs: [
            Tab(text: 'Live / Upcoming'),
            Tab(text: 'Recorded'),
            Tab(text: 'My courses'),
          ]),
        ),
        body: classes.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Couldn\'t load live classes.'),
                TextButton(
                  onPressed: () => ref.invalidate(liveClassesProvider),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
          data: (all) {
            final upcoming = all.where((c) => c.isLiveNow || c.isUpcoming).toList()
              ..sort((a, b) {
                if (a.isLiveNow != b.isLiveNow) return a.isLiveNow ? -1 : 1;
                return a.startsAt.compareTo(b.startsAt);
              });
            final recorded = all.where((c) => c.isEnded).toList().reversed.toList();
            final mine = all
                .where((c) => c.courseId != null && enrolled.contains(c.courseId))
                .toList();
            Widget list(List<LiveClass> items, String empty) => RefreshIndicator(
                  onRefresh: () => ref.refresh(liveClassesProvider.future),
                  child: items.isEmpty
                      ? ListView(children: [
                          const SizedBox(height: 120),
                          Center(child: Text(empty)),
                        ])
                      : ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: items.length,
                          itemBuilder: (_, i) => _LiveClassTile(
                            liveClass: items[i],
                            hasAccess: items[i].isFree ||
                                (items[i].courseId != null &&
                                    enrolled.contains(items[i].courseId)),
                          ),
                        ),
                );
            return TabBarView(children: [
              list(upcoming, 'No upcoming classes right now.'),
              list(recorded, 'No recorded classes yet.'),
              list(mine, 'No classes for your courses yet.'),
            ]);
          },
        ),
      ),
    );
  }
}

class _LiveClassTile extends StatelessWidget {
  const _LiveClassTile({required this.liveClass, required this.hasAccess});

  final LiveClass liveClass;
  final bool hasAccess;

  @override
  Widget build(BuildContext context) {
    final c = liveClass;
    final badge = c.isLiveNow
        ? _Badge('LIVE', Colors.red)
        : c.isUpcoming
            ? _Badge('UPCOMING', Colors.deepPurple)
            : _Badge('RECORDED', Colors.blueGrey);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        leading: CircleAvatar(
          backgroundColor: hasAccess ? Colors.deepPurple.shade50 : Colors.grey.shade200,
          child: Icon(
            hasAccess ? Icons.live_tv : Icons.lock_outline,
            color: hasAccess ? Colors.deepPurple : Colors.grey,
          ),
        ),
        title: Text(c.title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              badge,
              _Badge(c.isFree ? 'FREE' : 'PAID', c.isFree ? Colors.green : Colors.orange),
              Text(_when(c.startsAt), style: const TextStyle(fontSize: 12)),
              if (c.teacherName?.isNotEmpty == true)
                Text('· ${c.teacherName}', style: const TextStyle(fontSize: 12)),
            ],
          ),
        ),
        onTap: () {
          if (!hasAccess) {
            if (c.courseId != null) {
              context.push('/course/${c.courseId}');
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text('Enroll in this course to join its live classes.'),
              ));
            }
            return;
          }
          if (c.isUpcoming) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text('Class starts ${_when(c.startsAt)}.'),
            ));
            return;
          }
          context.push('/live/${c.id}', extra: c);
        },
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(text,
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color)),
      );
}

/// Plays a live class (or its replay) in the secure player.
class LiveClassPlayerScreen extends ConsumerStatefulWidget {
  const LiveClassPlayerScreen({super.key, required this.liveClassId, this.liveClass});

  final int liveClassId;
  final LiveClass? liveClass;

  @override
  ConsumerState<LiveClassPlayerScreen> createState() => _LiveClassPlayerScreenState();
}

class _LiveClassPlayerScreenState extends ConsumerState<LiveClassPlayerScreen> {
  SecureYoutubeController? _controller;
  PlaybackGuard? _guard;
  String? _error;
  bool _fullscreen = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _guard?.dispose();
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final id = await ref.read(liveClassRepositoryProvider).streamId(widget.liveClassId);
      if (!mounted) return;
      _guard = PlaybackGuard(
        supabase: ref.read(supabaseProvider),
        onTakenOver: () {
          _controller?.pause();
          if (!mounted) return;
          setState(() => _error =
              'Your account started playing on another device. One account '
              'can play on one device at a time.');
        },
      )..start(lessonId: 'live:${widget.liveClassId}');
      setState(() => _controller = SecureYoutubeController(videoId: id));
    } on LiveAccessException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.liveClass;
    final player = Container(
      color: Colors.black,
      child: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_error!, textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white)),
                  TextButton(onPressed: _load, child: const Text('Try again')),
                ]),
              ),
            )
          : _controller == null
              ? const Center(child: CircularProgressIndicator(color: Colors.white))
              : Stack(fit: StackFit.expand, children: [
                  SecureYoutubePlayer(
                    controller: _controller!,
                    isFullscreen: _fullscreen,
                    onToggleFullscreen: () => setState(() => _fullscreen = !_fullscreen),
                  ),
                  const UserWatermark(),
                ]),
    );

    if (_fullscreen) {
      return Scaffold(backgroundColor: Colors.black, body: SafeArea(child: player));
    }

    return Scaffold(
      appBar: AppBar(title: Text(c?.title ?? 'Live class')),
      body: ListView(
        children: [
          AspectRatio(aspectRatio: 16 / 9, child: player),
          if (c != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.title,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text([
                    _when(c.startsAt),
                    if (c.teacherName?.isNotEmpty == true) c.teacherName!,
                  ].join(' · '), style: TextStyle(color: Colors.grey.shade600)),
                  if (c.description?.isNotEmpty == true) ...[
                    const SizedBox(height: 12),
                    Text(c.description!),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
