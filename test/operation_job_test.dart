import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nex_file/features/operations/domain/operation_job.dart';

void main() {
  test('round-trips a job and its checkpoint', () {
    final now = DateTime(2026, 11, 27, 12);
    final job = OperationJob(
      id: 'job-1',
      kind: OperationJobKind.extract,
      label: 'Extracting book.rar',
      payload: <String, dynamic>{
        'archivePath': '/storage/emulated/0/Download/book.rar',
        'destinationDir': '/storage/emulated/0/Documents',
        'createSubfolder': true,
        'conflictPolicy': 'keepBoth',
        'hasPassword': true,
      },
      checkpoint: <String, dynamic>{
        'root': '/storage/emulated/0/Documents/book',
        'rootOwned': true,
      },
      status: OperationJobStatus.paused,
      detail: 'Paused',
      createdAt: now,
      updatedAt: now,
    );

    final json = jsonDecode(jsonEncode(job.toJson())) as Map<String, dynamic>;
    final restored = OperationJob.fromJson(json);

    expect(restored.id, job.id);
    expect(restored.kind, OperationJobKind.extract);
    expect(restored.status, OperationJobStatus.paused);
    expect(restored.checkpoint['root'], job.checkpoint['root']);
    expect(restored.payload['hasPassword'], isTrue);
    expect(restored.payload.containsKey('password'), isFalse);
    expect(jsonEncode(restored.toJson()).contains('secret'), isFalse);
  });

  test('unknown status falls back to pending', () {
    final restored = OperationJob.fromJson(<String, dynamic>{
      'id': 'job-2',
      'kind': 'copy',
      'label': 'Copy',
      'payload': <String, dynamic>{},
      'checkpoint': <String, dynamic>{},
      'status': 'future-status',
      'createdAt': DateTime(2026).toIso8601String(),
      'updatedAt': DateTime(2026).toIso8601String(),
    });

    expect(restored.status, OperationJobStatus.pending);
  });
}
