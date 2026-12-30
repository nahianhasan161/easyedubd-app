import 'dart:io';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:screen_protector/screen_protector.dart';

enum ScreenSecurityEventType { screenshot, screenRecord }

class ScreenSecurityEvent {
  const ScreenSecurityEvent(this.type, [this.isRecording]);

  final ScreenSecurityEventType type;

  /// Only meaningful for [ScreenSecurityEventType.screenRecord].
  final bool? isRecording;

  @override
  String toString() {
    switch (type) {
      case ScreenSecurityEventType.screenshot:
        return 'Screenshot attempt detected';
      case ScreenSecurityEventType.screenRecord:
        return 'Screen recording ${isRecording == true ? 'started' : 'stopped'}';
    }
  }
}

/// Centralizes all screen-security measures:
///  - blocks screenshots / screen capture
///  - blocks screen recording (iOS; macOS/Windows via the native runner,
///    which leaves the window out of screenshots and recordings)
///  - prevents data leakage by blanking the app in the app switcher /
///    when the app is backgrounded (iOS)
///
/// Emits live [eventStream] updates so a diagnostic UI can verify the
/// protection is actually working on a real device.
class ScreenSecurityService {
  ScreenSecurityService._();

  static bool _enabled = false;
  static bool _observing = false;

  /// Implemented in macos/Runner/MainFlutterWindow.swift and
  /// windows/runner/flutter_window.cpp. screen_protector has no desktop
  /// support, so desktop goes through this channel instead.
  static const MethodChannel _desktopChannel =
      MethodChannel('easyedubd/screen_security');

  static bool get _isDesktop => Platform.isMacOS || Platform.isWindows;

  static Future<void> _setDesktopSecure(bool enabled) async {
    final ok = await _desktopChannel.invokeMethod<bool>('setSecure', enabled);
    if (ok == false) {
      throw StateError('Window capture protection was refused by the OS');
    }
  }

  static final StreamController<ScreenSecurityEvent> _eventController =
      StreamController<ScreenSecurityEvent>.broadcast();

  /// Broadcast stream of screenshot / screen-recording events (iOS only).
  static Stream<ScreenSecurityEvent> get eventStream => _eventController.stream;

  static bool get isEnabled => _enabled;

  /// Enable screenshot blocking and (on iOS) data-leakage protection.
  /// Safe to call multiple times; it is idempotent.
  ///
  /// Debug builds leave screenshots on, so the app can be checked while it
  /// is being built. Release builds (everything students get) always block.
  static Future<void> enable() async {
    if (kDebugMode) return;
    try {
      if (_isDesktop) {
        await _setDesktopSecure(true);
        _enabled = true;
        return;
      }
      await ScreenProtector.preventScreenshotOn();
      if (Platform.isIOS) {
        // Hide sensitive content in the app switcher / when backgrounded.
        await ScreenProtector.protectDataLeakageWithColor(Colors.white);
      }
      _enabled = true;
      await _startObserving();
    } catch (e) {
      debugPrint('ScreenSecurity: failed to enable protection: $e');
    }
  }

  /// Disable protection (used by the diagnostic screen for comparison testing).
  static Future<void> disable() async {
    try {
      if (_isDesktop) {
        await _setDesktopSecure(false);
        _enabled = false;
        return;
      }
      await ScreenProtector.preventScreenshotOff();
      if (Platform.isIOS) {
        await ScreenProtector.protectDataLeakageWithColorOff();
      }
      _enabled = false;
    } catch (e) {
      debugPrint('ScreenSecurity: failed to disable protection: $e');
    }
  }

  /// Re-apply protection. Some Android OEMs reset the secure flag after the
  /// app is backgrounded, so re-enable it whenever the app resumes.
  static Future<void> reapply() async {
    if (!_enabled) return;
    await enable();
  }

  static Future<void> _startObserving() async {
    if (_observing || !Platform.isIOS) return;
    _observing = true;
    try {
      // iOS-only: notifies on screenshot and screen-recording state changes.
      ScreenProtector.addListener(
        () => _eventController
            .add(const ScreenSecurityEvent(ScreenSecurityEventType.screenshot)),
        (isRecording) => _eventController.add(
          ScreenSecurityEvent(ScreenSecurityEventType.screenRecord, isRecording),
        ),
      );
    } catch (e) {
      debugPrint('ScreenSecurity: observeScreenRecording failed: $e');
    }
  }

  /// Whether the device is currently screen recording (iOS only).
  static Future<bool> isRecording() async {
    if (!Platform.isIOS) return false;
    try {
      return await ScreenProtector.isRecording();
    } catch (e) {
      debugPrint('ScreenSecurity: isRecording failed: $e');
      return false;
    }
  }
}
