import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../core/utils/path_utils.dart';
import '../domain/entities/file_entry.dart';
import '../domain/entities/quick_location.dart';
import '../domain/repositories/file_system_repository.dart';

/// dart:io backed repository used by the Android app and desktop preview.
class LocalFileSystemRepository implements FileSystemRepository {
  const LocalFileSystemRepository();

  @override
  Future<String> defaultStartDirectory() async {
    if (Platform.isAndroid) {
      for (final candidate in const <String>[
        '/storage/emulated/0',
        '/sdcard',
      ]) {
        if (entityExistsSync(candidate)) return candidate;
      }
    }

    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home != null && home.isNotEmpty) return home;

    return Directory.current.path;
  }

  @override
  Future<List<FileEntry>> listDirectory(
    String path, {
    bool showHidden = false,
  }) async {
    final directory = Directory(path);
    if (!await directory.exists()) {
      throw FileSystemException('Folder not found', path);
    }

    final entries = <FileEntry>[];
    await for (final entity in directory.list(followLinks: false)) {
      final name = p.basename(entity.path);
      if (!showHidden && name.startsWith('.')) continue;

      try {
        final stat = await entity.stat();
        final isDirectory = stat.type == FileSystemEntityType.directory;
        entries.add(
          FileEntry.fromPath(
            path: entity.path,
            isDirectory: isDirectory,
            size: isDirectory ? 0 : stat.size,
            modified: stat.modified,
          ),
        );
      } on FileSystemException {
        // A racing delete or an unreadable entry should not fail the listing.
        continue;
      }
    }
    return entries;
  }

  @override
  Future<List<QuickLocation>> quickLocations() async {
    final locations = <QuickLocation>[];

    if (Platform.isAndroid) {
      const primary = '/storage/emulated/0';
      if (entityExistsSync(primary)) {
        locations.add(
          const QuickLocation(name: 'Internal storage', path: primary),
        );
      }

      // Removable volumes appear as /storage/XXXX-XXXX. `emulated` and `self`
      // are aliases for primary storage and are skipped.
      final storageRoot = Directory('/storage');
      if (await storageRoot.exists()) {
        try {
          await for (final entity in storageRoot.list(followLinks: false)) {
            final name = p.basename(entity.path);
            if (name == 'emulated' || name == 'self') continue;
            if (entity is Directory) {
              locations.add(
                QuickLocation(
                  name: 'SD card ($name)',
                  path: entity.path,
                  isSdCard: true,
                ),
              );
            }
          }
        } on FileSystemException {
          // /storage may not be listable without broad storage access.
        }
      }

      const mediaFolders = <String>[
        'Download',
        'Documents',
        'Pictures',
        'DCIM',
        'Music',
        'Movies',
      ];
      for (final folder in mediaFolders) {
        final folderPath = p.join(primary, folder);
        if (entityExistsSync(folderPath)) {
          locations.add(QuickLocation(name: folder, path: folderPath));
        }
      }
    } else {
      final home = Platform.environment['HOME'];
      if (home != null) {
        const names = <String>[
          'Downloads',
          'Documents',
          'Pictures',
          'Desktop',
          'Music',
          'Movies',
        ];
        for (final name in names) {
          final folderPath = p.join(home, name);
          if (entityExistsSync(folderPath)) {
            locations.add(QuickLocation(name: name, path: folderPath));
          }
        }
      }
    }

    return locations;
  }
}
