import '../entities/file_entry.dart';
import '../entities/quick_location.dart';

abstract interface class FileSystemRepository {
  /// First directory shown when the app opens.
  Future<String> defaultStartDirectory();

  /// Entries directly inside [path]. Hidden entries are filtered in the data
  /// layer so every pane sees the same result.
  Future<List<FileEntry>> listDirectory(String path, {bool showHidden = false});

  /// Internal storage, mounted SD cards, and common media folders.
  Future<List<QuickLocation>> quickLocations();
}
