import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../explorer/domain/entities/file_entry.dart';
import '../domain/dashboard_category.dart';

class CategoryScanResult {
  const CategoryScanResult({
    required this.counts,
    required this.files,
  });

  final Map<String, int> counts;
  final Map<String, List<FileEntry>> files;
}

class CategoryRepository {
  const CategoryRepository();

  static const String _categoriesFileName = 'dashboard_categories.json';

  Future<File> _getFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, _categoriesFileName));
  }

  Future<List<DashboardCategory>> loadCategories() async {
    try {
      final file = await _getFile();
      if (!await file.exists()) {
        return DashboardCategory.defaultCategories();
      }
      final content = await file.readAsString();
      final decoded = jsonDecode(content) as List<dynamic>;
      final categories = decoded
          .map((item) => DashboardCategory.fromJson(item as Map<String, dynamic>))
          .toList();
      categories.sort((a, b) => a.order.compareTo(b.order));
      return categories.isEmpty ? DashboardCategory.defaultCategories() : categories;
    } catch (_) {
      return DashboardCategory.defaultCategories();
    }
  }

  Future<void> saveCategories(List<DashboardCategory> categories) async {
    try {
      final file = await _getFile();
      final data = categories.map((c) => c.toJson()).toList();
      await file.writeAsString(jsonEncode(data), flush: true);
    } catch (_) {
      // Ignore write errors in restricted sandbox
    }
  }

  /// Scans roots and populates category file lists and counts.
  Future<CategoryScanResult> scanCategoryFiles({
    required List<DashboardCategory> categories,
    required List<String> storageRoots,
  }) async {
    final activeCategories = categories.where((c) => c.isVisible).toList();
    final counts = <String, int>{for (final c in activeCategories) c.id: 0};
    final files = <String, List<FileEntry>>{for (final c in activeCategories) c.id: <FileEntry>[]};

    if (activeCategories.isEmpty) {
      return CategoryScanResult(counts: counts, files: files);
    }

    // Determine target directories to scan
    final dirsToScan = <Directory>[];
    for (final root in storageRoots) {
      if (root.isEmpty) continue;
      final rootDir = Directory(root);
      if (rootDir.existsSync()) {
        dirsToScan.add(rootDir);
      }
    }

    // Also include category-scoped folders if not within existing roots
    for (final cat in activeCategories) {
      if (cat.scopeFolder != null && cat.scopeFolder!.isNotEmpty) {
        final scopeDir = Directory(cat.scopeFolder!);
        if (scopeDir.existsSync() && !dirsToScan.any((d) => p.equals(d.path, scopeDir.path))) {
          dirsToScan.add(scopeDir);
        }
      }
    }

    // Fast extension lookup: map extension -> list of category IDs that accept it
    final extToCategories = <String, List<DashboardCategory>>{};
    for (final cat in activeCategories) {
      for (final ext in cat.extensions) {
        final normalized = ext.toLowerCase();
        extToCategories.putIfAbsent(normalized, () => <DashboardCategory>[]).add(cat);
      }
    }

    for (final rootDir in dirsToScan) {
      await _scanDirectory(
        directory: rootDir,
        extToCategories: extToCategories,
        counts: counts,
        files: files,
        currentDepth: 0,
        maxDepth: 8,
      );
    }

    // Sort files by modified date descending
    for (final entry in files.entries) {
      entry.value.sort((a, b) => b.modified.compareTo(a.modified));
    }

    return CategoryScanResult(counts: counts, files: files);
  }

  Future<void> _scanDirectory({
    required Directory directory,
    required Map<String, List<DashboardCategory>> extToCategories,
    required Map<String, int> counts,
    required Map<String, List<FileEntry>> files,
    required int currentDepth,
    required int maxDepth,
  }) async {
    if (currentDepth > maxDepth) return;

    try {
      final entities = directory.listSync(followLinks: false);
      for (final entity in entities) {
        final name = p.basename(entity.path);
        // Skip hidden folders and files
        if (name.startsWith('.')) continue;

        if (entity is Directory) {
          // Skip Android internal app data and obb directories for speed & permission issues
          final lowerName = name.toLowerCase();
          if (lowerName == 'data' || lowerName == 'obb') {
            final parentName = p.basename(entity.parent.path).toLowerCase();
            if (parentName == 'android') continue;
          }

          await _scanDirectory(
            directory: entity,
            extToCategories: extToCategories,
            counts: counts,
            files: files,
            currentDepth: currentDepth + 1,
            maxDepth: maxDepth,
          );
        } else if (entity is File) {
          final ext = p.extension(name).toLowerCase();
          final matchingCategories = extToCategories[ext];
          if (matchingCategories == null || matchingCategories.isEmpty) continue;

          try {
            final stat = entity.statSync();
            final fileEntry = FileEntry.fromPath(
              path: entity.path,
              isDirectory: false,
              size: stat.size,
              modified: stat.modified,
            );

            for (final cat in matchingCategories) {
              if (cat.scopeFolder != null && cat.scopeFolder!.isNotEmpty) {
                if (!p.isWithin(cat.scopeFolder!, entity.path) && cat.scopeFolder != entity.path) {
                  continue;
                }
              }
              counts[cat.id] = (counts[cat.id] ?? 0) + 1;
              files[cat.id]?.add(fileEntry);
            }
          } catch (_) {
            // Unreadable file stat
          }
        }
      }
    } catch (_) {
      // Directory permission or I/O error
    }
  }
}
