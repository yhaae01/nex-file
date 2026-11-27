import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../../../core/utils/formatters.dart';

/// A single directory entry shown in a pane.
@immutable
class FileEntry {
  const FileEntry({
    required this.path,
    required this.name,
    required this.isDirectory,
    required this.size,
    required this.modified,
    required this.extension,
  });

  factory FileEntry.fromPath({
    required String path,
    required bool isDirectory,
    required int size,
    required DateTime modified,
  }) {
    return FileEntry(
      path: path,
      name: p.basename(path),
      isDirectory: isDirectory,
      size: size,
      modified: modified,
      extension: isDirectory ? '' : p.extension(path).toLowerCase(),
    );
  }

  final String path;
  final String name;
  final bool isDirectory;
  final int size;
  final DateTime modified;
  final String extension;

  bool get isArchive => !isDirectory && isArchiveName(name);

  bool get isZip => extension == '.zip';

  bool get isRar => extension == '.rar';

  @override
  bool operator ==(Object other) => other is FileEntry && other.path == path;

  @override
  int get hashCode => path.hashCode;
}
