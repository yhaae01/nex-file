import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/storage_access_service.dart';

final FutureProvider<StorageAccessStatus> storageAccessStatusProvider =
    FutureProvider<StorageAccessStatus>(
      (ref) => const StorageAccessService().currentStatus(),
    );

/// Shows a focused permission screen until full storage access is granted.
/// On desktop the service reports granted, so the explorer opens directly.
class StoragePermissionGate extends ConsumerStatefulWidget {
  const StoragePermissionGate({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<StoragePermissionGate> createState() =>
      _StoragePermissionGateState();
}

class _StoragePermissionGateState extends ConsumerState<StoragePermissionGate>
    with WidgetsBindingObserver {
  bool _requesting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(storageAccessStatusProvider);
    }
  }

  Future<void> _request() async {
    setState(() => _requesting = true);
    final status = await const StorageAccessService().request();
    if (!mounted) return;
    setState(() => _requesting = false);
    ref.invalidate(storageAccessStatusProvider);

    if (status == StorageAccessStatus.permanentlyDenied) {
      await const StorageAccessService().openSettings();
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(storageAccessStatusProvider);

    return status.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (error, _) => _PermissionScaffold(
        title: 'Storage access could not be checked',
        message: error.toString(),
        primaryLabel: 'Try again',
        onPrimary: () => ref.invalidate(storageAccessStatusProvider),
      ),
      data: (value) {
        if (value == StorageAccessStatus.granted) return widget.child;

        final permanentlyDenied =
            value == StorageAccessStatus.permanentlyDenied;
        return _PermissionScaffold(
          title: 'Allow access to your files',
          message: permanentlyDenied
              ? 'Full storage access is turned off for Super File Explorer. '
                    'Enable "All files access" in system settings to browse and '
                    'manage files.'
              : 'Super File Explorer needs full storage access to browse '
                    'internal storage and SD cards, copy files, and work with '
                    'archives. Media-only access is not enough for a file manager.',
          primaryLabel: _requesting
              ? 'Waiting for permission...'
              : permanentlyDenied
              ? 'Open settings'
              : 'Grant access',
          onPrimary: _requesting
              ? null
              : permanentlyDenied
              ? () async {
                  await const StorageAccessService().openSettings();
                  ref.invalidate(storageAccessStatusProvider);
                }
              : _request,
          secondary: TextButton(
            onPressed: () => ref.invalidate(storageAccessStatusProvider),
            child: const Text('Check again'),
          ),
        );
      },
    );
  }
}

class _PermissionScaffold extends StatelessWidget {
  const _PermissionScaffold({
    required this.title,
    required this.message,
    required this.primaryLabel,
    required this.onPrimary,
    this.secondary,
  });

  final String title;
  final String message;
  final String primaryLabel;
  final VoidCallback? onPrimary;
  final Widget? secondary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Icon(
                    Icons.folder_open_rounded,
                    size: 72,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 24),
                  Text(
                    title,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    message,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 28),
                  FilledButton.icon(
                    onPressed: onPrimary,
                    icon: const Icon(Icons.lock_open_rounded),
                    label: Text(primaryLabel),
                  ),
                  if (secondary != null) ...<Widget>[
                    const SizedBox(height: 4),
                    secondary!,
                  ],
                  const SizedBox(height: 16),
                  Text(
                    'Android 11+ requires "All files access". You can revoke it '
                    'at any time in App info → Permissions.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
