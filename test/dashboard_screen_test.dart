import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nex_file/features/dashboard/application/dashboard_controller.dart';
import 'package:nex_file/features/dashboard/data/category_repository.dart';
import 'package:nex_file/features/dashboard/domain/dashboard_category.dart';
import 'package:nex_file/features/dashboard/presentation/dashboard_screen.dart';
import 'package:nex_file/features/explorer/application/explorer_controller.dart';
import 'package:nex_file/features/explorer/domain/entities/file_entry.dart';
import 'package:nex_file/features/explorer/domain/entities/quick_location.dart';
import 'package:nex_file/features/explorer/domain/repositories/file_system_repository.dart';

class _MockCategoryRepository extends CategoryRepository {
  @override
  Future<List<DashboardCategory>> loadCategories() async {
    return DashboardCategory.defaultCategories();
  }

  @override
  Future<void> saveCategories(List<DashboardCategory> categories) async {}

  @override
  Future<CategoryScanResult> scanCategoryFiles({
    required List<DashboardCategory> categories,
    required List<String> storageRoots,
  }) async {
    return CategoryScanResult(
      counts: <String, int>{
        'images': 12,
        'videos': 4,
        'music': 8,
        'documents': 15,
        'apps': 3,
        'archives': 2,
      },
      files: <String, List<FileEntry>>{
        'apps': <FileEntry>[
          FileEntry.fromPath(
            path: '/storage/emulated/0/Download/test.apk',
            isDirectory: false,
            size: 15 * 1024 * 1024,
            modified: DateTime(2026, 11, 28),
          ),
        ],
      },
    );
  }
}

class _MockExplorerRepo implements FileSystemRepository {
  @override
  Future<String> defaultStartDirectory() async => '/storage/emulated/0';

  @override
  Future<List<FileEntry>> listDirectory(
    String path, {
    bool showHidden = false,
  }) async {
    return <FileEntry>[
      FileEntry.fromPath(
        path: '/storage/emulated/0/test.apk',
        isDirectory: false,
        size: 1024,
        modified: DateTime(2026, 11, 28),
      ),
    ];
  }

  @override
  Future<List<QuickLocation>> quickLocations() async => const <QuickLocation>[];
}

void main() {
  testWidgets('renders Dashboard with Storage and Categories', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          categoryRepositoryProvider.overrideWithValue(_MockCategoryRepository()),
          fileSystemRepositoryProvider.overrideWithValue(_MockExplorerRepo()),
          dashboardControllerProvider.overrideWith(DashboardController.new),
        ],
        child: const MaterialApp(home: DashboardScreen()),
      ),
    );

    // Initial pump
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Verify Title and Section Headers
    expect(find.text('Nex File'), findsOneWidget);
    expect(find.text('Penyimpanan'), findsOneWidget);
    expect(find.text('Kategori'), findsOneWidget);

    // Verify Default Categories exist
    expect(find.text('Images'), findsOneWidget);
    expect(find.text('Videos'), findsOneWidget);
    expect(find.text('Music'), findsOneWidget);
    expect(find.text('Documents'), findsOneWidget);
    expect(find.text('Aplikasi (APK)'), findsOneWidget);
    expect(find.text('Archives'), findsOneWidget);

    // Tap Customize button
    expect(find.text('Atur'), findsOneWidget);
    await tester.tap(find.text('Atur'));
    await tester.pumpAndSettle();

    // Verify Customize Categories screen opens
    expect(find.text('Atur Kategori'), findsOneWidget);
    expect(find.byTooltip('Tambah Kategori Custom'), findsOneWidget);

    // Go back
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Scroll until Aplikasi (APK) is visible
    final apkFinder = find.text('Aplikasi (APK)');
    await tester.scrollUntilVisible(
      apkFinder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    // Tap Aplikasi (APK) Category
    await tester.tap(apkFinder);
    await tester.pumpAndSettle();

    // Verify Category Files Screen opened
    expect(find.text('Aplikasi (APK)'), findsWidgets);
    expect(find.byTooltip('Cari file'), findsOneWidget);
    expect(find.byTooltip('Urutkan'), findsOneWidget);
  });
}
