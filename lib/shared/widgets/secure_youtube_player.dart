import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// A YouTube player for paid lessons that never lets the viewer reach YouTube.
///
/// Works on Android, iOS, macOS and Windows. Layers of protection:
///  1. The webview gets no pointer input at all ([IgnorePointer]). Every
///     control is a Flutter widget, so YouTube's logo, title and "Watch on
///     YouTube" links can't be clicked.
///  2. The YouTube iframe is sandboxed without `allow-popups` or
///     `allow-top-navigation`, so it can't open or redirect to youtube.com.
///  3. Any main-frame navigation away from the player page, any popup, and
///     any iframe navigation to a non-embed YouTube URL is cancelled.
///  4. Context menu, link previews, text selection, YouTube keyboard
///     shortcuts and the web inspector (F12 / Safari "Inspect") are disabled.
///  5. YouTube's own UI is covered before the start and after the end, so the
///     end screen with related videos never shows. A paused video stays
///     visible: students pause to copy the board. Layer 1 still applies.
///
/// YouTube now rejects embeds without a valid origin/referrer (errors 152 and
/// 153). Android/iOS/macOS load the page with a base URL, which gives it an
/// https origin. Windows' webview ignores the base URL, so on Windows the page
/// is served from a loopback-only HTTP server instead.

/// Extracts an 11-character YouTube video id from a bare id or any common
/// YouTube URL. Returns null when no valid id is found.
String? parseYoutubeVideoId(String input) {
  final s = input.trim();
  final bareId = RegExp(r'^[A-Za-z0-9_-]{11}$');
  if (bareId.hasMatch(s)) return s;
  final fromUrl = RegExp(
    r'(?:youtube(?:-nocookie)?\.com/(?:watch\?(?:.*&)?v=|embed/|shorts/|live/|v/)|youtu\.be/)([A-Za-z0-9_-]{11})',
  ).firstMatch(s);
  return fromUrl?.group(1);
}

/// True for YouTube URLs outside the embed player (watch pages, channels,
/// shorts, sign-in...). Navigations to these are cancelled.
bool isYoutubeExitUrl(String url) =>
    SecureYoutubePlayer._leavesEmbed.hasMatch(url);

enum SecurePlayerState {
  unknown,
  unStarted,
  ended,
  playing,
  paused,
  buffering,
  cued,
}

@immutable
class SecurePlayerValue {
  const SecurePlayerValue({
    this.isReady = false,
    this.state = SecurePlayerState.unknown,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.buffered = 0,
    this.playbackRate = 1.0,
    this.errorCode = 0,
    this.hasPlayed = false,
  });

  final bool isReady;
  final SecurePlayerState state;
  final Duration position;
  final Duration duration;

  /// Fraction of the video that is buffered, 0..1.
  final double buffered;
  final double playbackRate;

  /// YouTube iframe error code (2, 5, 100, 101, 150, 152, 153), or -1 when
  /// the player failed to load at all. 0 means no error.
  final int errorCode;

  /// True once the current video has started playing at least once.
  final bool hasPlayed;

  bool get isPlaying => state == SecurePlayerState.playing;
  bool get hasError => errorCode != 0;

  SecurePlayerValue copyWith({
    bool? isReady,
    SecurePlayerState? state,
    Duration? position,
    Duration? duration,
    double? buffered,
    double? playbackRate,
    int? errorCode,
    bool? hasPlayed,
  }) {
    return SecurePlayerValue(
      isReady: isReady ?? this.isReady,
      state: state ?? this.state,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      buffered: buffered ?? this.buffered,
      playbackRate: playbackRate ?? this.playbackRate,
      errorCode: errorCode ?? this.errorCode,
      hasPlayed: hasPlayed ?? this.hasPlayed,
    );
  }
}

/// User-facing text for a YouTube error code.
String describeYoutubeError(int code) {
  switch (code) {
    case 2:
      return 'This lesson has an invalid video link.';
    case 5:
      return 'This video can\'t be played on this device.';
    case 100:
      return 'This video was removed or made private.';
    case 101:
    case 150:
      return 'The video owner doesn\'t allow playback inside apps.';
    case 152:
    case 153:
      return 'The video player was blocked by YouTube. Please update the app.';
    case -1:
      return 'Couldn\'t load the video. Check your internet connection.';
    default:
      return 'Video unavailable (error $code).';
  }
}

class SecureYoutubeController extends ValueNotifier<SecurePlayerValue> {
  SecureYoutubeController({
    required String videoId,
    this.autoPlay = true,
    this.startAt = Duration.zero,
  }) : _videoId = videoId,
       super(const SecurePlayerValue());

  String _videoId;
  final bool autoPlay;
  final Duration startAt;

  InAppWebViewController? _web;
  bool _disposed = false;

  String get videoId => _videoId;

  Future<void> _run(String js) async {
    final web = _web;
    if (web == null || _disposed || !value.isReady) return;
    try {
      await web.evaluateJavascript(source: js);
    } catch (e) {
      debugPrint('SecureYoutubePlayer: JS call failed: $e');
    }
  }

  Future<void> play() => _run('ee.play()');
  Future<void> pause() => _run('ee.pause()');

  Future<void> seekTo(Duration position) {
    final d = value.duration;
    var target = position < Duration.zero ? Duration.zero : position;
    if (d > Duration.zero && target > d) target = d;
    _set(value.copyWith(position: target));
    return _run('ee.seek(${target.inMilliseconds / 1000})');
  }

  Future<void> seekBy(Duration offset) => seekTo(value.position + offset);

  Future<void> setPlaybackRate(double rate) {
    _set(value.copyWith(playbackRate: rate));
    return _run('ee.rate($rate)');
  }

  /// Loads another video into the same player.
  Future<void> load(String videoId, {Duration startAt = Duration.zero}) {
    final id = parseYoutubeVideoId(videoId);
    if (id == null) {
      _set(value.copyWith(errorCode: 2));
      return Future.value();
    }
    _videoId = id;
    _set(
      value.copyWith(
        state: SecurePlayerState.unknown,
        position: startAt,
        duration: Duration.zero,
        buffered: 0,
        errorCode: 0,
        hasPlayed: false,
      ),
    );
    return _run("ee.load('$id', ${startAt.inSeconds})");
  }

  /// Runs JavaScript in the player page. For tests and dev tooling only.
  @visibleForTesting
  Future<Object?> debugEvaluate(String js) async =>
      _web?.evaluateJavascript(source: js);

  void _attach(InAppWebViewController web) => _web = web;

  void _set(SecurePlayerValue v) {
    if (!_disposed) value = v;
  }

  @override
  void dispose() {
    _disposed = true;
    _web = null;
    super.dispose();
  }
}

/// Serves the player page on 127.0.0.1 so it has a real http origin (used on
/// Windows, where the webview can't give inline HTML a base URL). Each page
/// lives at an unguessable path and the server only answers loopback requests.
class _LoopbackPlayerServer {
  _LoopbackPlayerServer._();
  static final instance = _LoopbackPlayerServer._();

  Future<HttpServer>? _server;
  final Map<String, String> _pages = {};
  final Random _random = Random.secure();

  Future<Uri> host(String html) async {
    final server = await (_server ??= _start());
    final token = List.generate(
      24,
      (_) => _random.nextInt(256),
    ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    _pages[token] = html;
    while (_pages.length > 4) {
      _pages.remove(_pages.keys.first);
    }
    return Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: server.port,
      path: '/$token/player.html',
    );
  }

  Future<HttpServer> _start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final segments = request.uri.pathSegments;
      final html = segments.length == 2 && segments[1] == 'player.html'
          ? _pages[segments[0]]
          : null;
      final res = request.response;
      if (request.method != 'GET' || html == null) {
        res.statusCode = HttpStatus.notFound;
      } else {
        res.headers
          ..contentType = ContentType.html
          ..set(HttpHeaders.cacheControlHeader, 'no-store')
          ..set('Referrer-Policy', 'strict-origin-when-cross-origin');
        res.write(html);
      }
      await res.close();
    }, onError: (Object e) => debugPrint('SecureYoutubePlayer server: $e'));
    return server;
  }
}

class SecureYoutubePlayer extends StatefulWidget {
  const SecureYoutubePlayer({
    super.key,
    required this.controller,
    this.isFullscreen = false,
    this.onToggleFullscreen,
    this.onEnded,
  });

  final SecureYoutubeController controller;
  final bool isFullscreen;
  final VoidCallback? onToggleFullscreen;
  final VoidCallback? onEnded;

  /// Origin given to the inline page on Android/iOS/macOS.
  static final WebUri _baseUrl = WebUri('https://youtube-nocookie.com');

  /// Matches YouTube navigations that leave the embed (watch pages, channels,
  /// shorts, sign-in...). Used to cancel them inside the iframe. Only frame
  /// navigations are checked, never scripts or video data. The trailing `.*`
  /// is needed because Android applies it as a full-string match.
  static final RegExp _leavesEmbed = RegExp(
    r'^https?://([A-Za-z0-9-]+\.)*(youtube\.com|youtube-nocookie\.com|youtu\.be)(/(?!embed/).*)?$',
  );

  /// Forces the loopback-server loading path (the one Windows uses) on any
  /// platform, so it can be exercised on macOS during development.
  @visibleForTesting
  static bool debugForceLoopbackServer = false;

  /// Leaves the webview out, so widget tests can check the Flutter controls
  /// without the webview plugin.
  @visibleForTesting
  static bool debugOmitWebView = false;

  static bool get _useLoopbackServer =>
      debugForceLoopbackServer || (!kIsWeb && Platform.isWindows);

  @override
  State<SecureYoutubePlayer> createState() => _SecureYoutubePlayerState();
}

class _SecureYoutubePlayerState extends State<SecureYoutubePlayer> {
  static const _loadTimeout = Duration(seconds: 25);

  final FocusNode _focusNode = FocusNode(debugLabel: 'SecureYoutubePlayer');
  Future<Uri>? _pageUrl;
  late String _html;
  int _webViewGeneration = 0;
  Timer? _loadTimer;
  Timer? _hideTimer;
  bool _controlsVisible = true;
  double? _dragFraction;
  SecurePlayerState _lastState = SecurePlayerState.unknown;

  SecureYoutubeController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.addListener(_onValue);
    _prepare();
  }

  @override
  void didUpdateWidget(covariant SecureYoutubePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onValue);
      widget.controller.addListener(_onValue);
      _prepare();
    }
  }

  @override
  void dispose() {
    _c.removeListener(_onValue);
    _loadTimer?.cancel();
    _hideTimer?.cancel();
    _focusNode.dispose();
    super.dispose();
  }

  void _prepare() {
    _html = _buildHtml(
      videoId: parseYoutubeVideoId(_c.videoId) ?? '',
      autoPlay: _c.autoPlay,
      startSeconds: _c.startAt.inSeconds,
    );
    _pageUrl = SecureYoutubePlayer._useLoopbackServer
        ? _LoopbackPlayerServer.instance.host(_html)
        : null;
    _armLoadTimeout();
  }

  void _armLoadTimeout() {
    _loadTimer?.cancel();
    _loadTimer = Timer(_loadTimeout, () {
      if (mounted && !_c.value.isReady && !_c.value.hasError) {
        _c._set(_c.value.copyWith(errorCode: -1));
      }
    });
  }

  void _retry() {
    _c._set(const SecurePlayerValue());
    setState(() {
      _webViewGeneration++;
      _prepare();
    });
  }

  void _onValue() {
    final v = _c.value;
    if (v.isReady || v.hasError) _loadTimer?.cancel();
    if (v.state != _lastState) {
      final previous = _lastState;
      _lastState = v.state;
      if (v.state == SecurePlayerState.ended &&
          previous != SecurePlayerState.ended) {
        widget.onEnded?.call();
      }
      if (v.isPlaying) {
        _scheduleHide();
      } else {
        _showControls(autoHide: _canHideControls(v));
      }
    }
    if (mounted) setState(() {});
  }

  void _showControls({bool autoHide = true}) {
    _hideTimer?.cancel();
    if (!_controlsVisible && mounted) setState(() => _controlsVisible = true);
    if (autoHide) _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _canHideControls(_c.value) && _dragFraction == null) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _togglePlay() {
    final v = _c.value;
    if (!v.isReady) return;
    if (v.state == SecurePlayerState.ended) {
      _c.seekTo(Duration.zero);
      _c.play();
    } else if (v.isPlaying) {
      _c.pause();
    } else {
      _c.play();
    }
    _showControls();
  }

  // ---------------------------------------------------------------- webview

  InAppWebViewSettings get _settings => InAppWebViewSettings(
    javaScriptEnabled: true,
    mediaPlaybackRequiresUserGesture: false,
    allowsInlineMediaPlayback: true,
    allowsAirPlayForMediaPlayback: false,
    allowsPictureInPictureMediaPlayback: false,
    transparentBackground: true,
    disableContextMenu: true,
    disableLongPressContextMenuOnLinks: true,
    allowsLinkPreview: false,
    supportZoom: false,
    disableHorizontalScroll: true,
    disableVerticalScroll: true,
    useShouldOverrideUrlLoading: true,
    javaScriptCanOpenWindowsAutomatically: false,
    supportMultipleWindows: false,
    isInspectable: false,
    isTextInteractionEnabled: false,
    useHybridComposition: true,
    regexToCancelSubFramesLoading: SecureYoutubePlayer._leavesEmbed.pattern,
  );

  bool _isPlayerPage(Uri uri, Uri? pageUrl) {
    if (uri.scheme == 'about' || uri.scheme == 'data') return true;
    if (pageUrl != null) {
      return uri.host == pageUrl.host &&
          uri.port == pageUrl.port &&
          uri.path == pageUrl.path;
    }
    return uri.host == SecureYoutubePlayer._baseUrl.host;
  }

  Future<NavigationActionPolicy> _onNavigate(
    NavigationAction action,
    Uri? pageUrl,
  ) async {
    final uri = action.request.url;
    if (uri == null) return NavigationActionPolicy.CANCEL;
    if (action.isForMainFrame) {
      final allowed = _isPlayerPage(uri, pageUrl);
      if (!allowed) debugPrint('SecureYoutubePlayer: blocked navigation');
      return allowed
          ? NavigationActionPolicy.ALLOW
          : NavigationActionPolicy.CANCEL;
    }
    if (isYoutubeExitUrl(uri.toString())) {
      debugPrint('SecureYoutubePlayer: blocked iframe navigation');
      return NavigationActionPolicy.CANCEL;
    }
    return NavigationActionPolicy.ALLOW;
  }

  void _registerHandlers(InAppWebViewController web) {
    web
      ..addJavaScriptHandler(
        handlerName: 'Ready',
        callback: (args) {
          final duration = _seconds(args.isNotEmpty ? args.first : 0);
          _c._set(
            _c.value.copyWith(
              isReady: true,
              duration: duration > Duration.zero ? duration : null,
            ),
          );
        },
      )
      ..addJavaScriptHandler(
        handlerName: 'State',
        callback: (args) {
          final state = switch (args.isNotEmpty ? args.first : null) {
            -1 => SecurePlayerState.unStarted,
            0 => SecurePlayerState.ended,
            1 => SecurePlayerState.playing,
            2 => SecurePlayerState.paused,
            3 => SecurePlayerState.buffering,
            5 => SecurePlayerState.cued,
            _ => SecurePlayerState.unknown,
          };
          final v = _c.value;
          _c._set(
            v.copyWith(
              state: state,
              hasPlayed: v.hasPlayed || state == SecurePlayerState.playing,
              errorCode: state == SecurePlayerState.playing ? 0 : null,
            ),
          );
        },
      )
      ..addJavaScriptHandler(
        handlerName: 'Time',
        callback: (args) {
          if (args.length < 3) return;
          final duration = _seconds(args[1]);
          _c._set(
            _c.value.copyWith(
              position: _seconds(args[0]),
              duration: duration > Duration.zero ? duration : null,
              buffered: (args[2] as num?)?.toDouble().clamp(0.0, 1.0),
            ),
          );
        },
      )
      ..addJavaScriptHandler(
        handlerName: 'Rate',
        callback: (args) {
          final rate = args.isNotEmpty ? args.first : null;
          if (rate is num) {
            _c._set(_c.value.copyWith(playbackRate: rate.toDouble()));
          }
        },
      )
      ..addJavaScriptHandler(
        handlerName: 'Error',
        callback: (args) {
          final raw = args.isNotEmpty ? args.first : null;
          final code = raw is num ? raw.toInt() : int.tryParse('$raw') ?? -1;
          _c._set(_c.value.copyWith(errorCode: code == 0 ? -1 : code));
        },
      );
  }

  static Duration _seconds(Object? v) =>
      v is num ? Duration(milliseconds: (v * 1000).round()) : Duration.zero;

  Widget _buildWebView(Uri? pageUrl) {
    if (SecureYoutubePlayer.debugOmitWebView) return const SizedBox.shrink();
    return InAppWebView(
      key: ValueKey('yt-webview-$_webViewGeneration'),
      initialSettings: _settings,
      initialUrlRequest: pageUrl == null
          ? null
          : URLRequest(url: WebUri.uri(pageUrl)),
      initialData: pageUrl != null
          ? null
          : InAppWebViewInitialData(
              data: _html,
              mimeType: 'text/html',
              encoding: 'utf-8',
              baseUrl: SecureYoutubePlayer._baseUrl,
            ),
      onWebViewCreated: (web) {
        _c._attach(web);
        _registerHandlers(web);
      },
      shouldOverrideUrlLoading: (_, action) => _onNavigate(action, pageUrl),
      onCreateWindow: (_, _) async => false,
      onReceivedError: (_, request, error) {
        if (request.isForMainFrame ?? false) {
          debugPrint('SecureYoutubePlayer: page error ${error.type}');
          _c._set(_c.value.copyWith(errorCode: -1));
        }
      },
    );
  }

  // --------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    final v = _c.value;
    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _onKey,
      child: MouseRegion(
        onHover: (_) => _showControls(),
        child: ColoredBox(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(
                child: ExcludeSemantics(
                  child: _pageUrl == null
                      ? _buildWebView(null)
                      : FutureBuilder<Uri>(
                          future: _pageUrl,
                          builder: (context, snap) {
                            if (snap.hasError) {
                              WidgetsBinding.instance.addPostFrameCallback(
                                (_) =>
                                    _c._set(_c.value.copyWith(errorCode: -1)),
                              );
                            }
                            return snap.hasData
                                ? _buildWebView(snap.data)
                                : const SizedBox.shrink();
                          },
                        ),
                ),
              ),
              // Cover YouTube's own UI (thumbnail, end screen) before the
              // start and after the end, but never the paused picture.
              if (_shouldCover(v)) const ColoredBox(color: Colors.black),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _controlsVisible && _canHideControls(v)
                    ? setState(() => _controlsVisible = false)
                    : _showControls(),
                onDoubleTapDown: (d) {
                  if (!v.isReady) return;
                  final box = context.findRenderObject() as RenderBox?;
                  final width = box?.size.width ?? 0;
                  _c.seekBy(
                    Duration(
                      seconds: d.localPosition.dx < width / 2 ? -10 : 10,
                    ),
                  );
                  _showControls();
                },
                onDoubleTap: () {},
              ),
              if (v.hasError)
                _ErrorOverlay(
                  message: describeYoutubeError(v.errorCode),
                  onRetry: _retry,
                )
              else if (!v.isReady ||
                  (v.state == SecurePlayerState.buffering) ||
                  (!v.hasPlayed &&
                      v.state != SecurePlayerState.paused &&
                      v.state != SecurePlayerState.cued &&
                      v.state != SecurePlayerState.unStarted))
                const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                ),
              if (!v.hasError && v.isReady)
                AnimatedOpacity(
                  opacity: _controlsVisible || !_canHideControls(v) ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: IgnorePointer(
                    ignoring: !_controlsVisible && _canHideControls(v),
                    child: _buildControls(context, v),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// The controls sit on top of the picture, so they get out of the way
  /// while it plays and while someone reads a paused board.
  bool _canHideControls(SecurePlayerValue v) =>
      v.isPlaying || v.state == SecurePlayerState.paused;

  bool _shouldCover(SecurePlayerValue v) {
    if (v.hasError || !v.hasPlayed) return true;
    return v.state == SecurePlayerState.ended ||
        v.state == SecurePlayerState.cued ||
        v.state == SecurePlayerState.unStarted;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.keyK) {
      if (event is KeyDownEvent) _togglePlay();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.keyJ) {
      _c.seekBy(const Duration(seconds: -10));
      _showControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.keyL) {
      _c.seekBy(const Duration(seconds: 10));
      _showControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyF && event is KeyDownEvent) {
      widget.onToggleFullscreen?.call();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape &&
        widget.isFullscreen &&
        event is KeyDownEvent) {
      widget.onToggleFullscreen?.call();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _buildControls(BuildContext context, SecurePlayerValue v) {
    final durationMs = v.duration.inMilliseconds;
    final positionFraction = durationMs <= 0
        ? 0.0
        : (v.position.inMilliseconds / durationMs).clamp(0.0, 1.0);
    final shown = _dragFraction ?? positionFraction;
    final shownPosition = _dragFraction == null
        ? v.position
        : Duration(milliseconds: (durationMs * _dragFraction!).round());
    final ended = v.state == SecurePlayerState.ended;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Center: rewind / play-pause / forward.
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _RoundButton(
                icon: Icons.replay_10_rounded,
                tooltip: 'Back 10 seconds',
                onPressed: () {
                  _c.seekBy(const Duration(seconds: -10));
                  _showControls();
                },
              ),
              const SizedBox(width: 20),
              _RoundButton(
                icon: ended
                    ? Icons.replay_rounded
                    : v.isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                tooltip: ended ? 'Replay' : (v.isPlaying ? 'Pause' : 'Play'),
                size: 56,
                onPressed: _togglePlay,
              ),
              const SizedBox(width: 20),
              _RoundButton(
                icon: Icons.forward_10_rounded,
                tooltip: 'Forward 10 seconds',
                onPressed: () {
                  _c.seekBy(const Duration(seconds: 10));
                  _showControls();
                },
              ),
            ],
          ),
        ),
        // Bottom bar: time, seek bar, fullscreen.
        Align(
          alignment: Alignment.bottomCenter,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [Colors.black87, Colors.transparent],
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 16, 4, 2),
              child: Row(
                children: [
                  Text(
                    '${_fmt(shownPosition)} / ${_fmt(v.duration)}',
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                  // A Slider takes all the height it is offered. Without a fixed
                  // one it filled the whole video: the line sat in the middle and
                  // swallowed the taps meant for play/pause.
                  Expanded(
                    child: SizedBox(
                      height: 40,
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 6,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 12,
                          ),
                          activeTrackColor: Colors.red,
                          inactiveTrackColor: Colors.white30,
                          secondaryActiveTrackColor: Colors.white60,
                          thumbColor: Colors.red,
                        ),
                        child: Slider(
                          value: shown,
                          secondaryTrackValue: v.buffered.clamp(0.0, 1.0),
                          onChangeStart: (f) {
                            _hideTimer?.cancel();
                            setState(() => _dragFraction = f);
                          },
                          onChanged: (f) => setState(() => _dragFraction = f),
                          onChangeEnd: (f) {
                            setState(() => _dragFraction = null);
                            _c.seekTo(
                              Duration(milliseconds: (durationMs * f).round()),
                            );
                            _showControls();
                          },
                        ),
                      ),
                    ),
                  ),
                  if (widget.onToggleFullscreen != null)
                    IconButton(
                      tooltip: widget.isFullscreen
                          ? 'Exit fullscreen'
                          : 'Fullscreen',
                      color: Colors.white,
                      onPressed: widget.onToggleFullscreen,
                      icon: Icon(
                        widget.isFullscreen
                            ? Icons.fullscreen_exit_rounded
                            : Icons.fullscreen_rounded,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  static String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  // ------------------------------------------------------------------- HTML

  static String _buildHtml({
    required String videoId,
    required bool autoPlay,
    required int startSeconds,
  }) {
    // jsonEncode yields a safe JS string literal.
    final idJs = jsonEncode(videoId);
    return '''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>
  html, body { margin: 0; padding: 0; width: 100%; height: 100%; background: #000;
    overflow: hidden; -webkit-user-select: none; user-select: none;
    -webkit-touch-callout: none; }
  iframe { position: fixed; top: 0; left: 0; width: 100%; height: 100%;
    border: 0; pointer-events: none; }
</style>
</head>
<body>
<script>
(function () {
  var videoId = $idJs;
  var player = null, timer = null, queue = [];

  function send() {
    var args = Array.prototype.slice.call(arguments);
    var b = window.flutter_inappwebview;
    if (b && typeof b.callHandler === 'function') {
      try { b.callHandler.apply(b, args); return; } catch (e) {}
    }
    queue.push(args);
  }
  window.addEventListener('flutterInAppWebViewPlatformReady', function () {
    var q = queue; queue = [];
    q.forEach(function (a) { send.apply(null, a); });
  });

  // Nothing on this page may open windows or leave the page.
  window.open = function () { return null; };

  var params = [
    'enablejsapi=1', 'controls=0', 'disablekb=1', 'fs=0', 'rel=0',
    'iv_load_policy=3', 'modestbranding=1', 'playsinline=1',
    'cc_load_policy=0', 'autoplay=${autoPlay ? 1 : 0}', 'start=$startSeconds',
    'origin=' + encodeURIComponent(location.origin),
    'widget_referrer=' + encodeURIComponent(location.origin)
  ];
  var frame = document.createElement('iframe');
  frame.id = 'player';
  frame.setAttribute('allow', 'autoplay; encrypted-media');
  frame.setAttribute('referrerpolicy', 'strict-origin-when-cross-origin');
  // No allow-popups / allow-top-navigation: YouTube can't open its site.
  frame.setAttribute('sandbox', 'allow-scripts allow-same-origin allow-presentation');
  frame.src = 'https://www.youtube-nocookie.com/embed/' + encodeURIComponent(videoId) +
      '?' + params.join('&');
  document.body.appendChild(frame);

  function tick() {
    if (!player || typeof player.getCurrentTime !== 'function') return;
    send('Time', player.getCurrentTime() || 0, player.getDuration() || 0,
        player.getVideoLoadedFraction() || 0);
  }
  function stopTimer() { if (timer) { clearInterval(timer); timer = null; } }
  function startTimer() { stopTimer(); timer = setInterval(tick, 250); }

  window.onYouTubeIframeAPIReady = function () {
    player = new YT.Player('player', {
      events: {
        onReady: function () {
          send('Ready', player.getDuration() || 0);
          ${autoPlay ? 'player.playVideo();' : ''}
        },
        onStateChange: function (e) {
          send('State', e.data);
          if (e.data === 1) { startTimer(); } else { stopTimer(); tick(); }
        },
        onPlaybackRateChange: function (e) { send('Rate', e.data); },
        onError: function (e) { send('Error', e.data); }
      }
    });
  };

  window.ee = {
    play: function () { if (player) player.playVideo(); },
    pause: function () { if (player) player.pauseVideo(); },
    seek: function (s) { if (player) { player.seekTo(s, true); tick(); } },
    rate: function (r) { if (player) player.setPlaybackRate(r); },
    load: function (id, start) {
      if (player) player.loadVideoById({ videoId: id, startSeconds: start });
    }
  };

  var tag = document.createElement('script');
  tag.src = 'https://www.youtube.com/iframe_api';
  tag.onerror = function () { send('Error', -1); };
  document.head.appendChild(tag);
})();
</script>
</body>
</html>
''';
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 40,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black45,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        iconSize: size * 0.6,
        color: Colors.white,
        constraints: BoxConstraints.tightFor(width: size, height: size),
        padding: EdgeInsets.zero,
        onPressed: onPressed,
        icon: Icon(icon),
      ),
    );
  }
}

class _ErrorOverlay extends StatelessWidget {
  const _ErrorOverlay({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.white70, size: 36),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white54),
              ),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
