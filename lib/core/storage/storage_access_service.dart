import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';

enum StorageAccessStatus { granted, denied, permanentlyDenied }

/// Full file-manager access needs `MANAGE_EXTERNAL_STORAGE` on Android 11+
/// and the legacy read/write permission through Android 10.
class StorageAccessService {
  const StorageAccessService();

  Future<StorageAccessStatus> currentStatus() async {
    if (!Platform.isAndroid) return StorageAccessStatus.granted;
    final permission = await _permissionForThisDevice();
    return _map(await permission.status);
  }

  Future<StorageAccessStatus> request() async {
    if (!Platform.isAndroid) return StorageAccessStatus.granted;

    final permission = await _permissionForThisDevice();
    var status = await permission.status;
    if (status.isGranted) return StorageAccessStatus.granted;

    status = await permission.request();
    return _map(status);
  }

  Future<bool> openSettings() => openAppSettings();

  Future<Permission> _permissionForThisDevice() async {
    try {
      final info = await DeviceInfoPlugin().androidInfo;
      return info.version.sdkInt >= 30
          ? Permission.manageExternalStorage
          : Permission.storage;
    } catch (_) {
      return Permission.manageExternalStorage;
    }
  }

  StorageAccessStatus _map(PermissionStatus status) {
    if (status.isGranted || status.isLimited) {
      return StorageAccessStatus.granted;
    }
    if (status.isPermanentlyDenied || status.isRestricted) {
      return StorageAccessStatus.permanentlyDenied;
    }
    return StorageAccessStatus.denied;
  }
}
