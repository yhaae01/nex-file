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

/// Volume roots on Android that can be browsed directly.
const Set<String> _primaryStorageRoots = <String>{
  '/storage/emulated/0',
  '/storage/self/primary',
  '/sdcard',
};

final RegExp _removableStorageRoot = RegExp(
  r'^/(?:storage|mnt/media_rw)/[0-9A-Za-z]{4}-[0-9A-Za-z]{4}$',
);

/// True when [path] is a storage volume root (internal storage or SD card).
bool isStorageRootPath(String path) {
  final normalized = p.normalize(p.absolute(path));
  return _primaryStorageRoots.contains(normalized) ||
      _removableStorageRoot.hasMatch(normalized);
}

/// False for Android's protected `/storage` mount point and its aliases
/// (`/storage/emulated`, `/storage/self`, ...), which throw
/// "Permission denied" when listed. Volume roots and their descendants pass.
/// Non-Android paths pass unchanged.
bool isBrowsableStoragePath(String path) {
  final normalized = p.normalize(p.absolute(path));
  if (normalized == '/storage') return false;
  if (!normalized.startsWith('/storage/')) return true;

  final segments = p.split(normalized);
  if (segments.length < 4) return false;

  return switch (segments[2]) {
    'emulated' => segments[3] == '0',
    'self' => segments[3] == 'primary',
    _ => true,
  };
}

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
