import 'package:flutter/foundation.dart';

enum OperationJobKind { copy, move, delete, compress, extract }

enum OperationJobStatus { pending, running, paused, completed, failed }

/// A long-running operation that survives process restarts.
///
/// `payload` holds the immutable request. `checkpoint` is written as the job
/// progresses (completed items, resolved destinations, archive output path).
/// Passwords are deliberately never serialized.
@immutable
class OperationJob {
  const OperationJob({
    required this.id,
    required this.kind,
    required this.label,
    required this.payload,
    required this.createdAt,
    required this.updatedAt,
    this.status = OperationJobStatus.pending,
    this.checkpoint = const <String, dynamic>{},
    this.fraction,
    this.detail = 'Queued',
    this.error,
  });

  final String id;
  final OperationJobKind kind;
  final String label;
  final Map<String, dynamic> payload;
  final Map<String, dynamic> checkpoint;
  final OperationJobStatus status;
  final double? fraction;
  final String detail;
  final String? error;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get canResume =>
      status == OperationJobStatus.pending ||
      status == OperationJobStatus.paused ||
      status == OperationJobStatus.failed;

  bool get isActive => status == OperationJobStatus.running;

  OperationJob copyWith({
    OperationJobStatus? status,
    Map<String, dynamic>? checkpoint,
    Object? fraction = _unset,
    String? detail,
    Object? error = _unset,
    DateTime? updatedAt,
  }) {
    return OperationJob(
      id: id,
      kind: kind,
      label: label,
      payload: payload,
      checkpoint: checkpoint ?? this.checkpoint,
      status: status ?? this.status,
      fraction: identical(fraction, _unset)
          ? this.fraction
          : (fraction as num?)?.toDouble(),
      detail: detail ?? this.detail,
      error: identical(error, _unset) ? this.error : error as String?,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'kind': kind.name,
      'label': label,
      'payload': payload,
      'checkpoint': checkpoint,
      'status': status.name,
      'fraction': fraction,
      'detail': detail,
      'error': error,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  factory OperationJob.fromJson(Map<String, dynamic> json) {
    final kindName = json['kind'] as String?;
    final statusName = json['status'] as String?;
    final kind = OperationJobKind.values.firstWhere(
      (value) => value.name == kindName,
      orElse: () => throw const FormatException('Unknown operation kind'),
    );
    final status = OperationJobStatus.values.firstWhere(
      (value) => value.name == statusName,
      orElse: () => OperationJobStatus.pending,
    );

    return OperationJob(
      id: json['id'] as String,
      kind: kind,
      label: json['label'] as String? ?? 'File operation',
      payload: Map<String, dynamic>.from(
        json['payload'] as Map? ?? const <String, dynamic>{},
      ),
      checkpoint: Map<String, dynamic>.from(
        json['checkpoint'] as Map? ?? const <String, dynamic>{},
      ),
      status: status,
      fraction: (json['fraction'] as num?)?.toDouble(),
      detail: json['detail'] as String? ?? '',
      error: json['error'] as String?,
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}

const Object _unset = Object();
