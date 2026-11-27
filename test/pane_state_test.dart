import 'package:flutter_test/flutter_test.dart';
import 'package:nex_file/features/explorer/application/explorer_state.dart';
import 'package:nex_file/features/explorer/domain/entities/file_entry.dart';

FileEntry _entry(
  String name, {
  bool isDirectory = false,
  int size = 0,
  DateTime? modified,
}) {
  return FileEntry(
    path: '/root/$name',
    name: name,
    isDirectory: isDirectory,
    size: size,
    modified: modified ?? DateTime(2026),
    extension: isDirectory ? '' : '.txt',
  );
}

void main() {
  group('PaneState', () {
    test('lists folders first, then sorts files by name', () {
      final pane = PaneState(
        id: PaneId.first,
        directory: '/root',
        entries: <FileEntry>[
          _entry('zeta.txt'),
          _entry('Folder', isDirectory: true),
          _entry('alpha.txt'),
        ],
      );

      expect(pane.visibleEntries.map((entry) => entry.name).toList(), <String>[
        'Folder',
        'alpha.txt',
        'zeta.txt',
      ]);
    });

    test('filters visible entries without changing the raw listing', () {
      final pane = PaneState(
        id: PaneId.first,
        directory: '/root',
        entries: <FileEntry>[_entry('report.txt'), _entry('photo.jpg')],
        filter: 'REP',
      );

      expect(pane.visibleEntries, hasLength(1));
      expect(pane.visibleEntries.single.name, 'report.txt');
      expect(pane.entries, hasLength(2));
    });

    test('toggleSelected adds and removes a path', () {
      final pane = PaneState(id: PaneId.second, directory: '/root');

      final selected = pane.toggleSelected('/root/a.txt');
      expect(selected.selectedPaths, <String>{'/root/a.txt'});
      expect(selected.isSelectionMode, isTrue);

      final cleared = selected.toggleSelected('/root/a.txt');
      expect(cleared.selectedPaths, isEmpty);
      expect(cleared.isSelectionMode, isFalse);
    });

    test('selectAllVisible selects only filtered entries', () {
      final pane = PaneState(
        id: PaneId.first,
        directory: '/root',
        entries: <FileEntry>[_entry('report.txt'), _entry('photo.jpg')],
        filter: 'report',
      );

      expect(pane.selectAllVisible().selectedPaths, <String>{
        '/root/report.txt',
      });
    });
  });
}
