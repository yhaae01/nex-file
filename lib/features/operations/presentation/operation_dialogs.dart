import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/models/operation_types.dart';
import '../../../core/utils/formatters.dart';
import '../../explorer/domain/entities/file_entry.dart';
import '../application/operation_controller.dart';
import '../domain/archive_service.dart';

class CompressRequest {
  const CompressRequest({
    required this.archiveName,
    required this.destinationDir,
  });

  final String archiveName;
  final String destinationDir;
}

class ExtractRequest {
  const ExtractRequest({
    required this.destinationDir,
    required this.createSubfolder,
    required this.conflictPolicy,
    this.password,
  });

  final String destinationDir;
  final bool createSubfolder;
  final ConflictPolicy conflictPolicy;
  final String? password;
}

Future<String?> showTextInputDialog(
  BuildContext context, {
  required String title,
  required String label,
  String initialValue = '',
  String actionLabel = 'Save',
  String? helperText,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _TextInputDialog(
      title: title,
      label: label,
      initialValue: initialValue,
      actionLabel: actionLabel,
      helperText: helperText,
    ),
  );
}

Future<String?> showDestinationDialog(
  BuildContext context, {
  required String initialPath,
  required String currentPath,
  required String otherPath,
  required bool showOther,
  String title = 'Choose destination',
  String actionLabel = 'Continue',
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _DestinationDialog(
      initialPath: initialPath,
      currentPath: currentPath,
      otherPath: otherPath,
      showOther: showOther,
      title: title,
      actionLabel: actionLabel,
    ),
  );
}

Future<ConflictPolicy?> showConflictDialog(
  BuildContext context, {
  required List<String> conflicts,
}) {
  return showDialog<ConflictPolicy>(
    context: context,
    builder: (_) => _ConflictDialog(conflicts: conflicts),
  );
}

Future<CompressRequest?> showCompressDialog(
  BuildContext context, {
  required List<FileEntry> entries,
  required String currentDir,
  required String otherDir,
  required bool showOther,
}) {
  return showDialog<CompressRequest>(
    context: context,
    builder: (_) => _CompressDialog(
      entries: entries,
      currentDir: currentDir,
      otherDir: otherDir,
      showOther: showOther,
    ),
  );
}

Future<ExtractRequest?> showExtractDialog(
  BuildContext context, {
  required FileEntry archive,
  required String currentDir,
  required String otherDir,
  required bool showOther,
}) {
  return showDialog<ExtractRequest>(
    context: context,
    builder: (_) => _ExtractDialog(
      archive: archive,
      currentDir: currentDir,
      otherDir: otherDir,
      showOther: showOther,
    ),
  );
}

Future<bool> confirmDelete(
  BuildContext context, {
  required List<FileEntry> entries,
}) async {
  final names = entries.take(3).map((entry) => entry.name).join(', ');
  final remainder = entries.length > 3 ? ' and ${entries.length - 3} more' : '';
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('Delete ${entries.length} item(s)?'),
      content: Text('$names$remainder\n\nThis cannot be undone.'),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(dialogContext).colorScheme.error,
            foregroundColor: Theme.of(dialogContext).colorScheme.onError,
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  return result ?? false;
}

class _TextInputDialog extends StatefulWidget {
  const _TextInputDialog({
    required this.title,
    required this.label,
    required this.initialValue,
    required this.actionLabel,
    this.helperText,
  });

  final String title;
  final String label;
  final String initialValue;
  final String actionLabel;
  final String? helperText;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) {
      setState(() => _error = 'Enter a name.');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: widget.label,
          errorText: _error,
          helperText: widget.helperText,
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.actionLabel)),
      ],
    );
  }
}

class _DestinationDialog extends StatefulWidget {
  const _DestinationDialog({
    required this.initialPath,
    required this.currentPath,
    required this.otherPath,
    required this.showOther,
    required this.title,
    required this.actionLabel,
  });

  final String initialPath;
  final String currentPath;
  final String otherPath;
  final bool showOther;
  final String title;
  final String actionLabel;

  @override
  State<_DestinationDialog> createState() => _DestinationDialogState();
}

class _DestinationDialogState extends State<_DestinationDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialPath,
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) {
      setState(() => _error = 'Enter a folder path.');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              controller: _controller,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Destination folder',
                errorText: _error,
                prefixIcon: const Icon(Icons.folder_outlined),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                ActionChip(
                  avatar: const Icon(Icons.folder_rounded, size: 18),
                  label: Text('This pane: ${p.basename(widget.currentPath)}'),
                  onPressed: () =>
                      setState(() => _controller.text = widget.currentPath),
                ),
                if (widget.showOther)
                  ActionChip(
                    avatar: const Icon(Icons.vertical_split_rounded, size: 18),
                    label: Text('Other pane: ${p.basename(widget.otherPath)}'),
                    onPressed: () =>
                        setState(() => _controller.text = widget.otherPath),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.actionLabel)),
      ],
    );
  }
}

class _ConflictDialog extends StatefulWidget {
  const _ConflictDialog({required this.conflicts});

  final List<String> conflicts;

  @override
  State<_ConflictDialog> createState() => _ConflictDialogState();
}

class _ConflictDialogState extends State<_ConflictDialog> {
  ConflictPolicy _policy = ConflictPolicy.keepBoth;

  @override
  Widget build(BuildContext context) {
    final preview = widget.conflicts.take(5).join(', ');
    final extra = widget.conflicts.length > 5
        ? ' and ${widget.conflicts.length - 5} more'
        : '';
    final theme = Theme.of(context);

    return AlertDialog(
      title: Text('${widget.conflicts.length} conflict(s)'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '$preview$extra already exist in the destination.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            for (final policy in ConflictPolicy.values)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(switch (policy) {
                  ConflictPolicy.overwrite => Icons.swap_horiz_rounded,
                  ConflictPolicy.keepBoth => Icons.copy_all_rounded,
                  ConflictPolicy.skip => Icons.skip_next_rounded,
                }),
                title: Text(policy.label),
                subtitle: Text(switch (policy) {
                  ConflictPolicy.overwrite => 'Delete the existing item first.',
                  ConflictPolicy.keepBoth => 'Add a numbered suffix.',
                  ConflictPolicy.skip => 'Leave the existing item untouched.',
                }),
                trailing: _policy == policy
                    ? Icon(Icons.check_circle, color: theme.colorScheme.primary)
                    : null,
                onTap: () => setState(() => _policy = policy),
              ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_policy),
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

class _CompressDialog extends StatefulWidget {
  const _CompressDialog({
    required this.entries,
    required this.currentDir,
    required this.otherDir,
    required this.showOther,
  });

  final List<FileEntry> entries;
  final String currentDir;
  final String otherDir;
  final bool showOther;

  @override
  State<_CompressDialog> createState() => _CompressDialogState();
}

class _CompressDialogState extends State<_CompressDialog> {
  late final TextEditingController _name = TextEditingController(
    text: _defaultName(),
  );
  late final TextEditingController _destination = TextEditingController(
    text: widget.currentDir,
  );
  String? _error;

  String _defaultName() {
    if (widget.entries.length == 1) {
      final entry = widget.entries.first;
      final base = entry.isDirectory
          ? entry.name
          : p.basenameWithoutExtension(entry.name);
      return '${base.isEmpty ? 'archive' : base}.zip';
    }
    final folder = p.basename(widget.currentDir);
    return '${folder.isEmpty ? 'archive' : folder}-selection.zip';
  }

  int get _totalBytes => widget.entries
      .where((entry) => !entry.isDirectory)
      .fold<int>(0, (total, entry) => total + entry.size);

  @override
  void dispose() {
    _name.dispose();
    _destination.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final destination = _destination.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter an archive name.');
      return;
    }
    if (destination.isEmpty) {
      setState(() => _error = 'Choose a destination folder.');
      return;
    }
    Navigator.of(context)
        .pop(CompressRequest(archiveName: name, destinationDir: destination));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Compress to ZIP'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '${widget.entries.length} item(s)'
              '${_totalBytes > 0 ? ' • ${formatBytes(_totalBytes)}' : ''}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Archive name',
                helperText: '.zip is added automatically',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _destination,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Destination folder',
                errorText: _error,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                ActionChip(
                  avatar: const Icon(Icons.folder_rounded, size: 18),
                  label: const Text('This pane'),
                  onPressed: () =>
                      setState(() => _destination.text = widget.currentDir),
                ),
                if (widget.showOther)
                  ActionChip(
                    avatar: const Icon(Icons.vertical_split_rounded, size: 18),
                    label: const Text('Other pane'),
                    onPressed: () =>
                        setState(() => _destination.text = widget.otherDir),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(Icons.folder_zip_outlined),
          label: const Text('Compress'),
        ),
      ],
    );
  }
}

class _ExtractDialog extends ConsumerStatefulWidget {
  const _ExtractDialog({
    required this.archive,
    required this.currentDir,
    required this.otherDir,
    required this.showOther,
  });

  final FileEntry archive;
  final String currentDir;
  final String otherDir;
  final bool showOther;

  @override
  ConsumerState<_ExtractDialog> createState() => _ExtractDialogState();
}

class _ExtractDialogState extends ConsumerState<_ExtractDialog> {
  late final TextEditingController _destination = TextEditingController(
    text: widget.currentDir,
  );
  final TextEditingController _password = TextEditingController();
  ConflictPolicy _policy = ConflictPolicy.keepBoth;
  bool _createSubfolder = true;
  bool _obscurePassword = true;
  bool _loadingPreview = true;
  ArchivePreview? _preview;
  String? _previewError;

  @override
  void initState() {
    super.initState();
    _loadPreview();
  }

  @override
  void dispose() {
    _destination.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _loadPreview() async {
    setState(() {
      _loadingPreview = true;
      _previewError = null;
    });
    final password = _password.text.trim();
    try {
      final preview = await ref
          .read(archiveServiceProvider)
          .inspect(
            widget.archive.path,
            password: password.isEmpty ? null : password,
          );
      if (!mounted) return;
      setState(() {
        _preview = preview;
        _loadingPreview = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _preview = null;
        _loadingPreview = false;
        _previewError = error is ArchiveServiceException
            ? error.message
            : error.toString();
      });
    }
  }

  void _submit() {
    final destination = _destination.text.trim();
    if (destination.isEmpty) return;
    final password = _password.text.trim();
    Navigator.of(context).pop(
      ExtractRequest(
        destinationDir: destination,
        createSubfolder: _createSubfolder,
        conflictPolicy: _policy,
        password: password.isEmpty ? null : password,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text('Extract ${widget.archive.name}', maxLines: 2),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _previewSection(theme),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                obscureText: _obscurePassword,
                decoration: InputDecoration(
                  labelText: 'Password (optional)',
                  helperText: 'For encrypted ZIP or RAR archives',
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      IconButton(
                        tooltip: _obscurePassword
                            ? 'Show password'
                            : 'Hide password',
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Reload preview',
                        icon: const Icon(Icons.refresh_rounded),
                        onPressed: _loadingPreview ? null : _loadPreview,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _destination,
                decoration: const InputDecoration(
                  labelText: 'Extract to',
                  prefixIcon: Icon(Icons.folder_outlined),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  ActionChip(
                    avatar: const Icon(Icons.folder_rounded, size: 18),
                    label: const Text('This pane'),
                    onPressed: () =>
                        setState(() => _destination.text = widget.currentDir),
                  ),
                  if (widget.showOther)
                    ActionChip(
                      avatar: const Icon(
                        Icons.vertical_split_rounded,
                        size: 18,
                      ),
                      label: const Text('Other pane'),
                      onPressed: () =>
                          setState(() => _destination.text = widget.otherDir),
                    ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _createSubfolder,
                onChanged: (value) => setState(() => _createSubfolder = value),
                title: const Text('Create a folder for extracted files'),
                subtitle: Text(
                  _preview?.singleRootFolder != null
                      ? 'The archive already has a top-level folder; it is kept as is.'
                      : 'Adds a folder named after the archive.',
                ),
              ),
              const SizedBox(height: 4),
              Text('If items already exist', style: theme.textTheme.labelLarge),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final policy in ConflictPolicy.values)
                    ChoiceChip(
                      label: Text(switch (policy) {
                        ConflictPolicy.overwrite => 'Replace',
                        ConflictPolicy.keepBoth => 'Keep both',
                        ConflictPolicy.skip => 'Skip',
                      }),
                      selected: _policy == policy,
                      onSelected: (_) => setState(() => _policy = policy),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(Icons.unarchive_outlined),
          label: const Text('Extract'),
        ),
      ],
    );
  }

  Widget _previewSection(ThemeData theme) {
    if (_loadingPreview) {
      return const Row(
        children: <Widget>[
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 12),
          Text('Reading archive...'),
        ],
      );
    }

    if (_previewError != null) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.errorContainer.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              _previewError!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onErrorContainer,
              ),
            ),
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: _loadPreview,
              icon: const Icon(Icons.lock_open_rounded, size: 18),
              label: const Text('Retry with password'),
            ),
          ],
        ),
      );
    }

    final preview = _preview;
    if (preview == null) return const SizedBox.shrink();

    final shown = preview.entries.take(5).toList();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                preview.format == ArchiveFormat.rar
                    ? Icons.folder_zip_outlined
                    : Icons.folder_zip_rounded,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${preview.format.name.toUpperCase()} • ${preview.fileCount} file(s)'
                  '${preview.totalUncompressedBytes > 0 ? ' • ${formatBytes(preview.totalUncompressedBytes)}' : ''}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (preview.isEncrypted)
                Icon(
                  Icons.lock_rounded,
                  size: 16,
                  color: theme.colorScheme.primary,
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (final entry in shown)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: <Widget>[
                  Icon(
                    entry.isDirectory
                        ? Icons.folder_outlined
                        : Icons.insert_drive_file_outlined,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      entry.normalizedName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  if (!entry.isDirectory)
                    Text(
                      formatBytes(entry.size),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          if (preview.entries.length > shown.length)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '+ ${preview.entries.length - shown.length} more entry(ies)',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (preview.entries.length > 200) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              'Large archive: extraction may take several minutes.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
