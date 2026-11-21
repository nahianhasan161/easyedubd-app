import 'dart:async';

import 'package:easyedubd_app/core/device/device_provider.dart';
import 'package:easyedubd_app/core/device/device_service.dart';
import 'package:easyedubd_app/core/providers/supabase_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// One-time playback credentials for a VdoCipher (DRM) lesson.
class DrmOtp {
  final String otp;
  final String playbackInfo;
  final bool offline;
  final Duration? rental;

  const DrmOtp({
    required this.otp,
    required this.playbackInfo,
    required this.offline,
    this.rental,
  });
}

/// A playback request the server refused, with a message for students.
class DrmPlaybackException implements Exception {
  final String code;
  const DrmPlaybackException(this.code);

  String get message => switch (code) {
        'device_not_approved' =>
          'This device is not approved for your account. Contact support.',
        'not_enrolled' => 'Enroll in this course to watch this lesson.',
        'download_not_allowed' => 'This lesson can\'t be downloaded.',
        'no_media' => 'This video isn\'t available yet.',
        'unauthenticated' => 'Please sign in again.',
        'network' => 'No internet connection. Try again.',
        _ => 'Couldn\'t start the video. Please try again.',
      };

  @override
  String toString() => 'DrmPlaybackException($code)';
}

/// Talks to the `vdocipher-otp` edge function. The server checks sign-in,
/// device approval and enrollment before VdoCipher issues an OTP, so a
/// student can't play (or download) a lesson they haven't paid for, even
/// with a modified app.
class DrmPlaybackRepository {
  DrmPlaybackRepository(this._supabase, this._device);

  final SupabaseClient _supabase;
  final DeviceService _device;

  Future<DrmOtp> fetchOtp({
    required String lessonId,
    bool offline = false,
  }) async {
    final installationId = await _device.getInstallationId();
    try {
      final res = await _supabase.functions.invoke(
        'vdocipher-otp',
        body: {
          'lesson_id': lessonId,
          'installation_id': installationId,
          'offline': offline,
        },
      ).timeout(const Duration(seconds: 15));
      final data = res.data;
      if (data is! Map || data['otp'] == null) {
        throw const DrmPlaybackException('unknown');
      }
      final rental = data['rental_seconds'];
      return DrmOtp(
        otp: data['otp'] as String,
        playbackInfo: data['playbackInfo'] as String,
        offline: data['offline'] == true,
        rental: rental is num ? Duration(seconds: rental.toInt()) : null,
      );
    } on FunctionException catch (e) {
      final details = e.details;
      final code = details is Map ? '${details['error']}' : 'unknown';
      throw DrmPlaybackException(code);
    } on TimeoutException {
      throw const DrmPlaybackException('network');
    } on DrmPlaybackException {
      rethrow;
    } catch (e) {
      final s = e.toString().toLowerCase();
      if (s.contains('socket') || s.contains('host lookup') ||
          s.contains('network') || s.contains('connection')) {
        throw const DrmPlaybackException('network');
      }
      throw const DrmPlaybackException('unknown');
    }
  }
}

final drmPlaybackRepositoryProvider = Provider<DrmPlaybackRepository>((ref) {
  return DrmPlaybackRepository(
    ref.read(supabaseProvider),
    ref.read(deviceServiceProvider),
  );
});
