import 'dart:io';

import 'package:flutter/services.dart';

import '../../features/dashboard/domain/storage_volume_info.dart';

/// Calls into `MainActivity` for Android intents that require a Content URI
/// from FileProvider, package installation, and storage volume stats.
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

  Future<void> installPackage(String path) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError(
        'Installing packages is implemented for Android in this build.',
      );
    }
    await _channel.invokeMethod<void>('installPackage', <String, Object?>{
      'path': path,
    });
  }

  Future<bool> canRequestPackageInstalls() async {
    if (!Platform.isAndroid) return true;
    final result = await _channel.invokeMethod<bool>(
      'canRequestPackageInstalls',
    );
    return result ?? true;
  }

  Future<void> openInstallSettings() async {
    if (!Platform.isAndroid) return;
    await _channel.invokeMethod<void>('openInstallSettings');
  }

  Future<List<StorageVolumeInfo>> getStorageVolumes() async {
    if (!Platform.isAndroid) {
      // Desktop or test fallback
      final home =
          Platform.environment['HOME'] ??
          Platform.environment['USERPROFILE'] ??
          Directory.current.path;
      return <StorageVolumeInfo>[
        StorageVolumeInfo(
          id: 'internal',
          name: 'Internal Storage',
          path: home,
          isRemovable: false,
          totalBytes: 128 * 1024 * 1024 * 1024,
          availableBytes: 64 * 1024 * 1024 * 1024,
          usedBytes: 64 * 1024 * 1024 * 1024,
        ),
      ];
    }

    try {
      final list = await _channel.invokeListMethod<Map<dynamic, dynamic>>(
        'getStorageVolumes',
      );
      if (list == null || list.isEmpty) {
        return _fallbackAndroidVolumes();
      }
      return list.map((item) => StorageVolumeInfo.fromMap(item)).toList();
    } catch (_) {
      return _fallbackAndroidVolumes();
    }
  }

  List<StorageVolumeInfo> _fallbackAndroidVolumes() {
    const primary = '/storage/emulated/0';
    return const <StorageVolumeInfo>[
      StorageVolumeInfo(
        id: 'internal',
        name: 'Internal Storage',
        path: primary,
        isRemovable: false,
        totalBytes: 64 * 1024 * 1024 * 1024,
        availableBytes: 32 * 1024 * 1024 * 1024,
        usedBytes: 32 * 1024 * 1024 * 1024,
      ),
    ];
  }
}
