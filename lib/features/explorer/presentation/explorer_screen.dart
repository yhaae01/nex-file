import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/models/operation_types.dart';
import '../../../core/platform/native_file_channel.dart';
import '../../../core/storage/storage_access_service.dart';
import '../../operations/application/operation_controller.dart';
import '../../operations/application/operation_queue_controller.dart';
import '../../operations/domain/file_operation.dart';
import '../../operations/domain/operation_job.dart';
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

enum _MenuAction {
  selectAll,
  newFolder,
  sort,
  toggleHidden,
  locations,
  storageSettings,
}

class ExplorerScreen extends ConsumerStatefulWidget {
  const ExplorerScreen({super.key, this.initialPath});

  final String? initialPath;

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
        if (widget.initialPath != null && widget.initialPath!.isNotEmpty) {
          ref
              .read(explorerControllerProvider.notifier)
              .openDirectory(PaneId.first, widget.initialPath!);
        } else {
          ref.read(explorerControllerProvider.notifier).initialize();
        }
        ref.read(operationQueueProvider.notifier).restore();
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
    final queue = ref.watch(operationQueueProvider);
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
        if (explorer.active.showingStoragePicker) {
          await controller.hideStoragePicker(explorer.activePane);
          return;
        }
        final parent = p.dirname(explorer.active.directory);
        if (parent != explorer.active.directory) {
          if (widget.initialPath != null &&
              p.equals(widget.initialPath!, explorer.active.directory)) {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
              return;
            }
          }
          await controller.goUp(explorer.activePane);
          return;
        }
        if (explorer.isSplit) {
          controller.toggleViewMode();
          return;
        }
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
          return;
        }
        await SystemNavigator.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: Navigator.of(context).canPop()
              ? IconButton(
                  icon: const Icon(Icons.arrow_back_rounded),
                  tooltip: 'Kembali ke Dashboard',
                  onPressed: () => Navigator.of(context).pop(),
                )
              : null,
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
              tooltip: 'Operation queue',
              onPressed: _showQueue,
              icon: Badge.count(
                count: queue.attentionCount,
                isLabelVisible: queue.attentionCount > 0,
                child: const Icon(Icons.format_list_bulleted_rounded),
              ),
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
                const PopupMenuItem<_MenuAction>(
                  value: _MenuAction.locations,
                  child: _MenuRow(
                    icon: Icons.storage_rounded,
                    label: 'Switch location',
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
            if (queue.resumableCount > 0 && !queue.processing)
              _QueueBanner(
                count: queue.resumableCount,
                onResume: () =>
                    ref.read(operationQueueProvider.notifier).resumeAll(),
                onView: _showQueue,
              ),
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
      case _MenuAction.locations:
        _showLocations();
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

    final queue = ref.read(operationQueueProvider.notifier);
    final paneId = active.id;
    final result = move
        ? await queue.enqueueMove(
            sources: sources,
            targetDir: target,
            conflictPolicy: policy,
          )
        : await queue.enqueueCopy(
            sources: sources,
            targetDir: target,
            conflictPolicy: policy,
          );
    if (!mounted) return;

    _showResult(result);
    if (result.success) {
      _clearSelectionIfUnchanged(paneId, sources);
    }
  }

  Future<void> _deleteSelected() async {
    final active = ref.read(explorerControllerProvider).active;
    final entries = active.selectedEntries;
    if (entries.isEmpty) return;

    final confirmed = await confirmDelete(context, entries: entries);
    if (!confirmed || !mounted) return;

    final paths = entries.map((entry) => entry.path).toList();
    final queue = ref.read(operationQueueProvider.notifier);
    final result = await queue.enqueueDelete(paths: paths);
    if (!mounted) return;
    _showResult(result);
    if (result.success) {
      _clearSelectionIfUnchanged(active.id, paths);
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

    final sources = entries.map((entry) => entry.path).toList();
    final queue = ref.read(operationQueueProvider.notifier);
    final result = await queue.enqueueCompress(
      sources: sources,
      destinationDir: request.destinationDir,
      archiveName: request.archiveName,
    );
    if (!mounted) return;
    _showResult(result);
    if (result.success) {
      _clearSelectionIfUnchanged(active.id, sources);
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

    final queue = ref.read(operationQueueProvider.notifier);
    final paneId = active.id;
    final result = await queue.enqueueExtract(
      archivePath: archive.path,
      destinationDir: request.destinationDir,
      password: request.password,
      createSubfolder: request.createSubfolder,
      conflictPolicy: request.conflictPolicy,
    );
    if (!mounted) return;

    if (!result.success) {
      _showResult(result);
      return;
    }

    _clearSelectionIfUnchanged(paneId, <String>[archive.path]);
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
    final lower = entry.path.toLowerCase();
    final isApk = lower.endsWith('.apk') ||
        lower.endsWith('.xapk') ||
        lower.endsWith('.apkm');

    try {
      if (isApk) {
        await _native.installPackage(entry.path);
      } else {
        await _native.openFile(entry.path);
      }
    } on PlatformException catch (error) {
      if (!mounted) return;
      if (error.code == 'INSTALL_PERMISSION_REQUIRED') {
        _showInstallPermissionDialog();
      } else {
        _snack(
          error.message?.isNotEmpty == true
              ? error.message!
              : 'Tidak ada aplikasi yang dapat membuka file ini.',
        );
      }
    } on MissingPluginException {
      if (!mounted) return;
      _snack('Fitur ini hanya tersedia di Android.');
    } on UnsupportedError {
      if (!mounted) return;
      _snack('Fitur ini hanya tersedia di Android.');
    } catch (e) {
      if (!mounted) return;
      _snack('Gagal membuka file: $e');
    }
  }

  void _showInstallPermissionDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.security_rounded, size: 36, color: Colors.orange),
        title: const Text('Izin Instalasi Diperlukan'),
        content: const Text(
          'Untuk menginstal file APK/XAPK, aktifkan izin "Install unknown apps" / "Instal aplikasi tidak dikenal" untuk Nex File pada pengaturan sistem yang telah dibuka.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _native.openInstallSettings();
            },
            child: const Text('Buka Pengaturan'),
          ),
        ],
      ),
    );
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

  Future<void> _showQueue() {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => const _OperationQueueSheet(),
    );
  }

  Future<void> _showLocations() async {
    final paneId = ref.read(explorerControllerProvider).activePane;
    final chosen = await showModalBottomSheet<_LocationSelection>(
      context: context,
      showDragHandle: true,
      builder: (_) => const _LocationsSheet(),
    );
    if (chosen == null || !mounted) return;
    final controller = ref.read(explorerControllerProvider.notifier);
    if (chosen.showHomeStorage) {
      controller.showStoragePicker(paneId);
      return;
    }
    await controller.openDirectory(paneId, chosen.path!);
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

  void _clearSelectionIfUnchanged(PaneId paneId, Iterable<String> submitted) {
    final pane = ref.read(explorerControllerProvider).panes[paneId];
    if (pane == null) return;
    final expected = submitted.toSet();
    if (pane.selectedPaths.length == expected.length &&
        pane.selectedPaths.containsAll(expected)) {
      ref.read(explorerControllerProvider.notifier).clearSelection(paneId);
    }
  }

  void _showResult(OperationResult result) {
    if (!mounted) return;
    final scheme = Theme.of(context).colorScheme;

    if (result.cancelled) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${result.message} Progress was saved in the queue.'),
          action: SnackBarAction(label: 'Queue', onPressed: _showQueue),
        ),
      );
      return;
    }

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

/// Result of the Switch location sheet: either a folder to open or a request
/// to show the Home / Storage picker inside the active pane.
class _LocationSelection {
  const _LocationSelection.path(this.path) : showHomeStorage = false;
  const _LocationSelection.homeStorage()
    : path = null,
      showHomeStorage = true;

  final String? path;
  final bool showHomeStorage;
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
        child: ListView(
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
            ListTile(
              leading: const Icon(Icons.home_rounded),
              title: const Text('Home / Storage'),
              subtitle: const Text(
                'Internal or external storage',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => Navigator.of(
                context,
              ).pop(const _LocationSelection.homeStorage()),
            ),
            const Divider(height: 1),
            ...locations.when(
              loading: () => const <Widget>[
                Padding(
                  padding: EdgeInsets.all(48),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ],
              error: (error, _) => <Widget>[
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Could not discover storage: $error'),
                ),
              ],
              data: (items) => <Widget>[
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
                    onTap: () => Navigator.of(
                      context,
                    ).pop(_LocationSelection.path(location.path)),
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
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

class _QueueBanner extends StatelessWidget {
  const _QueueBanner({
    required this.count,
    required this.onResume,
    required this.onView,
  });

  final int count;
  final VoidCallback onResume;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Material(
      color: scheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
        child: Row(
          children: <Widget>[
            Icon(
              Icons.restore_rounded,
              size: 20,
              color: scheme.onTertiaryContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '$count operation(s) can be resumed.',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onTertiaryContainer,
                ),
              ),
            ),
            TextButton(onPressed: onView, child: const Text('View')),
            FilledButton.tonal(
              onPressed: onResume,
              child: const Text('Resume'),
            ),
          ],
        ),
      ),
    );
  }
}

class _OperationQueueSheet extends ConsumerWidget {
  const _OperationQueueSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(operationQueueProvider);
    final controller = ref.read(operationQueueProvider.notifier);
    final theme = Theme.of(context);
    final hasFinished = queue.jobs.any(
      (job) => job.status == OperationJobStatus.completed,
    );

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 6),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Operation queue',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          queue.jobs.isEmpty
                              ? 'No saved operations'
                              : '${queue.jobs.length} operation(s)',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (queue.resumableCount > 0)
                    TextButton(
                      onPressed: controller.resumeAll,
                      child: const Text('Resume all'),
                    ),
                  if (hasFinished)
                    IconButton(
                      tooltip: 'Clear finished',
                      onPressed: controller.clearFinished,
                      icon: const Icon(Icons.cleaning_services_outlined),
                    ),
                ],
              ),
            ),
            if (!queue.restored) const LinearProgressIndicator(minHeight: 2),
            const Divider(height: 1),
            Expanded(
              child: queue.jobs.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              Icons.playlist_add_check_circle_outlined,
                              size: 42,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              queue.restored
                                  ? 'Queued copy, move, and archive operations '
                                        'will appear here.'
                                  : 'Loading queue...',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      itemCount: queue.jobs.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final job = queue.jobs[index];
                        return _QueueJobTile(
                          job: job,
                          onResume: job.canResume
                              ? () {
                                  controller.resumeJob(job.id);
                                }
                              : null,
                          onRemove: job.isActive
                              ? null
                              : () async {
                                  final removed = await controller.removeJob(
                                    job.id,
                                  );
                                  if (!context.mounted) return;
                                  if (!removed) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'This operation is still running.',
                                        ),
                                      ),
                                    );
                                  }
                                },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QueueJobTile extends StatelessWidget {
  const _QueueJobTile({
    required this.job,
    required this.onResume,
    required this.onRemove,
  });

  final OperationJob job;
  final VoidCallback? onResume;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final statusColor = switch (job.status) {
      OperationJobStatus.completed => scheme.primary,
      OperationJobStatus.failed => scheme.error,
      OperationJobStatus.paused => scheme.tertiary,
      OperationJobStatus.running => scheme.primary,
      OperationJobStatus.pending => scheme.onSurfaceVariant,
    };
    final percent = job.fraction == null
        ? ''
        : ' ${(job.fraction! * 100).round()}%';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(_jobIcon(job.kind), color: statusColor, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      job.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_jobStatusLabel(job.status)}$percent • ${job.detail}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: statusColor,
                      ),
                    ),
                    if (job.error != null &&
                        job.error!.isNotEmpty &&
                        job.error != job.detail) ...<Widget>[
                      const SizedBox(height: 3),
                      Text(
                        job.error!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (onResume != null)
                IconButton(
                  tooltip: 'Resume',
                  onPressed: onResume,
                  icon: const Icon(Icons.play_arrow_rounded),
                ),
              if (onRemove != null)
                IconButton(
                  tooltip: 'Remove from queue',
                  onPressed: onRemove,
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
            ],
          ),
          if (job.status == OperationJobStatus.running || job.fraction != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(50, 6, 12, 0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: job.fraction,
                  minHeight: 4,
                  color: statusColor,
                  backgroundColor: statusColor.withValues(alpha: 0.15),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String _jobStatusLabel(OperationJobStatus status) {
  return switch (status) {
    OperationJobStatus.pending => 'Queued',
    OperationJobStatus.running => 'Running',
    OperationJobStatus.paused => 'Paused',
    OperationJobStatus.completed => 'Completed',
    OperationJobStatus.failed => 'Failed',
  };
}

IconData _jobIcon(OperationJobKind kind) {
  return switch (kind) {
    OperationJobKind.copy => Icons.content_copy_rounded,
    OperationJobKind.move => Icons.drive_file_move_rounded,
    OperationJobKind.delete => Icons.delete_outline_rounded,
    OperationJobKind.compress => Icons.folder_zip_outlined,
    OperationJobKind.extract => Icons.unarchive_outlined,
  };
}
