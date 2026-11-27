/// How an existing destination is treated during copy, move, or extraction.
enum ConflictPolicy {
  overwrite,
  keepBoth,
  skip;

  String get label {
    switch (this) {
      case ConflictPolicy.overwrite:
        return 'Replace existing';
      case ConflictPolicy.keepBoth:
        return 'Keep both (rename)';
      case ConflictPolicy.skip:
        return 'Skip existing';
    }
  }
}

/// Reports a 0..1 fraction (or `null` when unknown) and a human readable step.
typedef ProgressReporter = void Function(double? fraction, String detail);

/// Polled between files and stream chunks to support cooperative cancellation.
typedef CancellationCheck = bool Function();
