import 'dart:io';

import 'archive_service.dart';

class OperationResult {
  const OperationResult.success(
    this.message, {
    this.affectedPaths = const <String>[],
  }) : success = true,
       cancelled = false;

  const OperationResult.failure(this.message)
    : success = false,
      cancelled = false,
      affectedPaths = const <String>[];

  const OperationResult.cancelled([this.message = 'Operation paused.'])
    : success = false,
      cancelled = true,
      affectedPaths = const <String>[];

  final bool success;
  final bool cancelled;
  final String message;
  final List<String> affectedPaths;
}

class OperationCancelledException implements Exception {
  const OperationCancelledException();
}

/// Turns low-level dart:io failures into messages a user can act on.
String describeOperationError(Object error) {
  if (error is OperationCancelledException) return 'Operation cancelled.';
  if (error is ArchiveServiceException) return error.message;

  if (error is FileSystemException) {
    final code = error.osError?.errorCode;
    switch (code) {
      case 1:
        return 'Operation not permitted by the system.';
      case 5:
        return 'The file is busy or the storage reported an I/O error.';
      case 13:
        return 'Permission denied. Grant full storage access and try again.';
      case 17:
        return 'An item with that name already exists.';
      case 28:
        return 'Not enough free space on the destination.';
      case 30:
        return 'The destination is read-only. SD cards can be mounted read-only.';
    }
    final detail = error.osError?.message ?? error.message;
    return detail.isEmpty ? 'File operation failed.' : detail;
  }

  return error.toString().replaceFirst('Exception: ', '');
}
