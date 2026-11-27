import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

/// Keeps the process alive while queued file operations run and mirrors their
/// progress into an ongoing Android notification.
///
/// The native service does not perform file I/O itself; Dart remains the single
/// implementation. The persisted queue is what makes work recoverable if the
/// process is killed.
class ForegroundOperationService {
  const ForegroundOperationService._();

  static const MethodChannel _channel = MethodChannel(
    'com.superfileexplorer/foreground',
  );

  static bool _active = false;
  static bool _notificationAsked = false;
  static DateTime _lastUpdate = DateTime.fromMillisecondsSinceEpoch(0);

  static bool get isActive => _active;

  static Future<void> start({
    required String title,
    required String text,
    double? fraction,
  }) async {
    if (!Platform.isAndroid) return;
    await _requestNotificationPermission();

    try {
      await _channel.invokeMethod<void>(
        'start',
        _arguments(title, text, fraction),
      );
      _active = true;
      _lastUpdate = DateTime.now();
    } on PlatformException {
      _active = false;
    } on MissingPluginException {
      _active = false;
    }
  }

  static Future<void> update({
    required String title,
    required String text,
    double? fraction,
    bool force = false,
  }) async {
    if (!Platform.isAndroid || !_active) return;

    final now = DateTime.now();
    if (!force && now.difference(_lastUpdate) < const Duration(seconds: 1)) {
      return;
    }
    _lastUpdate = now;

    try {
      await _channel.invokeMethod<void>(
        'update',
        _arguments(title, text, fraction),
      );
    } on PlatformException {
      // A killed service should not break the operation.
    } on MissingPluginException {
      _active = false;
    }
  }

  static Future<void> stop() async {
    _active = false;
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } on PlatformException {
      // Best effort.
    } on MissingPluginException {
      // Best effort.
    }
  }

  static Map<String, Object> _arguments(
    String title,
    String text,
    double? fraction,
  ) {
    return <String, Object>{
      'title': title,
      'text': text,
      'progress': fraction == null
          ? -1
          : (fraction * 100).round().clamp(0, 100),
    };
  }

  static Future<void> _requestNotificationPermission() async {
    if (_notificationAsked) return;
    _notificationAsked = true;
    try {
      await Permission.notification.request();
    } catch (_) {
      // Denial is non-fatal: the operation still runs, and Android 13+ simply
      // hides the notification from the drawer.
    }
  }
}
