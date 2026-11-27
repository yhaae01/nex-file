import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../../core/models/operation_types.dart';

enum ArchiveFormat { zip, rar }

@immutable
class ArchiveEntryInfo {
  const ArchiveEntryInfo({
    required this.name,
    required this.size,
    required this.isDirectory,
    this.isEncrypted = false,
  });

  final String name;
  final int size;
  final bool isDirectory;
  final bool isEncrypted;

  String get normalizedName => name.replaceAll('\\', '/');
}

@immutable
class ArchivePreview {
  const ArchivePreview({
    required this.archivePath,
    required this.format,
    required this.entries,
    this.isEncrypted = false,
  });

  final String archivePath;
  final ArchiveFormat format;
  final List<ArchiveEntryInfo> entries;
  final bool isEncrypted;

  int get fileCount => entries.where((entry) => !entry.isDirectory).length;

  int get totalUncompressedBytes => entries.fold<int>(
    0,
    (total, entry) => total + (entry.isDirectory ? 0 : entry.size),
  );

  /// When every entry lives under one top-level folder, extraction can skip
  /// adding another `archive-name/` wrapper.
  String? get singleRootFolder {
    String? root;
    var hasNestedEntry = false;

    for (final entry in entries) {
      final normalized = entry.normalizedName;
      if (normalized.isEmpty) continue;
      final first = normalized.split('/').first;
      if (first.isEmpty) continue;
      if (normalized.contains('/')) hasNestedEntry = true;
      root ??= first;
      if (first != root) return null;
    }
    if (!hasNestedEntry || root == null) return null;
    return root;
  }
}

@immutable
class ExtractOptions {
  const ExtractOptions({
    required this.archivePath,
    required this.destinationDir,
    this.password,
    this.createSubfolder = true,
    this.conflictPolicy = ConflictPolicy.keepBoth,
    this.outputRoot,
  });

  final String archivePath;
  final String destinationDir;
  final String? password;
  final bool createSubfolder;
  final ConflictPolicy conflictPolicy;

  /// Stable root recorded by a queued extraction so a resume writes into the
  /// same folder instead of creating a numbered sibling.
  final String? outputRoot;

  /// Folder the archive contents are written into.
  String rootFor(ArchivePreview preview) {
    if (outputRoot != null) return outputRoot!;
    if (!createSubfolder || preview.singleRootFolder != null) {
      return destinationDir;
    }
    var baseName = p.basenameWithoutExtension(archivePath);
    if (baseName.isEmpty) baseName = 'extracted';
    return p.join(destinationDir, baseName);
  }
}

class ArchiveServiceException implements Exception {
  const ArchiveServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// ZIP and RAR operations live behind this interface so the UI does not care
/// whether work happens in Dart or in native UnRAR.
abstract interface class ArchiveService {
  bool supports(String archivePath);

  Future<ArchivePreview> inspect(String archivePath, {String? password});

  /// Creates a ZIP next to [destinationDir] and returns its absolute path.
  Future<String> compressZip({
    required List<String> sourcePaths,
    required String destinationDir,
    required String archiveName,
    ProgressReporter? onProgress,
    CancellationCheck? isCancelled,
    String? outputPath,
    Future<void> Function(String path)? onOutputSelected,
  });

  /// Extracts ZIP or RAR into the folder chosen for [options].
  Future<String> extract({
    required ExtractOptions options,
    ProgressReporter? onProgress,
    CancellationCheck? isCancelled,
    Future<void> Function(String root)? onRootSelected,
  });
}
