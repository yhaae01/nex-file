import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../domain/operation_job.dart';

/// Small JSON-backed queue. Jobs are written to an atomic temp file before
/// replacing the previous copy so a process death cannot leave half-written
/// JSON behind.
class OperationQueueStore {
  const OperationQueueStore();

  static const String _fileName = 'operation_queue.json';
  static String? _cachedDirectory;

  Future<File> _file() async {
    var directoryPath = _cachedDirectory;
    if (directoryPath == null) {
      final directory = await getApplicationSupportDirectory();
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }
      directoryPath = directory.path;
      _cachedDirectory = directoryPath;
    }
    return File(p.join(directoryPath, _fileName));
  }

  Future<List<OperationJob>> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return const <OperationJob>[];
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return const <OperationJob>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <OperationJob>[];

      final jobs = <OperationJob>[];
      for (final entry in decoded) {
        if (entry is! Map) continue;
        try {
          jobs.add(OperationJob.fromJson(Map<String, dynamic>.from(entry)));
        } on Object {
          // Ignore a single corrupt job instead of losing the whole queue.
        }
      }
      return jobs;
    } on Object {
      return const <OperationJob>[];
    }
  }

  Future<void> save(List<OperationJob> jobs) async {
    final file = await _file();
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(
      jsonEncode(jobs.map((job) => job.toJson()).toList()),
      flush: true,
    );
    await temporary.rename(file.path);
  }
}
