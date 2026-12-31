import 'dart:async';

import 'package:easyedubd_app/core/network/connectivity_provider.dart';
import 'package:easyedubd_app/core/network/retry.dart';
import 'package:easyedubd_app/core/providers/course_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/models/course.dart';
import 'package:easyedubd_app/features/presentation/screens/courses/screens/pages/course_list/repository/course_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:developer' as developer;

/// Marks "argument not passed" in [CourseListState.copyWith], so that
/// `copyWith(error: null)` really clears the error.
const Object _unset = Object();

class CourseListState {
  final List<Course> courses;
  final List<Course> allCourses; // Unfiltered list (for client-side filter)
  final bool isInitialLoading;
  final bool isLoadingMore;
  final bool hasMore;
  final String? error;
  final int page;
  final String year;
  final String subject;
  final String type;
  final String searchQuery;
  final Set<int>? enrolledCourseIds;

  const CourseListState({
    this.courses = const [],
    this.allCourses = const [],
    this.isInitialLoading = false,
    this.isLoadingMore = false,
    this.hasMore = true,
    this.error,
    this.page = 0,
    this.year = 'All',
    this.subject = 'All',
    this.type = 'All',
    this.searchQuery = '',
    this.enrolledCourseIds,
  });

  CourseListState copyWith({
    List<Course>? courses,
    List<Course>? allCourses,
    bool? isInitialLoading,
    bool? isLoadingMore,
    bool? hasMore,
    Object? error = _unset,
    int? page,
    String? year,
    String? subject,
    String? type,
    String? searchQuery,
    Set<int>? enrolledCourseIds,
  }) {
    return CourseListState(
      courses: courses ?? this.courses,
      allCourses: allCourses ?? this.allCourses,
      isInitialLoading: isInitialLoading ?? this.isInitialLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
      error: identical(error, _unset) ? this.error : error as String?,
      page: page ?? this.page,
      year: year ?? this.year,
      subject: subject ?? this.subject,
      type: type ?? this.type,
      searchQuery: searchQuery ?? this.searchQuery,
      enrolledCourseIds: enrolledCourseIds ?? this.enrolledCourseIds,
    );
  }
}

class CourseListNotifier extends Notifier<CourseListState> {
  CourseListNotifier(this.enrolledOnly);

  final bool enrolledOnly;

  // A getter, not `late final`: build() runs again after an invalidation,
  // and assigning a `late final` twice throws.
  CourseRepository get _repository => ref.read(courseRepositoryProvider);
  Timer? _searchDebounce;

  /// Bumped every time a new initial load starts (or the filter changes
  /// in-memory). A fetch that finishes after a newer one started is
  /// stale and must not overwrite the state — otherwise overlapping
  /// reloads (resume + cache invalidation + pull-to-refresh) can show
  /// old data on top of fresh data.
  int _generation = 0;

  @override
  CourseListState build() {
    ref.onDispose(() {
      _searchDebounce?.cancel();
    });
    return const CourseListState(isInitialLoading: true);
  }

  static const int pageSize = 10;
  static const Duration _searchDebounceDuration = Duration(milliseconds: 350);

  Future<void> loadInitial({bool forceRefresh = false}) async {
    try {
      // If we already have courses on screen, keep showing them while the
      // refetch happens in the background. This prevents the UI from
      // flashing to a loading spinner and then to an error when the
      // network call fails (e.g. DNS not ready after reconnecting).
      final generation = ++_generation;
      final hasExistingData = state.courses.isNotEmpty;
      state = state.copyWith(
        isInitialLoading: !hasExistingData,
        isLoadingMore: false,
        error: null,
        courses: hasExistingData ? state.courses : const [],
        page: 0,
        hasMore: true,
      );

      await _fetchPage(0, generation, forceRefresh: forceRefresh);
    } catch (_) {
      // Outer safety net: if `_fetchPage` somehow throws past its own
      // try/catch (e.g. an unexpected error in a helper), keep the
      // existing courses visible and surface a soft error rather than
      // letting the notifier enter a bad state.
      if (state.courses.isEmpty) {
        state = state.copyWith(
          isInitialLoading: false,
          isLoadingMore: false,
          error: 'Could not load courses',
        );
      } else {
        state = state.copyWith(
          isInitialLoading: false,
          isLoadingMore: false,
          error: null,
        );
      }
    }
  }

  Future<void> loadMore() async {
    if (state.isInitialLoading ||
        state.isLoadingMore ||
        !state.hasMore ||
        state.error != null) {
      return;
    }

    state = state.copyWith(isLoadingMore: true, error: null);
    try {
      await _fetchPage(state.page + 1, _generation);
    } catch (_) {
      // Same outer safety net as loadInitial: swallow unexpected throws
      // and surface a soft error only if there's nothing else to show.
      if (state.courses.isEmpty) {
        state = state.copyWith(
          isLoadingMore: false,
          error: 'Could not load more courses',
        );
      } else {
        state = state.copyWith(isLoadingMore: false, error: null);
      }
    }
  }

  /// Update the search query. The actual network / cache fetch is debounced
  /// so we don't fire a request on every keystroke.
  void setSearchQuery(String value) {
    final trimmed = value;
    if (trimmed == state.searchQuery) return;
    state = state.copyWith(searchQuery: trimmed);
    _searchDebounce?.cancel();
    _searchDebounce = Timer(_searchDebounceDuration, () {
      loadInitial();
    });
  }

Future<void> _fetchPage(
    int page,
    int generation, {
    bool forceRefresh = false,
  }) async {
    final isOffline = ref.read(isOfflineProvider);
    final search = state.searchQuery.trim().isEmpty
        ? null
        : state.searchQuery.trim();
    try {
      if (enrolledOnly) {
        final ids = state.enrolledCourseIds;
        final fetched = (ids == null || ids.isEmpty)
            ? <Course>[]
            // When offline, don't force-refresh — use the cache. The
            // repository's cache-first logic will return cached data
            // without attempting a network call.
            : await _repository.getCoursesByIds(
                ids.toList(),
                includeChapters: true,
                forceRefresh: forceRefresh && !isOffline,
              );

        if (generation != _generation) return;

        // Apply client-side search so the "My Courses" tab also respects it.
        final searched = _applyClientSearch(fetched, search);

        final courses = page == 0 ? searched : [...state.courses, ...searched];

        state = state.copyWith(
          courses: courses,
          page: page,
          hasMore: false, // No pagination for enrolled-only tab
          isInitialLoading: false,
          isLoadingMore: false,
          error: null,
        );
      } else if (isOffline) {
      // OFFLINE: the server-side filter doesn't work, so we use the full
      // unfiltered cached list and apply the filter client-side.
      final all = await _repository.getAllCoursesForOffline(
        forceRefresh: forceRefresh,
      );
      if (generation != _generation) return;

      // Apply enrolled filter first.
      final enrolled = state.enrolledCourseIds;
      final withoutEnrolled = enrolled != null && enrolled.isNotEmpty
          ? all.where((c) => !enrolled.contains(c.id)).toList()
          : all;

      // Apply the year / subject / type filter on top.
      final filtered = _applyClientFilters(withoutEnrolled);
      final searched = _applyClientSearch(filtered, search);

      // Simulate pagination: pageSize at a time.
      final start = page * pageSize;
      final end = (start + pageSize).clamp(0, searched.length);
      final pageItems = start >= searched.length
          ? <Course>[]
          : searched.sublist(start, end);
      final hasMoreData = end < searched.length;

      final courses = page == 0 ? pageItems : [...state.courses, ...pageItems];

      state = state.copyWith(
        allCourses: all,
        courses: courses,
        page: page,
        hasMore: hasMoreData,
        isInitialLoading: false,
        isLoadingMore: false,
        error: null,
      );
    } else {
      // ONLINE: server-side filtering (saves bandwidth on big catalogs).
      // Fetch one extra item to correctly determine if there are more pages
      // after filtering out enrolled courses.
      final rawFetched = await _repository.getCourses(
        limit: pageSize + 1,
        offset: page * pageSize,
        year: state.year,
        subject: state.subject,
        type: state.type,
        includeChapters: false,
        forceRefresh: forceRefresh,
        search: search,
      );
      if (generation != _generation) return;

      // Hide enrolled courses from the "All Courses" tab so they only
      // appear under "My Courses".
      final enrolled = state.enrolledCourseIds;
      final fetched = enrolled != null && enrolled.isNotEmpty
          ? rawFetched.where((course) => !enrolled.contains(course.id)).toList()
          : rawFetched;

      // Determine if there are more pages: we fetched pageSize + 1 from the API.
      // If we got exactly pageSize + 1, there are more pages available.
      // If we got less than or equal to pageSize, we've reached the end.
      final hasMoreData = rawFetched.length == pageSize + 1;

      final courses = page == 0 ? fetched : [...state.courses, ...fetched];

      state = state.copyWith(
        courses: courses,
        page: page,
        hasMore: hasMoreData,
        isInitialLoading: false,
        isLoadingMore: false,
        error: null,
      );

      // In the background, also refresh the unfiltered cached list so the
      // user has a full snapshot for offline filter use.
      // Fire and forget; ignore errors.
      if (page == 0) {
        // ignore: discarded_futures
        _repository.getAllCoursesForOffline().catchError((_) {
          return <Course>[];
        });
      }
    }
  } catch (e) {
    if (generation != _generation) return;
    // If we already have courses on screen, keep showing them and just
    // surface a soft error message — don't blow the list away because of
    // a transient network blip on a background re-fetch.
    final hasExistingData = state.courses.isNotEmpty;
    final isTransient = isTransientNetworkError(e);
    developer.log(
      '_fetchPage failed (hasExistingData=$hasExistingData, isTransient=$isTransient): $e',
      error: e,
    );

    // If this was a transient network error and we have no data to show,
    // retry once after a short delay. This handles the "DNS not ready
    // after reconnecting" case without bothering the user.
    if (isTransient && !hasExistingData) {
      try {
        await Future.delayed(const Duration(seconds: 1));
        await _fetchPage(page, generation, forceRefresh: forceRefresh);
        return;
      } catch (_) {
        // Fall through to the error state below.
      }
      if (generation != _generation) return;
    }

    state = state.copyWith(
      isInitialLoading: false,
      isLoadingMore: false,
      // Only show the full error view when we have nothing else to show.
      error: hasExistingData ? null : e.toString(),
    );
  }
}

/// Applies the current year/subject/type filters in-memory.
List<Course> _applyClientFilters(List<Course> source) {
  return source.where((course) {
    if (state.year != 'All' && course.year != state.year) return false;
    if (state.subject != 'All' &&
        course.subject.toLowerCase() != state.subject.toLowerCase()) {
      return false;
    }
    if (state.type == 'Free' && !course.is_free) return false;
    if (state.type == 'Paid' && course.is_free) return false;
    return true;
  }).toList();
}

/// Applies the free-text search in-memory (used offline and for the
/// enrolled-only tab, where we can't rely on a server-side query).
List<Course> _applyClientSearch(List<Course> source, String? search) {
  final q = search?.trim().toLowerCase();
  if (q == null || q.isEmpty) return source;
  return source.where((course) {
    final title = course.title.toLowerCase();
    final description = course.description.toLowerCase();
    return title.contains(q) || description.contains(q);
  }).toList();
}

  void updateFilters({String? year, String? subject, String? type}) {
    final nextYear = year ?? state.year;
    final nextSubject = subject ?? state.subject;
    final nextType = type ?? state.type;

    if (nextYear == state.year &&
        nextSubject == state.subject &&
        nextType == state.type) {
      return;
    }

    state = state.copyWith(
      year: nextYear,
      subject: nextSubject,
      type: nextType,
    );

    final isOffline = ref.read(isOfflineProvider);

    // OFFLINE: the server can't apply the filter, so re-filter the cached
    // full list in memory. No network call needed.
    if (isOffline && state.allCourses.isNotEmpty) {
      _generation++; // drop any in-flight fetch for the old filter
      final enrolled = state.enrolledCourseIds;
      final withoutEnrolled = enrolled != null && enrolled.isNotEmpty
          ? state.allCourses.where((c) => !enrolled.contains(c.id)).toList()
          : state.allCourses;
      final filtered = _applyClientFilters(withoutEnrolled);
      final searched = _applyClientSearch(filtered, state.searchQuery.trim().isEmpty
          ? null
          : state.searchQuery.trim());

      // Apply just the first page of the filtered list so the UI updates.
      final pageItems = searched.take(pageSize).toList();
      state = state.copyWith(
        courses: pageItems,
        page: 0,
        hasMore: searched.length > pageSize,
        isInitialLoading: false,
        isLoadingMore: false,
        error: null,
      );
      return;
    }

    loadInitial();
  }

  void setEnrolledCourseIds(Set<int> ids) {
    final current = state.enrolledCourseIds;

    if (current != null &&
        current.length == ids.length &&
        current.containsAll(ids)) {
      return;
    }

    state = state.copyWith(enrolledCourseIds: ids);

    // For the "All Courses" tab we already fetched the courses once (without
    // enrolled ids). We can avoid a second network round-trip by simply
    // filtering the already-loaded list in-memory; only trigger a real
    // re-fetch if we don't have any courses yet.
    if (!enrolledOnly) {
      if (state.courses.isEmpty) {
        loadInitial();
      } else {
        // Re-filter the already-fetched list to drop newly-enrolled courses.
        // No network call needed.
        state = state.copyWith(
          courses: state.courses
              .where((c) => !ids.contains(c.id))
              .toList(),
        );
      }
      return;
    }

    // For the "My Courses" tab we genuinely need to fetch the course
    // details for the enrolled ids, so do the full reload.
    loadInitial();
  }
}

final courseListProvider =
    NotifierProvider.family<CourseListNotifier, CourseListState, bool>(
  CourseListNotifier.new,
);
