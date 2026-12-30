class Lesson {
  final String id;
  final String title;
  final String description;

  final String videoId;
  final Duration duration;
  final bool isCompleted;
  final bool isLocked;
  final int? position;

  /// 'youtube' (legacy, plays [videoId]) or 'vdocipher' (DRM; the video id
  /// stays on the server and playback goes through the vdocipher-otp
  /// edge function). Columns from migration 0011; defaults keep old rows
  /// and old cache entries working.
  final String videoProvider;

  /// Admin allowed offline download (DRM lessons only).
  final bool allowDownload;

  /// Watchable without enrolling (sample lesson of a paid course).
  final bool isFreePreview;

  /// The lesson's video is public on YouTube, so it's open to everyone.
  /// Kept up to date by the youtube-public-sync edge function (0012).
  final bool isYoutubePublic;

  const Lesson({
    required this.id,
    required this.title,
    required this.description,

    required this.videoId,
    required this.duration,
    this.isCompleted = false,
    this.isLocked = false,
    this.position,
    this.videoProvider = 'youtube',
    this.allowDownload = false,
    this.isFreePreview = false,
    this.isYoutubePublic = false,
  });

  bool get isDrm => videoProvider == 'vdocipher';

  /// Watchable without enrolling. A DRM lesson is never open because of an
  /// old YouTube link.
  bool get isOpenToAll => isFreePreview || (isYoutubePublic && !isDrm);

  /// Has something to play (otherwise the app shows "coming soon").
  bool get hasVideo => isDrm || videoId.isNotEmpty;

  /// Offline download is possible for this lesson.
  bool get canDownload => isDrm && allowDownload;

  factory Lesson.fromJson(Map<String, dynamic> json) {
    // Supabase returns snake_case column names, so read both conventions.
    final videoId = (json['videoId'] ?? json['video_id'] ?? '').toString();
    final isCompleted =
        (json['isComplete'] ?? json['isCompleted'] ?? json['is_completed'] ?? false) as bool;
    final isLocked = (json['isLock'] ?? json['is_locked'] ?? false) as bool;
    final position = json['position'] is int ? json['position'] as int : null;

    return Lesson(
      id: json['id'].toString(),

      title: json['title'] ?? '',

      description: json['description'] ?? '',

      videoId: videoId,

      duration: Duration(minutes: json['duration'] ?? 0),

      isCompleted: isCompleted,

      isLocked: isLocked,
      position: position,
      videoProvider:
          (json['video_provider'] ?? 'youtube').toString().toLowerCase(),
      allowDownload: json['allow_download'] == true,
      isFreePreview: json['is_free_preview'] == true,
      isYoutubePublic: json['youtube_public'] == true,
    );
  }
}
