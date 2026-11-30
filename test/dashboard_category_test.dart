import 'package:flutter_test/flutter_test.dart';
import 'package:nex_file/features/dashboard/domain/dashboard_category.dart';
import 'package:nex_file/features/dashboard/domain/storage_volume_info.dart';

void main() {
  group('DashboardCategory', () {
    test('defaultCategories includes all required categories', () {
      final defaults = DashboardCategory.defaultCategories();
      final ids = defaults.map((c) => c.id).toList();

      expect(ids, containsAll(<String>[
        'images',
        'videos',
        'music',
        'documents',
        'apps',
        'archives',
      ]));

      final appsCat = defaults.firstWhere((c) => c.id == 'apps');
      expect(appsCat.extensions, containsAll(<String>['.apk', '.xapk', '.apkm']));
    });

    test('matches correctly evaluates file extensions case-insensitively', () {
      const category = DashboardCategory(
        id: 'test_apk',
        title: 'APK Files',
        extensions: <String>['.apk', '.xapk', '.apkm'],
      );

      expect(category.matches('/storage/emulated/0/Download/test.apk'), isTrue);
      expect(category.matches('/storage/emulated/0/Download/TEST.APK'), isTrue);
      expect(category.matches('/storage/emulated/0/Download/app.xapk'), isTrue);
      expect(category.matches('/storage/emulated/0/Download/app.apkm'), isTrue);
      expect(category.matches('/storage/emulated/0/Download/app.zip'), isFalse);
    });

    test('matches respects scopeFolder when defined', () {
      const category = DashboardCategory(
        id: 'scoped_docs',
        title: 'My Docs',
        extensions: <String>['.pdf'],
        scopeFolder: '/storage/emulated/0/Documents',
      );

      expect(
        category.matches('/storage/emulated/0/Documents/report.pdf'),
        isTrue,
      );
      expect(
        category.matches('/storage/emulated/0/Download/report.pdf'),
        isFalse,
      );
    });

    test('toJson and fromJson preserves all category properties', () {
      const original = DashboardCategory(
        id: 'custom_1',
        title: 'Work Files',
        extensions: <String>['.pdf', '.docx'],
        scopeFolder: '/work',
        isCustom: true,
        isVisible: false,
        order: 3,
        iconName: 'document',
      );

      final json = original.toJson();
      final restored = DashboardCategory.fromJson(json);

      expect(restored.id, original.id);
      expect(restored.title, original.title);
      expect(restored.extensions, original.extensions);
      expect(restored.scopeFolder, original.scopeFolder);
      expect(restored.isCustom, original.isCustom);
      expect(restored.isVisible, original.isVisible);
      expect(restored.order, original.order);
      expect(restored.iconName, original.iconName);
    });
  });

  group('StorageVolumeInfo', () {
    test('calculates usagePercent accurately', () {
      const info = StorageVolumeInfo(
        id: 'internal',
        name: 'Internal Storage',
        path: '/storage/emulated/0',
        isRemovable: false,
        totalBytes: 100,
        availableBytes: 25,
        usedBytes: 75,
      );

      expect(info.usagePercent, 0.75);
    });

    test('fromMap parses integers and strings properly', () {
      final map = <String, dynamic>{
        'id': 'sd_123',
        'name': 'Kartu SD',
        'path': '/storage/1234-5678',
        'isRemovable': true,
        'totalBytes': 64000,
        'availableBytes': 20000,
        'usedBytes': 44000,
      };

      final volume = StorageVolumeInfo.fromMap(map);
      expect(volume.id, 'sd_123');
      expect(volume.name, 'Kartu SD');
      expect(volume.path, '/storage/1234-5678');
      expect(volume.isRemovable, isTrue);
      expect(volume.totalBytes, 64000);
      expect(volume.availableBytes, 20000);
      expect(volume.usedBytes, 44000);
    });
  });
}
