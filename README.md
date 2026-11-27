# Super File Explorer

A dual-pane Android file manager built with Flutter. Browse internal storage and
SD cards, manage files in single or Total Commander-style split view, and work
with ZIP/RAR archives.

## Documentation

The complete technical specification, architecture, UI flows, edge cases, and
implementation guide is in
[`docs/SUPER_FILE_EXPLORER_SPEC.md`](docs/SUPER_FILE_EXPLORER_SPEC.md).

## Run

```bash
flutter pub get
flutter run -d <android-device>
```

On first launch, grant **All files access** (`MANAGE_EXTERNAL_STORAGE`). Android
11+ requires this for full file-manager behavior; media-only permissions are not
enough to copy, rename, or extract files.

## Checks

```bash
flutter analyze
flutter test
flutter build apk --debug
```

## Current scope

* Single-pane and responsive split-pane browsing with per-pane breadcrumbs,
  history, layout, sort, and selection.
* Copy, move, delete, rename, new folder, ZIP compress, ZIP/RAR extract with
  preview and conflict policies, and multi-file share via FileProvider.
* Persisted sequential operation queue with a `dataSync` foreground-service
  progress notification, pause/resume for copy/move, compress, and extract,
  plus a queue badge, resume banner, and job sheet.
* Current-folder quick filter, storage/location switcher, and permission gate.

Known v1 limits (recursive search, automatic resume after process death, SAF
for restricted folders, encrypted-job password re-entry, and others) are listed
in the specification.
