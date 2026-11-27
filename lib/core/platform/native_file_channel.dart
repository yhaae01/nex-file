import 'dart:io';

import 'package:flutter/services.dart';

/// Calls into `MainActivity` for Android intents that require a Content URI
/// from FileProvider. Both methods accept absolute file paths.
class NativeFileChannel {
  const NativeFileChannel();

  static const MethodChannel _channel = MethodChannel(
    'com.superfileexplorer/native',
  );

  Future<void> shareFiles(List<String> paths) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError(
        'Sharing is implemented for Android in this build.',
      );
    }
    await _channel.invokeMethod<void>('shareFiles', <String, Object?>{
      'paths': paths,
    });
  }

  Future<void> openFile(String path) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError(
        'Opening files is implemented for Android in this build.',
      );
    }
    await _channel.invokeMethod<void>('openFile', <String, Object?>{
      'path': path,
    });
  }
}
