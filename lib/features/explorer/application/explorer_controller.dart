import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../data/local_file_system_repository.dart';
import '../domain/entities/file_entry.dart';
import '../domain/repositories/file_system_repository.dart';
import 'explorer_state.dart';

final Provider<FileSystemRepository> fileSystemRepositoryProvider =
    Provider<FileSystemRepository>((ref) => const LocalFileSystemRepository());

final NotifierProvider<ExplorerController, ExplorerState>
explorerControllerProvider =
    NotifierProvider<ExplorerController, ExplorerState>(ExplorerController.new);

/// Owns both browser panes. All mutations flow through this controller so
/// split-pane transfers, selection, and refresh stay consistent.
class ExplorerController extends Notifier<ExplorerState> {
  final Map<PaneId, int> _loadGeneration = <PaneId, int>{};
  bool _initialized = false;

  FileSystemRepository get _repository =>
      ref.read(fileSystemRepositoryProvider);

  @override
  ExplorerState build() {
    final start = _bootstrapDirectory();
    return ExplorerState(
      viewMode: ExplorerViewMode.single,
      activePane: PaneId.first,
      panes: <PaneId, PaneState>{
        PaneId.first: PaneState.initial(PaneId.first, start),
        PaneId.second: PaneState.initial(PaneId.second, start),
      },
    );
  }

  String _bootstrapDirectory() {
    if (Platform.isAndroid) {
      if (Directory('/storage/emulated/0').existsSync()) {
        return '/storage/emulated/0';
      }
    }
    return Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    final start = await _repository.defaultStartDirectory();
    await Future.wait(<Future<void>>[
      _loadPane(PaneId.first, start, resetHistory: true),
      _loadPane(PaneId.second, start, resetHistory: true),
    ]);
  }

  Future<void> ensurePaneLoaded(PaneId id) async {
    final pane = state.pane(id);
    if (pane.hasLoaded || pane.isLoading) return;
    await _loadPane(id, pane.directory);
  }

  void setActivePane(PaneId id) {
    if (state.activePane == id) return;
    state = state.copyWith(activePane: id);
  }

  void toggleViewMode() {
    final next = state.isSplit
        ? ExplorerViewMode.single
        : ExplorerViewMode.split;
    state = state.copyWith(viewMode: next);
    if (next == ExplorerViewMode.split) {
      unawaited(ensurePaneLoaded(PaneId.second));
      unawaited(ensurePaneLoaded(PaneId.first));
    }
  }

  Future<void> openDirectory(PaneId id, String directory) async {
    state = state.copyWith(activePane: id);
    await _loadPane(id, directory, recordHistory: true);
  }

  Future<void> goUp(PaneId id) async {
    final current = state.pane(id).directory;
    final parent = p.dirname(current);
    if (parent == current) return;
    await openDirectory(id, parent);
  }

  Future<void> goBack(PaneId id) async {
    final pane = state.pane(id);
    if (!pane.canGoBack) return;
    final nextIndex = pane.historyIndex - 1;
    _updatePane(pane.copyWith(historyIndex: nextIndex));
    await _loadPane(id, pane.history[nextIndex]);
    state = state.copyWith(activePane: id);
  }

  Future<void> goForward(PaneId id) async {
    final pane = state.pane(id);
    if (!pane.canGoForward) return;
    final nextIndex = pane.historyIndex + 1;
    _updatePane(pane.copyWith(historyIndex: nextIndex));
    await _loadPane(id, pane.history[nextIndex]);
    state = state.copyWith(activePane: id);
  }

  Future<void> refreshPane(PaneId id) async {
    final pane = state.pane(id);
    await _loadPane(id, pane.directory, resetSelection: false);
  }

  Future<void> refreshAll() async {
    final loaded = state.panes.values.where((pane) => pane.hasLoaded).toList();
    await Future.wait<void>(
      loaded.map(
        (pane) => _loadPane(pane.id, pane.directory, resetSelection: false),
      ),
    );
  }

  void setSortField(PaneId id, FileSortField field) {
    final pane = state.pane(id);
    final ascending = pane.sortField == field ? !pane.sortAscending : true;
    _updatePane(pane.copyWith(sortField: field, sortAscending: ascending));
  }

  void setSortDirection(PaneId id, bool ascending) {
    _updatePane(state.pane(id).copyWith(sortAscending: ascending));
  }

  void toggleLayout(PaneId id) {
    final pane = state.pane(id);
    _updatePane(
      pane.copyWith(
        layout: pane.layout == PaneLayout.list
            ? PaneLayout.grid
            : PaneLayout.list,
      ),
    );
  }

  void setFilter(PaneId id, String value) {
    _updatePane(state.pane(id).copyWith(filter: value));
  }

  void toggleSelection(PaneId id, String path) {
    state = state.copyWith(activePane: id);
    _updatePane(state.pane(id).toggleSelected(path));
  }

  void selectOnly(PaneId id, String path) {
    state = state.copyWith(activePane: id);
    _updatePane(state.pane(id).selectOnly(path));
  }

  void selectAll(PaneId id) {
    state = state.copyWith(activePane: id);
    _updatePane(state.pane(id).selectAllVisible());
  }

  void clearSelection(PaneId id) {
    _updatePane(state.pane(id).copyWith(selectedPaths: const <String>{}));
  }

  Future<void> toggleShowHidden() async {
    state = state.copyWith(showHidden: !state.showHidden);
    final loaded = state.panes.values.where((pane) => pane.hasLoaded).toList();
    await Future.wait<void>(
      loaded.map(
        (pane) => _loadPane(pane.id, pane.directory, resetSelection: false),
      ),
    );
  }

  List<FileEntry> selectedEntries(PaneId id) => state.pane(id).selectedEntries;

  List<String> selectedPaths(PaneId id) =>
      state.pane(id).selectedPaths.toList();

  /// Directory of the other pane, used as the default transfer target.
  String transferTarget(PaneId id) => state.pane(id.other).directory;

  Future<void> _loadPane(
    PaneId id,
    String directory, {
    bool recordHistory = false,
    bool resetHistory = false,
    bool resetSelection = true,
  }) async {
    final generation = (_loadGeneration[id] ?? 0) + 1;
    _loadGeneration[id] = generation;

    final pane = state.pane(id);
    var history = pane.history;
    var historyIndex = pane.historyIndex;
    if (resetHistory) {
      history = <String>[directory];
      historyIndex = 0;
    } else if (recordHistory && pane.directory != directory) {
      history = <String>[
        ...pane.history.take(pane.historyIndex + 1),
        directory,
      ];
      historyIndex = history.length - 1;
    }

    _updatePane(
      pane.copyWith(
        directory: directory,
        isLoading: true,
        hasLoaded: true,
        error: null,
        history: history,
        historyIndex: historyIndex,
        selectedPaths: resetSelection ? const <String>{} : pane.selectedPaths,
        filter: resetSelection ? '' : pane.filter,
      ),
    );

    try {
      final entries = await _repository.listDirectory(
        directory,
        showHidden: state.showHidden,
      );
      if (!ref.mounted || _loadGeneration[id] != generation) return;

      final current = state.pane(id);
      final available = entries.map((entry) => entry.path).toSet();
      _updatePane(
        current.copyWith(
          entries: entries,
          isLoading: false,
          error: null,
          selectedPaths: current.selectedPaths.intersection(available),
        ),
      );
    } catch (error) {
      if (!ref.mounted || _loadGeneration[id] != generation) return;
      _updatePane(
        state
            .pane(id)
            .copyWith(
              entries: const <FileEntry>[],
              isLoading: false,
              error: _friendlyError(error),
              selectedPaths: const <String>{},
            ),
      );
    }
  }

  void _updatePane(PaneState pane) {
    state = state.withPane(pane);
  }

  String _friendlyError(Object error) {
    if (error is FileSystemException) {
      final code = error.osError?.errorCode;
      if (code == 13) {
        return 'Permission denied. Grant storage access and try again.';
      }
      if (code == 2 || code == 20) return 'This folder no longer exists.';
      return error.message.isEmpty
          ? 'Could not open this folder.'
          : error.message;
    }
    return error.toString();
  }
}
