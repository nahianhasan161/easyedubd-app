import 'package:easyedubd_app/core/progress/lesson_progress.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/lesson_player.dart';
import 'package:easyedubd_app/shared/widgets/secure_youtube_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseYoutubeVideoId', () {
    test('accepts bare ids', () {
      expect(parseYoutubeVideoId('NrLLeV_VqhM'), 'NrLLeV_VqhM');
      expect(parseYoutubeVideoId('  a-b_c1234Z9  '), 'a-b_c1234Z9');
    });

    test('extracts ids from common URL forms', () {
      const id = 'NrLLeV_VqhM';
      for (final url in [
        'https://www.youtube.com/watch?v=$id',
        'https://youtube.com/watch?feature=share&v=$id&t=10',
        'https://m.youtube.com/watch?v=$id',
        'https://youtu.be/$id',
        'https://youtu.be/$id?si=abc',
        'https://www.youtube.com/embed/$id',
        'https://www.youtube-nocookie.com/embed/$id?rel=0',
        'https://www.youtube.com/shorts/$id',
        'https://www.youtube.com/live/$id',
      ]) {
        expect(parseYoutubeVideoId(url), id, reason: url);
      }
    });

    test('rejects invalid input instead of passing it through', () {
      expect(parseYoutubeVideoId(''), isNull);
      expect(parseYoutubeVideoId('short'), isNull);
      expect(parseYoutubeVideoId("abc');alert(1);//"), isNull);
      expect(parseYoutubeVideoId('https://example.com/watch?v=NrLLeV_VqhM'),
          isNull);
    });
  });

  group('isYoutubeExitUrl', () {
    test('blocks pages that leave the embed player', () {
      for (final url in [
        'https://www.youtube.com/watch?v=NrLLeV_VqhM',
        'https://youtube.com/',
        'https://youtube.com',
        'https://m.youtube.com/@EasyEducationBangladesh',
        'https://www.youtube.com/channel/UC123',
        'https://www.youtube.com/shorts/NrLLeV_VqhM',
        'https://youtu.be/NrLLeV_VqhM',
        'http://www.youtube-nocookie.com/watch?v=NrLLeV_VqhM',
      ]) {
        expect(isYoutubeExitUrl(url), isTrue, reason: url);
      }
    });

    test('allows the embed player and unrelated frames', () {
      for (final url in [
        'https://www.youtube.com/embed/NrLLeV_VqhM?enablejsapi=1',
        'https://www.youtube-nocookie.com/embed/NrLLeV_VqhM',
        'about:blank',
        'https://googleads.g.doubleclick.net/pagead/id',
        'https://notyoutube.com/watch?v=x',
      ]) {
        expect(isYoutubeExitUrl(url), isFalse, reason: url);
      }
    });
  });

  group('describeYoutubeError', () {
    test('has friendly text for embed-blocked and network errors', () {
      expect(describeYoutubeError(150), contains('owner'));
      expect(describeYoutubeError(-1), contains('internet'));
      expect(describeYoutubeError(999), contains('999'));
    });
  });

  testWidgets(
      'LessonPlayer with an invalid video link shows an error, not a crash',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        completedLessonIdsProvider.overrideWith((ref) async => <String>{}),
      ],
      child: const MaterialApp(
        home: LessonPlayer(videoId: 'not a video', title: 'Broken lesson'),
      ),
    ));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('This lesson has an invalid video link.'), findsOneWidget);
    expect(find.byType(SecureYoutubePlayer), findsNothing);

    // Disposing used to throw LateInitializationError.
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  group('on-screen controls', () {
    late _RecordingController controller;

    Future<void> open(WidgetTester tester) async {
      SecureYoutubePlayer.debugOmitWebView = true;
      addTearDown(() => SecureYoutubePlayer.debugOmitWebView = false);
      controller = _RecordingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 411,
              height: 231,
              child: SecureYoutubePlayer(
                controller: controller,
                onToggleFullscreen: () {},
              ),
            ),
          ),
        ),
      ));
      controller.value = const SecurePlayerValue(
        isReady: true,
        hasPlayed: true,
        state: SecurePlayerState.playing,
        position: Duration(minutes: 9),
        duration: Duration(minutes: 19),
      );
      await tester.pump();
    }

    testWidgets('time line stays at the bottom, clear of the pause button',
        (tester) async {
      await open(tester);
      final line = tester.getRect(find.byType(Slider));
      final player = tester.getRect(find.byType(SecureYoutubePlayer));
      final pause = tester.getRect(find.byTooltip('Pause'));
      expect(line.overlaps(pause), isFalse);
      expect(line.center.dy, greaterThan(player.top + player.height * 0.8));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('tapping pause pauses and does not seek', (tester) async {
      await open(tester);
      await tester.tapAt(tester.getCenter(find.byTooltip('Pause')));
      await tester.pump();
      expect(controller.calls, ['pause']);
      await tester.pumpWidget(const SizedBox());
    });

    // Black boxes over the picture (the player's own background is outside
    // the Stack, so it is not counted).
    Finder cover() => find.descendant(
          of: find.byType(SecureYoutubePlayer),
          matching: find.byWidgetPredicate(
            (w) => w is ColoredBox && w.color == Colors.black && w.child == null,
          ),
        );
    double controlsOpacity(WidgetTester tester) => tester
        .widget<AnimatedOpacity>(find.descendant(
          of: find.byType(SecureYoutubePlayer),
          matching: find.byType(AnimatedOpacity),
        ))
        .opacity;

    testWidgets('a paused picture stays readable; a tap brings controls back',
        (tester) async {
      await open(tester);
      controller.value =
          controller.value.copyWith(state: SecurePlayerState.paused);
      await tester.pump();
      expect(cover(), findsNothing);
      expect(controlsOpacity(tester), 1);

      await tester.pump(const Duration(seconds: 4));
      expect(controlsOpacity(tester), 0);

      await tester.tapAt(tester.getCenter(find.byType(SecureYoutubePlayer)));
      await tester.pump(const Duration(milliseconds: 400));
      expect(controlsOpacity(tester), 1);
      expect(controller.calls, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the end screen is still covered, with replay in reach',
        (tester) async {
      await open(tester);
      controller.value =
          controller.value.copyWith(state: SecurePlayerState.ended);
      await tester.pump(const Duration(seconds: 4));
      expect(cover(), findsOneWidget);
      expect(controlsOpacity(tester), 1);
      expect(find.byTooltip('Replay'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}

class _RecordingController extends SecureYoutubeController {
  _RecordingController() : super(videoId: 'NrLLeV_VqhM');
  final calls = <String>[];

  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> play() async => calls.add('play');
  @override
  Future<void> seekTo(Duration position) async => calls.add('seek');
}
