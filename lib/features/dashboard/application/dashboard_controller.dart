import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/platform/native_file_channel.dart';
import '../../explorer/domain/entities/file_entry.dart';
import '../data/category_repository.dart';
import '../domain/dashboard_category.dart';
import '../domain/storage_volume_info.dart';

class DashboardState {
  const DashboardState({
    required this.storages,
    required this.categories,
    required this.categoryCounts,
    required this.categoryFiles,
    this.isLoading = false,
    this.isScanning = false,
    this.isRefreshingStorage = false,
    this.error,
  });

  final List<StorageVolumeInfo> storages;
  final List<DashboardCategory> categories;
  final Map<String, int> categoryCounts;
  final Map<String, List<FileEntry>> categoryFiles;
  final bool isLoading;
  final bool isScanning;
  final bool isRefreshingStorage;
  final String? error;

  List<DashboardCategory> get visibleCategories =>
      categories.where((c) => c.isVisible).toList();

  DashboardState copyWith({
    List<StorageVolumeInfo>? storages,
    List<DashboardCategory>? categories,
    Map<String, int>? categoryCounts,
    Map<String, List<FileEntry>>? categoryFiles,
    bool? isLoading,
    bool? isScanning,
    bool? isRefreshingStorage,
    String? error,
  }) {
    return DashboardState(
      storages: storages ?? this.storages,
      categories: categories ?? this.categories,
      categoryCounts: categoryCounts ?? this.categoryCounts,
      categoryFiles: categoryFiles ?? this.categoryFiles,
      isLoading: isLoading ?? this.isLoading,
      isScanning: isScanning ?? this.isScanning,
      isRefreshingStorage: isRefreshingStorage ?? this.isRefreshingStorage,
      error: error,
    );
  }
}

final categoryRepositoryProvider = Provider<CategoryRepository>(
  (ref) => const CategoryRepository(),
);

final dashboardControllerProvider =
    NotifierProvider<DashboardController, DashboardState>(
      DashboardController.new,
    );

class DashboardController extends Notifier<DashboardState> {
  final NativeFileChannel _channel = const NativeFileChannel();
  bool _initialized = false;

  CategoryRepository get _repository => ref.read(categoryRepositoryProvider);

  @override
  DashboardState build() {
    return const DashboardState(
      storages: <StorageVolumeInfo>[],
      categories: <DashboardCategory>[],
      categoryCounts: <String, int>{},
      categoryFiles: <String, List<FileEntry>>{},
      isLoading: true,
    );
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    await refresh();
  }

  Future<void> refresh() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final volumes = await _channel.getStorageVolumes();
      final loadedCategories = await _repository.loadCategories();

      state = state.copyWith(
        storages: volumes,
        categories: loadedCategories,
        isLoading: false,
        isScanning: true,
      );

      final roots = volumes.map((v) => v.path).toList();
      final scanResult = await _repository.scanCategoryFiles(
        categories: loadedCategories,
        storageRoots: roots,
      );

      state = state.copyWith(
        categoryCounts: scanResult.counts,
        categoryFiles: scanResult.files,
        isScanning: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        isScanning: false,
        error: e.toString(),
      );
    }
  }

  /// Re-reads only the storage volume capacity stats.
  ///
  /// Deletions and app resumes call this instead of [refresh] so the free/used
  /// figures update immediately without triggering an expensive category scan.
  Future<void> refreshStorage() async {
    // A refresh that is already in flight will pick up the latest values.
    if (state.isRefreshingStorage) return;
    state = state.copyWith(isRefreshingStorage: true);
    try {
      final volumes = await _channel.getStorageVolumes();
      if (!ref.mounted) return;
      state = state.copyWith(storages: volumes);
    } catch (_) {
      // Keep the previous figures if the volume query fails.
    } finally {
      if (ref.mounted) {
        state = state.copyWith(isRefreshingStorage: false);
      }
    }
  }

  /// Applies the paths removed by a successful delete to the cached category
  /// file lists, then refreshes the volume capacity figures.
  ///
  /// Recomputing from the cached lists avoids a full storage rescan while still
  /// keeping the dashboard counts in sync with the deletion.
  Future<void> refreshAfterDelete(List<String> deletedPaths) async {
    if (deletedPaths.isNotEmpty) {
      final roots = deletedPaths.map(p.normalize).toList();

      bool isDeleted(String path) {
        final candidate = p.normalize(path);
        for (final root in roots) {
          if (candidate == root || p.isWithin(root, candidate)) return true;
        }
        return false;
      }

      final updatedFiles = <String, List<FileEntry>>{};
      final updatedCounts = Map<String, int>.from(state.categoryCounts);
      state.categoryFiles.forEach((id, files) {
        final remaining = files
            .where((entry) => !isDeleted(entry.path))
            .toList();
        updatedFiles[id] = remaining;
        updatedCounts[id] = remaining.length;
      });

      state = state.copyWith(
        categoryFiles: updatedFiles,
        categoryCounts: updatedCounts,
      );
    }

    await refreshStorage();
  }

  Future<void> toggleCategoryVisibility(String id) async {
    final updated = state.categories.map((c) {
      if (c.id == id) {
        return c.copyWith(isVisible: !c.isVisible);
      }
      return c;
    }).toList();

    state = state.copyWith(categories: updated);
    await _repository.saveCategories(updated);
    await _rescanFiles(updated);
  }

  Future<void> reorderCategories(int oldIndex, int newIndex) async {
    final list = List<DashboardCategory>.from(state.categories);
    if (newIndex > oldIndex) {
      newIndex -= 1;
    }
    final item = list.removeAt(oldIndex);
    list.insert(newIndex, item);

    final reordered = <DashboardCategory>[];
    for (int i = 0; i < list.length; i++) {
      reordered.add(list[i].copyWith(order: i));
    }

    state = state.copyWith(categories: reordered);
    await _repository.saveCategories(reordered);
  }

  Future<void> addCustomCategory(DashboardCategory category) async {
    final newOrder = state.categories.length;
    final categoryWithOrder = category.copyWith(order: newOrder, isCustom: true);
    final updated = [...state.categories, categoryWithOrder];

    state = state.copyWith(categories: updated);
    await _repository.saveCategories(updated);
    await _rescanFiles(updated);
  }

  Future<void> updateCustomCategory(DashboardCategory category) async {
    final updated = state.categories.map((c) {
      return c.id == category.id ? category : c;
    }).toList();

    state = state.copyWith(categories: updated);
    await _repository.saveCategories(updated);
    await _rescanFiles(updated);
  }

  Future<void> deleteCustomCategory(String id) async {
    final updated = state.categories.where((c) => c.id != id).toList();
    for (int i = 0; i < updated.length; i++) {
      updated[i] = updated[i].copyWith(order: i);
    }

    final newCounts = Map<String, int>.from(state.categoryCounts)..remove(id);
    final newFiles = Map<String, List<FileEntry>>.from(state.categoryFiles)..remove(id);

    state = state.copyWith(
      categories: updated,
      categoryCounts: newCounts,
      categoryFiles: newFiles,
    );
    await _repository.saveCategories(updated);
  }

  Future<void> resetCategoriesToDefault() async {
    final defaults = DashboardCategory.defaultCategories();
    state = state.copyWith(categories: defaults);
    await _repository.saveCategories(defaults);
    await _rescanFiles(defaults);
  }

  Future<void> _rescanFiles(List<DashboardCategory> categories) async {
    state = state.copyWith(isScanning: true);
    final roots = state.storages.map((v) => v.path).toList();
    final scanResult = await _repository.scanCategoryFiles(
      categories: categories,
      storageRoots: roots,
    );
    state = state.copyWith(
      categoryCounts: scanResult.counts,
      categoryFiles: scanResult.files,
      isScanning: false,
    );
  }
}
