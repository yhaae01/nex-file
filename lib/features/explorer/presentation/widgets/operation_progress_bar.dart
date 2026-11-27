import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../operations/application/operation_controller.dart';

class OperationProgressBar extends ConsumerWidget {
  const OperationProgressBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final operation = ref.watch(operationControllerProvider);
    if (!operation.running) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Material(
      color: scheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 10),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: scheme.onTertiaryContainer,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    operation.label,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: scheme.onTertiaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    operation.detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onTertiaryContainer,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: operation.fraction,
                      minHeight: 4,
                      backgroundColor: scheme.onTertiaryContainer.withValues(
                        alpha: 0.15,
                      ),
                      color: scheme.onTertiaryContainer,
                    ),
                  ),
                ],
              ),
            ),
            if (operation.cancellable)
              IconButton(
                tooltip: 'Cancel operation',
                onPressed: ref
                    .read(operationControllerProvider.notifier)
                    .cancel,
                icon: Icon(
                  Icons.close_rounded,
                  color: scheme.onTertiaryContainer,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
