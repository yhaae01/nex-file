import 'package:flutter/material.dart';

/// The divider between the two panes. It doubles as the cross-pane action bar
/// and rotates for stacked portrait layouts.
class PaneTransferBar extends StatelessWidget {
  const PaneTransferBar({
    required this.axis,
    required this.enabled,
    required this.sourceLabel,
    required this.targetLabel,
    required this.onCopy,
    required this.onMove,
    super.key,
  });

  final Axis axis;
  final bool enabled;
  final String sourceLabel;
  final String targetLabel;
  final VoidCallback onCopy;
  final VoidCallback onMove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final barColor = scheme.surfaceContainerHigh;

    if (axis == Axis.vertical) {
      return Container(
        width: 54,
        color: barColor,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(
              Icons.swap_horiz_rounded,
              size: 16,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 4),
            _TransferButton(
              icon: Icons.content_copy_rounded,
              tooltip: 'Copy $sourceLabel → $targetLabel',
              onPressed: enabled ? onCopy : null,
            ),
            const SizedBox(height: 4),
            _TransferButton(
              icon: Icons.drive_file_move_rounded,
              tooltip: 'Move $sourceLabel → $targetLabel',
              onPressed: enabled ? onMove : null,
            ),
            const SizedBox(height: 8),
            Text(
              sourceLabel,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      height: 46,
      color: barColor,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.swap_vert_rounded,
            size: 16,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$sourceLabel → $targetLabel',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Copy $sourceLabel → $targetLabel',
            onPressed: enabled ? onCopy : null,
            icon: const Icon(Icons.content_copy_rounded, size: 20),
          ),
          IconButton(
            tooltip: 'Move $sourceLabel → $targetLabel',
            onPressed: enabled ? onMove : null,
            icon: const Icon(Icons.drive_file_move_rounded, size: 20),
          ),
        ],
      ),
    );
  }
}

class _TransferButton extends StatelessWidget {
  const _TransferButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton.filledTonal(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: 18,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 36, height: 36),
      icon: Icon(icon),
    );
  }
}
