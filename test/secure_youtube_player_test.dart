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
}
