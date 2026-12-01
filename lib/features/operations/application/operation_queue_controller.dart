import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/models/operation_types.dart';
import '../../../core/platform/foreground_operation_service.dart';
import '../../../core/utils/path_utils.dart';
import '../../dashboard/application/dashboard_controller.dart';
import '../data/file_operation_service.dart';
import '../data/operation_queue_store.dart';
import '../domain/archive_service.dart';
import '../domain/file_operation.dart';
import '../domain/operation_job.dart';
import 'operation_controller.dart';

final Provider<OperationQueueStore> operationQueueStoreProvider =
    Provider<OperationQueueStore>((ref) => const OperationQueueStore());

final NotifierProvider<OperationQueueController, OperationQueueState>
operationQueueProvider =
    NotifierProvider<OperationQueueController, OperationQueueState>(
      OperationQueueController.new,
    );

@immutable
class OperationQueueState {
  const OperationQueueState({
    this.jobs = const <OperationJob>[],
    this.activeJobId,
    this.processing = false,
    this.restored = false,
  });

  final List<OperationJob> jobs;
  final String? activeJobId;
  final bool processing;
  final bool restored;

  /// Pending or user-paused jobs. Failed jobs are retried from the queue sheet.
  int get resumableCount => jobs
      .where(
        (job) =>
            job.status == OperationJobStatus.paused ||
            job.status == OperationJobStatus.pending,
      )
      .length;

  /// Everything that needs user attention, including failed jobs.
  int get attentionCount => jobs.where((job) => job.canResume).length;

  OperationJob? get activeJob {
    final id = activeJobId;
    if (id == null) return null;
    for (final job in jobs) {
      if (job.id == id) return job;
    }
    return null;
  }

  OperationQueueState copyWith({
    List<OperationJob>? jobs,
    Object? activeJobId = _unset,
    bool? processing,
    bool? restored,
  }) {
    return OperationQueueState(
      jobs: jobs ?? this.jobs,
      activeJobId: identical(activeJobId, _unset)
          ? this.activeJobId
          : activeJobId as String?,
      processing: processing ?? this.processing,
      restored: restored ?? this.restored,
    );
  }
}

const Object _unset = Object();

/// Runs long operations one at a time, persists their request/checkpoint to
/// disk, and keeps a foreground notification alive while work is underway.
///
/// Resume semantics:
/// * Copy/move skip selected items already recorded as completed and clean up
///   a partially written destination before retrying that item.
/// * Compress writes back to the same archive path, replacing a partial ZIP.
/// * Extract reuses the recorded output root and clears a job-owned folder
///   before restarting. Extracting directly into a user folder cannot safely
///   clear partial data, so conflict policy applies on retry.
/// * Delete is idempotent.
///
/// Passwords are kept in memory only and are never written to the queue file.
class OperationQueueController extends Notifier<OperationQueueState> {
  bool _restored = false;
  bool _draining = false;
  int _idCounter = 0;
  final Map<String, Completer<OperationResult>> _waiters =
      <String, Completer<OperationResult>>{};
  final Map<String, String?> _passwords = <String, String?>{};
  Future<void> _saveChain = Future<void>.value();

  @override
  OperationQueueState build() => const OperationQueueState();

  Future<void> restore() async {
    if (_restored) return;
    _restored = true;

    final store = ref.read(operationQueueStoreProvider);
    final loaded = await store.load();
    if (!ref.mounted) return;

    final normalized = <OperationJob>[];
    for (final job in loaded) {
      final hasPassword =
          job.kind == OperationJobKind.extract &&
          job.payload['hasPassword'] == true;

      // The password map is memory-only. Any unfinished encrypted job is
      // therefore unrecoverable after a process restart.
      if (hasPassword &&
          job.status != OperationJobStatus.completed &&
          job.status != OperationJobStatus.failed) {
        normalized.add(
          job.copyWith(
            status: OperationJobStatus.failed,
            detail: 'Password required',
            error:
                'Passwords are not stored. Remove this job and extract the '
                'archive again.',
            updatedAt: DateTime.now(),
          ),
        );
        continue;
      }

      if (job.status != OperationJobStatus.running) {
        normalized.add(job);
        continue;
      }
      normalized.add(
        job.copyWith(
          status: OperationJobStatus.paused,
          detail: 'Interrupted. Resume to continue.',
          error: 'The app stopped before this job finished.',
          updatedAt: DateTime.now(),
        ),
      );
    }

    state = state.copyWith(jobs: normalized, restored: true);
    await _persist();

    if (normalized.any((job) => job.status == OperationJobStatus.pending)) {
      unawaited(_drain());
    }
  }

  Future<OperationResult> enqueueCopy({
    required List<String> sources,
    required String targetDir,
    required ConflictPolicy conflictPolicy,
  }) {
    return _enqueue(
      _newJob(
        kind: OperationJobKind.copy,
        label: 'Copying ${sources.length} item(s)',
        payload: <String, dynamic>{
          'sources': List<String>.from(sources),
          'targetDir': targetDir,
          'conflictPolicy': conflictPolicy.name,
        },
      ),
    );
  }

  Future<OperationResult> enqueueMove({
    required List<String> sources,
    required String targetDir,
    required ConflictPolicy conflictPolicy,
  }) {
    return _enqueue(
      _newJob(
        kind: OperationJobKind.move,
        label: 'Moving ${sources.length} item(s)',
        payload: <String, dynamic>{
          'sources': List<String>.from(sources),
          'targetDir': targetDir,
          'conflictPolicy': conflictPolicy.name,
        },
      ),
    );
  }

  Future<OperationResult> enqueueDelete({required List<String> paths}) {
    return _enqueue(
      _newJob(
        kind: OperationJobKind.delete,
        label: 'Deleting ${paths.length} item(s)',
        payload: <String, dynamic>{'paths': List<String>.from(paths)},
      ),
    );
  }

  Future<OperationResult> enqueueCompress({
    required List<String> sources,
    required String destinationDir,
    required String archiveName,
  }) {
    return _enqueue(
      _newJob(
        kind: OperationJobKind.compress,
        label: 'Compressing ${sources.length} item(s)',
        payload: <String, dynamic>{
          'sources': List<String>.from(sources),
          'destinationDir': destinationDir,
          'archiveName': archiveName,
        },
      ),
    );
  }

  Future<OperationResult> enqueueExtract({
    required String archivePath,
    required String destinationDir,
    required bool createSubfolder,
    required ConflictPolicy conflictPolicy,
    String? password,
  }) {
    final job = _newJob(
      kind: OperationJobKind.extract,
      label: 'Extracting ${p.basename(archivePath)}',
      payload: <String, dynamic>{
        'archivePath': archivePath,
        'destinationDir': destinationDir,
        'createSubfolder': createSubfolder,
        'conflictPolicy': conflictPolicy.name,
        'hasPassword': password != null,
      },
    );
    if (password != null) _passwords[job.id] = password;
    return _enqueue(job);
  }

  OperationJob _newJob({
    required OperationJobKind kind,
    required String label,
    required Map<String, dynamic> payload,
  }) {
    final now = DateTime.now();
    return OperationJob(
      id: '${now.microsecondsSinceEpoch}-${_idCounter++}',
      kind: kind,
      label: label,
      payload: payload,
      createdAt: now,
      updatedAt: now,
    );
  }

  Future<OperationResult> _enqueue(OperationJob job) async {
    await restore();

    final completer = Completer<OperationResult>();
    _waiters[job.id] = completer;

    final jobs = <OperationJob>[...state.jobs, job];
    if (jobs.length > 50) {
      final finished = jobs
          .where((value) => value.status == OperationJobStatus.completed)
          .take(jobs.length - 50)
          .map((value) => value.id)
          .toSet();
      jobs.removeWhere((value) => finished.contains(value.id));
    }

    state = state.copyWith(jobs: jobs);
    await _persist();
    unawaited(_drain());
    return completer.future;
  }

  Future<void> _drain() async {
    if (_draining) return;
    _draining = true;

    await restore();
    if (!ref.mounted) {
      _draining = false;
      return;
    }

    if (!state.jobs.any((job) => job.status == OperationJobStatus.pending)) {
      _draining = false;
      return;
    }

    state = state.copyWith(processing: true);
    await ForegroundOperationService.start(
      title: 'Super File Explorer',
      text: 'Starting queued operation...',
      fraction: null,
    );

    var pauseQueue = false;
    while (ref.mounted && !pauseQueue) {
      final job = _nextPending();
      if (job == null) break;
      final result = await _runJob(job);
      if (result.cancelled) pauseQueue = true;
    }

    await ForegroundOperationService.stop();
    if (!ref.mounted) {
      _draining = false;
      return;
    }

    state = state.copyWith(activeJobId: null, processing: false);
    _draining = false;

    // An enqueue can race with the loop exit; start again if work arrived.
    if (state.jobs.any((job) => job.status == OperationJobStatus.pending)) {
      unawaited(_drain());
    }
  }

  OperationJob? _nextPending() {
    for (final job in state.jobs) {
      if (job.status == OperationJobStatus.pending) return job;
    }
    return null;
  }

  Future<OperationResult> _runJob(OperationJob job) async {
    _replaceJob(
      job.copyWith(
        status: OperationJobStatus.running,
        detail: 'Starting...',
        error: null,
        updatedAt: DateTime.now(),
      ),
    );
    state = state.copyWith(activeJobId: job.id, processing: true);
    await _persist();
    await ForegroundOperationService.update(
      title: 'Super File Explorer',
      text: job.label,
      fraction: null,
      force: true,
    );

    final started = _jobById(job.id) ?? job;
    OperationResult result;
    try {
      result = await ref
          .read(operationControllerProvider.notifier)
          .run(
            label: started.label,
            task: (progress, cancelled) =>
                _execute(started, (fraction, detail) {
                  progress(fraction, detail);
                  _updateRunningJob(started.id, fraction, detail);
                }, cancelled),
          );
    } catch (error) {
      result = OperationResult.failure(describeOperationError(error));
    }

    if (!ref.mounted) return result;

    final current = _jobById(job.id) ?? started;
    final status = result.cancelled
        ? OperationJobStatus.paused
        : result.success
        ? OperationJobStatus.completed
        : OperationJobStatus.failed;

    _replaceJob(
      current.copyWith(
        status: status,
        fraction: result.success ? 1.0 : current.fraction,
        detail: result.message,
        error: result.success ? null : result.message,
        updatedAt: DateTime.now(),
      ),
    );
    state = state.copyWith(activeJobId: null);
    await _persist();

    if (result.success) _passwords.remove(job.id);
    _waiters.remove(job.id)?.complete(result);

    // Deleting files changes the volume's free/used space and the cached
    // category lists, so update the dashboard right away instead of waiting
    // for a manual refresh. The job payload covers single and multiple deletes
    // as well as resumed/queued jobs (already-removed paths are harmless here).
    if (result.success && job.kind == OperationJobKind.delete) {
      unawaited(
        ref
            .read(dashboardControllerProvider.notifier)
            .refreshAfterDelete(_stringList(job.payload['paths'])),
      );
    }
    return result;
  }

  Future<OperationResult> _execute(
    OperationJob job,
    ProgressReporter progress,
    CancellationCheck cancelled,
  ) async {
    final service = ref.read(fileOperationServiceProvider);
    final payload = job.payload;

    switch (job.kind) {
      case OperationJobKind.copy:
        return _executeCopy(job, service, progress, cancelled);
      case OperationJobKind.move:
        return _executeMove(job, service, progress, cancelled);
      case OperationJobKind.delete:
        return service.delete(
          paths: _stringList(payload['paths']),
          onProgress: progress,
          isCancelled: cancelled,
        );
      case OperationJobKind.compress:
        final outputPath = job.checkpoint['outputPath'] as String?;
        return service.compress(
          sources: _stringList(payload['sources']),
          destinationDir: payload['destinationDir'] as String? ?? '',
          archiveName: payload['archiveName'] as String? ?? 'archive.zip',
          outputPath: outputPath,
          onOutputSelected: (path) async {
            await _updateCheckpoint(job.id, <String, dynamic>{
              ..._checkpointOf(job.id),
              'outputPath': path,
            });
          },
          onProgress: progress,
          isCancelled: cancelled,
        );
      case OperationJobKind.extract:
        return _executeExtract(job, service, progress, cancelled);
    }
  }

  Future<OperationResult> _executeCopy(
    OperationJob job,
    FileOperationService service,
    ProgressReporter progress,
    CancellationCheck cancelled,
  ) async {
    final sources = _stringList(job.payload['sources']);
    final targetDir = job.payload['targetDir'] as String? ?? '';
    final policy = _policy(job.payload['conflictPolicy']);
    final completed = _stringSet(job.checkpoint['completed']);
    final destinations = _stringMap(job.checkpoint['destinations']);

    return service.copy(
      sources: sources,
      targetDir: targetDir,
      conflictPolicy: policy,
      resumeCompleted: completed,
      resumeDestinations: destinations,
      onDestinationResolved: (source, destination) async {
        destinations[source] = destination;
        await _saveResumeCheckpoint(job.id, destinations, completed);
      },
      onItemCompleted: (source, destination) async {
        completed.add(source);
        await _saveResumeCheckpoint(job.id, destinations, completed);
      },
      onProgress: progress,
      isCancelled: cancelled,
    );
  }

  Future<OperationResult> _executeMove(
    OperationJob job,
    FileOperationService service,
    ProgressReporter progress,
    CancellationCheck cancelled,
  ) async {
    final sources = _stringList(job.payload['sources']);
    final targetDir = job.payload['targetDir'] as String? ?? '';
    final policy = _policy(job.payload['conflictPolicy']);
    final completed = _stringSet(job.checkpoint['completed']);
    final destinations = _stringMap(job.checkpoint['destinations']);

    return service.move(
      sources: sources,
      targetDir: targetDir,
      conflictPolicy: policy,
      resumeCompleted: completed,
      resumeDestinations: destinations,
      onDestinationResolved: (source, destination) async {
        destinations[source] = destination;
        await _saveResumeCheckpoint(job.id, destinations, completed);
      },
      onItemCompleted: (source, destination) async {
        completed.add(source);
        await _saveResumeCheckpoint(job.id, destinations, completed);
      },
      onProgress: progress,
      isCancelled: cancelled,
    );
  }

  Future<OperationResult> _executeExtract(
    OperationJob job,
    FileOperationService service,
    ProgressReporter progress,
    CancellationCheck cancelled,
  ) async {
    final hasPassword = job.payload['hasPassword'] == true;
    final password = _passwords[job.id];
    if (hasPassword && password == null) {
      return const OperationResult.failure(
        'Password-protected extraction cannot be resumed after a restart. '
        'Remove this job and extract the archive again.',
      );
    }

    final destinationDir = job.payload['destinationDir'] as String? ?? '';
    final storedRoot = job.checkpoint['root'] as String?;
    final rootOwned = job.checkpoint['rootOwned'] == true;

    if (storedRoot != null &&
        rootOwned &&
        storedRoot != destinationDir &&
        entityExists(storedRoot)) {
      try {
        await Directory(storedRoot).delete(recursive: true);
      } catch (_) {
        // If cleanup fails, extraction still applies the conflict policy.
      }
    }

    return service.extract(
      options: ExtractOptions(
        archivePath: job.payload['archivePath'] as String? ?? '',
        destinationDir: destinationDir,
        password: password,
        createSubfolder: job.payload['createSubfolder'] != false,
        conflictPolicy: _policy(job.payload['conflictPolicy']),
        outputRoot: storedRoot,
      ),
      onRootSelected: (root) async {
        // Only a folder created by this job may be deleted on resume. If the
        // wrapper folder already existed, extraction merged into user data.
        final owned = storedRoot != null
            ? rootOwned
            : root != destinationDir && !entityExists(root);
        await _updateCheckpoint(job.id, <String, dynamic>{
          ..._checkpointOf(job.id),
          'root': root,
          'rootOwned': owned,
        });
      },
      onProgress: progress,
      isCancelled: cancelled,
    );
  }

  Future<void> _saveResumeCheckpoint(
    String jobId,
    Map<String, String> destinations,
    Set<String> completed,
  ) async {
    await _updateCheckpoint(jobId, <String, dynamic>{
      ..._checkpointOf(jobId),
      'destinations': destinations,
      'completed': completed.toList(),
    });
  }

  Future<void> _updateCheckpoint(
    String jobId,
    Map<String, dynamic> checkpoint,
  ) async {
    if (!ref.mounted) return;
    final job = _jobById(jobId);
    if (job == null) return;
    _replaceJob(
      job.copyWith(checkpoint: checkpoint, updatedAt: DateTime.now()),
    );
    await _persist();
  }

  void _updateRunningJob(String id, double? fraction, String detail) {
    final job = _jobById(id);
    if (job == null || job.status != OperationJobStatus.running) return;
    _replaceJob(
      job.copyWith(
        fraction: fraction,
        detail: detail,
        updatedAt: DateTime.now(),
      ),
    );
  }

  Future<void> resumeJob(String id) async {
    await restore();
    final job = _jobById(id);
    if (job == null || job.status == OperationJobStatus.running) return;

    if (!_queueForResume(job)) {
      await _persist();
      return;
    }
    await _persist();
    unawaited(_drain());
  }

  Future<void> resumeAll() async {
    await restore();
    var changed = false;
    for (final job in List<OperationJob>.from(state.jobs)) {
      if (job.status != OperationJobStatus.paused &&
          job.status != OperationJobStatus.pending) {
        continue;
      }
      changed = _queueForResume(job) || changed;
    }
    if (changed) await _persist();
    unawaited(_drain());
  }

  bool _queueForResume(OperationJob job) {
    final needsPassword =
        job.kind == OperationJobKind.extract &&
        job.payload['hasPassword'] == true;
    if (needsPassword && !_passwords.containsKey(job.id)) {
      _replaceJob(
        job.copyWith(
          status: OperationJobStatus.failed,
          detail: 'Password required',
          error:
              'Passwords are not stored. Remove this job and extract the '
              'archive again.',
          updatedAt: DateTime.now(),
        ),
      );
      return false;
    }

    _replaceJob(
      job.copyWith(
        status: OperationJobStatus.pending,
        detail: 'Queued for resume',
        error: null,
        updatedAt: DateTime.now(),
      ),
    );
    return true;
  }

  Future<bool> removeJob(String id) async {
    final job = _jobById(id);
    if (job == null || job.status == OperationJobStatus.running) return false;

    state = state.copyWith(
      jobs: state.jobs.where((value) => value.id != id).toList(),
    );
    _passwords.remove(id);
    _waiters
        .remove(id)
        ?.complete(
          const OperationResult.failure('Job removed from the queue.'),
        );
    await _persist();
    return true;
  }

  Future<void> clearFinished() async {
    state = state.copyWith(
      jobs: state.jobs
          .where((job) => job.status != OperationJobStatus.completed)
          .toList(),
    );
    await _persist();
  }

  OperationJob? _jobById(String id) {
    for (final job in state.jobs) {
      if (job.id == id) return job;
    }
    return null;
  }

  void _replaceJob(OperationJob updated) {
    final jobs = <OperationJob>[...state.jobs];
    final index = jobs.indexWhere((job) => job.id == updated.id);
    if (index == -1) return;
    jobs[index] = updated;
    state = state.copyWith(jobs: jobs);
  }

  Future<void> _persist() {
    if (!ref.mounted) return Future<void>.value();
    final snapshot = List<OperationJob>.unmodifiable(state.jobs);
    final store = ref.read(operationQueueStoreProvider);
    _saveChain = _saveChain.then((_) async {
      try {
        await store.save(snapshot);
      } catch (_) {
        // Queue persistence is best effort; the in-memory job still runs.
      }
    });
    return _saveChain;
  }

  List<String> _stringList(Object? value) {
    if (value is List) return value.whereType<String>().toList();
    return const <String>[];
  }

  Set<String> _stringSet(Object? value) {
    if (value is List) return value.whereType<String>().toSet();
    return <String>{};
  }

  Map<String, String> _stringMap(Object? value) {
    final result = <String, String>{};
    if (value is Map) {
      value.forEach((key, entry) {
        if (key is String && entry is String) result[key] = entry;
      });
    }
    return result;
  }

  ConflictPolicy _policy(Object? value) {
    return ConflictPolicy.values.firstWhere(
      (policy) => policy.name == value,
      orElse: () => ConflictPolicy.keepBoth,
    );
  }

  Map<String, dynamic> _checkpointOf(String id) {
    return Map<String, dynamic>.from(
      _jobById(id)?.checkpoint ?? const <String, dynamic>{},
    );
  }
}
