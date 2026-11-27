import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../../core/utils/formatters.dart';
import '../../application/explorer_controller.dart';
import '../../application/explorer_state.dart';
import '../../domain/entities/file_entry.dart';

/// One independently navigable pane. In split mode two instances are mounted;
/// in single mode only the active pane is shown.
class BrowserPane extends ConsumerWidget {
  const BrowserPane({
    required this.paneId,
    required this.onOpenFile,
    super.key,
  });

  final PaneId paneId;
  final ValueChanged<FileEntry> onOpenFile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final explorer = ref.watch(explorerControllerProvider);
    final pane = explorer.pane(paneId);
    final isActive = explorer.activePane == paneId;
    final controller = ref.read(explorerControllerProvider.notifier);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isActive
              ? scheme.primary
              : scheme.outlineVariant.withValues(alpha: 0.7),
          width: isActive ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: <Widget>[
            _PaneHeader(
              pane: pane,
              isActive: isActive,
              onBack: pane.canGoBack ? () => controller.goBack(paneId) : null,
              onForward: pane.canGoForward
                  ? () => controller.goForward(paneId)
                  : null,
              onUp: () => controller.goUp(paneId),
              onRefresh: () => controller.refreshPane(paneId),
              onToggleLayout: () => controller.toggleLayout(paneId),
              onNavigate: (path) => controller.openDirectory(paneId, path),
            ),
            if (pane.isLoading && pane.entries.isNotEmpty)
              LinearProgressIndicator(
                minHeight: 2,
                color: scheme.primary,
                backgroundColor: scheme.surfaceContainerHighest,
              )
            else
              Divider(height: 1, color: scheme.outlineVariant),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => controller.setActivePane(paneId),
                child: _buildBody(context, ref, pane, controller),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    WidgetRef ref,
    PaneState pane,
    ExplorerController controller,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (pane.isLoading && pane.entries.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (pane.error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.folder_off_outlined, size: 42, color: scheme.error),
              const SizedBox(height: 12),
              Text(
                pane.error!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: () => controller.refreshPane(pane.id),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final entries = pane.visibleEntries;
    if (entries.isEmpty) {
      final filtering = pane.filter.trim().isNotEmpty;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                filtering
                    ? Icons.search_off_rounded
                    : Icons.folder_open_rounded,
                size: 42,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(height: 10),
              Text(
                filtering
                    ? 'No matches in this folder'
                    : 'This folder is empty',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (filtering) ...<Widget>[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => controller.setFilter(pane.id, ''),
                  child: const Text('Clear search'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final body = pane.layout == PaneLayout.list
        ? ListView.builder(
            key: PageStorageKey<String>('${pane.id}-${pane.directory}-list'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final entry = entries[index];
              final selected = pane.selectedPaths.contains(entry.path);
              return ListTile(
                dense: true,
                selected: selected,
                selectedTileColor: scheme.primaryContainer.withValues(
                  alpha: 0.45,
                ),
                leading: _FileTypeIcon(entry: entry),
                title: Text(
                  entry.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  entry.isDirectory
                      ? 'Folder'
                      : '${formatBytes(entry.size)} • ${formatFileDate(entry.modified)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                trailing: pane.isSelectionMode
                    ? Icon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        color: selected ? scheme.primary : scheme.outline,
                        size: 20,
                      )
                    : (entry.isDirectory
                          ? Icon(
                              Icons.chevron_right_rounded,
                              color: scheme.onSurfaceVariant,
                            )
                          : null),
                onTap: () => _handleTap(ref, pane, entry),
                onLongPress: () {
                  controller.selectOnly(paneId, entry.path);
                },
              );
            },
          )
        : GridView.builder(
            key: PageStorageKey<String>('${pane.id}-${pane.directory}-grid'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(8),
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 124,
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
              childAspectRatio: 0.88,
            ),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final entry = entries[index];
              final selected = pane.selectedPaths.contains(entry.path);
              return _GridEntry(
                entry: entry,
                selected: selected,
                selectionMode: pane.isSelectionMode,
                onTap: () => _handleTap(ref, pane, entry),
                onLongPress: () => controller.selectOnly(paneId, entry.path),
              );
            },
          );

    return RefreshIndicator(
      onRefresh: () => controller.refreshPane(pane.id),
      child: body,
    );
  }

  void _handleTap(WidgetRef ref, PaneState pane, FileEntry entry) {
    final controller = ref.read(explorerControllerProvider.notifier);
    if (pane.isSelectionMode) {
      controller.toggleSelection(paneId, entry.path);
      return;
    }

    controller.setActivePane(paneId);
    if (entry.isDirectory) {
      controller.openDirectory(paneId, entry.path);
    } else {
      onOpenFile(entry);
    }
  }
}

class _PaneHeader extends StatelessWidget {
  const _PaneHeader({
    required this.pane,
    required this.isActive,
    required this.onBack,
    required this.onForward,
    required this.onUp,
    required this.onRefresh,
    required this.onToggleLayout,
    required this.onNavigate,
  });

  final PaneState pane;
  final bool isActive;
  final VoidCallback? onBack;
  final VoidCallback? onForward;
  final VoidCallback onUp;
  final VoidCallback onRefresh;
  final VoidCallback onToggleLayout;
  final ValueChanged<String> onNavigate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Material(
      color: isActive ? scheme.primary.withValues(alpha: 0.08) : scheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(5, 4, 2, 4),
        child: Row(
          children: <Widget>[
            Tooltip(
              message: isActive ? 'Active pane' : 'Tap to activate',
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: isActive
                      ? scheme.primary
                      : scheme.surfaceContainerHighest,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  pane.id == PaneId.first ? 'A' : 'B',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: isActive
                        ? scheme.onPrimary
                        : scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            _CompactIconButton(
              icon: Icons.arrow_back_ios_new_rounded,
              tooltip: 'Back',
              onPressed: onBack,
            ),
            _CompactIconButton(
              icon: Icons.arrow_upward_rounded,
              tooltip: 'Up one level',
              onPressed: onUp,
            ),
            _CompactIconButton(
              icon: Icons.arrow_forward_ios_rounded,
              tooltip: 'Forward',
              onPressed: onForward,
            ),
            const SizedBox(width: 2),
            Expanded(
              child: _Breadcrumb(path: pane.directory, onTap: onNavigate),
            ),
            _CompactIconButton(
              icon: Icons.refresh_rounded,
              tooltip: 'Refresh',
              onPressed: onRefresh,
            ),
            _CompactIconButton(
              icon: pane.layout == PaneLayout.list
                  ? Icons.grid_view_rounded
                  : Icons.view_list_rounded,
              tooltip: pane.layout == PaneLayout.list
                  ? 'Grid view'
                  : 'List view',
              onPressed: onToggleLayout,
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactIconButton extends StatelessWidget {
  const _CompactIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 17),
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 30, height: 30),
    );
  }
}

class _Breadcrumb extends StatelessWidget {
  const _Breadcrumb({required this.path, required this.onTap});

  final String path;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final absolute = p.normalize(p.absolute(path));
    final segments = absolute
        .split(p.separator)
        .where((segment) => segment.isNotEmpty)
        .toList();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final children = <Widget>[];

    if (p.isAbsolute(absolute)) {
      children.add(_Crumb(label: '/', onTap: () => onTap('/')));
    }

    var accumulated = '';
    for (var index = 0; index < segments.length; index++) {
      accumulated = '$accumulated${p.separator}${segments[index]}';
      final isLast = index == segments.length - 1;
      final crumbPath = accumulated;
      children.add(
        Icon(
          Icons.chevron_right_rounded,
          size: 14,
          color: scheme.onSurfaceVariant,
        ),
      );
      children.add(
        _Crumb(
          label: segments[index],
          onTap: isLast ? null : () => onTap(crumbPath),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      reverse: true,
      child: Row(children: children),
    );
  }
}

class _Crumb extends StatelessWidget {
  const _Crumb({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: Size.zero,
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        textStyle: theme.textTheme.labelMedium,
        foregroundColor: onTap == null
            ? theme.colorScheme.onSurface
            : theme.colorScheme.onSurfaceVariant,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 170),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: onTap == null
              ? const TextStyle(fontWeight: FontWeight.w700)
              : null,
        ),
      ),
    );
  }
}

class _FileTypeIcon extends StatelessWidget {
  const _FileTypeIcon({required this.entry});

  final FileEntry entry;

  @override
  Widget build(BuildContext context) {
    final color = _colorFor(entry);
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(_iconFor(entry), color: color, size: 22),
    );
  }
}

class _GridEntry extends StatelessWidget {
  const _GridEntry({
    required this.entry,
    required this.selected,
    required this.selectionMode,
    required this.onTap,
    required this.onLongPress,
  });

  final FileEntry entry;
  final bool selected;
  final bool selectionMode;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = _colorFor(entry);

    return Material(
      color: selected
          ? scheme.primaryContainer.withValues(alpha: 0.55)
          : scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Stack(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(_iconFor(entry), size: 34, color: color),
                  const SizedBox(height: 8),
                  Text(
                    entry.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (!entry.isDirectory) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      formatBytes(entry.size),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (selectionMode)
              Positioned(
                top: 4,
                right: 4,
                child: Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 18,
                  color: selected ? scheme.primary : scheme.outline,
                ),
              ),
            if (selected)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: scheme.primary, width: 2),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Color _colorFor(FileEntry entry) {
  if (entry.isDirectory) return const Color(0xFFF59E0B);
  return switch (entry.extension) {
    '.jpg' ||
    '.jpeg' ||
    '.png' ||
    '.gif' ||
    '.webp' ||
    '.heic' ||
    '.bmp' => const Color(0xFF0EA5E9),
    '.mp4' ||
    '.mkv' ||
    '.avi' ||
    '.mov' ||
    '.webm' ||
    '.3gp' => const Color(0xFF8B5CF6),
    '.mp3' ||
    '.flac' ||
    '.wav' ||
    '.ogg' ||
    '.m4a' ||
    '.aac' => const Color(0xFFEC4899),
    '.pdf' => const Color(0xFFDC2626),
    '.zip' ||
    '.rar' ||
    '.7z' ||
    '.tar' ||
    '.gz' ||
    '.cbz' ||
    '.cbr' => const Color(0xFF14B8A6),
    '.apk' => const Color(0xFF22C55E),
    '.doc' || '.docx' || '.odt' || '.rtf' => const Color(0xFF2563EB),
    '.xls' || '.xlsx' || '.csv' => const Color(0xFF16A34A),
    '.ppt' || '.pptx' => const Color(0xFFEA580C),
    _ => const Color(0xFF64748B),
  };
}

IconData _iconFor(FileEntry entry) {
  if (entry.isDirectory) return Icons.folder_rounded;
  return switch (entry.extension) {
    '.jpg' ||
    '.jpeg' ||
    '.png' ||
    '.gif' ||
    '.webp' ||
    '.heic' ||
    '.bmp' => Icons.image_outlined,
    '.mp4' ||
    '.mkv' ||
    '.avi' ||
    '.mov' ||
    '.webm' ||
    '.3gp' => Icons.movie_outlined,
    '.mp3' ||
    '.flac' ||
    '.wav' ||
    '.ogg' ||
    '.m4a' ||
    '.aac' => Icons.audio_file_outlined,
    '.pdf' => Icons.picture_as_pdf_outlined,
    '.zip' ||
    '.rar' ||
    '.7z' ||
    '.tar' ||
    '.gz' ||
    '.cbz' ||
    '.cbr' => Icons.folder_zip_outlined,
    '.apk' => Icons.android,
    '.txt' ||
    '.md' ||
    '.log' ||
    '.json' ||
    '.xml' => Icons.description_outlined,
    '.doc' || '.docx' || '.odt' || '.rtf' => Icons.article_outlined,
    '.xls' || '.xlsx' || '.csv' => Icons.table_chart_outlined,
    '.ppt' || '.pptx' => Icons.slideshow_outlined,
    _ => Icons.insert_drive_file_outlined,
  };
}
