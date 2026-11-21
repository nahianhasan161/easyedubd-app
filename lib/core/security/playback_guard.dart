import 'dart:async';

import 'package:easyedubd_app/core/device/device_service.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// One device plays at a time (anti account-sharing).
///
/// [start] claims playback for this installation (`claim_playback`, newest
/// device wins). A heartbeat then checks every [interval] whether this
/// installation still owns it; when another device has taken over,
/// [onTakenOver] fires and the player should stop.
///
/// Network errors never stop playback (slow connections are common), and
/// before migration 0011 is applied the RPCs don't exist, so every
/// failure is treated as "allowed".
class PlaybackGuard {
  PlaybackGuard({
    required SupabaseClient supabase,
    required this.onTakenOver,
    DeviceService? deviceService,
    this.interval = const Duration(seconds: 45),
  })  : _supabase = supabase,
        _device = deviceService ?? DeviceService();

  final SupabaseClient _supabase;
  final DeviceService _device;
  final VoidCallback onTakenOver;
  final Duration interval;

  Timer? _timer;
  String? _installationId;
  bool _claimed = false;
  bool _disposed = false;

  Future<void> start({required String lessonId}) async {
    _timer?.cancel();
    _claimed = false;
    try {
      _installationId ??= await _device.getInstallationId();
      final ok = await _supabase.rpc('claim_playback', params: {
        'p_installation_id': _installationId,
        'p_lesson_id': lessonId,
      }).timeout(const Duration(seconds: 6));
      _claimed = ok == true;
    } catch (e) {
      debugPrint('PlaybackGuard: claim skipped ($e)');
      return;
    }
    if (!_claimed || _disposed) return;
    _timer = Timer.periodic(interval, (_) => _beat());
  }

  Future<void> _beat() async {
    if (_disposed || !_claimed) return;
    try {
      final owner = await _supabase.rpc('playback_heartbeat', params: {
        'p_installation_id': _installationId,
      }).timeout(const Duration(seconds: 6));
      if (owner == false && !_disposed) {
        _timer?.cancel();
        _claimed = false;
        onTakenOver();
      }
    } catch (e) {
      debugPrint('PlaybackGuard: heartbeat skipped ($e)');
    }
  }

  void stop() {
    _timer?.cancel();
    _claimed = false;
  }

  void dispose() {
    _disposed = true;
    stop();
  }
}
