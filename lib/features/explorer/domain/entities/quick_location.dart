import 'package:flutter/foundation.dart';

/// A storage root or common folder offered in the location switcher.
@immutable
class QuickLocation {
  const QuickLocation({
    required this.name,
    required this.path,
    this.isSdCard = false,
  });

  final String name;
  final String path;
  final bool isSdCard;

  @override
  bool operator ==(Object other) =>
      other is QuickLocation && other.path == path;

  @override
  int get hashCode => path.hashCode;
}
