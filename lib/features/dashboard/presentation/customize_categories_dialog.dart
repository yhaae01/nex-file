import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/dashboard_controller.dart';
import '../domain/dashboard_category.dart';

class CustomizeCategoriesDialog extends ConsumerStatefulWidget {
  const CustomizeCategoriesDialog({super.key});

  @override
  ConsumerState<CustomizeCategoriesDialog> createState() =>
      _CustomizeCategoriesDialogState();
}

class _CustomizeCategoriesDialogState
    extends ConsumerState<CustomizeCategoriesDialog> {
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dashboardControllerProvider);
    final controller = ref.read(dashboardControllerProvider.notifier);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Atur Kategori'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Tambah Kategori Custom',
            icon: const Icon(Icons.add_rounded),
            onPressed: () => _showAddEditCategoryDialog(context),
          ),
          PopupMenuButton<String>(
            tooltip: 'Menu',
            onSelected: (value) async {
              if (value == 'reset') {
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Reset Kategori?'),
                    content: const Text(
                      'Kembalikan semua kategori ke pengaturan awal bawaan?',
                    ),
                    actions: <Widget>[
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Batal'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Reset'),
                      ),
                    ],
                  ),
                );
                if (confirm == true) {
                  await controller.resetCategoriesToDefault();
                }
              }
            },
            itemBuilder: (ctx) => <PopupMenuEntry<String>>[
              const PopupMenuItem<String>(
                value: 'reset',
                child: Row(
                  children: <Widget>[
                    Icon(Icons.restore_rounded),
                    SizedBox(width: 12),
                    Text('Reset ke Bawaan'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Tahan & geser untuk mengubah urutan. Gunakan centang untuk menampilkan atau menyembunyikan.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ReorderableListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: state.categories.length,
              // ignore: deprecated_member_use
              onReorder: (oldIndex, newIndex) {
                controller.reorderCategories(oldIndex, newIndex);
              },
              itemBuilder: (context, index) {
                final category = state.categories[index];
                return ListTile(
                  key: ValueKey(category.id),
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: category.iconColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      category.iconData,
                      color: category.iconColor,
                      size: 22,
                    ),
                  ),
                  title: Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          category.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (category.isCustom) ...<Widget>[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'Custom',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onPrimaryContainer,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  subtitle: Text(
                    category.extensions.join(', '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (category.isCustom) ...<Widget>[
                        IconButton(
                          tooltip: 'Edit',
                          icon: const Icon(Icons.edit_outlined, size: 20),
                          onPressed: () => _showAddEditCategoryDialog(
                            context,
                            category: category,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Hapus',
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            size: 20,
                            color: theme.colorScheme.error,
                          ),
                          onPressed: () => _confirmDelete(context, category),
                        ),
                      ],
                      Switch(
                        value: category.isVisible,
                        onChanged: (_) {
                          controller.toggleCategoryVisibility(category.id);
                        },
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.drag_handle_rounded),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    DashboardCategory category,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Kategori?'),
        content: Text(
          'Apakah Anda yakin ingin menghapus kategori custom "${category.title}"?',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await ref
          .read(dashboardControllerProvider.notifier)
          .deleteCustomCategory(category.id);
    }
  }

  Future<void> _showAddEditCategoryDialog(
    BuildContext context, {
    DashboardCategory? category,
  }) async {
    final isEditing = category != null;
    final titleController = TextEditingController(text: category?.title ?? '');
    final extensionsController = TextEditingController(
      text: category?.extensions.map((e) => e.replaceAll('.', '')).join(', ') ?? '',
    );
    final scopeController = TextEditingController(
      text: category?.scopeFolder ?? '',
    );
    String selectedIcon = category?.iconName ?? 'custom';

    final result = await showDialog<DashboardCategory>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            title: Text(isEditing ? 'Edit Kategori' : 'Tambah Kategori Custom'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  TextField(
                    controller: titleController,
                    decoration: const InputDecoration(
                      labelText: 'Nama Kategori',
                      hintText: 'Misal: Dokumen Pajak, E-Book, dll',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: extensionsController,
                    decoration: const InputDecoration(
                      labelText: 'Ekstensi File (pisahkan koma)',
                      hintText: 'Misal: pdf, docx, txt atau apk, xapk',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: scopeController,
                    decoration: const InputDecoration(
                      labelText: 'Folder Cakupan (Opsional)',
                      hintText: 'Biarkan kosong untuk seluruh penyimpanan',
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Pilih Ikon:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <String>[
                      'custom',
                      'document',
                      'image',
                      'video',
                      'music',
                      'android',
                      'archive',
                    ].map((iconKey) {
                      final isSelected = selectedIcon == iconKey;
                      final dummy = DashboardCategory(
                        id: '',
                        title: '',
                        extensions: const <String>[],
                        iconName: iconKey,
                      );
                      return InkWell(
                        onTap: () {
                          setDialogState(() {
                            selectedIcon = iconKey;
                          });
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: isSelected
                                  ? Theme.of(context).colorScheme.primary
                                  : Colors.transparent,
                              width: 2,
                            ),
                            color: dummy.iconColor.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            dummy.iconData,
                            color: dummy.iconColor,
                            size: 24,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: () {
                  final title = titleController.text.trim();
                  if (title.isEmpty) return;
                  final rawExts = extensionsController.text
                      .split(',')
                      .map((e) => e.trim())
                      .where((e) => e.isNotEmpty)
                      .map((e) => e.startsWith('.') ? e.toLowerCase() : '.$e'.toLowerCase())
                      .toList();
                  if (rawExts.isEmpty) return;

                  final scope = scopeController.text.trim();

                  final newCat = DashboardCategory(
                    id: category?.id ?? UniqueKey().toString(),
                    title: title,
                    extensions: rawExts,
                    scopeFolder: scope.isEmpty ? null : scope,
                    isCustom: true,
                    isVisible: category?.isVisible ?? true,
                    order: category?.order ?? 0,
                    iconName: selectedIcon,
                  );
                  Navigator.pop(ctx, newCat);
                },
                child: Text(isEditing ? 'Simpan' : 'Tambah'),
              ),
            ],
          );
        },
      ),
    );

    if (result != null) {
      final controller = ref.read(dashboardControllerProvider.notifier);
      if (isEditing) {
        await controller.updateCustomCategory(result);
      } else {
        await controller.addCustomCategory(result);
      }
    }
  }
}
