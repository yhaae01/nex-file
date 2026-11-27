import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nex_file/features/operations/data/dart_archive_service.dart';
import 'package:nex_file/features/operations/domain/archive_service.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('sfe_archive_test_');
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  test('compresses a folder and extracts it back', () async {
    final source = Directory(p.join(temp.path, 'photos'))
      ..createSync(recursive: true);
    File(p.join(source.path, 'a.txt')).writeAsStringSync('hello');
    final nested = Directory(p.join(source.path, 'nested'))
      ..createSync(recursive: true);
    File(p.join(nested.path, 'b.txt')).writeAsStringSync('world');

    final output = Directory(p.join(temp.path, 'output'))..createSync();
    const service = DartArchiveService();

    final archivePath = await service.compressZip(
      sourcePaths: <String>[source.path],
      destinationDir: output.path,
      archiveName: 'photos.zip',
    );

    expect(File(archivePath).existsSync(), isTrue);
    expect(p.basename(archivePath), 'photos.zip');

    final preview = await service.inspect(archivePath);
    expect(preview.fileCount, 2);
    expect(preview.singleRootFolder, 'photos');

    final extractDir = Directory(p.join(temp.path, 'extracted'))..createSync();
    final root = await service.extract(
      options: ExtractOptions(
        archivePath: archivePath,
        destinationDir: extractDir.path,
        createSubfolder: false,
      ),
    );

    expect(File(p.join(root, 'photos', 'a.txt')).readAsStringSync(), 'hello');
    expect(
      File(p.join(root, 'photos', 'nested', 'b.txt')).readAsStringSync(),
      'world',
    );
  });
}
