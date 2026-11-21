import 'package:easyedubd_app/core/config/app_config.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/course.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/lessons.dart';
import 'package:easyedubd_app/features/presentation/screens/live_stream/live_class.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Lesson (0011 columns)', () {
    test('old rows / old cache default to a YouTube lesson', () {
      final l = Lesson.fromJson({'id': 1, 'title': 'A', 'videoId': 'abc'});
      expect(l.videoProvider, 'youtube');
      expect(l.isDrm, isFalse);
      expect(l.hasVideo, isTrue);
      expect(l.canDownload, isFalse);
      expect(l.isFreePreview, isFalse);
    });

    test('DRM lesson has video even with an empty legacy videoId', () {
      final l = Lesson.fromJson({
        'id': 2,
        'title': 'B',
        'videoId': '',
        'video_provider': 'vdocipher',
        'allow_download': true,
        'is_free_preview': true,
      });
      expect(l.isDrm, isTrue);
      expect(l.hasVideo, isTrue);
      expect(l.canDownload, isTrue);
      expect(l.isFreePreview, isTrue);
    });

    test('download flag is ignored for YouTube lessons', () {
      final l = Lesson.fromJson({
        'id': 3,
        'videoId': 'x',
        'allow_download': true,
      });
      expect(l.canDownload, isFalse);
    });

    test('no video id and not DRM = coming soon', () {
      final l = Lesson.fromJson({'id': 4, 'videoId': ''});
      expect(l.hasVideo, isFalse);
    });
  });

  test('Course parses level_id and tolerates its absence', () {
    expect(Course.fromJson({'id': 1}).levelId, isNull);
    expect(Course.fromJson({'id': 1, 'level_id': 3}).levelId, 3);
  });

  group('AppConfig', () {
    test('defaults never block anyone', () {
      expect(AppConfig.defaults.minSupportedBuild, 0);
      expect(AppConfig.defaults.paymentMethods, isEmpty);
    });

    test('parses rows and drops payment methods without a number', () {
      final c = AppConfig.fromMap({
        'min_supported_build': 15,
        'single_playback': false,
        'offline_rental_days': 10,
        'payment_methods': [
          {'id': 'bkash', 'name': 'bKash', 'number': '01700000000'},
          {'id': 'nagad', 'name': 'Nagad', 'number': ''},
        ],
      });
      expect(c.minSupportedBuild, 15);
      expect(c.singlePlayback, isFalse);
      expect(c.offlineRentalDays, 10);
      expect(c.paymentMethods.map((p) => p.id), ['bkash']);
    });

    test('bad values fall back to defaults', () {
      final c = AppConfig.fromMap({'min_supported_build': 'oops', 'update_url': ''});
      expect(c.minSupportedBuild, 0);
      expect(c.updateUrl, AppConfig.defaults.updateUrl);
    });
  });

  group('LiveClass timing', () {
    LiveClass at(Duration fromNow, {String status = 'scheduled', int minutes = 60}) =>
        LiveClass(
          id: 1,
          title: 't',
          isFree: true,
          startsAt: DateTime.now().add(fromNow),
          durationMinutes: minutes,
          status: status,
        );

    test('upcoming', () {
      final c = at(const Duration(hours: 2));
      expect(c.isUpcoming, isTrue);
      expect(c.isLiveNow, isFalse);
      expect(c.isEnded, isFalse);
    });

    test('inside its slot counts as live even if admin forgot to flip it', () {
      final c = at(const Duration(minutes: -10));
      expect(c.isLiveNow, isTrue);
    });

    test('past its slot is ended (recording)', () {
      final c = at(const Duration(hours: -3));
      expect(c.isEnded, isTrue);
      expect(c.isLiveNow, isFalse);
    });

    test('admin status wins', () {
      expect(at(const Duration(hours: 5), status: 'live').isLiveNow, isTrue);
      expect(at(const Duration(minutes: -5), status: 'ended').isEnded, isTrue);
    });
  });
}
