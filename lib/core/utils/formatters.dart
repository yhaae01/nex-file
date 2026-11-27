import 'dart:math' as math;

const List<String> _months = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Human readable size, e.g. `1.4 MB`.
String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = <String>['B', 'KB', 'MB', 'GB', 'TB'];
  final exponent = (math.log(bytes) / math.log(1024)).floor().clamp(
    0,
    units.length - 1,
  );
  final value = bytes / math.pow(1024, exponent);
  final digits = exponent == 0 ? 0 : (value >= 10 ? 0 : 1);
  return '${value.toStringAsFixed(digits)} ${units[exponent]}';
}

/// Compact local timestamp for file rows.
String formatFileDate(DateTime value) {
  final local = value.toLocal();
  final now = DateTime.now();
  final time = '${_two(local.hour)}:${_two(local.minute)}';
  if (local.year == now.year) {
    return '${_months[local.month - 1]} ${local.day}, $time';
  }
  return '${_months[local.month - 1]} ${local.day} ${local.year}';
}

String _two(int value) => value.toString().padLeft(2, '0');

const Set<String> _archiveExtensions = <String>{
  '.zip',
  '.rar',
  '.cbr',
  '.cbz',
  '.rev',
};

bool isArchiveName(String name) {
  final lower = name.toLowerCase();
  return _archiveExtensions.any(lower.endsWith);
}

bool isRarName(String name) => name.toLowerCase().endsWith('.rar');
