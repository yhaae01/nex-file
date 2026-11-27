import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/operation_types.dart';
import '../../../core/platform/foreground_operation_service.dart';
import '../../explorer/application/explorer_controller.dart';
import '../data/dart_archive_service.dart';
import '../data/file_operation_service.dart';
import '../domain/archive_service.dart';
import '../domain/file_operation.dart';

final Provider<ArchiveService> archiveServiceProvider =
    Provider<ArchiveService>((ref) => const DartArchiveService());

final Provider<FileOperationService> fileOperationServiceProvider =
    Provider<FileOperationService>(
      (ref) => FileOperationService(ref.watch(archiveServiceProvider)),
    );

final NotifierProvider<OperationController, OperationState>
operationControllerProvider =
    NotifierProvider<OperationController, OperationState>(
      OperationController.new,
    );

@immutable
class OperationState {
  const OperationState({
    this.running = false,
    this.label = '',
    this.detail = '',
    this.fraction,
    this.cancellable = false,
  });

  final bool running;
  final String label;
  final String detail;

  /// `null` while the total is unknown (ZIP building, RAR extraction).
  final double? fraction;
  final bool cancellable;

  OperationState copyWith({
    bool? running,
    String? label,
    String? detail,
    Object? fraction = _unset,
    bool? cancellable,
  }) {
    return OperationState(
      running: running ?? this.running,
      label: label ?? this.label,
      detail: detail ?? this.detail,
      fraction: identical(fraction, _unset)
          ? this.fraction
          : (fraction as num?)?.toDouble(),
      cancellable: cancellable ?? this.cancellable,
    );
  }
}

const Object _unset = Object();

/// Runs one long operation at a time and publishes progress to the UI.
/// Cancellation is cooperative: services poll [CancellationCheck] between
/// files and stream chunks. Native RAR extraction cannot be interrupted mid-way.
class OperationController extends Notifier<OperationState> {
  bool _cancelRequested = false;
  DateTime _lastProgress = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  OperationState build() => const OperationState();

  Future<OperationResult> run({
    required String label,
    required Future<OperationResult> Function(
      ProgressReporter onProgress,
      CancellationCheck isCancelled,
    )
    task,
    bool refreshOnSuccess = true,
  }) async {
    if (state.running) {
      return const OperationResult.failure(
        'Another operation is already running.',
      );
    }

    _cancelRequested = false;
    _lastProgress = DateTime.fromMillisecondsSinceEpoch(0);
    state = OperationState(
      running: true,
      label: label,
      detail: 'Preparing...',
      cancellable: true,
    );

    try {
      final result = await task((fraction, detail) {
        if (!ref.mounted) return;
        final now = DateTime.now();
        final finished = fraction != null && fraction >= 1;
        if (!finished &&
            now.difference(_lastProgress) < const Duration(milliseconds: 80)) {
          return;
        }
        _lastProgress = now;
        state = state.copyWith(fraction: fraction, detail: detail);
        unawaited(
          ForegroundOperationService.update(
            title: label,
            text: detail,
            fraction: fraction,
          ),
        );
      }, () => _cancelRequested);

      if (result.success && refreshOnSuccess && ref.mounted) {
        await ref.read(explorerControllerProvider.notifier).refreshAll();
      }
      return result;
    } catch (error) {
      return OperationResult.failure(describeOperationError(error));
    } finally {
      if (ref.mounted) state = const OperationState();
    }
  }

  void cancel() {
    if (!state.running) return;
    _cancelRequested = true;
    state = state.copyWith(detail: 'Cancelling...');
  }
}
