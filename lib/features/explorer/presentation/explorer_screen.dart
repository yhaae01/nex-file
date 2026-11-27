import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/models/operation_types.dart';
import '../../../core/platform/native_file_channel.dart';
import '../../../core/storage/storage_access_service.dart';
import '../../operations/application/operation_controller.dart';
import '../../operations/domain/archive_service.dart';
import '../../operations/domain/file_operation.dart';
import '../../operations/presentation/operation_dialogs.dart';
import '../application/explorer_controller.dart';
import '../application/explorer_state.dart';
import '../domain/entities/file_entry.dart';
import '../domain/entities/quick_location.dart';
import 'widgets/operation_progress_bar.dart';
import 'widgets/pane_transfer_bar.dart';
import 'widgets/pane_view.dart';
import 'widgets/selection_toolbar.dart';

final FutureProvider<List<QuickLocation>> quickLocationsProvider =
    FutureProvider<List<QuickLocation>>(
      (ref) => ref.watch(fileSystemRepositoryProvider).quickLocations(),
    );

enum _MenuAction { selectAll, newFolder, sort, toggleHidden, storageSettings }

class ExplorerScreen extends ConsumerStatefulWidget {
  const ExplorerScreen({super.key});

  @override
  ConsumerState<ExplorerScreen> createState() => _ExplorerScreenState();
}

class _ExplorerScreenState extends ConsumerState<ExplorerScreen> {
  bool _searchOpen = false;
  final TextEditingController _search = TextEditingController();
  final NativeFileChannel _native = const NativeFileChannel();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(explorerControllerProvider.notifier).initialize();
      }
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(explorerControllerProvider);
    final controller = ref.read(explorerControllerProvider.notifier);
    final active = state.active;
    final selected = active.selectedEntries;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final explorer = ref.read(explorerControllerProvider);
        final controller = ref.read(explorerControllerProvider.notifier);
        if (explorer.active.isSelectionMode) {
          controller.clearSelection(explorer.activePane);
          return;
        }
        final parent = p.dirname(explorer.active.directory);
        if (parent != explorer.active.directory) {
          await controller.goUp(explorer.activePane);
          return;
        }
        if (explorer.isSplit) {
          controller.toggleViewMode();
          return;
        }
        await SystemNavigator.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'Super File Explorer',
            overflow: TextOverflow.ellipsis,
          ),
          actions: <Widget>[
            IconButton(
              tooltip: state.isSplit ? 'Single pane' : 'Split pane',
              onPressed: controller.toggleViewMode,
              icon: Icon(
                state.isSplit
                    ? Icons.view_agenda_outlined
                    : Icons.vertical_split_rounded,
              ),
            ),
            IconButton(
              tooltip: _searchOpen ? 'Close search' : 'Search this folder',
              onPressed: _toggleSearch,
              icon: Icon(_searchOpen ? Icons.search_off_rounded : Icons.search),
            ),
            IconButton(
              tooltip: 'Switch location',
              onPressed: _showLocations,
              icon: const Icon(Icons.storage_rounded),
            ),
            PopupMenuButton<_MenuAction>(
              tooltip: 'More',
              onSelected: _handleMenu,
              itemBuilder: (context) => <PopupMenuEntry<_MenuAction>>[
                const PopupMenuItem<_MenuAction>(
                  value: _MenuAction.selectAll,
                  child: _MenuRow(
                    icon: Icons.select_all_rounded,
                    label: 'Select all',
                  ),
                ),
                const PopupMenuItem<_MenuAction>(
                  value: _MenuAction.newFolder,
                  child: _MenuRow(
                    icon: Icons.create_new_folder_outlined,
                    label: 'New folder',
                  ),
                ),
                const PopupMenuItem<_MenuAction>(
                  value: _MenuAction.sort,
                  child: _MenuRow(
                    icon: Icons.sort_rounded,
                    label: 'Sort options',
                  ),
                ),
                CheckedPopupMenuItem<_MenuAction>(
                  value: _MenuAction.toggleHidden,
                  checked: state.showHidden,
                  child: const Text('Show hidden files'),
                ),
                const PopupMenuItem<_MenuAction>(
                  value: _MenuAction.storageSettings,
                  child: _MenuRow(
                    icon: Icons.admin_panel_settings_outlined,
                    label: 'Storage access',
                  ),
                ),
              ],
            ),
          ],
        ),
        body: Column(
          children: <Widget>[
            if (_searchOpen) _searchField(state.activePane),
            const OperationProgressBar(),
            if (active.isSelectionMode)
              SelectionToolbar(
                count: active.selectedPaths.length,
                copyLabel: state.isSplit
                    ? 'Copy → ${_paneLetter(state.activePane.other)}'
                    : 'Copy',
                moveLabel: state.isSplit
                    ? 'Move → ${_paneLetter(state.activePane.other)}'
                    : 'Move',
                canRename: selected.length == 1,
                canExtract:
                    selected.length == 1 &&
                    (selected.first.isZip || selected.first.isRar),
                canShare:
                    selected.isNotEmpty &&
                    selected.every((entry) => !entry.isDirectory),
                onClear: () => controller.clearSelection(active.id),
                onCopy: () => _transfer(move: false, useOtherPane: true),
                onMove: () => _transfer(move: true, useOtherPane: true),
                onDelete: _deleteSelected,
                onRename: _renameSelected,
                onCompress: _compressSelected,
                onExtract: _extractSelected,
                onShare: _shareSelected,
                onMore: _showMoreActions,
              ),
            Expanded(child: _buildPanes(state)),
          ],
        ),
      ),
    );
  }

  Widget _searchField(PaneId paneId) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        child: TextField(
          controller: _search,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Filter items in this folder',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: IconButton(
              tooltip: 'Clear',
              icon: const Icon(Icons.close_rounded),
              onPressed: () {
                _search.clear();
                ref
                    .read(explorerControllerProvider.notifier)
                    .setFilter(paneId, '');
              },
            ),
          ),
          onChanged: (value) => ref
              .read(explorerControllerProvider.notifier)
              .setFilter(paneId, value),
        ),
      ),
    );
  }

  Widget _buildPanes(ExplorerState state) {
    if (!state.isSplit) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: BrowserPane(paneId: state.activePane, onOpenFile: _openFile),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final orientation = MediaQuery.orientationOf(context);
        final sideBySide =
            constraints.maxWidth >= 720 ||
            (orientation == Orientation.landscape &&
                constraints.maxWidth >= 560);
        final active = state.active;

        final first = BrowserPane(paneId: PaneId.first, onOpenFile: _openFile);
        final second = BrowserPane(
          paneId: PaneId.second,
          onOpenFile: _openFile,
        );
        final transfer = PaneTransferBar(
          axis: sideBySide ? Axis.vertical : Axis.horizontal,
          enabled: active.isSelectionMode,
          sourceLabel: 'Pane ${_paneLetter(active.id)}',
          targetLabel: 'Pane ${_paneLetter(active.id.other)}',
          onCopy: () => _transfer(move: false, useOtherPane: true),
          onMove: () => _transfer(move: true, useOtherPane: true),
        );

        if (sideBySide) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
            child: Row(
              children: <Widget>[
                Expanded(child: first),
                transfer,
                Expanded(child: second),
              ],
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
          child: Column(
            children: <Widget>[
              Expanded(child: first),
              transfer,
              Expanded(child: second),
            ],
          ),
        );
      },
    );
  }

  void _toggleSearch() {
    final controller = ref.read(explorerControllerProvider.notifier);
    setState(() {
      _searchOpen = !_searchOpen;
    });
    if (!_searchOpen) {
      _search.clear();
      controller.setFilter(ref.read(explorerControllerProvider).activePane, '');
    }
  }

  void _handleMenu(_MenuAction action) {
    final controller = ref.read(explorerControllerProvider.notifier);
    final state = ref.read(explorerControllerProvider);
    switch (action) {
      case _MenuAction.selectAll:
        controller.selectAll(state.activePane);
      case _MenuAction.newFolder:
        _createFolder();
      case _MenuAction.sort:
        _showSortSheet(state.activePane);
      case _MenuAction.toggleHidden:
        controller.toggleShowHidden();
      case _MenuAction.storageSettings:
        _openStorageSettings();
    }
  }

  Future<void> _createFolder() async {
    final pane = ref.read(explorerControllerProvider).active;
    final name = await showTextInputDialog(
      context,
      title: 'New folder',
      label: 'Folder name',
      actionLabel: 'Create',
    );
    if (name == null || !mounted) return;

    final operations = ref.read(operationControllerProvider.notifier);
    final service = ref.read(fileOperationServiceProvider);
    final result = await operations.run(
      label: 'Creating folder',
      task: (_, _) =>
          service.createFolder(parentDir: pane.directory, name: name),
    );
    if (!mounted) return;
    _showResult(result);
  }

  Future<void> _transfer({
    required bool move,
    bool useOtherPane = false,
  }) async {
    final explorer = ref.read(explorerControllerProvider);
    final active = explorer.active;
    final sources = active.selectedPaths.toList();
    if (sources.isEmpty) return;

    var target = explorer.inactive.directory;
    if (!explorer.isSplit || !useOtherPane) {
      final chosen = await showDestinationDialog(
        context,
        initialPath: target,
        currentPath: active.directory,
        otherPath: explorer.inactive.directory,
        showOther: explorer.isSplit,
        title: move ? 'Move to...' : 'Copy to...',
      );
      if (chosen == null || !mounted) return;
      target = chosen;
    }

    final service = ref.read(fileOperationServiceProvider);
    final conflicts = await service.findConflicts(sources, target);
    if (!mounted) return;

    var policy = ConflictPolicy.keepBoth;
    if (conflicts.isNotEmpty) {
      final chosen = await showConflictDialog(context, conflicts: conflicts);
      if (chosen == null || !mounted) return;
      policy = chosen;
    }

    final operations = ref.read(operationControllerProvider.notifier);
    final paneId = active.id;
    final result = await operations.run(
      label: move
          ? 'Moving ${sources.length} item(s)'
          : 'Copying ${sources.length} item(s)',
      task: (progress, cancelled) => move
          ? service.move(
              sources: sources,
              targetDir: target,
              conflictPolicy: policy,
              onProgress: progress,
              isCancelled: cancelled,
            )
          : service.copy(
              sources: sources,
              targetDir: target,
              conflictPolicy: policy,
              onProgress: progress,
              isCancelled: cancelled,
            ),
    );
    if (!mounted) return;

    _showResult(result);
    if (result.success) {
      ref.read(explorerControllerProvider.notifier).clearSelection(paneId);
    }
  }

  Future<void> _deleteSelected() async {
    final active = ref.read(explorerControllerProvider).active;
    final entries = active.selectedEntries;
    if (entries.isEmpty) return;

    final confirmed = await confirmDelete(context, entries: entries);
    if (!confirmed || !mounted) return;

    final operations = ref.read(operationControllerProvider.notifier);
    final service = ref.read(fileOperationServiceProvider);
    final result = await operations.run(
      label: 'Deleting ${entries.length} item(s)',
      task: (progress, cancelled) => service.delete(
        paths: entries.map((entry) => entry.path).toList(),
        onProgress: progress,
        isCancelled: cancelled,
      ),
    );
    if (!mounted) return;
    _showResult(result);
    if (result.success) {
      ref.read(explorerControllerProvider.notifier).clearSelection(active.id);
    }
  }

  Future<void> _renameSelected() async {
    final active = ref.read(explorerControllerProvider).active;
    if (active.selectedEntries.length != 1) return;
    final entry = active.selectedEntries.first;

    final newName = await showTextInputDialog(
      context,
      title: 'Rename',
      label: 'New name',
      initialValue: entry.name,
      actionLabel: 'Rename',
    );
    if (newName == null || !mounted) return;

    final operations = ref.read(operationControllerProvider.notifier);
    final service = ref.read(fileOperationServiceProvider);
    final result = await operations.run(
      label: 'Renaming ${entry.name}',
      task: (_, _) => service.rename(path: entry.path, newName: newName),
    );
    if (!mounted) return;
    _showResult(result);
    if (result.success) {
      ref.read(explorerControllerProvider.notifier).clearSelection(active.id);
    }
  }

  Future<void> _compressSelected() async {
    final explorer = ref.read(explorerControllerProvider);
    final active = explorer.active;
    final entries = active.selectedEntries;
    if (entries.isEmpty) return;

    final request = await showCompressDialog(
      context,
      entries: entries,
      currentDir: active.directory,
      otherDir: explorer.inactive.directory,
      showOther: explorer.isSplit,
    );
    if (request == null || !mounted) return;

    final operations = ref.read(operationControllerProvider.notifier);
    final service = ref.read(fileOperationServiceProvider);
    final result = await operations.run(
      label: 'Compressing ${entries.length} item(s)',
      task: (progress, cancelled) => service.compress(
        sources: entries.map((entry) => entry.path).toList(),
        destinationDir: request.destinationDir,
        archiveName: request.archiveName,
        onProgress: progress,
        isCancelled: cancelled,
      ),
    );
    if (!mounted) return;
    _showResult(result);
    if (result.success) {
      ref.read(explorerControllerProvider.notifier).clearSelection(active.id);
    }
  }

  Future<void> _extractSelected() async {
    final explorer = ref.read(explorerControllerProvider);
    final active = explorer.active;
    final entries = active.selectedEntries;
    if (entries.length != 1 || !entries.first.isArchive) return;
    final archive = entries.first;

    final request = await showExtractDialog(
      context,
      archive: archive,
      currentDir: active.directory,
      otherDir: explorer.inactive.directory,
      showOther: explorer.isSplit,
    );
    if (request == null || !mounted) return;

    final operations = ref.read(operationControllerProvider.notifier);
    final service = ref.read(fileOperationServiceProvider);
    final paneId = active.id;
    final result = await operations.run(
      label: 'Extracting ${archive.name}',
      task: (progress, cancelled) => service.extract(
        options: ExtractOptions(
          archivePath: archive.path,
          destinationDir: request.destinationDir,
          password: request.password,
          createSubfolder: request.createSubfolder,
          conflictPolicy: request.conflictPolicy,
        ),
        onProgress: progress,
        isCancelled: cancelled,
      ),
    );
    if (!mounted) return;

    if (!result.success) {
      _showResult(result);
      return;
    }

    ref.read(explorerControllerProvider.notifier).clearSelection(paneId);
    final output = result.affectedPaths.isEmpty
        ? request.destinationDir
        : result.affectedPaths.first;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.message),
        action: SnackBarAction(
          label: 'Open',
          onPressed: () => ref
              .read(explorerControllerProvider.notifier)
              .openDirectory(paneId, output),
        ),
      ),
    );
  }

  Future<void> _shareSelected() async {
    final active = ref.read(explorerControllerProvider).active;
    final entries = active.selectedEntries;
    if (entries.isEmpty) return;

    if (entries.any((entry) => entry.isDirectory)) {
      _snack('Folders cannot be shared directly. Compress the folder first.');
      return;
    }

    try {
      await _native.shareFiles(entries.map((entry) => entry.path).toList());
    } on PlatformException catch (error) {
      if (!mounted) return;
      _snack(error.message ?? 'Could not open the Android share sheet.');
    } on MissingPluginException {
      if (!mounted) return;
      _snack('Sharing is available on Android in this build.');
    } on UnsupportedError {
      if (!mounted) return;
      _snack('Sharing is available on Android in this build.');
    }
  }

  Future<void> _openFile(FileEntry entry) async {
    try {
      await _native.openFile(entry.path);
    } on PlatformException catch (error) {
      if (!mounted) return;
      _snack(
        error.message?.isNotEmpty == true
            ? error.message!
            : 'No installed app can open this file.',
      );
    } on MissingPluginException {
      if (!mounted) return;
      _snack('Opening files is available on Android in this build.');
    } on UnsupportedError {
      if (!mounted) return;
      _snack('Opening files is available on Android in this build.');
    }
  }

  Future<void> _showMoreActions() async {
    final active = ref.read(explorerControllerProvider).active;
    if (!active.isSelectionMode) return;

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.select_all_rounded),
              title: const Text('Select all in this folder'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                ref
                    .read(explorerControllerProvider.notifier)
                    .selectAll(active.id);
              },
            ),
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: const Text('New folder'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _createFolder();
              },
            ),
            ListTile(
              leading: const Icon(Icons.content_copy_rounded),
              title: const Text('Copy to...'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _transfer(move: false);
              },
            ),
            ListTile(
              leading: const Icon(Icons.drive_file_move_rounded),
              title: const Text('Move to...'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _transfer(move: true);
              },
            ),
            ListTile(
              leading: Icon(
                Icons.delete_outline_rounded,
                color: Theme.of(sheetContext).colorScheme.error,
              ),
              title: Text(
                'Delete',
                style: TextStyle(
                  color: Theme.of(sheetContext).colorScheme.error,
                ),
              ),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _deleteSelected();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showLocations() async {
    final paneId = ref.read(explorerControllerProvider).activePane;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (_) => const _LocationsSheet(),
    );
    if (chosen == null || !mounted) return;
    await ref
        .read(explorerControllerProvider.notifier)
        .openDirectory(paneId, chosen);
  }

  Future<void> _showSortSheet(PaneId paneId) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => _SortSheet(paneId: paneId),
    );
  }

  Future<void> _openStorageSettings() async {
    if (!Platform.isAndroid) {
      _snack('Storage permissions are Android-specific.');
      return;
    }
    await const StorageAccessService().openSettings();
  }

  void _showResult(OperationResult result) {
    if (!mounted) return;
    final scheme = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.message,
          style: result.success
              ? null
              : TextStyle(color: scheme.onErrorContainer),
        ),
        backgroundColor: result.success ? null : scheme.errorContainer,
      ),
    );
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  String _paneLetter(PaneId id) => id == PaneId.first ? 'A' : 'B';
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(icon, size: 20),
        const SizedBox(width: 12),
        Text(label),
      ],
    );
  }
}

class _LocationsSheet extends ConsumerWidget {
  const _LocationsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locations = ref.watch(quickLocationsProvider);
    final theme = Theme.of(context);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.62,
        ),
        child: locations.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(48),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (error, _) => Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Could not discover storage: $error'),
          ),
          data: (items) {
            return ListView(
              shrinkWrap: true,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    'Switch location',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (items.isEmpty)
                  const ListTile(
                    leading: Icon(Icons.info_outline),
                    title: Text('No storage locations found.'),
                  ),
                for (final location in items)
                  ListTile(
                    leading: Icon(
                      location.isSdCard
                          ? Icons.sd_card_outlined
                          : _locationIcon(location),
                    ),
                    title: Text(location.name),
                    subtitle: Text(
                      location.path,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => Navigator.of(context).pop(location.path),
                  ),
                const SizedBox(height: 8),
              ],
            );
          },
        ),
      ),
    );
  }

  IconData _locationIcon(QuickLocation location) {
    return switch (location.name) {
      'Download' => Icons.download_rounded,
      'Documents' => Icons.description_outlined,
      'Pictures' => Icons.photo_library_outlined,
      'DCIM' => Icons.photo_camera_outlined,
      'Music' => Icons.library_music_outlined,
      'Movies' => Icons.movie_outlined,
      'Desktop' => Icons.desktop_windows_outlined,
      'Internal storage' => Icons.phone_android_rounded,
      _ => Icons.folder_rounded,
    };
  }
}

class _SortSheet extends ConsumerWidget {
  const _SortSheet({required this.paneId});

  final PaneId paneId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pane = ref.watch(explorerControllerProvider).pane(paneId);
    final controller = ref.read(explorerControllerProvider.notifier);
    final theme = Theme.of(context);

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Sort Pane ${paneId == PaneId.first ? 'A' : 'B'}',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          for (final field in FileSortField.values)
            ListTile(
              leading: Icon(switch (field) {
                FileSortField.name => Icons.sort_by_alpha_rounded,
                FileSortField.size => Icons.data_usage_rounded,
                FileSortField.modified => Icons.schedule_rounded,
                FileSortField.type => Icons.category_outlined,
              }),
              title: Text(switch (field) {
                FileSortField.name => 'Name',
                FileSortField.size => 'Size',
                FileSortField.modified => 'Date modified',
                FileSortField.type => 'Type',
              }),
              trailing: pane.sortField == field
                  ? Icon(Icons.check_rounded, color: theme.colorScheme.primary)
                  : null,
              onTap: () => controller.setSortField(paneId, field),
            ),
          SwitchListTile(
            secondary: Icon(
              pane.sortAscending
                  ? Icons.arrow_upward_rounded
                  : Icons.arrow_downward_rounded,
            ),
            title: const Text('Ascending'),
            subtitle: const Text('Folders are always listed first.'),
            value: pane.sortAscending,
            onChanged: (value) => controller.setSortDirection(paneId, value),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
