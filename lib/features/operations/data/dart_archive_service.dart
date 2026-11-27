import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart' hide ArchiveFormat;
import 'package:flutter_rar/flutter_rar.dart';
import 'package:path/path.dart' as p;

import '../../../core/models/operation_types.dart';
import '../../../core/utils/path_utils.dart';
import '../domain/archive_service.dart';

/// ZIP is handled by the pure-Dart `archive` package. RAR is delegated to
/// native UnRAR (`flutter_rar`) because RAR is proprietary and not supported by
/// `archive`.
class DartArchiveService implements ArchiveService {
  const DartArchiveService();

  static const Set<String> _supportedExtensions = <String>{'.zip', '.rar'};

  @override
  bool supports(String archivePath) {
    return _supportedExtensions.contains(
      p.extension(archivePath).toLowerCase(),
    );
  }

  @override
  Future<ArchivePreview> inspect(String archivePath, {String? password}) async {
    final extension = p.extension(archivePath).toLowerCase();
    if (extension == '.rar') return _inspectRar(archivePath, password);
    if (extension == '.zip') return _inspectZip(archivePath, password);
    throw const ArchiveServiceException(
      'Unsupported archive. Only ZIP and RAR files can be opened.',
    );
  }

  Future<ArchivePreview> _inspectRar(
    String archivePath,
    String? password,
  ) async {
    final result = await FlutterRar.listContents(
      rarFilePath: archivePath,
      password: password,
    );
    if (!result.success) {
      throw ArchiveServiceException(_rarMessage(result.message));
    }
    return ArchivePreview(
      archivePath: archivePath,
      format: ArchiveFormat.rar,
      isEncrypted: result.isEncrypted,
      entries: result.entries
          .map(
            (entry) => ArchiveEntryInfo(
              name: entry.name,
              size: entry.uncompressedSize,
              isDirectory: entry.isDirectory,
              isEncrypted: entry.isEncrypted,
            ),
          )
          .toList(),
    );
  }

  Future<ArchivePreview> _inspectZip(
    String archivePath,
    String? password,
  ) async {
    final input = InputFileStream(archivePath);
    try {
      final archive = ZipDecoder().decodeStream(
        input,
        password: password,
        throwOnError: false,
      );
      return ArchivePreview(
        archivePath: archivePath,
        format: ArchiveFormat.zip,
        entries: archive.files
            .map(
              (entry) => ArchiveEntryInfo(
                name: entry.name,
                size: entry.size,
                isDirectory: entry.isDirectory,
              ),
            )
            .toList(),
      );
    } on ArchivePasswordException {
      throw const ArchiveServiceException(
        'This ZIP is password-protected. Enter the correct password and try again.',
      );
    } on ArchiveException catch (error) {
      throw ArchiveServiceException(
        'Could not read the ZIP archive: ${error.message}',
      );
    } finally {
      await input.close();
    }
  }

  @override
  Future<String> compressZip({
    required List<String> sourcePaths,
    required String destinationDir,
    required String archiveName,
    ProgressReporter? onProgress,
    CancellationCheck? isCancelled,
    String? outputPath,
    Future<void> Function(String path)? onOutputSelected,
  }) async {
    if (sourcePaths.isEmpty) {
      throw const ArchiveServiceException(
        'Select at least one item to compress.',
      );
    }
    if (isCancelled?.call() ?? false) {
      throw const ArchiveServiceException('Compression cancelled.');
    }

    // Strip any path components so the archive cannot be written outside the
    // destination the user picked.
    var name = p.basename(archiveName.trim());
    if (name.isEmpty || name == '.' || name == '..') name = 'archive.zip';
    if (!name.toLowerCase().endsWith('.zip')) name = '$name.zip';

    await Directory(destinationDir).create(recursive: true);
    final targetPath =
        outputPath ?? uniquePathSync(p.join(destinationDir, name));

    // Writing the archive inside a folder that is being compressed would make
    // the encoder include its own growing output.
    for (final source in sourcePaths) {
      if (isSameOrInside(source, targetPath)) {
        throw const ArchiveServiceException(
          'Choose an archive destination outside the folder being compressed.',
        );
      }
    }

    if (outputPath != null && entityExists(outputPath)) {
      final type = await FileSystemEntity.type(outputPath, followLinks: false);
      if (type == FileSystemEntityType.directory) {
        throw const ArchiveServiceException(
          'The archive path is a folder. Choose another name.',
        );
      }
      // A resumed compression restarts from a clean archive file.
      await File(outputPath).delete();
    }
    await onOutputSelected?.call(targetPath);

    onProgress?.call(null, 'Building archive...');
    try {
      // ZIP encoding runs off the UI isolate. The archive package streams file
      // contents to disk, so memory use stays bounded by the codec buffers.
      await Isolate.run(() => _writeZip(sourcePaths, targetPath));
    } catch (error) {
      try {
        if (entityExists(targetPath)) await File(targetPath).delete();
      } catch (_) {
        // Best effort cleanup of a partial archive.
      }
      throw ArchiveServiceException('Could not create ZIP: $error');
    }

    onProgress?.call(1, 'Archive created');
    return targetPath;
  }

  @override
  Future<String> extract({
    required ExtractOptions options,
    ProgressReporter? onProgress,
    CancellationCheck? isCancelled,
    Future<void> Function(String root)? onRootSelected,
  }) async {
    final preview = await inspect(
      options.archivePath,
      password: options.password,
    );
    if (preview.entries.isEmpty) {
      throw const ArchiveServiceException('This archive is empty.');
    }
    if (isCancelled?.call() ?? false) {
      throw const ArchiveServiceException('Extraction cancelled.');
    }

    final root = options.rootFor(preview);
    await onRootSelected?.call(root);
    await Directory(root).create(recursive: true);

    if (preview.format == ArchiveFormat.rar) {
      return _extractRar(options, root, onProgress, isCancelled);
    }
    return _extractZip(options, root, onProgress, isCancelled);
  }

  Future<String> _extractZip(
    ExtractOptions options,
    String root,
    ProgressReporter? onProgress,
    CancellationCheck? isCancelled,
  ) async {
    final input = InputFileStream(options.archivePath);
    try {
      final archive = ZipDecoder().decodeStream(
        input,
        password: options.password,
        throwOnError: false,
      );
      final totalBytes = archive.files.fold<int>(
        0,
        (total, entry) => total + (entry.isDirectory ? 0 : entry.size),
      );
      var writtenBytes = 0;

      for (final entry in archive.files) {
        if (isCancelled?.call() ?? false) {
          throw const ArchiveServiceException('Extraction cancelled.');
        }

        final relativePath = _safeArchivePath(entry.name);
        if (relativePath == null) continue;

        final targetPath = p.normalize(p.join(root, relativePath));
        if (!_isInside(root, targetPath)) continue;

        if (entry.isDirectory) {
          await Directory(targetPath).create(recursive: true);
          continue;
        }

        final resolved = await _resolveConflict(
          targetPath,
          options.conflictPolicy,
        );
        if (resolved == null) {
          writtenBytes += entry.size;
          continue;
        }

        await Directory(p.dirname(resolved)).create(recursive: true);
        final output = OutputFileStream(resolved);
        try {
          entry.writeContent(output);
          await output.close();
        } catch (_) {
          await output.close();
          rethrow;
        }

        writtenBytes += entry.size;
        onProgress?.call(
          totalBytes == 0 ? null : writtenBytes / totalBytes,
          'Extracting ${p.basename(entry.name)}',
        );
      }
      return root;
    } on ArchivePasswordException {
      throw const ArchiveServiceException(
        'Password required or incorrect. Check the password and try again.',
      );
    } on ArchiveMacException {
      throw const ArchiveServiceException(
        'The archive failed its integrity check. It may be damaged.',
      );
    } on ArchiveException catch (error) {
      throw ArchiveServiceException('Extraction failed: ${error.message}');
    } finally {
      await input.close();
    }
  }

  Future<String> _extractRar(
    ExtractOptions options,
    String root,
    ProgressReporter? onProgress,
    CancellationCheck? isCancelled,
  ) async {
    // Native UnRAR writes files directly, without exposing per-entry conflict
    // callbacks. Stage the output first, then merge with our conflict policy.
    final staging = await Directory.systemTemp.createTemp('sfe_rar_');
    try {
      onProgress?.call(null, 'Extracting RAR...');
      final result = await FlutterRar.extract(
        rarFilePath: options.archivePath,
        destinationPath: staging.path,
        password: options.password,
      );
      if (!result.success) {
        throw ArchiveServiceException(_rarMessage(result.message));
      }
      if (isCancelled?.call() ?? false) {
        throw const ArchiveServiceException('Extraction cancelled.');
      }

      await _mergeStagedDirectory(
        staging,
        root,
        options.conflictPolicy,
        onProgress,
        isCancelled,
      );
      onProgress?.call(1, 'Extraction complete');
      return root;
    } on ArchiveServiceException {
      rethrow;
    } catch (error) {
      throw ArchiveServiceException('RAR extraction failed: $error');
    } finally {
      try {
        await staging.delete(recursive: true);
      } catch (_) {
        // The OS will clean the app cache eventually.
      }
    }
  }

  Future<void> _mergeStagedDirectory(
    Directory staging,
    String root,
    ConflictPolicy policy,
    ProgressReporter? onProgress,
    CancellationCheck? isCancelled,
  ) async {
    final files = <File>[];
    final directories = <Directory>[];

    await for (final entity in staging.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is File) {
        files.add(entity);
      } else if (entity is Directory) {
        directories.add(entity);
      }
    }

    for (final directory in directories) {
      final relative = p.relative(directory.path, from: staging.path);
      await Directory(p.join(root, relative)).create(recursive: true);
    }

    var totalBytes = 0;
    final sizes = <String, int>{};
    for (final file in files) {
      final size = await file.length();
      sizes[file.path] = size;
      totalBytes += size;
    }

    var writtenBytes = 0;
    for (final file in files) {
      if (isCancelled?.call() ?? false) {
        throw const ArchiveServiceException('Extraction cancelled.');
      }

      final relative = p.relative(file.path, from: staging.path);
      final desired = p.normalize(p.join(root, relative));
      if (!_isInside(root, desired)) continue;

      final resolved = await _resolveConflict(desired, policy);
      if (resolved == null) {
        writtenBytes += sizes[file.path] ?? 0;
        continue;
      }

      await Directory(p.dirname(resolved)).create(recursive: true);
      final sink = File(resolved).openWrite();
      try {
        await for (final chunk in file.openRead()) {
          if (isCancelled?.call() ?? false) {
            throw const ArchiveServiceException('Extraction cancelled.');
          }
          sink.add(chunk);
          writtenBytes += chunk.length;
          onProgress?.call(
            totalBytes == 0 ? null : writtenBytes / totalBytes,
            'Extracting ${p.basename(file.path)}',
          );
        }
      } finally {
        await sink.close();
      }
    }
  }

  Future<String?> _resolveConflict(
    String desired,
    ConflictPolicy policy,
  ) async {
    if (!entityExists(desired)) return desired;

    switch (policy) {
      case ConflictPolicy.overwrite:
        await _deletePath(desired);
        return desired;
      case ConflictPolicy.skip:
        return null;
      case ConflictPolicy.keepBoth:
        return uniquePathSync(desired);
    }
  }

  Future<void> _deletePath(String path) async {
    final type = await FileSystemEntity.type(path, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      await Directory(path).delete(recursive: true);
    } else if (type == FileSystemEntityType.link) {
      await Link(path).delete();
    } else {
      await File(path).delete();
    }
  }

  String? _safeArchivePath(String rawName) {
    var normalized = p.posix.normalize(rawName.replaceAll('\\', '/'));
    if (normalized == '.' || normalized == '..') return null;
    if (normalized.startsWith('/') || p.posix.isAbsolute(normalized)) {
      return null;
    }
    if (normalized.startsWith('../') || normalized.contains('/../')) {
      return null;
    }
    if (normalized.split('/').any((segment) => segment.contains(':'))) {
      return null;
    }
    normalized = normalized.replaceFirst(RegExp(r'^\./'), '');
    return normalized.isEmpty ? null : normalized;
  }

  bool _isInside(String root, String target) {
    final normalizedRoot = p.normalize(p.absolute(root));
    final normalizedTarget = p.normalize(p.absolute(target));
    return normalizedTarget == normalizedRoot ||
        p.isWithin(normalizedRoot, normalizedTarget);
  }

  String _rarMessage(String message) {
    final lower = message.toLowerCase();
    if (lower.contains('password')) {
      return 'Password required or incorrect. Check the password and try again.';
    }
    if (lower.contains('volume')) {
      return 'Multi-volume RAR sets are not supported yet.';
    }
    return message.isEmpty ? 'Could not read the RAR archive.' : message;
  }
}

/// Runs in a background isolate. Only sendable strings cross the boundary.
Future<void> _writeZip(List<String> sources, String outputPath) async {
  final encoder = ZipFileEncoder();
  encoder.create(outputPath);
  try {
    for (final source in sources) {
      final type = FileSystemEntity.typeSync(source);
      if (type == FileSystemEntityType.directory) {
        await encoder.addDirectory(
          Directory(source),
          includeDirName: true,
          followLinks: false,
        );
      } else if (type == FileSystemEntityType.file) {
        await encoder.addFile(File(source), p.basename(source));
      }
    }
  } finally {
    await encoder.close();
  }
}
