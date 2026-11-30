import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

@immutable
class DashboardCategory {
  const DashboardCategory({
    required this.id,
    required this.title,
    required this.extensions,
    this.scopeFolder,
    this.isCustom = false,
    this.isVisible = true,
    this.order = 0,
    this.iconName = 'custom',
  });

  final String id;
  final String title;
  final List<String> extensions;
  final String? scopeFolder;
  final bool isCustom;
  final bool isVisible;
  final int order;
  final String iconName;

  bool matches(String filePath) {
    if (scopeFolder != null && scopeFolder!.isNotEmpty) {
      if (!p.isWithin(scopeFolder!, filePath) && scopeFolder != filePath) {
        return false;
      }
    }
    final ext = p.extension(filePath).toLowerCase();
    return extensions.map((e) => e.toLowerCase()).contains(ext);
  }

  DashboardCategory copyWith({
    String? title,
    List<String>? extensions,
    String? scopeFolder,
    bool? isCustom,
    bool? isVisible,
    int? order,
    String? iconName,
  }) {
    return DashboardCategory(
      id: id,
      title: title ?? this.title,
      extensions: extensions ?? this.extensions,
      scopeFolder: scopeFolder ?? this.scopeFolder,
      isCustom: isCustom ?? this.isCustom,
      isVisible: isVisible ?? this.isVisible,
      order: order ?? this.order,
      iconName: iconName ?? this.iconName,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'extensions': extensions,
    'scopeFolder': scopeFolder,
    'isCustom': isCustom,
    'isVisible': isVisible,
    'order': order,
    'iconName': iconName,
  };

  factory DashboardCategory.fromJson(Map<String, dynamic> json) {
    return DashboardCategory(
      id: json['id'] as String? ?? UniqueKey().toString(),
      title: json['title'] as String? ?? 'Category',
      extensions:
          (json['extensions'] as List<dynamic>?)
              ?.map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .map((e) => e.startsWith('.') ? e.toLowerCase() : '.$e'.toLowerCase())
              .toList() ??
          <String>[],
      scopeFolder: json['scopeFolder'] as String?,
      isCustom: json['isCustom'] as bool? ?? false,
      isVisible: json['isVisible'] as bool? ?? true,
      order: json['order'] as int? ?? 0,
      iconName: json['iconName'] as String? ?? 'custom',
    );
  }

  static List<DashboardCategory> defaultCategories() {
    return const <DashboardCategory>[
      DashboardCategory(
        id: 'images',
        title: 'Images',
        extensions: <String>[
          '.jpg',
          '.jpeg',
          '.png',
          '.gif',
          '.webp',
          '.bmp',
          '.svg',
          '.heic',
        ],
        iconName: 'image',
        order: 0,
      ),
      DashboardCategory(
        id: 'videos',
        title: 'Videos',
        extensions: <String>[
          '.mp4',
          '.mkv',
          '.avi',
          '.mov',
          '.wmv',
          '.flv',
          '.webm',
          '.3gp',
        ],
        iconName: 'video',
        order: 1,
      ),
      DashboardCategory(
        id: 'music',
        title: 'Music',
        extensions: <String>[
          '.mp3',
          '.m4a',
          '.wav',
          '.aac',
          '.flac',
          '.ogg',
          '.wma',
          '.opus',
        ],
        iconName: 'music',
        order: 2,
      ),
      DashboardCategory(
        id: 'documents',
        title: 'Documents',
        extensions: <String>[
          '.pdf',
          '.doc',
          '.docx',
          '.xls',
          '.xlsx',
          '.ppt',
          '.pptx',
          '.txt',
          '.epub',
          '.csv',
        ],
        iconName: 'document',
        order: 3,
      ),
      DashboardCategory(
        id: 'apps',
        title: 'Aplikasi (APK)',
        extensions: <String>['.apk', '.xapk', '.apkm'],
        iconName: 'android',
        order: 4,
      ),
      DashboardCategory(
        id: 'archives',
        title: 'Archives',
        extensions: <String>[
          '.zip',
          '.rar',
          '.7z',
          '.tar',
          '.gz',
          '.xz',
          '.bz2',
        ],
        iconName: 'archive',
        order: 5,
      ),
    ];
  }

  IconData get iconData {
    switch (iconName) {
      case 'image':
        return Icons.image_rounded;
      case 'video':
        return Icons.videocam_rounded;
      case 'music':
        return Icons.music_note_rounded;
      case 'document':
        return Icons.description_rounded;
      case 'android':
        return Icons.android_rounded;
      case 'archive':
        return Icons.archive_rounded;
      default:
        return Icons.folder_special_rounded;
    }
  }

  Color get iconColor {
    switch (iconName) {
      case 'image':
        return const Color(0xFF38BDF8); // Sky blue
      case 'video':
        return const Color(0xFFF43F5E); // Rose
      case 'music':
        return const Color(0xFFA855F7); // Purple
      case 'document':
        return const Color(0xFFF59E0B); // Amber
      case 'android':
        return const Color(0xFF22C55E); // Green
      case 'archive':
        return const Color(0xFFEAB308); // Yellow
      default:
        return const Color(0xFF14B8A6); // Teal
    }
  }
}
