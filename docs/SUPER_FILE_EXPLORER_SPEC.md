# Super File Explorer — Technical Specification & Development Guide

Status: **v1 scaffold implemented** in this repository  
Platform: **Android** (Flutter targets exist for desktop/web, but platform channels and storage permissions are Android-first)  
Verified on: macOS host, Flutter 3.47.7 / Dart 3.13.5, Android debug APK

---

## 1. Product concept and scope

Super File Explorer is a dual-view Android file manager for power users that
stays simple on first launch.

* **Single-pane mode** — one browser, one-handed navigation, destination prompts
  for copy/move.
* **Split-pane mode** — two independently navigable panes with a clear active
  pane, a breadcrumb per pane, and a middle transfer bar. Side-by-side on wide
  or landscape screens; stacked top/bottom on portrait phones.
* **Contextual action bar** — appears only when something is selected: Copy,
  Move, Delete, Rename, Compress, Extract, Share, plus a "More" sheet for
  Select all, New folder, and Copy/Move to a typed destination.
* **File management** — internal storage, SD cards, common media folders,
  current-folder quick filter, sort by name/size/date/type, list or grid view
  per pane.
* **ZIP** creation with a custom name/destination, ZIP/RAR extraction with
  preview, password support, optional root folder, and overwrite/keep-both/skip
  conflict policies.
* **Direct share** through `Intent.ACTION_SEND` /
  `ACTION_SEND_MULTIPLE` with FileProvider content URIs.
* **Modern storage access** through `MANAGE_EXTERNAL_STORAGE` on Android 11+
  and legacy storage permissions on Android 10 and below, with a dedicated
  permission gate.

### Deliberate v1 limits

See [§6 Known limitations](#6-known-limitations-and-next-steps). The most
important ones: search filters the current folder only, operations are
foreground-only (no WorkManager), and SAF is not yet wired for the two
restricted Android directories (`Android/data`, `Android/obb`).

---

## 2. Architecture and technology stack

### 2.1 Stack summary

| Concern | Choice | Version | Why |
|---|---|---|---|
| UI | Flutter / Material 3 | Flutter 3.47.7 | Single codebase, Android file APIs via channels |
| State | Riverpod `Notifier` | `flutter_riverpod ^3.5.0` | Compile-safe DI, immutable state, testable controllers |
| Filesystem | `dart:io` | SDK | Direct access with `MANAGE_EXTERNAL_STORAGE` |
| ZIP | `archive` | `^4.7.1` | Pure Dart, streaming `ZipFileEncoder`, AES/ZipCrypto extraction |
| RAR | `flutter_rar` | `^0.2.1` | Native UnRAR; RAR4/RAR5, encrypted headers; no RAR creation |
| Permissions | `permission_handler` | `^12.0.1` | `manageExternalStorage`, settings, status |
| Android SDK check | `device_info_plus` | `^13.3.0` | Pick legacy vs. MANAGE permission path |
| Paths | `path` | `^1.9.1` | Cross-platform path handling |
| Sharing | Android `MethodChannel` | — | Explicit `ACTION_SEND*` + FileProvider demo |
| Project id | `nex_file` / `com.example.nex_file` | — | Rename before publishing |

`permission_handler` is pinned to 12.x: 13.x requires `compileSdk 37`, while the
project uses AGP 9.1 / compileSdk 36. Revisit after the AGP upgrade.

### 2.2 Layering and data flow

Feature-first with a light clean architecture. Widgets never call `dart:io`
directly; all mutations go through controllers and services.

```
core/
  models/operation_types.dart        ConflictPolicy, ProgressReporter, CancellationCheck
  platform/native_file_channel.dart  Dart side of the Android share/open channel
  storage/storage_access_service.dart Permission matrix
  theme/, utils/

features/explorer/
  domain/                            FileEntry, QuickLocation, repository contract
  data/local_file_system_repository.dart
  application/explorer_state.dart    Immutable PaneState / ExplorerState
  application/explorer_controller.dart Riverpod Notifier: panes, nav, selection
  presentation/explorer_screen.dart  App bar, search, split layout, flows
  presentation/widgets/              BrowserPane, breadcrumb, transfer bar, toolbars

features/operations/
  domain/archive_service.dart        Preview/ExtractOptions/ArchiveService
  domain/file_operation.dart         OperationResult, error mapping
  data/dart_archive_service.dart     archive + flutter_rar implementation
  data/file_operation_service.dart   Copy/move/delete/rename/compress/extract
  application/operation_controller.dart Progress, cancellation, refresh
  presentation/operation_dialogs.dart   All dialogs

features/permissions/
  presentation/storage_permission_gate.dart
```

Data flow:

```
Widget (ConsumerWidget)
  │ ref.watch(explorerControllerProvider)
  ▼
ExplorerController (Notifier<ExplorerState>)
  │
  ├── FileSystemRepository ──► dart:io directory listing
  └── FileOperationService ──► ArchiveService ──► archive (ZIP)
                                               └─► FlutterRar (native UnRAR)

OperationController (Notifier<OperationState>)
  ├── throttled progress into a persistent strip
  ├── cooperative cancel flag
  └── ExplorerController.refreshAll() after success
```

### 2.3 State model

```dart
enum PaneId { first, second }
enum ExplorerViewMode { single, split }
enum PaneLayout { list, grid }
enum FileSortField { name, size, modified, type }

class PaneState {
  final String directory;
  final List<FileEntry> entries;       // raw listing
  final Set<String> selectedPaths;     // per-pane selection
  final FileSortField sortField;
  final bool sortAscending;
  final PaneLayout layout;
  final String filter;                 // current-folder quick filter
  final List<String> history;
  final int historyIndex;
  final bool isLoading;
  final bool hasLoaded;
  final String? error;

  List<FileEntry> get visibleEntries;  // filter + folders-first sort
}

class ExplorerState {
  final ExplorerViewMode viewMode;
  final PaneId activePane;
  final Map<PaneId, PaneState> panes;
  final bool showHidden;
}
```

Rules encoded in `ExplorerController`:

* Both panes are loaded at startup so switching layout is instant.
* Single-pane mode only renders the active pane; split mode renders both.
* Navigating a pane makes it active.
* A pane keeps its own layout, sort, filter, and history.
* Selection is per pane and never shared across panes.
* `refreshAll()` re-lists every loaded pane after a mutation.
* A generation counter per pane drops stale async listings (fast tapping
  through folders cannot show an older result).
* A `PaneState` error is rendered in-pane with Retry; it never crashes the app.

### 2.4 Split-pane sizing

`ExplorerScreen` uses `LayoutBuilder` plus orientation:

```dart
final sideBySide = constraints.maxWidth >= 720 ||
    (orientation == Orientation.landscape && constraints.maxWidth >= 560);
```

* **Side-by-side**: `Row[ Pane A | 54px transfer bar | Pane B ]`
* **Stacked**: `Column[ Pane A | 46px transfer bar | Pane B ]`
* **Single**: only the active pane, with 8px page padding.

The middle transfer bar is both a visual divider and the cross-pane quick
action bar (copy/move selection to the other pane).

---

## 3. UI / UX and interaction flows

### 3.1 Screen anatomy

Single-pane:

```
┌──────────────────────────────────────────────┐
│ Super File Explorer      [split] [search] [⋯] │
├──────────────────────────────────────────────┤
│ (operation progress strip, when running)      │
├──────────────────────────────────────────────┤
│ [✕] 12  [Copy] [Move] [Delete] [Rename] …     │  ← only with selection
├──────────────────────────────────────────────┤
│ (A) ← ↑ →  /storage/emulated/0/Download  ⟳ ▦ │
│ 📁 Camera                                     │
│ 🖼 IMG_2041.jpg   4.2 MB · Nov 26, 14:02      │
│ 📄 notes.txt      2 KB  · Nov 25, 09:11       │
└──────────────────────────────────────────────┘
```

Split landscape:

```
┌───────────────────────┬────┬───────────────────────┐
│ (A) /storage/…/Download│ ▶  │ (B) /storage/…/Pictures│
│ ← ↑ →  breadcrumb  ⟳ ▦ │copy│ ← ↑ →  breadcrumb  ⟳ ▦ │
│ 📁 Trip               │move│ 📁 Camera              │
│ 📄 report.pdf         │    │ 🖼 IMG_2041.jpg        │
└───────────────────────┴────┴───────────────────────┘
         active pane: teal 2px border + filled “A” badge
```

Portrait split stacks the same panes with a 46px horizontal transfer bar.

### 3.2 Pane anatomy

* **Badge A/B** — filled with the primary colour when active; tooltip explains.
* **Back / Up / Forward** — compact 30×30 buttons; disabled when unavailable.
* **Breadcrumb** — horizontal, scrolls to the current end, every segment before
  the last is tappable. `/` navigates to the filesystem root.
* **Refresh** — re-list without clearing selection when possible.
* **Layout toggle** — per-pane list/grid switch.
* **Tiles** — folder icon + name + “Folder” or size + modified date; chevron
  for folders; selection ring replaces the chevron in selection mode.
* **Grid** — up to ~124px-wide cards, name on two lines, size caption.
* **Empty state** — “This folder is empty”; filtered empty state offers
  “Clear search”.
* **Error state** — in-pane message and Retry button.
* **Pull-to-refresh** on list and grid.
* **System Back** clears selection first, then navigates up one folder, then
  collapses split mode, then exits. This is implemented with `PopScope`.

### 3.3 Selection model

| Gesture | Normal mode | Selection mode |
|---|---|---|
| Tap folder | Make pane active, navigate | Toggle that item |
| Tap file | Make pane active, open with Android viewer | Toggle that item |
| Long-press any item | Select only that item | Select only that item |
| Close (✕) | — | Clear selection |
| Select all | From overflow | Selects all **visible** (filtered/sorted) entries |
| Tapping empty pane space | Make pane active | Make pane active (selection retained) |

The contextual bar appears as soon as `selectedPaths` is non-empty and
disappears when it becomes empty.

### 3.4 Copy and move

**In split mode (fast path)**

1. Long-press items in Pane A; the toolbar shows `Copy → B` / `Move → B`.
2. Tap Copy/Move (or the middle arrow buttons).
3. The destination is the **other pane's current directory** — no dialog.
4. If any basename already exists there, a conflict dialog appears:
   Replace / Keep both (numbered suffix) / Skip.
5. The progress strip reports bytes copied; Cancel stops between chunks.
6. On success both panes refresh, the source selection clears, and a snackbar
   reports the destination.

**In single mode**

1. Select items → Copy / Move.
2. A destination dialog opens with an editable absolute path and chips for
   “This pane” and (in split) “Other pane”. Copy to another location chooses
   any valid folder.
3. Conflict preflight and progress are identical.

Move first attempts an atomic `File/Directory.rename`. Only `EXDEV`
(cross-volume, e.g. internal storage → SD card) triggers a streaming
copy-then-delete fallback. Permission errors surface instead of silently
duplicating data.

Guardrails: a folder cannot be copied/moved into itself or its own subtree;
source == destination is rejected. Symlinks are skipped in v1.

### 3.5 Delete

1. Select items → Delete.
2. Confirmation lists up to three names and warns it cannot be undone.
3. Deletion is recursive for folders; root `/` is explicitly rejected.
4. Both panes refresh; the operation is cancellable between items.

### 3.6 Rename

1. Select exactly one item → Rename.
2. Dialog is prefilled with the current name; empty names and slashes are
   rejected.
3. If the target name exists, the current implementation keeps both by adding
   ` (1)` automatically (`ConflictPolicy.keepBoth`). A follow-up can replace
   this with an explicit conflict prompt.

### 3.7 Compress (ZIP)

1. Select one or more items → Compress.
2. Dialog shows item count and total file bytes, an archive name prefilled from
   the selection, and an editable destination (current/other pane chips).
3. `.zip` is appended when missing; an existing archive gets a unique name.
4. `ZipFileEncoder` runs inside `Isolate.run`, so UI stays responsive.
5. The progress strip is indeterminate while building (the encoder does not
   emit granular progress), then both panes refresh.

### 3.8 Extract (ZIP / RAR)

1. Select a single `.zip` or `.rar` → Extract.
2. The dialog reads the archive for a preview: format, file count, uncompressed
   size, first five entries, and the encryption indicator.
3. If headers are encrypted or the file is a RAR with encrypted headers, the
   preview shows the error and a “Retry with password” action.
4. Choose destination, optional password, “Create a folder for extracted
   files”, and conflict policy (Replace / Keep both / Skip).
5. **Root handling**: if all entries already live under one top-level folder,
   no extra archive-name wrapper is added. Otherwise the archive name is used.
6. ZIP is extracted entry by entry from an `InputFileStream` (no full-file read).
   RAR is extracted by native UnRAR into a system-temp staging folder, then
   merged into the destination with the chosen conflict policy.
7. On success the snackbar offers **Open**, which navigates the active pane to
   the output folder.

### 3.9 Share

1. Select one or more **files** → Share.
2. Folders are rejected with guidance to ZIP them first.
3. Dart calls `com.superfileexplorer/native` → Kotlin builds
   `ACTION_SEND` (one) or `ACTION_SEND_MULTIPLE` (many).
4. Every file is converted with
   `FileProvider.getUriForFile(..., "$packageName.fileprovider", ...)`;
   MIME type is derived from the extension (`*/*` fallback).
5. The target intent carries `FLAG_GRANT_READ_URI_PERMISSION` and a `ClipData`
   list so apps that read the clip receive access too.

### 3.10 Search, sort, and locations

* **Search** (app bar) opens an inline field that filters the active pane's
  current directory live, case-insensitive. Clearing restores the listing.
  Recursive search is a v2 item; the architecture supports adding it to
  `FileSystemRepository` without changing widgets.
* **Sort** bottom sheet: Name / Size / Date modified / Type and Ascending.
  Folders always sort before files. Picking the active field flips direction.
* **Locations** bottom sheet: internal storage, mounted SD volumes discovered
  under `/storage`, and `Download`, `Documents`, `Pictures`, `DCIM`, `Music`,
  `Movies` when present. Selecting one navigates the active pane.

### 3.11 Feedback and accessibility

* Persistent progress strip with label, detail, determinate/indeterminate bar,
  and Cancel.
* Success/error snackbars; errors use the error-container colour.
* Tooltips on every icon-only control.
* Large tap targets (tiles ~56px minimum; compact nav icons are 30px visual
  with Material tap-target expansion).
* Material 3 light/dark themes follow the system.
* No text-only colour cues: selection has both tint and a check icon/border.

---

## 4. Android integration

### 4.1 Manifest

```xml
<uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE"
    android:maxSdkVersion="32" />
<uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE"
    android:maxSdkVersion="29" />
<uses-permission android:name="android.permission.MANAGE_EXTERNAL_STORAGE" />

<application
    android:label="Super File Explorer"
    android:requestLegacyExternalStorage="true" ...>

    <provider
        android:name="androidx.core.content.FileProvider"
        android:authorities="${applicationId}.fileprovider"
        android:exported="false"
        android:grantUriPermissions="true">
        <meta-data
            android:name="android.support.FILE_PROVIDER_PATHS"
            android:resource="@xml/file_paths" />
    </provider>
</application>
```

`res/xml/file_paths.xml`:

```xml
<paths xmlns:android="http://schemas.android.com/apk/res/android">
    <external-path name="primary_external" path="." />
    <root-path name="device_storage" path="/" />
</paths>
```

`root-path` is intentionally broad because removable volumes live at
`/storage/XXXX-XXXX`. FileProvider itself is `exported=false`; the app grants
access **per URI and per intent**, and no provider URI is public by default.
For a stricter production profile, replace `root-path` with per-volume paths
(or move sharing to SAF/MediaStore).

### 4.2 Native share/open channel

Dart (`NativeFileChannel`):

```dart
static const _channel = MethodChannel('com.superfileexplorer/native');

Future<void> shareFiles(List<String> paths) =>
    _channel.invokeMethod<void>('shareFiles', {'paths': paths});

Future<void> openFile(String path) =>
    _channel.invokeMethod<void>('openFile', {'path': path});
```

Kotlin (`MainActivity`):

```kotlin
MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
  .setMethodCallHandler { call, result ->
    when (call.method) {
      "shareFiles" -> shareFiles(call, result)
      "openFile" -> openFile(call, result)
      else -> result.notImplemented()
    }
  }

private fun uriFor(file: File): Uri =
  FileProvider.getUriForFile(this, "$packageName.fileprovider", file)

// one file: ACTION_SEND + EXTRA_STREAM
// many:    ACTION_SEND_MULTIPLE + putParcelableArrayListExtra
intent.type = mimeType
intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
intent.clipData = buildClipData(uris)
startActivity(Intent.createChooser(intent, "Share via"))
```

`openFile` uses the same FileProvider URI and `ACTION_VIEW`; the UI reports
“No installed app can open this file” when Android cannot resolve a viewer.

### 4.3 Runtime permissions

`StorageAccessService` branches on `Build.VERSION.SDK_INT`:

| Android | Permission | Notes |
|---|---|---|
| 6–9 (API 23–28) | `READ/WRITE_EXTERNAL_STORAGE` | Legacy full access at runtime |
| 10 (29) | `READ/WRITE_EXTERNAL_STORAGE` + `requestLegacyExternalStorage` | Legacy flag matters |
| 11–12 (30–32) | `MANAGE_EXTERNAL_STORAGE` | Opens “All files access” settings |
| 13+ (33+) | `MANAGE_EXTERNAL_STORAGE` | `READ_MEDIA_*` is media-only and insufficient |

The app never auto-opens settings on first launch; `StoragePermissionGate`
explains why full access is needed, offers Grant, a Check-again action, and an
Open-settings path after permanent denial. It re-checks on app resume.

**SAF fallback (designed, not implemented):** use
`ACTION_OPEN_DOCUMENT_TREE`, `takePersistableUriPermission`, and a
`DocumentFile`-backed repository for folders that `MANAGE_EXTERNAL_STORAGE`
cannot reach (`Android/data`, `Android/obb` on Android 11+) and for Play Store
distribution where All-files access is restricted. Keep the repository
interface so panes do not change.

---

## 5. Archive strategy in detail

### 5.1 ZIP — `archive` 4.7.1

* **Create**: `Isolate.run` → `ZipFileEncoder.create()`,
  `addDirectory(..., includeDirName: true, followLinks: false)`,
  `addFile(...)`, `close()`. Streams from disk; no whole-archive byte buffer.
  Progress is indeterminate because the encoder runs off-isolate.
* **Inspect**: `InputFileStream` + `ZipDecoder.decodeStream(password: ...)`;
  maps entries to `ArchiveEntryInfo` and closes the stream.
* **Extract**: decode entry metadata, then for each file use
  `OutputFileStream` + `entry.writeContent(output)`. Reports bytes written.
* **Password**: `archive` handles ZipCrypto and AES/ZIP encrypted entries.
  Wrong/missing passwords surface as `ArchivePasswordException` and are mapped
  to a friendly retry message.
* **Conflicts**: overwrite (delete target first), keep both (numbered name),
  skip. Applied before writing each entry.
* **Zip-slip defense**: rejects absolute paths, `..` segments, drive letters,
  and any normalized path outside the chosen root. Directory traversal entries
  are skipped, not written.
* **Limit**: no explicit decompression-bomb limit in v1. A production build
  should pass `maxSize` where available or enforce a per-entry/extracted-total
  cap before writing.

### 5.2 RAR — `flutter_rar` 0.2.1 (native UnRAR)

* Supports **RAR4 and RAR5**, password-protected archives, and encrypted
  headers (`rar -hp`); returns entry metadata and extracted paths.
* **No RAR creation** (proprietary algorithm). The UI only offers ZIP for
  compression.
* **No multi-volume support**; the service maps that error to a clear message.
* Native extraction writes directly, without a per-file conflict callback.
  Therefore the service extracts into a unique system-temp staging directory
  and then merges into the destination, applying the same conflict policy and
  progress reporting. Staging is deleted in a `finally` block.
* Native RAR work cannot be cancelled mid-call; cancel is checked before and
  after extraction and during the merge.

Alternative considered: `junrar` (pure Java) — does not support RAR5.
`archive` does not support RAR at all. `libarchive` wrappers exist but were not
used because the chosen plugin exposes the needed RAR5/password behavior and
builds cleanly on this Android toolchain.

---

## 6. Edge cases and handling

| Situation | Current behavior | Follow-up |
|---|---|---|
| Name conflict on copy/move | Preflight `findConflicts`; dialog: replace / keep both / skip | Add “apply to all” and per-item detail |
| Name conflict on extract | Same policy, applied per file; RAR goes through staging merge | Remember last policy per session |
| Rename to an existing name | Automatically `name (1).ext` | Prompt with conflict options |
| Password-protected ZIP/RAR | Password field + preview retry; friendly error on wrong password | Biometric/password vault is out of scope |
| Encrypted headers on RAR | Preview fails until password supplied; extraction passes it to UnRAR | — |
| Large file copy | `File.openRead` → `openWrite` streaming, byte progress, cancel between chunks | Copy in isolate + foreground notification |
| Large ZIP creation | Background isolate; indeterminate progress | SendPort progress + cancel |
| Large ZIP extraction | Per-entry progress, cancel between entries; decoding runs on UI isolate in v1 | Move whole extraction to isolate with progress port |
| RAR extraction cancellation | Cooperative only before/after native call and during merge | Native cancel plumbing |
| App killed mid-operation | Partial destination remains; no journal/resume | WorkManager/foreground service + temp-file journal |
| Storage full / read-only SD | `ENOSPC` and `EROFS` mapped to actionable messages | Free-space precheck |
| Permission denied (`EACCES`) | “Grant full storage access” message | Navigate directly to the app settings page |
| Cross-volume move (EXDEV) | Streaming copy then delete | Preserve progress granularity for the copy phase |
| Folder into its own subtree | Rejected before work starts | — |
| ZIP destination inside a selected folder | Rejected before encoding (prevents the archive including itself) | Offer an auto-suggested safe destination |
| Deleting `/` | Rejected | Also reject storage roots |
| Symlinks | Skipped during copy/move; shown as entries | Optional “follow safe symlinks” |
| Source disappears mid-operation | Skipped; other items continue | Report per-item failures |
| Zip Slip / absolute archive paths | Sanitized and skipped | Add an extraction report |
| Unknown/unsupported archive | Extract button only enabled for `.zip`/`.rar`; service throws clear error | Add 7z/tar |
| Huge archive (>200 entries) | Dialog warns extraction may take minutes | Estimated time + background mode |
| Filter with no matches | Dedicated empty state + Clear search | — |
| Stale async listings | Per-pane generation counter | — |
| Multi-window / pane switch mid-operation | Operation targets captured at start; both panes refresh on completion | Allow queued operations |
| SAF-only folders (`Android/data`) | Not accessible in v1 | Document-tree access |
| SD card mounted read-only | Write error surfaces with explanation | Offer read-only browsing mode |

---

## 7. Key code map and snippets

### 7.1 Split-pane state

`lib/features/explorer/application/explorer_state.dart`

```dart
class PaneState {
  final String directory;
  final List<FileEntry> entries;
  final Set<String> selectedPaths;
  final FileSortField sortField;
  final bool sortAscending;
  final PaneLayout layout;
  final String filter;
  final List<String> history;
  final int historyIndex;

  List<FileEntry> get visibleEntries { /* filter + folders-first sort */ }
}

class ExplorerState {
  final ExplorerViewMode viewMode;
  final PaneId activePane;
  final Map<PaneId, PaneState> panes;
  final bool showHidden;
}
```

`ExplorerController` exposes navigation, per-pane layout/sort/filter, selection,
and refresh. Example:

```dart
Future<void> openDirectory(PaneId id, String directory) async {
  state = state.copyWith(activePane: id);
  await _loadPane(id, directory, recordHistory: true);
}

void toggleSelection(PaneId id, String path) {
  state = state.copyWith(activePane: id);
  _updatePane(state.pane(id).toggleSelected(path));
}
```

### 7.2 Cross-pane transfer (UI)

```dart
final sources = explorer.active.selectedPaths.toList();
final target = explorer.inactive.directory;   // split fast path

final conflicts = await service.findConflicts(sources, target);
final policy = conflicts.isEmpty
    ? ConflictPolicy.keepBoth
    : await showConflictDialog(context, conflicts: conflicts);

final result = await operations.run(
  label: 'Copying ${sources.length} item(s)',
  task: (progress, cancelled) => service.copy(
    sources: sources,
    targetDir: target,
    conflictPolicy: policy,
    onProgress: progress,
    isCancelled: cancelled,
  ),
);
```

### 7.3 Operation controller

`OperationController.run` accepts the service callback, throttles progress to
80 ms, exposes `cancel()`, refreshes loaded panes after success, and resets the
strip in `finally`. `OperationState.fraction == null` means indeterminate.

### 7.4 FileProvider and share

See [§4.1](#41-manifest) and [§4.2](#42-native-shareopen-channel). Actual files:

* `android/app/src/main/AndroidManifest.xml`
* `android/app/src/main/res/xml/file_paths.xml`
* `android/app/src/main/kotlin/com/example/nex_file/MainActivity.kt`
* `lib/core/platform/native_file_channel.dart`

### 7.5 Running

```bash
flutter pub get
flutter run -d <android-device>
# On first launch: Grant access → All files access → Allow
```

Build and checks:

```bash
flutter analyze
flutter test
flutter build apk --debug
```

Current verification result:

* `flutter analyze` — no issues.
* `flutter test` — 6 tests pass (4 pane-state, 1 ZIP round-trip, 1 explorer/split-pane widget test).
* `flutter build apk --debug` — success, APK at
  `build/app/outputs/flutter-apk/app-debug.apk`.
* Runtime behavior on a physical device (permission flow, FileProvider share
  targets, RAR extraction) has **not** been device-tested in this environment.

### 7.6 Branding / release checklist

1. Change `applicationId` and `namespace` from `com.example.nex_file`.
2. Change `android:label` if needed (already “Super File Explorer”).
3. Add release signing; current release config uses debug keys.
4. Review the `FileProvider` root path and `MANAGE_EXTERNAL_STORAGE`
   declaration (Play Store requires a justified declaration; SAF is the
   policy-friendly alternative).
5. Add an app icon and splash screen.
6. Run `flutter test` and a real-device smoke test of:
   permission grant/revoke, SD-card write, copy to other pane, conflict policy,
   ZIP round-trip, RAR with password, multi-file share, and open-with.

---

## 8. Known limitations and next steps

**Search** — v1 filters the current folder in memory. Next: async recursive
search in `FileSystemRepository` with cancellation and a results view; do not
block the listing stream.

**Background execution** — operations live with the Flutter process. Next:
foreground service (`FOREGROUND_SERVICE_DATA_SYNC` +
notification) or WorkManager for copy/compress/extract, plus a persisted queue
and resumable temp files. This is required for multi-GB archives.

**SAF** — implement a `DocumentFile` repository adapter and persisted tree
permissions for restricted directories and Play-compliant distribution.

**Isolate extraction** — move ZIP extraction into an isolate with a SendPort
for progress and cancellation; native RAR cancellation needs UnRAR callback
plumbing.

**Undo/trash** — deletion is permanent. Add a trash directory or
MediaStore-based deletion with undo.

**Archive breadth** — add 7z/tar/tar.gz create/extract, multi-volume RAR,
archive integrity testing, and a searchable in-archive tree.

**File details** — add a properties sheet (permissions, MIME, checksum,
recursive folder size); folder sizes currently show as 0.

**Media** — thumbnails and a built-in image/video/PDF viewer.

**Quality** — integration tests for permission flows and FileProvider sharing,
plus a real-device test matrix (Android 10, 12, 14, 15/16, SD card, large file,
encrypted RAR).
