import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nex_file/core/models/operation_types.dart';
import 'package:nex_file/features/operations/application/operation_queue_controller.dart';
import 'package:nex_file/features/operations/data/dart_archive_service.dart';
import 'package:nex_file/features/operations/data/operation_queue_store.dart';
import 'package:nex_file/features/operations/domain/operation_job.dart';
import 'package:path/path.dart' as p;

class _MemoryQueueStore implements OperationQueueStore {
  _MemoryQueueStore([List<OperationJob> initial = const <OperationJob>[]])
    : initial = List<OperationJob>.of(initial);

  final List<OperationJob> initial;
  List<OperationJob> saved = <OperationJob>[];

  @override
  Future<List<OperationJob>> load() async => initial;

  @override
  Future<void> save(List<OperationJob> jobs) async {
    saved = List<OperationJob>.of(jobs);
  }
}

void main() {
  test('queued copy completes and persists a completed job', () async {
    final temp = Directory.systemTemp.createTempSync('sfe_queue_test_');
    addTearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    final source = File(p.join(temp.path, 'queued.txt'))
      ..writeAsStringSync('queued-data');
    final target = Directory(p.join(temp.path, 'target'))..createSync();
    final store = _MemoryQueueStore();

    final container = ProviderContainer(
      overrides: [operationQueueStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    final result = await container
        .read(operationQueueProvider.notifier)
        .enqueueCopy(
          sources: <String>[source.path],
          targetDir: target.path,
          conflictPolicy: ConflictPolicy.keepBoth,
        );

    expect(result.success, isTrue);
    expect(
      File(p.join(target.path, 'queued.txt')).readAsStringSync(),
      'queued-data',
    );
    expect(store.saved, isNotEmpty);
    expect(store.saved.last.status, OperationJobStatus.completed);
    expect(store.saved.last.fraction, 1.0);
  });

  test('restore pauses a job that was running when the process died', () async {
    final now = DateTime(2026, 11, 27, 12);
    final store = _MemoryQueueStore(<OperationJob>[
      OperationJob(
        id: 'interrupted',
        kind: OperationJobKind.copy,
        label: 'Copying 1 item(s)',
        payload: <String, dynamic>{
          'sources': <String>['/missing/source.txt'],
          'targetDir': '/missing',
          'conflictPolicy': 'keepBoth',
        },
        status: OperationJobStatus.running,
        detail: 'Copying',
        fraction: 0.4,
        createdAt: now,
        updatedAt: now,
      ),
    ]);

    final container = ProviderContainer(
      overrides: [operationQueueStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    await container.read(operationQueueProvider.notifier).restore();

    final restored = container.read(operationQueueProvider).jobs.single;
    expect(restored.status, OperationJobStatus.paused);
    expect(restored.detail, contains('Interrupted'));
    expect(store.saved.single.status, OperationJobStatus.paused);
  });

  test(
    'restore fails encrypted jobs because passwords are not stored',
    () async {
      final now = DateTime(2026, 11, 27, 12);
      final store = _MemoryQueueStore(<OperationJob>[
        OperationJob(
          id: 'encrypted',
          kind: OperationJobKind.extract,
          label: 'Extracting secret.zip',
          payload: <String, dynamic>{
            'archivePath': '/missing/secret.zip',
            'destinationDir': '/missing',
            'createSubfolder': true,
            'conflictPolicy': 'keepBoth',
            'hasPassword': true,
          },
          status: OperationJobStatus.paused,
          createdAt: now,
          updatedAt: now,
        ),
      ]);

      final container = ProviderContainer(
        overrides: [operationQueueStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);

      await container.read(operationQueueProvider.notifier).restore();

      final restored = container.read(operationQueueProvider).jobs.single;
      expect(restored.status, OperationJobStatus.failed);
      expect(restored.detail, 'Password required');
      expect(restored.error, contains('Passwords are not stored'));
      expect(store.saved.single.status, OperationJobStatus.failed);
    },
  );

  test('extract does not claim a pre-existing wrapper folder', () async {
    final temp = Directory.systemTemp.createTempSync('sfe_extract_test_');
    addTearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    final sourceDir = Directory(p.join(temp.path, 'src'))..createSync();
    final sourceA = File(p.join(sourceDir.path, 'a.txt'))
      ..writeAsStringSync('a');
    final sourceB = File(p.join(sourceDir.path, 'b.txt'))
      ..writeAsStringSync('b');
    final archivePath = await const DartArchiveService().compressZip(
      sourcePaths: <String>[sourceA.path, sourceB.path],
      destinationDir: temp.path,
      archiveName: 'bundle.zip',
    );

    final target = Directory(p.join(temp.path, 'target'))..createSync();
    final wrapper = Directory(p.join(target.path, 'bundle'))..createSync();
    final userFile = File(p.join(wrapper.path, 'keep.txt'))
      ..writeAsStringSync('user-data');

    final store = _MemoryQueueStore();
    final container = ProviderContainer(
      overrides: [operationQueueStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    final result = await container
        .read(operationQueueProvider.notifier)
        .enqueueExtract(
          archivePath: archivePath,
          destinationDir: target.path,
          createSubfolder: true,
          conflictPolicy: ConflictPolicy.keepBoth,
        );

    expect(result.success, isTrue);
    expect(userFile.readAsStringSync(), 'user-data');
    expect(File(p.join(wrapper.path, 'a.txt')).existsSync(), isTrue);
    expect(File(p.join(wrapper.path, 'b.txt')).existsSync(), isTrue);

    final job = container.read(operationQueueProvider).jobs.single;
    expect(job.checkpoint['rootOwned'], isFalse);
  });
}
