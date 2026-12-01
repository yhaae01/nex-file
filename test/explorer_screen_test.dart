import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nex_file/features/dashboard/domain/storage_volume_info.dart';
import 'package:nex_file/features/explorer/application/explorer_controller.dart';
import 'package:nex_file/features/explorer/domain/entities/file_entry.dart';
import 'package:nex_file/features/explorer/domain/entities/quick_location.dart';
import 'package:nex_file/features/explorer/domain/repositories/file_system_repository.dart';
import 'package:nex_file/features/explorer/presentation/explorer_screen.dart';

class _FakeRepository implements FileSystemRepository {
  @override
  Future<String> defaultStartDirectory() async => '/test';

  @override
  Future<List<FileEntry>> listDirectory(
    String path, {
    bool showHidden = false,
  }) async {
    return <FileEntry>[
      FileEntry.fromPath(
        path: '/test/hello.txt',
        isDirectory: false,
        size: 5,
        modified: DateTime(2026, 11, 27),
      ),
    ];
  }

  @override
  Future<List<QuickLocation>> quickLocations() async => const <QuickLocation>[];
}

void main() {
  testWidgets('renders a folder and toggles split view', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fileSystemRepositoryProvider.overrideWithValue(_FakeRepository()),
        ],
        child: const MaterialApp(home: ExplorerScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Super File Explorer'), findsOneWidget);
    expect(find.text('hello.txt'), findsOneWidget);

    await tester.tap(find.byTooltip('Split pane'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Single pane'), findsOneWidget);
    expect(find.text('hello.txt'), findsNWidgets(2));
  });

  testWidgets('Home shows the storage picker and opens the chosen volume', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fileSystemRepositoryProvider.overrideWithValue(_FakeRepository()),
          storageVolumesProvider.overrideWith(
            (ref) async => <StorageVolumeInfo>[
              const StorageVolumeInfo(
                id: 'internal',
                name: 'Internal Storage',
                path: '/test',
                isRemovable: false,
                totalBytes: 1000,
                availableBytes: 400,
                usedBytes: 600,
              ),
            ],
          ),
        ],
        child: const MaterialApp(home: ExplorerScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Home / Storage'));
    await tester.pumpAndSettle();

    expect(find.text('Internal Storage'), findsOneWidget);
    expect(find.text('/storage'), findsNothing);
    expect(find.text('hello.txt'), findsNothing);

    await tester.tap(find.text('Internal Storage'));
    await tester.pumpAndSettle();

    expect(find.text('hello.txt'), findsOneWidget);
  });

  testWidgets('Switch location offers the Home / Storage picker', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fileSystemRepositoryProvider.overrideWithValue(_FakeRepository()),
          storageVolumesProvider.overrideWith(
            (ref) async => <StorageVolumeInfo>[
              const StorageVolumeInfo(
                id: 'internal',
                name: 'Internal Storage',
                path: '/test',
                isRemovable: false,
                totalBytes: 1000,
                availableBytes: 400,
                usedBytes: 600,
              ),
            ],
          ),
        ],
        child: const MaterialApp(home: ExplorerScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Switch location'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Home / Storage'));
    await tester.pumpAndSettle();

    expect(find.text('Internal Storage'), findsOneWidget);
    expect(find.text('hello.txt'), findsNothing);
  });
}
