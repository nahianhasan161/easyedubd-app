import 'dart:async';

import 'package:easyedubd_app/core/providers/course_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/course.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/providers/bundle_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/providers/course_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/course_details_screen.dart';
import 'package:easyedubd_app/core/progress/lesson_progress.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/public_lessons_repository.dart';
import 'package:easyedubd_app/features/presentation/screens/admin/public_lessons_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/chapter.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/lessons.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/lesson_player.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/widgets/free_lessons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

LessonYoutubeStatus status(String id, String privacy,
        {bool freeCourse = false, String? copy}) =>
    LessonYoutubeStatus(
      lessonId: id,
      videoId: 'v$id',
      privacy: privacy,
      lessonTitle: 'Lesson $id',
      courseTitle: 'Course',
      courseIsFree: freeCourse,
      publicCopyId: copy,
    );

class _FakeRepo implements PublicLessonsRepository {
  _FakeRepo(this.report, {this.error});
  PublicLessonsReport report;
  final Object? error;
  final calls = <String>[];

  @override
  Future<PublicLessonsReport> load() async =>
      error != null ? throw error! : report;
  @override
  Future<void> checkNow() async => calls.add('check');
  @override
  Future<void> setAutoUnlock(bool value) async => calls.add('auto $value');
  @override
  Future<({String path, String chapterTitle})?> editPage(
          String lessonId) async =>
      lessonId == '5'
          ? (path: '/edit?lesson=$lessonId', chapterTitle: 'Chapter X')
          : null;
  @override
  Future<void> setFree(String lessonId, bool free) async =>
      calls.add('free $lessonId $free');
}

void main() {
  test('a lesson opens for all when its video is public', () {
    Lesson parse(Map<String, dynamic> extra) =>
        Lesson.fromJson({'id': 1, 'title': 'A', 'videoId': 'x', ...extra});
    expect(parse({}).isOpenToAll, isFalse);
    expect(parse({'youtube_public': false}).isOpenToAll, isFalse);
    expect(parse({'youtube_public': true}).isOpenToAll, isTrue);
    expect(parse({'is_free_preview': true}).isOpenToAll, isTrue);
    expect(
      parse({'youtube_public': true, 'video_provider': 'vdocipher'}).isOpenToAll,
      isFalse,
    );
  });

  Future<_FakeRepo> openAdmin(WidgetTester tester, _FakeRepo repo) async {
    // Tall, so every section of the list is built.
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [publicLessonsRepositoryProvider.overrideWithValue(repo)],
      child: const MaterialApp(home: PublicLessonsScreen()),
    ));
    await tester.pumpAndSettle();
    return repo;
  }

  final report = PublicLessonsReport(
    autoUnlock: false,
    lastRunAt: DateTime(2026, 12, 31),
    lessons: [
      status('1', 'public'),
      status('2', 'public', freeCourse: true),
      status('3', 'unlisted', copy: 'other'),
      status('4', 'unlisted'),
      status('5', 'missing'),
    ],
  );

  testWidgets('switching on says how many paid lessons open, then does it',
      (tester) async {
    final repo = await openAdmin(tester, _FakeRepo(report));
    expect(find.text('Public on YouTube (2)'), findsOneWidget);
    expect(find.text('Has a public copy (1)'), findsOneWidget);
    expect(find.text('Video not found (1)'), findsOneWidget);

    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('1 lessons of paid courses'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repo.calls, isEmpty);

    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['auto true']);
  });

  testWidgets('a lesson without a video opens for fixing', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        publicLessonsRepositoryProvider.overrideWithValue(_FakeRepo(report)),
      ],
      child: MaterialApp.router(
        routerConfig: GoRouter(routes: [
          GoRoute(path: '/', builder: (_, _) => const PublicLessonsScreen()),
          GoRoute(
            path: '/edit',
            builder: (_, s) => Scaffold(
              appBar: AppBar(),
              body: Text('${s.extra} ${s.uri.queryParameters['lesson']}'),
            ),
          ),
        ]),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Video not found (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lesson 5'));
    await tester.pumpAndSettle();
    expect(find.text('Chapter X 5'), findsOneWidget);

    // Back on the list it can be used again; a deleted lesson says so.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Public on YouTube (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lesson 1'));
    await tester.pumpAndSettle();
    expect(find.text('Video in the app (public)'), findsOneWidget);
    expect(find.text('Public video with the same name'), findsNothing);
    await tester.tap(find.text('Edit this lesson'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('This lesson no longer exists.'), findsOneWidget);
  });

  testWidgets('a copy shows both videos', (tester) async {
    final repo = await openAdmin(tester, _FakeRepo(report));
    await tester.tap(find.text('Has a public copy (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lesson 3'));
    await tester.pumpAndSettle();
    expect(find.text('Video in the app (unlisted)'), findsOneWidget);
    expect(find.text('Public video with the same name'), findsOneWidget);
    expect(find.text('Watch on YouTube'), findsNWidgets(2));
    expect(repo.calls, isEmpty); // looking changes nothing
  });

  testWidgets('a copy is made free one by one', (tester) async {
    final repo = await openAdmin(tester, _FakeRepo(report));
    await tester.tap(find.text('Has a public copy (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();
    expect(repo.calls, ['free 3 true']);
  });

  testWidgets('cannot switch on before the first check', (tester) async {
    await openAdmin(
        tester, _FakeRepo(const PublicLessonsReport(autoUnlock: false)));
    expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
    expect(find.text('Not checked yet'), findsOneWidget);
  });

  testWidgets('says so when the server part is missing', (tester) async {
    await openAdmin(
      tester,
      _FakeRepo(report, error: PublicLessonsException.notSetUp),
    );
    expect(find.textContaining('not set up on the server'), findsOneWidget);
  });

  testWidgets('a free lesson does not lead into locked ones', (tester) async {
    tester.view.physicalSize = const Size(600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Lesson lesson(String id, {bool open = false}) => Lesson(
          id: id,
          title: 'Lesson $id',
          description: '',
          videoId: 'NrLLeV_VqhM',
          duration: Duration.zero,
          isYoutubePublic: open,
        );
    final chapters = [
      Chapter(id: 'c1', title: 'One', description: '', lessons: [
        lesson('a', open: true),
        lesson('b'),
      ]),
      Chapter(id: 'c2', title: 'Two', description: '', lessons: [lesson('c')]),
    ];
    Widget app({required bool access}) => ProviderScope(
          key: ValueKey(access),
          overrides: [
            completedLessonIdsProvider.overrideWith((ref) async => <String>{}),
          ],
          child: MaterialApp(
            home: LessonPlayer(
              // An invalid link, so no webview is needed.
              videoId: 'not a video',
              title: 'Lesson a',
              courseId: 1,
              chapterId: 'c1',
              lessonId: 'a',
              lessonsInChapter: chapters.first.lessons,
              allChapters: chapters,
              nextChapter: const ChapterNav(id: 'c2', title: 'Two'),
              hasFullAccess: access,
            ),
          ),
        );

    await tester.pumpWidget(app(access: false));
    await tester.pump();
    expect(find.byIcon(Icons.lock_rounded), findsOneWidget);
    expect(find.text('This class is free'), findsOneWidget);
    expect(find.byType(FreeTag), findsOneWidget);
    for (final target in ['Lesson b', 'Two']) {
      await tester.tap(find.text(target));
      await tester.pumpAndSettle();
      expect(find.text('Locked Lesson'), findsOneWidget, reason: target);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(app(access: true));
    await tester.pump();
    expect(find.byIcon(Icons.lock_rounded), findsNothing);
    expect(find.text('This class is free'), findsNothing);
    expect(find.byType(FreeTag), findsNothing);
  });

  testWidgets('the course page tells who has not bought it what is free',
      (tester) async {
    tester.view.physicalSize = const Size(600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Lesson lesson(String id, {bool open = false, String video = 'v'}) => Lesson(
          id: id,
          title: 'Lesson $id',
          description: '',
          videoId: video,
          duration: Duration.zero,
          isYoutubePublic: open,
        );
    Course course({bool free = false}) => Course(
          id: 1,
          title: 'C',
          description: 'd',
          imageUrl: '',
          progress: 0,
          is_free: free,
          status: 'published',
          year: '1',
          subject: 's',
          chapters: [
            Chapter(id: 'c1', title: 'One', description: '', lessons: [
              lesson('a', open: true),
              lesson('b'),
              // Nothing to play, so it isn't counted.
              lesson('e', open: true, video: ''),
            ]),
          ],
        );
    Future<void> open(Course c, Future<Set<int>> enrolled) async {
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          courseByIdProvider.overrideWith((ref, id) async => c),
          enrolledCourseIdsProvider.overrideWith((ref) => enrolled),
          activeBundlesProvider.overrideWith((ref) async => const []),
          completedLessonIdsProvider.overrideWith((ref) async => <String>{}),
        ],
        child: const MaterialApp(home: CourseDetailsScreen(courseId: 1)),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('One'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    final notice = find.byType(FreeLessonsNotice);

    await open(course(), Future.value({}));
    expect(find.text('1 free class in this course'), findsOneWidget);
    expect(find.textContaining('1 free'), findsNWidgets(2));
    expect(find.byType(FreeTag), findsOneWidget);
    await tester.tap(find.text('Lesson b'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('You have not bought this course.'),
        findsOneWidget);

    for (final (c, ids) in [
      (course(), Future.value({1})), // bought
      (course(free: true), Future.value(<int>{})), // free course
      (course(), Completer<Set<int>>().future), // not known yet
    ]) {
      await open(c, ids);
      expect(notice, findsNothing);
      expect(find.byType(FreeTag), findsNothing);
    }
  });
}
