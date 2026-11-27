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
| Queue persistence | `path_provider` + JSON | `^2.1.6` | Atomic job file in the app support directory |
| Background notification | Kotlin foreground service | — | `dataSync` FGS; Dart keeps the file I/O |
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
  platform/foreground_operation_service.dart  FGS start/update/stop channel
  storage/storage_access_service.dart Permission matrix
  theme/, utils/

features/explorer/
  domain/                            FileEntry, QuickLocation, repository contract
  data/local_file_system_repository.dart
  application/explorer_state.dart    Immutable PaneState / ExplorerState
  application/explorer_controller.dart Riverpod Notifier: panes, nav, selection
  presentation/explorer_screen.dart  App bar, queue UI, split layout, flows
  presentation/widgets/              BrowserPane, breadcrumb, transfer bar, toolbars

features/operations/
  domain/archive_service.dart        Preview/ExtractOptions/ArchiveService
  domain/file_operation.dart         OperationResult, error mapping
  domain/operation_job.dart          Serializable queue job + checkpoint
  data/dart_archive_service.dart     archive + flutter_rar implementation
  data/file_operation_service.dart   Copy/move/delete/rename/compress/extract
  data/operation_queue_store.dart    Atomic JSON queue persistence
  application/operation_controller.dart Progress, cancellation, refresh
  application/operation_queue_controller.dart Sequential runner + resume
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

OperationQueueController (Notifier<OperationQueueState>)
  ├── restores pending jobs; interrupted running jobs become paused
  ├── executes jobs sequentially through OperationController
  ├── persists checkpoints after each top-level item / archive output
  └── ForegroundOperationService ──► dataSync notification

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

### 2.5 Background operations and the resumable queue

Copy, move, delete, ZIP compress, and extract go through a persisted queue.
Rename, new folder, and share stay inline. The queue is deliberately small:

```dart
class OperationJob {
  final String id;
  final OperationJobKind kind;   // copy, move, delete, compress, extract
  final String label;
  final Map<String, dynamic> payload;     // paths, conflict policy, flags
  final Map<String, dynamic> checkpoint;  // completed items / output paths
  final OperationJobStatus status;        // pending, running, paused, completed, failed
  final String detail;
  final String? error;
  final double? fraction;
}
```

* Jobs are saved atomically to
  `<app-support-dir>/operation_queue.json`. Finished jobs beyond the newest 50
  are pruned; queued, paused, and failed jobs are retained until removed by the
  user.
* Only one job runs at a time. New submissions append to the queue and their
  Future completes when that job reaches a terminal state.
* The Kotlin `OperationForegroundService` is started for the drain, with type
  `dataSync` and a low-importance progress notification. It owns the
  notification/lifecycle only: the Flutter engine still performs all file I/O.
  Progress updates call the running service instance directly, so they keep
  working when the activity is in the background.
* Cancellation marks the active job `paused`, persists its checkpoint, and
  pauses the drain; jobs behind it stay `pending` until Resume. The app bar
  queue icon shows an attention badge; an in-app banner offers **View** and
  **Resume**. The queue sheet can resume or remove paused, failed, and pending
  jobs and can clear completed ones.
* On app start, `pending` jobs are restored and run automatically. A job that
  was `running` when the process died is conservatively marked `paused`; the user
  chooses when to resume it.

Resume semantics:

| Kind | Checkpoint / resume behavior |
|---|---|
| Copy / Move | Granularity is the **top-level selected item**. Completed items are skipped. A planned destination that is only partially written is deleted and recopied before its source is copied again. Move treats all planned destinations existing with missing sources as already complete. |
| Delete | Idempotent: missing paths are skipped; re-running continues through the list. |
| Compress | The output `.zip` path is chosen once and checkpointed. A resumed job deletes the partial archive and encodes again, so there is no duplicate archive. |
| Extract | The extraction root is chosen once and checkpointed. A resumed job removes that root only when the job created it and it is not the user's destination directory; a pre-existing wrapper folder is never deleted. |

Passwords are held in memory only and are **never** serialized. On restore, any
unfinished encrypted extract job is marked failed with a password-required
error, because the password is gone. The job must be removed and the archive
submitted again. This is an intentional trade-off.

Limitations are explicit: the foreground service reduces the chance of Android
killing the process while the app is backgrounded; it does not make the queue
immortal. If the process is killed, recovery comes from the persisted spec on
next launch, not from a background Dart isolate. ZIP compression runs in a
short-lived isolate, but ZIP extraction and RAR work still run on the Flutter UI
isolate, so a very large archive can still make the UI less responsive.

---

## 3. UI / UX and interaction flows

### 3.1 Screen anatomy

Single-pane:

```
┌──────────────────────────────────────────────┐
│ Super File Explorer   [split] [search] [queue] [⋯] │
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

The queue button in the app bar carries an attention badge for pending, paused,
and failed jobs. When resumable jobs exist and nothing is processing, a banner
below the app bar offers **View** / **Resume**. The queue bottom sheet lists each
job's kind, status, detail, progress, and Resume/Remove actions; completed jobs
can be cleared.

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
5. The job enters the persisted queue and starts (or waits for earlier jobs).
   The progress strip reports bytes copied; Cancel pauses between chunks and
   keeps a resume checkpoint.
6. On success both panes refresh, the source selection clears, and a snackbar
   reports the destination. If the job was paused, the snackbar links to the
   queue instead.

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
4. The job is queued; both panes refresh on success. Cancel pauses between
   items, and resuming skips paths that are already gone.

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
5. The job is queued and its output path is checkpointed before encoding. The
   progress strip is indeterminate while building (the encoder does not emit
   granular progress), then both panes refresh. Cancellation is cooperative
   before/after the isolate; a resumed job replaces the partial archive.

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
7. The job is queued. Its stable output root is checkpointed so a resume can
   remove the job-owned partial folder and extract again.
8. On success the snackbar offers **Open**, which navigates the active pane to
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
* Queue attention badge and resume banner for interrupted/pending work.
* Success/error snackbars; errors use the error-container colour. A paused job
  says its progress was saved and links to the queue.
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
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_DATA_SYNC" />
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />

<application
    android:label="Super File Explorer"
    android:requestLegacyExternalStorage="true" ...>

    <service
        android:name=".OperationForegroundService"
        android:exported="false"
        android:foregroundServiceType="dataSync" />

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

On Android 13+, `POST_NOTIFICATIONS` is requested when the first queued
operation starts the foreground service. Denial does not stop the file
operation; Android simply hides the progress notification.

**SAF fallback (designed, not implemented):** use
`ACTION_OPEN_DOCUMENT_TREE`, `takePersistableUriPermission`, and a
`DocumentFile`-backed repository for folders that `MANAGE_EXTERNAL_STORAGE`
cannot reach (`Android/data`, `Android/obb` on Android 11+) and for Play Store
distribution where All-files access is restricted. Keep the repository
interface so panes do not change.

### 4.4 Foreground operation service

Dart wrapper (`lib/core/platform/foreground_operation_service.dart`) uses the
channel `com.superfileexplorer/foreground`:

```dart
Future<void> start({required String title, required String text});
Future<void> update({required String title, required String text, int progress});
Future<void> stop();
```

`start` requests notification permission once, then calls
`startForegroundService` with `ACTION_START`. Kotlin owns a low-importance channel
and a single notification; the content intent returns to `MainActivity`.

```kotlin
class OperationForegroundService : Service() {
    companion object {
        @Volatile var instance: OperationForegroundService? = null
    }

    override fun onCreate() { instance = this; createChannel() }

    override fun onStartCommand(...): Int {
        startForeground(NOTIFICATION_ID, buildNotification())
        started = true
        return START_NOT_STICKY
    }

    fun updateFromDart(title: String, text: String, progress: Int) {
        if (!started) return
        notificationManager.notify(NOTIFICATION_ID, buildNotification())
    }

    fun stopFromDart() { stopForeground(STOP_FOREGROUND_REMOVE); stopSelf() }
}
```

`MainActivity` calls `instance.updateFromDart(...)` / `stopFromDart()` directly
for updates. Calling `startService` for every progress tick would hit Android's
background-service start restrictions once the activity is backgrounded.
`START_NOT_STICKY` avoids restarting an empty service after process death; queue
recovery happens in Dart on the next launch. The service contains no file logic.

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
| Large file copy | `File.openRead` → `openWrite` streaming, byte progress, cancel between chunks; queued with a foreground notification | Copy in isolate + per-chunk resume journal |
| Large ZIP creation | Queued; deterministic output path; `Isolate.run`; indeterminate progress; cancel before/after the isolate | SendPort progress + isolate cancellation |
| Large ZIP extraction | Queued; stable output root checkpoint; per-entry progress, cancel between entries; decoding runs on UI isolate in v1 | Move whole extraction to isolate with progress port |
| RAR extraction cancellation | Cooperative only before/after native call and during merge | Native cancel plumbing |
| App killed mid-operation | Persisted queue restores on next launch; a running job becomes paused. Resume skips completed top-level items and recopies planned partial destinations. Foreground service reduces eviction but is not sticky. | Temp-file journal that can distinguish completed partial files; optional auto-resume |
| Encrypted archive job after process death | Password is memory-only, so the job cannot resume; it fails with a password-required error and must be submitted again | Session password vault with explicit opt-in |
| Notification permission denied (13+) | File operation continues; progress notification may be hidden | In-app warning on first denial |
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
| Huge archive (>200 entries) | Dialog warns extraction may take minutes; extraction is queued with foreground progress | Estimated time + isolate extraction |
| Filter with no matches | Dedicated empty state + Clear search | — |
| Stale async listings | Per-pane generation counter | — |
| Multi-window / pane switch mid-operation | Operation targets captured at start; jobs run sequentially; both panes refresh on completion | — |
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

final queue = ref.read(operationQueueProvider.notifier);
final result = await queue.enqueueCopy(
  sources: sources,
  targetDir: target,
  conflictPolicy: policy,
);
```

### 7.3 Operation controller

`OperationController.run` accepts the service callback, throttles progress to
80 ms, exposes `cancel()`, refreshes loaded panes after success, and resets the
strip in `finally`. `OperationState.fraction == null` means indeterminate.

`OperationQueueController` owns the serialized queue. `enqueueCopy`, `enqueueMove`,
`enqueueDelete`, `enqueueCompress`, and `enqueueExtract` return a Future that
completes when that job becomes completed, failed, or paused. A single `_drain`
loop starts the foreground service, runs the next pending job through
`OperationController`, persists checkpoints, and stops the service when no jobs
remain. `restore()` loads the JSON file, marks previously running jobs paused,
and auto-drains pending jobs.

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
* `flutter test` — 15 tests pass (4 pane-state, 1 ZIP round-trip, 2 job
  serialization, 3 copy/move resume, 4 queue integration/recovery, 1 explorer/
  split-pane widget test).
* `flutter build apk --debug` — success, APK at
  `build/app/outputs/flutter-apk/app-debug.apk`. This compiles the Kotlin
  `OperationForegroundService` and packages the manifest/service declaration.
* Runtime behavior on a physical device (permission flow, FileProvider share
  targets, RAR extraction, notification updates, background execution) has
  **not** been device-tested in this environment.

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
   minimize the app during a large copy and watch the notification, cancel and
   resume from the banner, force-stop/relaunch and resume a paused job,
   ZIP round-trip, RAR with password, multi-file share, and open-with.

---

## 8. Known limitations and next steps

**Search** — v1 filters the current folder in memory. Next: async recursive
search in `FileSystemRepository` with cancellation and a results view; do not
block the listing stream.

**Background execution** — copy, move, delete, ZIP compress, and extract are
persisted in a sequential queue and run under a `dataSync` foreground service
with a progress notification. Remaining: auto-resume after process death
(currently an explicit Resume action), password re-entry for encrypted jobs,
true background-isolate execution for archive encoding/extraction, and
WorkManager if jobs must outlive the process. This matters for multi-GB
archives and slow SD cards.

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
