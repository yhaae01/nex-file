import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nex_file/core/models/operation_types.dart';
import 'package:nex_file/features/operations/data/dart_archive_service.dart';
import 'package:nex_file/features/operations/data/file_operation_service.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;
  const service = FileOperationService(DartArchiveService());

  setUp(() {
    temp = Directory.systemTemp.createTempSync('sfe_resume_test_');
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  test(
    'copy skips completed items and replaces a planned partial item',
    () async {
      final sourceA = File(p.join(temp.path, 'a.txt'))
        ..writeAsStringSync('source-a');
      final sourceB = File(p.join(temp.path, 'b.txt'))
        ..writeAsStringSync('source-b');
      final target = Directory(p.join(temp.path, 'target'))..createSync();
      final destinationA = File(p.join(target.path, 'a.txt'))
        ..writeAsStringSync('already-complete');
      final destinationB = File(p.join(target.path, 'b.txt'))
        ..writeAsStringSync('partial');

      final result = await service.copy(
        sources: <String>[sourceA.path, sourceB.path],
        targetDir: target.path,
        conflictPolicy: ConflictPolicy.keepBoth,
        onProgress: (_, _) {},
        resumeCompleted: <String>{sourceA.path},
        resumeDestinations: <String, String>{
          sourceA.path: destinationA.path,
          sourceB.path: destinationB.path,
        },
      );

      expect(result.success, isTrue);
      expect(destinationA.readAsStringSync(), 'already-complete');
      expect(destinationB.readAsStringSync(), 'source-b');
    },
  );

  test('copy reports cancellation so the queue can pause', () async {
    final source = File(p.join(temp.path, 'a.txt'))..writeAsStringSync('data');
    final target = Directory(p.join(temp.path, 'target'))..createSync();

    final result = await service.copy(
      sources: <String>[source.path],
      targetDir: target.path,
      conflictPolicy: ConflictPolicy.keepBoth,
      onProgress: (_, _) {},
      isCancelled: () => true,
    );

    expect(result.cancelled, isTrue);
    expect(result.success, isFalse);
  });

  test(
    'move treats all planned destinations as complete after interruption',
    () async {
      final target = Directory(p.join(temp.path, 'target'))..createSync();
      final destination = File(p.join(target.path, 'a.txt'))
        ..writeAsStringSync('moved');

      final result = await service.move(
        sources: <String>[p.join(temp.path, 'a.txt')],
        targetDir: target.path,
        conflictPolicy: ConflictPolicy.keepBoth,
        onProgress: (_, _) {},
        resumeDestinations: <String, String>{
          p.join(temp.path, 'a.txt'): destination.path,
        },
      );

      expect(result.success, isTrue);
      expect(result.message, contains('already complete'));
      expect(destination.readAsStringSync(), 'moved');
    },
  );
}
