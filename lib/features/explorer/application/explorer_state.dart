import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../domain/entities/file_entry.dart';

enum PaneId { first, second }

extension PaneIdX on PaneId {
  PaneId get other => this == PaneId.first ? PaneId.second : PaneId.first;
}

enum ExplorerViewMode { single, split }

enum PaneLayout { list, grid }

enum FileSortField { name, size, modified, type }

/// An immutable snapshot of one browser pane.
@immutable
class PaneState {
  const PaneState({
    required this.id,
    required this.directory,
    this.entries = const <FileEntry>[],
    this.selectedPaths = const <String>{},
    this.sortField = FileSortField.name,
    this.sortAscending = true,
    this.layout = PaneLayout.list,
    this.isLoading = false,
    this.hasLoaded = false,
    this.showingStoragePicker = false,
    this.error,
    this.filter = '',
    this.history = const <String>[],
    this.historyIndex = 0,
  });

  factory PaneState.initial(PaneId id, String directory) {
    return PaneState(
      id: id,
      directory: directory,
      history: <String>[directory],
    );
  }

  final PaneId id;
  final String directory;
  final List<FileEntry> entries;
  final Set<String> selectedPaths;
  final FileSortField sortField;
  final bool sortAscending;
  final PaneLayout layout;
  final bool isLoading;
  final bool hasLoaded;

  /// When true the pane shows the Home / Storage picker instead of a folder.
  final bool showingStoragePicker;
  final String? error;
  final String filter;
  final List<String> history;
  final int historyIndex;

  bool get isSelectionMode => selectedPaths.isNotEmpty;

  bool get canGoBack => historyIndex > 0;

  bool get canGoForward => historyIndex < history.length - 1;

  List<FileEntry> get visibleEntries {
    Iterable<FileEntry> items = entries;
    if (filter.trim().isNotEmpty) {
      final query = filter.trim().toLowerCase();
      items = items.where((entry) => entry.name.toLowerCase().contains(query));
    }
    final sorted = items.toList()..sort(_compare);
    return sorted;
  }

  List<FileEntry> get selectedEntries {
    return entries
        .where((entry) => selectedPaths.contains(entry.path))
        .toList();
  }

  int _compare(FileEntry a, FileEntry b) {
    if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;

    var result = switch (sortField) {
      FileSortField.name => a.name.toLowerCase().compareTo(
        b.name.toLowerCase(),
      ),
      FileSortField.size => a.size.compareTo(b.size),
      FileSortField.modified => a.modified.compareTo(b.modified),
      FileSortField.type => a.extension.compareTo(b.extension),
    };
    if (result == 0) {
      result = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    }
    return sortAscending ? result : -result;
  }

  PaneState copyWith({
    String? directory,
    List<FileEntry>? entries,
    Set<String>? selectedPaths,
    FileSortField? sortField,
    bool? sortAscending,
    PaneLayout? layout,
    bool? isLoading,
    bool? hasLoaded,
    bool? showingStoragePicker,
    Object? error = _unset,
    String? filter,
    List<String>? history,
    int? historyIndex,
  }) {
    return PaneState(
      id: id,
      directory: directory ?? this.directory,
      entries: entries ?? this.entries,
      selectedPaths: selectedPaths ?? this.selectedPaths,
      sortField: sortField ?? this.sortField,
      sortAscending: sortAscending ?? this.sortAscending,
      layout: layout ?? this.layout,
      isLoading: isLoading ?? this.isLoading,
      hasLoaded: hasLoaded ?? this.hasLoaded,
      showingStoragePicker: showingStoragePicker ?? this.showingStoragePicker,
      error: identical(error, _unset) ? this.error : error as String?,
      filter: filter ?? this.filter,
      history: history ?? this.history,
      historyIndex: historyIndex ?? this.historyIndex,
    );
  }

  PaneState toggleSelected(String path) {
    final next = <String>{...selectedPaths};
    if (!next.remove(path)) next.add(path);
    return copyWith(selectedPaths: next);
  }

  PaneState selectOnly(String path) {
    return copyWith(selectedPaths: <String>{path});
  }

  PaneState selectAllVisible() {
    return copyWith(
      selectedPaths: visibleEntries.map((entry) => entry.path).toSet(),
    );
  }

  String get displayName {
    if (directory == '/' || directory.isEmpty) return '/';
    return p.basename(directory);
  }
}

const Object _unset = Object();

@immutable
class ExplorerState {
  const ExplorerState({
    required this.viewMode,
    required this.activePane,
    required this.panes,
    this.showHidden = false,
  });

  final ExplorerViewMode viewMode;
  final PaneId activePane;
  final Map<PaneId, PaneState> panes;
  final bool showHidden;

  PaneState pane(PaneId id) => panes[id]!;

  PaneState get active => pane(activePane);

  PaneState get inactive => pane(activePane.other);

  bool get isSplit => viewMode == ExplorerViewMode.split;

  ExplorerState copyWith({
    ExplorerViewMode? viewMode,
    PaneId? activePane,
    Map<PaneId, PaneState>? panes,
    bool? showHidden,
  }) {
    return ExplorerState(
      viewMode: viewMode ?? this.viewMode,
      activePane: activePane ?? this.activePane,
      panes: panes ?? this.panes,
      showHidden: showHidden ?? this.showHidden,
    );
  }

  ExplorerState withPane(PaneState pane) {
    return copyWith(panes: <PaneId, PaneState>{...panes, pane.id: pane});
  }
}
