import 'package:flutter/foundation.dart';

@immutable
class StorageVolumeInfo {
  const StorageVolumeInfo({
    required this.id,
    required this.name,
    required this.path,
    required this.isRemovable,
    required this.totalBytes,
    required this.availableBytes,
    required this.usedBytes,
  });

  final String id;
  final String name;
  final String path;
  final bool isRemovable;
  final int totalBytes;
  final int availableBytes;
  final int usedBytes;

  double get usagePercent =>
      totalBytes > 0 ? (usedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;

  factory StorageVolumeInfo.fromMap(Map<dynamic, dynamic> map) {
    return StorageVolumeInfo(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? 'Penyimpanan',
      path: map['path']?.toString() ?? '',
      isRemovable: map['isRemovable'] as bool? ?? false,
      totalBytes: (map['totalBytes'] as num?)?.toInt() ?? 0,
      availableBytes: (map['availableBytes'] as num?)?.toInt() ?? 0,
      usedBytes: (map['usedBytes'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    'id': id,
    'name': name,
    'path': path,
    'isRemovable': isRemovable,
    'totalBytes': totalBytes,
    'availableBytes': availableBytes,
    'usedBytes': usedBytes,
  };
}
