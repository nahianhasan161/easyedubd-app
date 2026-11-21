import 'dart:async';
import 'dart:io';

import 'package:easyedubd_app/core/downloads/offline_downloads.dart';
import 'package:easyedubd_app/core/progress/lesson_progress.dart';
import 'package:easyedubd_app/core/progress/watch_history.dart';
import 'package:easyedubd_app/core/providers/supabase_provider.dart';
import 'package:easyedubd_app/core/security/playback_guard.dart';
import 'package:easyedubd_app/core/video/drm_playback_repository.dart';
import 'package:easyedubd_app/shared/widgets/user_watermark.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:vdocipher_flutter/vdocipher_flutter.dart';

/// Arguments for `/drm-lesson`.
class DrmLessonArgs {
  final String lessonId;
  final String title;
  final int courseId;
  final String courseTitle;
  final bool allowDownload;
  final Duration startAt;

  /// Play this downloaded copy instead of streaming.
  final String? offlineMediaId;

  const DrmLessonArgs({
    required this.lessonId,
    required this.title,
    required this.courseId,
    this.courseTitle = '',
    this.allowDownload = false,
    this.startAt = Duration.zero,
    this.offlineMediaId,
  });
}

/// Player for VdoCipher (Widevine DRM) lessons.
///
/// Protection layers: the server issues a short-lived OTP only to an
/// enrolled user on an approved device; DRM keeps the stream and
/// downloads encrypted; the VdoCipher SDK refuses rooted / ADB-debugging
/// setups; screen capture is blocked app-wide; a moving watermark names
/// the viewer; and only one device of an account plays at a time.
class DrmLessonPlayer extends ConsumerStatefulWidget {
  const DrmLessonPlayer({super.key, required this.args});

  final DrmLessonArgs args;

  @override
  ConsumerState<DrmLessonPlayer> createState() => _DrmLessonPlayerState();
}

class _DrmLessonPlayerState extends ConsumerState<DrmLessonPlayer> {
  static bool get _isMobile =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  EmbedInfo? _embed;
  Uri? _webUrl; // desktop: VdoCipher web player
  String? _error;
  bool _loading = true;
  bool _fullscreen = false;
  bool _completing = false;

  VdoPlayerController? _controller;
  PlaybackGuard? _guard;
  late final WatchHistoryNotifier _watch;
  Timer? _saveTimer;

  DrmLessonArgs get a => widget.args;

  @override
  void initState() {
    super.initState();
    _watch = ref.read(watchHistoryProvider.notifier);
    _prepare();
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _guard?.dispose();
    final v = _controller?.value;
    if (v != null) {
      final watch = _watch;
      final lessonId = a.lessonId;
      final courseId = a.courseId;
      final position = v.position;
      final duration = v.duration;
      Future.microtask(() => watch.record(
            lessonId: lessonId,
            courseId: courseId,
            position: position,
            duration: duration,
            sync: true,
          ));
    }
    if (_fullscreen && _isMobile) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    }
    super.dispose();
  }

  Duration get _resumeAt {
    if (a.startAt > Duration.zero) return a.startAt;
    return _watch.entryFor(a.lessonId)?.resumeAt ?? Duration.zero;
  }

  Future<void> _prepare() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    // Downloaded copy: plays without internet and without a new OTP.
    String? offlineId = a.offlineMediaId;
    if (offlineId == null && _isMobile) {
      final item = ref.read(offlineDownloadsProvider.notifier).itemFor(a.lessonId);
      if (item != null && item.isPlayable) offlineId = item.record.mediaId;
    }
    if (offlineId != null && _isMobile) {
      setState(() {
        _embed = EmbedInfo.offline(
          mediaId: offlineId!,
          embedInfoOptions: EmbedInfoOptions(
            autoplay: true,
            resumePosition: _resumeAt,
          ),
        );
        _loading = false;
      });
      return;
    }

    try {
      final otp = await ref
          .read(drmPlaybackRepositoryProvider)
          .fetchOtp(lessonId: a.lessonId);
      if (!mounted) return;
      _startGuard();
      setState(() {
        if (_isMobile) {
          _embed = EmbedInfo.streaming(
            otp: otp.otp,
            playbackInfo: otp.playbackInfo,
            embedInfoOptions: EmbedInfoOptions(
              autoplay: true,
              resumePosition: _resumeAt,
            ),
          );
        } else {
          _webUrl = Uri.https('player.vdocipher.com', '/v2/', {
            'otp': otp.otp,
            'playbackInfo': otp.playbackInfo,
          });
        }
        _loading = false;
      });
    } on DrmPlaybackException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  void _startGuard() {
    _guard?.dispose();
    _guard = PlaybackGuard(
      supabase: ref.read(supabaseProvider),
      onTakenOver: _onTakenOver,
    )..start(lessonId: a.lessonId);
  }

  void _onTakenOver() {
    if (!mounted) return;
    _controller?.pause();
    setState(() {
      _embed = null;
      _webUrl = null;
      _error = 'Your account started playing on another device, so '
          'playback stopped here. One account can play on one device at '
          'a time.';
    });
  }

  void _onPlayerCreated(VdoPlayerController? controller) {
    _controller = controller;
    _saveTimer?.cancel();
    _saveTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      final v = _controller?.value;
      if (v == null || !v.isPlaying) return;
      _watch.record(
        lessonId: a.lessonId,
        courseId: a.courseId,
        position: v.position,
        duration: v.duration,
        sync: true,
      );
    });
  }

  void _onFullscreenChange(bool isFullscreen) {
    setState(() => _fullscreen = isFullscreen);
  }

  Future<void> _toggleComplete(bool done) async {
    setState(() => _completing = true);
    try {
      await ref
          .read(lessonProgressRepositoryProvider)
          .setCompleted(a.lessonId, completed: !done);
      ref.invalidate(completedLessonIdsProvider);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Couldn\'t update progress. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _completing = false);
    }
  }

  Widget _player() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: Colors.white));
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline, color: Colors.white70, size: 36),
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: _prepare,
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }
    if (_embed != null) {
      return VdoPlayer(
        embedInfo: _embed!,
        onPlayerCreated: _onPlayerCreated,
        onFullscreenChange: _onFullscreenChange,
        onError: (VdoError e) {
          if (!mounted) return;
          setState(() => _error = 'Playback error (${e.code}). ${e.message}');
        },
      );
    }
    if (_webUrl != null) {
      return InAppWebView(
        initialUrlRequest: URLRequest(url: WebUri.uri(_webUrl!)),
        initialSettings: InAppWebViewSettings(
          mediaPlaybackRequiresUserGesture: false,
          allowsInlineMediaPlayback: true,
          isInspectable: false,
          supportMultipleWindows: false,
          javaScriptCanOpenWindowsAutomatically: false,
          disableContextMenu: true,
        ),
        // Stay on the VdoCipher player; never open other pages.
        shouldOverrideUrlLoading: (controller, action) async {
          final host = action.request.url?.host ?? '';
          return host == 'player.vdocipher.com' || host.isEmpty
              ? NavigationActionPolicy.ALLOW
              : NavigationActionPolicy.CANCEL;
        },
        onCreateWindow: (controller, action) async => false,
      );
    }
    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final video = Container(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _player(),
          if (_error == null && !_loading) const UserWatermark(),
        ],
      ),
    );

    if (_fullscreen) {
      return Scaffold(backgroundColor: Colors.black, body: video);
    }

    final done = (ref.watch(completedLessonIdsProvider).value ?? const {})
        .contains(a.lessonId);
    final download = a.allowDownload && OfflineDownloads.isSupported
        ? ref
            .watch(offlineDownloadsProvider)
            .where((i) => i.record.lessonId == a.lessonId)
            .firstOrNull
        : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(a.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.canPop() ? context.pop() : context.go('/dashboard'),
        ),
      ),
      body: ListView(
        children: [
          AspectRatio(aspectRatio: 16 / 9, child: video),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(a.title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        )),
                if (a.courseTitle.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(a.courseTitle,
                      style: TextStyle(color: Colors.grey.shade600)),
                ],
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _completing ? null : () => _toggleComplete(done),
                      icon: Icon(done ? Icons.check_circle : Icons.check_circle_outline),
                      label: Text(done ? 'Completed' : 'Mark as complete'),
                    ),
                    if (a.allowDownload && OfflineDownloads.isSupported)
                      _DownloadButton(args: a, item: download),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Downloaded lessons play only inside this app on this '
                  'device, and expire after a few days unless you go online.',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DownloadButton extends ConsumerStatefulWidget {
  const _DownloadButton({required this.args, required this.item});

  final DrmLessonArgs args;
  final DownloadItem? item;

  @override
  ConsumerState<_DownloadButton> createState() => _DownloadButtonState();
}

class _DownloadButtonState extends ConsumerState<_DownloadButton> {
  bool _starting = false;

  Future<void> _start() async {
    setState(() => _starting = true);
    try {
      await ref.read(offlineDownloadsProvider.notifier).start(
            lessonId: widget.args.lessonId,
            title: widget.args.title,
            courseId: widget.args.courseId,
            courseTitle: widget.args.courseTitle,
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Download started')),
        );
      }
    } on DrmPlaybackException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Download failed. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    if (_starting) {
      return const OutlinedButton(
        onPressed: null,
        child: SizedBox(
            width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (item == null || item.state == DownloadState.failed ||
        item.state == DownloadState.expired) {
      return OutlinedButton.icon(
        onPressed: _start,
        icon: const Icon(Icons.download_outlined),
        label: Text(item == null ? 'Download' : 'Download again'),
      );
    }
    if (item.state == DownloadState.completed) {
      return OutlinedButton.icon(
        onPressed: () => context.push('/downloads'),
        icon: const Icon(Icons.download_done),
        label: const Text('Downloaded'),
      );
    }
    return OutlinedButton.icon(
      onPressed: () => context.push('/downloads'),
      icon: const Icon(Icons.downloading),
      label: Text('Downloading ${item.percent}%'),
    );
  }
}
