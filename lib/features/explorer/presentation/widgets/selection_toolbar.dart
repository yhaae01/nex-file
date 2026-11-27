import 'package:flutter/material.dart';

class SelectionToolbar extends StatelessWidget {
  const SelectionToolbar({
    required this.count,
    required this.copyLabel,
    required this.moveLabel,
    required this.canRename,
    required this.canExtract,
    required this.canShare,
    required this.onClear,
    required this.onCopy,
    required this.onMove,
    required this.onDelete,
    required this.onRename,
    required this.onCompress,
    required this.onExtract,
    required this.onShare,
    required this.onMore,
    super.key,
  });

  final int count;
  final String copyLabel;
  final String moveLabel;
  final bool canRename;
  final bool canExtract;
  final bool canShare;
  final VoidCallback onClear;
  final VoidCallback onCopy;
  final VoidCallback onMove;
  final VoidCallback onDelete;
  final VoidCallback onRename;
  final VoidCallback onCompress;
  final VoidCallback onExtract;
  final VoidCallback onShare;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Material(
      color: scheme.secondaryContainer,
      child: SizedBox(
        height: 58,
        child: Row(
          children: <Widget>[
            IconButton(
              tooltip: 'Clear selection',
              onPressed: onClear,
              icon: const Icon(Icons.close_rounded),
            ),
            Text(
              '$count',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.onSecondaryContainer,
              ),
            ),
            const SizedBox(width: 4),
            VerticalDivider(
              width: 12,
              indent: 14,
              endIndent: 14,
              color: scheme.onSecondaryContainer.withValues(alpha: 0.2),
            ),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Row(
                  children: <Widget>[
                    _ToolbarAction(
                      icon: Icons.content_copy_rounded,
                      label: copyLabel,
                      onPressed: onCopy,
                    ),
                    _ToolbarAction(
                      icon: Icons.drive_file_move_rounded,
                      label: moveLabel,
                      onPressed: onMove,
                    ),
                    _ToolbarAction(
                      icon: Icons.delete_outline_rounded,
                      label: 'Delete',
                      color: scheme.error,
                      onPressed: onDelete,
                    ),
                    _ToolbarAction(
                      icon: Icons.drive_file_rename_outline_rounded,
                      label: 'Rename',
                      onPressed: canRename ? onRename : null,
                    ),
                    _ToolbarAction(
                      icon: Icons.folder_zip_outlined,
                      label: 'Compress',
                      onPressed: onCompress,
                    ),
                    _ToolbarAction(
                      icon: Icons.unarchive_outlined,
                      label: 'Extract',
                      onPressed: canExtract ? onExtract : null,
                    ),
                    _ToolbarAction(
                      icon: Icons.share_outlined,
                      label: 'Share',
                      onPressed: canShare ? onShare : null,
                    ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: 'More actions',
              onPressed: onMore,
              icon: const Icon(Icons.more_vert_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolbarAction extends StatelessWidget {
  const _ToolbarAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = onPressed != null;
    final effectiveColor =
        color ??
        (enabled
            ? theme.colorScheme.onSecondaryContainer
            : theme.colorScheme.onSecondaryContainer.withValues(alpha: 0.38));

    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 20, color: effectiveColor),
            const SizedBox(height: 2),
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: effectiveColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
