import 'dart:io';

import 'package:path/path.dart' as p;

bool entityExists(String path) {
  try {
    return FileSystemEntity.typeSync(path, followLinks: false) !=
        FileSystemEntityType.notFound;
  } on FileSystemException {
    return false;
  }
}

bool entityExistsSync(String path) => entityExists(path);

/// True when [child] is [parent] itself or lives below it.
///
/// This is a lexical check; callers that accept symlinks must resolve them
/// separately. It is used to block copying a folder into its own subtree.
bool isSameOrInside(String parent, String child) {
  final parentPath = p.normalize(p.absolute(parent));
  final childPath = p.normalize(p.absolute(child));
  return childPath == parentPath || p.isWithin(parentPath, childPath);
}

/// Returns [desired] when free, otherwise `name (1).ext`, `name (2).ext`, ...
String uniquePathSync(String desired, {bool isDirectory = false}) {
  if (!entityExists(desired)) return desired;

  final directory = p.dirname(desired);
  final extension = isDirectory ? '' : p.extension(desired);
  final base = isDirectory
      ? p.basename(desired)
      : p.basenameWithoutExtension(desired);

  for (var index = 1; index < 1000; index++) {
    final candidate = p.join(directory, '$base ($index)$extension');
    if (!entityExists(candidate)) return candidate;
  }
  final stamp = DateTime.now().millisecondsSinceEpoch;
  return p.join(directory, '$base ($stamp)$extension');
}

/// Rejects empty, dot-only, and path-separator-containing names.
String? validateFileName(String raw) {
  final name = raw.trim();
  if (name.isEmpty) return 'Name cannot be empty.';
  if (name == '.' || name == '..') return 'That name is reserved.';
  if (name.contains('/') || name.contains('\\')) {
    return 'Name cannot contain slashes.';
  }
  if (name.length > 255) return 'Name is too long.';
  return null;
}
