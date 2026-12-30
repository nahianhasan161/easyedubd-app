import 'package:easyedubd_app/core/progress/watch_history.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/bundle.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/chapter.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/course.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/lessons.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/lesson_player.dart';
import 'package:easyedubd_app/features/presentation/screens/dashboard/widgets/continue_watching_section.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

WatchEntry entry(
  String lessonId, {
  int courseId = 1,
  int pos = 60,
  int dur = 600,
  int minutesAgo = 0,
}) =>
    WatchEntry(
      lessonId: lessonId,
      courseId: courseId,
      position: Duration(seconds: pos),
      duration: Duration(seconds: dur),
      updatedAt: DateTime(2026, 11, 19, 12).subtract(Duration(minutes: minutesAgo)),
    );

Lesson lesson(String id, {String video = 'dQw4w9WgXcQ', bool public = false}) => Lesson(
      id: id,
      title: 'Lesson $id',
      description: '',
      videoId: video,
      duration: const Duration(minutes: 10),
      isYoutubePublic: public,
    );

Course course(int id, List<List<Lesson>> chapters, {bool free = true}) => Course(
      id: id,
      title: 'Course $id',
      description: '',
      imageUrl: '',
      progress: 0,
      is_free: free,
      status: 'published',
      year: '',
      subject: '',
      price: free ? null : 500,
      chapters: [
        for (var i = 0; i < chapters.length; i++)
          Chapter(id: 'c$id-$i', title: 'Chapter $i', description: '', lessons: chapters[i]),
      ],
    );

class _FakeRepo extends WatchHistoryRepository {
  _FakeRepo({this.remote = const []}) : super(null);

  final List<WatchEntry> remote;
  final pushed = <WatchEntry>[];

  @override
  String? get currentUserId => 'user-1';

  @override
  Future<List<WatchEntry>> fetchRemote(String userId) async => remote;

  @override
  Future<void> push(String userId, WatchEntry entry) async => pushed.add(entry);
}

void main() {
  group('WatchEntry', () {
    test('fraction, finished and resume point', () {
      final e = entry('a', pos: 300, dur: 600);
      expect(e.fraction, 0.5);
      expect(e.isFinished, isFalse);
      expect(e.resumeAt, const Duration(seconds: 297));

      expect(entry('a', pos: 590, dur: 600).isFinished, isTrue);
      expect(entry('a', pos: 590, dur: 600).resumeAt, Duration.zero);
      expect(entry('a', pos: 3, dur: 600).resumeAt, Duration.zero);
      expect(entry('a', pos: 10, dur: 0).fraction, 0);
      expect(entry('a', pos: 10, dur: 0).isFinished, isFalse);
    });

    test('round-trips through json and rejects junk', () {
      final e = entry('42', courseId: 7, pos: 123, dur: 456);
      final back = WatchEntry.tryParse(e.toJson())!;
      expect(back.lessonId, '42');
      expect(back.courseId, 7);
      expect(back.position, const Duration(seconds: 123));
      expect(back.duration, const Duration(seconds: 456));
      expect(back.updatedAt.isAtSameMomentAs(e.updatedAt), isTrue);

      expect(WatchEntry.tryParse('nope'), isNull);
      expect(WatchEntry.tryParse({'lesson_id': '1'}), isNull);
    });
  });

  test('mergeWatchEntries keeps newest per lesson, newest first, capped', () {
    final merged = mergeWatchEntries(
      [entry('a', pos: 10, minutesAgo: 5), entry('b', minutesAgo: 1)],
      [entry('a', pos: 99, minutesAgo: 0), entry('c', minutesAgo: 9)],
      limit: 2,
    );
    expect(merged.map((e) => e.lessonId), ['a', 'b']);
    expect(merged.first.position, const Duration(seconds: 99));
  });

  group('resolveContinueItems', () {
    final c1 = course(1, [
      [lesson('1a'), lesson('1b')],
      [lesson('1c', video: ''), lesson('1d')],
    ]);
    final paid = course(2, [
      [lesson('2a')],
    ], free: false);

    test('resumes an unfinished lesson at its saved spot', () {
      final items = resolveContinueItems(
        history: [entry('1b', pos: 120)],
        coursesById: {1: c1},
        enrolledCourseIds: {},
      );
      expect(items, hasLength(1));
      expect(items.single.lesson.id, '1b');
      expect(items.single.startAt, const Duration(seconds: 117));
      expect(items.single.isUpNext, isFalse);
      expect(items.single.chapterTitle, 'Chapter 0');
    });

    test('finished lesson moves to the next lesson with a video', () {
      final items = resolveContinueItems(
        history: [entry('1b', pos: 600)],
        coursesById: {1: c1},
        enrolledCourseIds: {},
      );
      // 1c has no video, so it's skipped.
      expect(items.single.lesson.id, '1d');
      expect(items.single.chapterIndex, 1);
      expect(items.single.isUpNext, isTrue);
      expect(items.single.startAt, Duration.zero);
    });

    test('finished course, removed lesson and locked course are dropped', () {
      expect(
        resolveContinueItems(
          history: [entry('1d', pos: 600)],
          coursesById: {1: c1},
          enrolledCourseIds: {},
        ),
        isEmpty,
      );
      expect(
        resolveContinueItems(
          history: [entry('gone')],
          coursesById: {1: c1},
          enrolledCourseIds: {},
        ),
        isEmpty,
      );
      expect(
        resolveContinueItems(
          history: [entry('2a', courseId: 2)],
          coursesById: {2: paid},
          enrolledCourseIds: {},
        ),
        isEmpty,
      );
      expect(
        resolveContinueItems(
          history: [entry('2a', courseId: 2)],
          coursesById: {2: paid},
          enrolledCourseIds: {2},
        ),
        hasLength(1),
      );
    });

    test('one card per course, using its most recent lesson', () {
      final items = resolveContinueItems(
        history: [
          entry('1a', minutesAgo: 0),
          entry('2a', courseId: 2, minutesAgo: 1),
          entry('1b', minutesAgo: 2),
        ],
        coursesById: {1: c1, 2: paid},
        enrolledCourseIds: {2},
      );
      expect(items.map((i) => i.lesson.id), ['1a', '2a']);
    });
  });

  test('without an enrollment only lessons open to all continue', () {
    final paid = course(5, [
      [lesson('open', public: true), lesson('locked'), lesson('open2', public: true)],
    ], free: false);
    List<ContinueItem> itemsFor(WatchEntry e) => resolveContinueItems(
          history: [e],
          coursesById: {5: paid},
          enrolledCourseIds: {},
        );

    expect(itemsFor(entry('locked', courseId: 5)), isEmpty);
    final open = itemsFor(entry('open', courseId: 5)).single;
    expect(open.lesson.id, 'open');
    expect(open.hasFullAccess, isFalse);
    // Finished: the next card skips the locked lesson.
    final next = itemsFor(entry('open', courseId: 5, pos: 600, dur: 600)).single;
    expect(next.lesson.id, 'open2');
  });

  test('LessonPlayerArgs.forLesson fills chapter navigation', () {
    final c = course(1, [
      [lesson('a')],
      [lesson('b')],
      [lesson('c')],
    ]);
    final args = LessonPlayerArgs.forLesson(
      course: c,
      chapterIndex: 1,
      lesson: c.chapters[1].lessons.first,
      hasFullAccess: true,
      startAt: const Duration(seconds: 30),
    );
    expect(args.lessonId, 'b');
    expect(args.courseId, 1);
    expect(args.previousChapter?.id, 'c1-0');
    expect(args.nextChapter?.id, 'c1-2');
    expect(args.startAt, const Duration(seconds: 30));
  });

  group('WatchHistoryNotifier', () {
    test('merges remote history and records positions', () async {
      final repo = _FakeRepo(remote: [entry('r', minutesAgo: 60)]);
      final container = ProviderContainer(
        overrides: [watchHistoryRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      expect(container.read(watchHistoryProvider), isEmpty);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(watchHistoryProvider).map((e) => e.lessonId), ['r']);

      final notifier = container.read(watchHistoryProvider.notifier);
      // Nothing loaded yet: ignored.
      await notifier.record(
        lessonId: 'x',
        courseId: 1,
        position: Duration.zero,
        duration: Duration.zero,
      );
      expect(notifier.entryFor('x'), isNull);

      await notifier.record(
        lessonId: 'x',
        courseId: 1,
        position: const Duration(seconds: 42),
        duration: const Duration(seconds: 600),
      );
      expect(container.read(watchHistoryProvider).first.lessonId, 'x');
      expect(repo.pushed, isEmpty);

      await notifier.record(
        lessonId: 'x',
        courseId: 1,
        position: const Duration(seconds: 50),
        duration: const Duration(seconds: 600),
        sync: true,
      );
      expect(repo.pushed.single.position, const Duration(seconds: 50));
      expect(notifier.entryFor('x')!.position, const Duration(seconds: 50));
    });
  });

  group('Bundle', () {
    test('parses price (x100), course ids and ownership', () {
      final b = Bundle.fromJson({
        'id': 3,
        'created_at': '2026-11-01T00:00:00Z',
        'title': 'Math pack',
        'is_active': true,
        'price': 150000,
        'bundle_courses': [
          {'course_id': 1},
          {'course_id': 2},
          {'course_id': 2},
        ],
      });
      expect(b.price, 1500);
      expect(b.courseIds, [1, 2]);
      expect(b.isOwnedBy({1}), isFalse);
      expect(b.isOwnedBy({1, 2, 5}), isTrue);
      expect(Bundle.fromJson(b.toJson()).price, 1500);
    });

    test('works without price column or course links', () {
      final b = Bundle.fromJson({
        'id': 4,
        'created_at': '2026-11-01T00:00:00Z',
      });
      expect(b.price, isNull);
      expect(b.courseIds, isEmpty);
      expect(b.isOwnedBy({1}), isFalse);
    });
  });
}
