import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../core/models/operation_types.dart';
import '../../../core/utils/path_utils.dart';
import '../domain/archive_service.dart';
import '../domain/file_operation.dart';

/// Filesystem mutations shared by single-pane and split-pane flows.
///
/// Copy streams bytes (bounded memory, byte-level progress, cooperative
/// cancellation). Archive work is delegated to [ArchiveService].
class FileOperationService {
  const FileOperationService(this._archiveService);

  final ArchiveService _archiveService;

  Future<List<String>> findConflicts(
    List<String> sources,
    String targetDir,
  ) async {
    final conflicts = <String>[];
    for (final source in sources) {
      final desired = p.join(targetDir, p.basename(source));
      if (entityExists(desired)) conflicts.add(p.basename(source));
    }
    return conflicts;
  }

  Future<OperationResult> copy({
    required List<String> sources,
    required String targetDir,
    required ConflictPolicy conflictPolicy,
    required ProgressReporter onProgress,
    CancellationCheck? isCancelled,
  }) async {
    if (sources.isEmpty) {
      return const OperationResult.failure('Select at least one item.');
    }
    if (!await Directory(targetDir).exists()) {
      return const OperationResult.failure(
        'The destination folder is missing.',
      );
    }
    for (final source in sources) {
      if (isSameOrInside(source, targetDir)) {
        return const OperationResult.failure(
          'A folder cannot be copied into itself.',
        );
      }
    }

    try {
      final totalBytes = await _measure(sources);
      var copiedBytes = 0;
      final affected = <String>[];

      for (final source in sources) {
        if (isCancelled?.call() ?? false) {
          throw const OperationCancelledException();
        }
        if (!entityExists(source)) continue;

        final desired = p.join(targetDir, p.basename(source));
        final resolved = await _resolveConflict(desired, conflictPolicy);
        if (resolved == null) continue;

        final itemName = p.basename(source);
        try {
          await _copyEntity(
            source,
            resolved,
            onBytes: (bytes) {
              copiedBytes += bytes;
              onProgress(
                totalBytes == 0 ? null : copiedBytes / totalBytes,
                'Copying $itemName',
              );
            },
            isCancelled: isCancelled,
          );
        } on OperationCancelledException {
          await _deleteQuietly(resolved);
          rethrow;
        }
        affected.add(resolved);
      }

      if (affected.isEmpty) {
        return const OperationResult.failure('Nothing was copied.');
      }
      return OperationResult.success(
        'Copied ${affected.length} item(s) to ${p.basename(targetDir)}.',
        affectedPaths: affected,
      );
    } catch (error) {
      return OperationResult.failure(describeOperationError(error));
    }
  }

  Future<OperationResult> move({
    required List<String> sources,
    required String targetDir,
    required ConflictPolicy conflictPolicy,
    required ProgressReporter onProgress,
    CancellationCheck? isCancelled,
  }) async {
    if (sources.isEmpty) {
      return const OperationResult.failure('Select at least one item.');
    }
    if (!await Directory(targetDir).exists()) {
      return const OperationResult.failure(
        'The destination folder is missing.',
      );
    }
    for (final source in sources) {
      if (isSameOrInside(source, targetDir)) {
        return const OperationResult.failure(
          'A folder cannot be moved into itself.',
        );
      }
      if (p.dirname(source) == p.normalize(targetDir)) {
        return const OperationResult.failure(
          'Source and destination are the same folder.',
        );
      }
    }

    try {
      final affected = <String>[];
      for (var index = 0; index < sources.length; index++) {
        if (isCancelled?.call() ?? false) {
          throw const OperationCancelledException();
        }
        final source = sources[index];
        if (!entityExists(source)) continue;

        final desired = p.join(targetDir, p.basename(source));
        final resolved = await _resolveConflict(desired, conflictPolicy);
        if (resolved == null) continue;

        final itemName = p.basename(source);
        onProgress((index + 1) / sources.length, 'Moving $itemName');
        await _moveEntity(source, resolved, isCancelled: isCancelled);
        affected.add(resolved);
      }

      if (affected.isEmpty) {
        return const OperationResult.failure('Nothing was moved.');
      }
      return OperationResult.success(
        'Moved ${affected.length} item(s) to ${p.basename(targetDir)}.',
        affectedPaths: affected,
      );
    } catch (error) {
      return OperationResult.failure(describeOperationError(error));
    }
  }

  Future<OperationResult> delete({
    required List<String> paths,
    ProgressReporter? onProgress,
    CancellationCheck? isCancelled,
  }) async {
    if (paths.isEmpty) {
      return const OperationResult.failure('Select at least one item.');
    }
    try {
      var removed = 0;
      for (var index = 0; index < paths.length; index++) {
        if (isCancelled?.call() ?? false) {
          throw const OperationCancelledException();
        }
        final path = paths[index];
        if (p.normalize(p.absolute(path)) == p.normalize(p.absolute('/'))) {
          return const OperationResult.failure(
            'The storage root cannot be deleted.',
          );
        }
        if (!entityExists(path)) continue;
        onProgress?.call(
          (index + 1) / paths.length,
          'Deleting ${p.basename(path)}',
        );
        await _deleteEntity(path);
        removed++;
      }
      return OperationResult.success('Deleted $removed item(s).');
    } catch (error) {
      return OperationResult.failure(describeOperationError(error));
    }
  }

  Future<OperationResult> rename({
    required String path,
    required String newName,
    ConflictPolicy conflictPolicy = ConflictPolicy.keepBoth,
  }) async {
    final validation = validateFileName(newName);
    if (validation != null) return OperationResult.failure(validation);

    final sourceName = p.basename(path);
    if (sourceName == newName.trim()) {
      return const OperationResult.success('Name unchanged.');
    }

    try {
      final desired = p.join(p.dirname(path), newName.trim());
      final resolved = await _resolveConflict(desired, conflictPolicy);
      if (resolved == null) {
        return const OperationResult.failure('An item with that name exists.');
      }
      await _renameEntity(path, resolved);
      return OperationResult.success(
        'Renamed to ${p.basename(resolved)}.',
        affectedPaths: <String>[resolved],
      );
    } catch (error) {
      return OperationResult.failure(describeOperationError(error));
    }
  }

  Future<OperationResult> createFolder({
    required String parentDir,
    required String name,
  }) async {
    final validation = validateFileName(name);
    if (validation != null) return OperationResult.failure(validation);

    final parent = Directory(parentDir);
    if (!await parent.exists()) {
      return const OperationResult.failure('Parent folder is missing.');
    }
    final target = p.join(parentDir, name.trim());
    if (entityExists(target)) {
      return const OperationResult.failure(
        'A file or folder with that name already exists.',
      );
    }

    try {
      await Directory(target).create();
      return OperationResult.success(
        'Created ${p.basename(target)}.',
        affectedPaths: <String>[target],
      );
    } catch (error) {
      return OperationResult.failure(describeOperationError(error));
    }
  }

  Future<OperationResult> compress({
    required List<String> sources,
    required String destinationDir,
    required String archiveName,
    required ProgressReporter onProgress,
    CancellationCheck? isCancelled,
  }) async {
    try {
      final output = await _archiveService.compressZip(
        sourcePaths: sources,
        destinationDir: destinationDir,
        archiveName: archiveName,
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
      return OperationResult.success(
        'Created ${p.basename(output)}.',
        affectedPaths: <String>[output],
      );
    } catch (error) {
      return OperationResult.failure(describeOperationError(error));
    }
  }

  Future<OperationResult> extract({
    required ExtractOptions options,
    required ProgressReporter onProgress,
    CancellationCheck? isCancelled,
  }) async {
    try {
      final outputDir = await _archiveService.extract(
        options: options,
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
      return OperationResult.success(
        'Extracted to ${p.basename(outputDir)}.',
        affectedPaths: <String>[outputDir],
      );
    } catch (error) {
      return OperationResult.failure(describeOperationError(error));
    }
  }

  Future<int> _measure(List<String> paths) async {
    var total = 0;
    for (final path in paths) {
      final type = await FileSystemEntity.type(path, followLinks: false);
      if (type == FileSystemEntityType.directory) {
        try {
          await for (final entity in Directory(
            path,
          ).list(recursive: true, followLinks: false)) {
            if (entity is File) total += await entity.length();
          }
        } on FileSystemException {
          continue;
        }
      } else if (type == FileSystemEntityType.file) {
        try {
          total += await File(path).length();
        } on FileSystemException {
          continue;
        }
      }
    }
    return total;
  }

  Future<void> _copyEntity(
    String sourcePath,
    String destinationPath, {
    required void Function(int bytes) onBytes,
    CancellationCheck? isCancelled,
  }) async {
    final type = await FileSystemEntity.type(sourcePath, followLinks: false);

    if (type == FileSystemEntityType.directory) {
      await Directory(destinationPath).create(recursive: true);
      await for (final entity in Directory(
        sourcePath,
      ).list(followLinks: false)) {
        if (isCancelled?.call() ?? false) {
          throw const OperationCancelledException();
        }
        // Symlinks are skipped rather than followed: copying their targets can
        // escape the selected folder or duplicate data unexpectedly.
        if (entity is Link) continue;
        await _copyEntity(
          entity.path,
          p.join(destinationPath, p.basename(entity.path)),
          onBytes: onBytes,
          isCancelled: isCancelled,
        );
      }
      return;
    }

    if (type != FileSystemEntityType.file) return;

    final source = File(sourcePath);
    final destination = File(destinationPath);
    await destination.parent.create(recursive: true);

    final sink = destination.openWrite();
    try {
      await for (final chunk in source.openRead()) {
        if (isCancelled?.call() ?? false) {
          throw const OperationCancelledException();
        }
        sink.add(chunk);
        onBytes(chunk.length);
      }
    } finally {
      await sink.close();
    }

    try {
      final stat = await source.stat();
      await destination.setLastModified(stat.modified);
    } on FileSystemException {
      // Timestamp preservation is best effort.
    }
  }

  Future<void> _moveEntity(
    String sourcePath,
    String destinationPath, {
    CancellationCheck? isCancelled,
  }) async {
    try {
      await _renameEntity(sourcePath, destinationPath);
    } on FileSystemException catch (error) {
      // Only EXDEV (cross-volume) falls back to copy + delete. Permission and
      // read-only failures must surface instead of duplicating the file.
      if (error.osError?.errorCode != 18) rethrow;
      await _copyEntity(
        sourcePath,
        destinationPath,
        onBytes: (_) {},
        isCancelled: isCancelled,
      );
      await _deleteEntity(sourcePath);
    }
  }

  Future<void> _renameEntity(String sourcePath, String destinationPath) async {
    final type = await FileSystemEntity.type(sourcePath, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      await Directory(sourcePath).rename(destinationPath);
    } else {
      await File(sourcePath).rename(destinationPath);
    }
  }

  Future<void> _deleteEntity(String path) async {
    final type = await FileSystemEntity.type(path, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      await Directory(path).delete(recursive: true);
    } else if (type == FileSystemEntityType.link) {
      await Link(path).delete();
    } else {
      await File(path).delete();
    }
  }

  Future<void> _deleteQuietly(String path) async {
    try {
      if (entityExists(path)) await _deleteEntity(path);
    } catch (_) {
      // Preserve the original error.
    }
  }

  Future<String?> _resolveConflict(
    String desired,
    ConflictPolicy policy,
  ) async {
    if (!entityExists(desired)) return desired;

    switch (policy) {
      case ConflictPolicy.overwrite:
        await _deleteEntity(desired);
        return desired;
      case ConflictPolicy.skip:
        return null;
      case ConflictPolicy.keepBoth:
        return uniquePathSync(desired);
    }
  }
}
