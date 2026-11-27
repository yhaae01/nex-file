# Nex File

Nex File is a modern dual-pane file manager built with Flutter. It is designed
for Android and also includes Flutter desktop and web targets. Browse internal
storage and SD cards, switch between single-pane and split-pane layouts, and
manage ZIP/RAR archives.

<p align="center">
  <img src="assets/icon/icon.png" alt="Nex File app icon" width="160">
</p>

## Features

- Responsive single-pane and dual-pane browsing
- Per-pane breadcrumbs, history, sorting, layout, and selection
- Copy, move, delete, rename, and create folders
- ZIP compression and ZIP/RAR extraction
- Extraction preview and overwrite, skip, rename, or ask conflict policies
- Persistent sequential operation queue with pause/resume support
- Foreground progress notifications for background file operations
- Storage/location switcher and quick folder filtering
- Light and dark themes
- Multi-file sharing through Android `FileProvider`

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

For a desktop target:

```bash
flutter run -d macos
flutter run -d windows
flutter run -d linux
```

Desktop support depends on the host platform and Flutter plugins available for
that platform.

## Checks

```bash
flutter analyze
flutter test
flutter build apk --debug
```

## Build release

```bash
flutter build apk --release
flutter build appbundle --release
```

Android release artifacts are produced in `build/app/outputs/flutter-apk/` and
`build/app/outputs/bundle/`.

## Known limits

Current v1 limits include recursive search, automatic job resume after process
death, SAF support for restricted folders, and encrypted-job password re-entry.
See the specification for details.
