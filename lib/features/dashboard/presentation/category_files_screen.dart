import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/platform/native_file_channel.dart';
import '../../../core/utils/formatters.dart';
import '../../explorer/application/explorer_controller.dart';
import '../../explorer/application/explorer_state.dart';
import '../../explorer/domain/entities/file_entry.dart';
import '../../explorer/presentation/explorer_screen.dart';
import '../application/dashboard_controller.dart';
import '../domain/dashboard_category.dart';

enum _FileSortBy { dateDesc, dateAsc, nameAsc, nameDesc, sizeDesc, sizeAsc }

class CategoryFilesScreen extends ConsumerStatefulWidget {
  const CategoryFilesScreen({required this.category, super.key});

  final DashboardCategory category;

  @override
  ConsumerState<CategoryFilesScreen> createState() =>
      _CategoryFilesScreenState();
}

class _CategoryFilesScreenState extends ConsumerState<CategoryFilesScreen> {
  final NativeFileChannel _channel = const NativeFileChannel();
  final TextEditingController _searchController = TextEditingController();
  bool _searchOpen = false;
  _FileSortBy _sortBy = _FileSortBy.dateDesc;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dashboardControllerProvider);
    final rawFiles = state.categoryFiles[widget.category.id] ?? <FileEntry>[];
    final theme = Theme.of(context);

    // Filter
    final query = _searchController.text.trim().toLowerCase();
    final filtered = query.isEmpty
        ? rawFiles
        : rawFiles.where((f) => f.name.toLowerCase().contains(query)).toList();

    // Sort
    final sorted = List<FileEntry>.from(filtered);
    switch (_sortBy) {
      case _FileSortBy.dateDesc:
        sorted.sort((a, b) => b.modified.compareTo(a.modified));
      case _FileSortBy.dateAsc:
        sorted.sort((a, b) => a.modified.compareTo(b.modified));
      case _FileSortBy.nameAsc:
        sorted.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case _FileSortBy.nameDesc:
        sorted.sort((a, b) => b.name.toLowerCase().compareTo(a.name.toLowerCase()));
      case _FileSortBy.sizeDesc:
        sorted.sort((a, b) => b.size.compareTo(a.size));
      case _FileSortBy.sizeAsc:
        sorted.sort((a, b) => a.size.compareTo(b.size));
    }

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(widget.category.title),
            Text(
              '${sorted.length} item',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: _searchOpen ? 'Tutup pencarian' : 'Cari file',
            icon: Icon(_searchOpen ? Icons.search_off_rounded : Icons.search_rounded),
            onPressed: () {
              setState(() {
                _searchOpen = !_searchOpen;
                if (!_searchOpen) {
                  _searchController.clear();
                }
              });
            },
          ),
          PopupMenuButton<_FileSortBy>(
            tooltip: 'Urutkan',
            icon: const Icon(Icons.sort_rounded),
            initialValue: _sortBy,
            onSelected: (val) => setState(() => _sortBy = val),
            itemBuilder: (ctx) => <PopupMenuEntry<_FileSortBy>>[
              const PopupMenuItem(
                value: _FileSortBy.dateDesc,
                child: Text('Terbaru dulu'),
              ),
              const PopupMenuItem(
                value: _FileSortBy.dateAsc,
                child: Text('Terlama dulu'),
              ),
              const PopupMenuItem(
                value: _FileSortBy.nameAsc,
                child: Text('Nama (A-Z)'),
              ),
              const PopupMenuItem(
                value: _FileSortBy.nameDesc,
                child: Text('Nama (Z-A)'),
              ),
              const PopupMenuItem(
                value: _FileSortBy.sizeDesc,
                child: Text('Ukuran (Terbesar)'),
              ),
              const PopupMenuItem(
                value: _FileSortBy.sizeAsc,
                child: Text('Ukuran (Terkecil)'),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (_searchOpen)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: TextField(
                controller: _searchController,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'Cari dalam ${widget.category.title}...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded),
                          onPressed: () {
                            _searchController.clear();
                            setState(() {});
                          },
                        )
                      : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
          Expanded(
            child: sorted.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Icon(
                            widget.category.iconData,
                            size: 64,
                            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            query.isEmpty
                                ? 'Tidak ada file dalam kategori ini'
                                : 'Tidak ditemukan file yang cocok',
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            query.isEmpty
                                ? 'Ekstensi: ${widget.category.extensions.join(", ")}'
                                : 'Coba kata kunci pencarian yang lain',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: sorted.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final file = sorted[index];
                      final isApkType = file.path.endsWith('.apk') ||
                          file.path.endsWith('.xapk') ||
                          file.path.endsWith('.apkm');

                      return ListTile(
                        leading: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: _iconColorFor(file.path).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            _iconFor(file.path),
                            color: _iconColorFor(file.path),
                            size: 24,
                          ),
                        ),
                        title: Text(
                          file.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const SizedBox(height: 2),
                            Text(
                              '${formatBytes(file.size)} • ${formatFileDate(file.modified)}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            Text(
                              p.dirname(file.path),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                              ),
                            ),
                          ],
                        ),
                        trailing: PopupMenuButton<String>(
                          tooltip: 'Opsi',
                          onSelected: (val) {
                            if (val == 'open') {
                              _handleFileClick(file);
                            } else if (val == 'reveal') {
                              _revealInExplorer(file);
                            } else if (val == 'share') {
                              _shareFile(file);
                            }
                          },
                          itemBuilder: (ctx) => <PopupMenuEntry<String>>[
                            PopupMenuItem(
                              value: 'open',
                              child: Row(
                                children: <Widget>[
                                  Icon(
                                    isApkType
                                        ? Icons.system_update_rounded
                                        : Icons.open_in_new_rounded,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 12),
                                  Text(isApkType ? 'Install Paket' : 'Buka'),
                                ],
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'reveal',
                              child: Row(
                                children: <Widget>[
                                  Icon(Icons.folder_open_rounded, size: 20),
                                  SizedBox(width: 12),
                                  Text('Buka di Folder'),
                                ],
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'share',
                              child: Row(
                                children: <Widget>[
                                  Icon(Icons.share_rounded, size: 20),
                                  SizedBox(width: 12),
                                  Text('Bagikan'),
                                ],
                              ),
                            ),
                          ],
                        ),
                        onTap: () => _handleFileClick(file),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleFileClick(FileEntry file) async {
    final lower = file.path.toLowerCase();
    final isApk = lower.endsWith('.apk') || lower.endsWith('.xapk') || lower.endsWith('.apkm');

    try {
      if (isApk) {
        await _channel.installPackage(file.path);
      } else {
        await _channel.openFile(file.path);
      }
    } on PlatformException catch (error) {
      if (!mounted) return;
      if (error.code == 'INSTALL_PERMISSION_REQUIRED') {
        _showInstallPermissionDialog();
      } else {
        _showErrorSnackBar(error.message ?? 'Gagal membuka file.');
      }
    } catch (e) {
      if (!mounted) return;
      _showErrorSnackBar('Gagal membuka file: $e');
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
              _channel.openInstallSettings();
            },
            child: const Text('Buka Pengaturan'),
          ),
        ],
      ),
    );
  }

  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _revealInExplorer(FileEntry file) async {
    final parentDir = p.dirname(file.path);
    final controller = ref.read(explorerControllerProvider.notifier);
    await controller.openDirectory(PaneId.first, parentDir);
    controller.selectOnly(PaneId.first, file.path);

    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ExplorerScreen(initialPath: parentDir),
      ),
    );
  }

  Future<void> _shareFile(FileEntry file) async {
    try {
      await _channel.shareFiles(<String>[file.path]);
    } catch (e) {
      if (!mounted) return;
      _showErrorSnackBar('Gagal membagikan file: $e');
    }
  }

  IconData _iconFor(String path) {
    final ext = p.extension(path).toLowerCase();
    switch (ext) {
      case '.apk':
      case '.xapk':
      case '.apkm':
        return Icons.android_rounded;
      case '.jpg':
      case '.jpeg':
      case '.png':
      case '.gif':
      case '.webp':
      case '.bmp':
      case '.heic':
        return Icons.image_rounded;
      case '.mp4':
      case '.mkv':
      case '.avi':
      case '.mov':
      case '.webm':
        return Icons.videocam_rounded;
      case '.mp3':
      case '.m4a':
      case '.wav':
      case '.aac':
      case '.flac':
      case '.ogg':
        return Icons.music_note_rounded;
      case '.pdf':
      case '.doc':
      case '.docx':
      case '.txt':
      case '.epub':
        return Icons.description_rounded;
      case '.zip':
      case '.rar':
      case '.7z':
      case '.tar':
      case '.gz':
        return Icons.archive_rounded;
      default:
        return Icons.insert_drive_file_rounded;
    }
  }

  Color _iconColorFor(String path) {
    final ext = p.extension(path).toLowerCase();
    switch (ext) {
      case '.apk':
      case '.xapk':
      case '.apkm':
        return const Color(0xFF22C55E);
      case '.jpg':
      case '.jpeg':
      case '.png':
      case '.gif':
      case '.webp':
      case '.bmp':
      case '.heic':
        return const Color(0xFF38BDF8);
      case '.mp4':
      case '.mkv':
      case '.avi':
      case '.mov':
      case '.webm':
        return const Color(0xFFF43F5E);
      case '.mp3':
      case '.m4a':
      case '.wav':
      case '.aac':
      case '.flac':
      case '.ogg':
        return const Color(0xFFA855F7);
      case '.pdf':
      case '.doc':
      case '.docx':
      case '.txt':
      case '.epub':
        return const Color(0xFFF59E0B);
      case '.zip':
      case '.rar':
      case '.7z':
      case '.tar':
      case '.gz':
        return const Color(0xFFEAB308);
      default:
        return const Color(0xFF94A3B8);
    }
  }
}
