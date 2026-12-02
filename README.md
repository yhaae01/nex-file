<div align="center">

<img src="assets/icon/icon.png" alt="Ikon Nex File" width="140">

# Nex File

**File manager dua panel untuk Android, dibangun dengan Flutter.**

Jelajahi dua folder sekaligus, kelola berkas dengan antrean operasi yang bisa dilanjutkan,
dan pantau kapasitas penyimpanan dari satu dashboard.

[![Flutter](https://img.shields.io/badge/Flutter-3.47+-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.13+-0175C2?logo=dart&logoColor=white)](https://dart.dev)
[![Android](https://img.shields.io/badge/Android-7.0%2B-3DDC84?logo=android&logoColor=white)](https://developer.android.com)
[![State](https://img.shields.io/badge/State-Riverpod-4B3F72)](https://riverpod.dev)
[![Arsitektur](https://img.shields.io/badge/Arsitektur-Feature--first%20%2B%20Clean-0F766E)](#arsitektur)

</div>

---

## Ringkasan

Nex File adalah aplikasi pengelola berkas untuk Android yang menempatkan produktivitas
di depan: dashboard penyimpanan, pengelompokan berkas per kategori, dan file explorer
*single-pane* maupun *dual-pane* dalam satu aplikasi. Semua operasi berkas berjalan
melalui lapisan layanan yang dapat diuji, dengan antrean persisten yang tahan terhadap
gangguan proses.

- **Platform utama:** Android (minSdk 24) — target iOS, Linux, macOS, web, dan Windows
  tersedia sebagai runner Flutter, belum menjadi fokus pengujian.
- **Status:** proyek pribadi, sedang dikembangkan. Lihat [batasan yang diketahui](#batasan-yang-diketahui).

## Tangkapan layar

| Dashboard penyimpanan | Daftar berkas per kategori |
|:---:|:---:|
| <img src="assets/screenshots/dashboard.png" width="300" alt="Dashboard Nex File: kartu Internal Storage dan enam kategori berkas"> | <img src="assets/screenshots/category-images.png" width="300" alt="Daftar berkas kategori Images dengan ukuran, tanggal, dan lokasi"> |
| **Explorer satu panel** | **Explorer dua panel** |
| <img src="assets/screenshots/explorer-single-pane.png" width="300" alt="File explorer satu panel di folder Download"> | <img src="assets/screenshots/explorer-dual-pane.png" width="300" alt="File explorer dua panel dengan panel A di Download dan panel B di root penyimpanan"> |

<sub>Diambil pada emulator Android 16 (API 36) menggunakan data contoh.</sub>

## Fitur

### Dashboard & penyimpanan
- Kartu penyimpanan **Internal** dan **External SD Card** (bila terpasang) dengan data
  native Android melalui `StatFs` dan `StorageManager`.
- Indikator `Sisa: XX.XX GB / XXX GB`, *progress bar*, dan warna dinamis sesuai tingkat
  pemakaian.
- Tap kartu penyimpanan langsung membuka explorer pada *root* volume tersebut.

### Kategori berkas
- Kategori bawaan: **Images**, **Videos**, **Music**, **Documents**, **APK**, dan
  **Archives**, lengkap dengan jumlah item.
- Daftar berkas per kategori dengan pencarian, pengurutan (waktu, ukuran, nama), aksi
  buka, bagikan, dan **Reveal in Explorer**.
- Kustomisasi kategori: sembunyikan/tampilkan, ubah urutan (*drag & drop*), tambah
  kategori baru (nama, ekstensi, folder cakupan, ikon).
- Konfigurasi persisten di `dashboard_categories.json`.

### Instalasi paket
- APK dibuka melalui **Package Installer** resmi Android, bukan gagal diam-diam.
- Content URI via `FileProvider` dengan jalur `root-path`, `external-path`, `files-path`,
  dan `cache-path`.
- Pemeriksaan `canRequestPackageInstalls()` dengan pengarahan ke pengaturan sistem bila
  izin **Install unknown apps** belum aktif.
- Dukungan *split APK bundle* (**XAPK / APKM**) via `PackageInstaller.Session`.

### File explorer
- Mode **single-pane** dan **split-pane** untuk transfer antar panel.
- Salin, pindahkan, hapus, ganti nama, buat folder, kompres ZIP, serta ekstrak ZIP/RAR.
- **Antrean operasi persisten:** dieksekusi berurutan, menyimpan *checkpoint*, berjalan di
  bawah *foreground service*, dan mendukung jeda/lanjutkan.
- Berbagi satu atau banyak berkas melalui Android Share Sheet.

## Stack

| Kebutuhan | Pilihan | Versi |
|---|---|---|
| UI | Flutter / Material 3 | 3.47+ |
| State & DI | `flutter_riverpod` | `^3.5.0` |
| Filesystem | `dart:io` + `MANAGE_EXTERNAL_STORAGE` | SDK |
| ZIP | `archive` (pure Dart, streaming encoder) | `^4.7.1` |
| RAR | `flutter_rar` (UnRAR native; ekstrak saja) | `^0.2.1` |
| Izin | `permission_handler` | `^12.0.1` |
| Deteksi SDK | `device_info_plus` | `^13.3.0` |
| Path | `path` | `^1.9.1` |
| Persistensi antrean | `path_provider` + JSON atomik | `^2.1.6` |
| Integrasi Android | Kotlin `MethodChannel` + `dataSync` foreground service | — |

> `permission_handler` dipin di 12.x karena 13.x memerlukan `compileSdk 37`, sementara
> proyek masih menggunakan `compileSdk 36`. Akan ditinjau setelah upgrade AGP.

## Arsitektur

Feature-first dengan lapisan ringan ala clean architecture: `domain` (kontrak & model),
`data` (implementasi I/O), `application` (controller Riverpod), dan `presentation`
(widget). Widget tidak pernah memanggil `dart:io` secara langsung — semua mutasi melewati
controller dan service, sehingga mudah diuji dan alurnya satu arah.

```text
Dashboard / Explorer (ConsumerWidget)
        │ ref.watch
        ▼
ExplorerController ──► FileSystemRepository ──► dart:io
        │
        └──► FileOperationService ──► ArchiveService ──► archive (ZIP)
                                                     └─► flutter_rar (RAR)

OperationQueueController ──► checkpoint JSON + ForegroundOperationService
        └──► OperationController ──► progress, cancel, refresh
```

Spesifikasi teknis lengkap, termasuk model state, alur UI, dan strategi arsip, ada di
[`docs/SUPER_FILE_EXPLORER_SPEC.md`](docs/SUPER_FILE_EXPLORER_SPEC.md).

## Struktur proyek

```text
.
├── android/                 Manifest, FileProvider, dan handler native Kotlin
├── assets/icon/             Ikon master aplikasi
├── docs/                    Spesifikasi teknis dan catatan arsitektur
├── lib/
│   ├── app.dart             MaterialApp, tema, dan root gate
│   ├── main.dart            Entry point
│   ├── core/                Tema, path utils, platform channel, akses penyimpanan
│   └── features/
│       ├── dashboard/       Dashboard, kategori, repository, dan UI kustomisasi
│       ├── explorer/        Navigasi folder, state pane, dan UI explorer
│       ├── operations/      Operasi berkas, arsip, dan antrean pekerjaan
│       └── permissions/     Gate izin All Files Access
├── test/                    Unit test dan widget test
├── analysis_options.yaml    Aturan linting Dart
└── pubspec.yaml             Metadata dan dependensi
```

## Memulai

**Prasyarat**

- Flutter SDK 3.47+ (Dart 3.13+) — cek dengan `flutter --version`
- Android SDK dengan perangkat/emulator **Android 7.0 (API 24)** atau lebih baru

**Langkah**

```bash
# 1. Unduh dependensi
flutter pub get

# 2. Cek perangkat yang tersedia
flutter devices

# 3. Jalankan aplikasi
flutter run -d <device-id>
```

**Izin yang dibutuhkan**

| Izin | Kapan | Tujuan |
|---|---|---|
| **All files access** (*Kelola semua berkas*) | Saat pertama membuka aplikasi di Android 11+ | Mengelola seluruh penyimpanan perangkat |
| **Install unknown apps** | Saat pertama menginstal APK | Membuka Package Installer sistem |

Aplikasi mengarahkan ke halaman Pengaturan yang tepat bila izin belum aktif.

## Kualitas kode

```bash
flutter analyze   # analisis statis
flutter test      # seluruh unit & widget test
```

Cakupan pengujian saat ini:

| Area | Berkas |
|---|---|
| Pemetaan ekstensi kategori | `dashboard_category_test.dart` |
| Render dashboard, kartu storage, navigasi kategori | `dashboard_screen_test.dart` |
| State pane, seleksi, dan filter | `pane_state_test.dart`, `explorer_screen_test.dart` |
| Kompresi & ekstraksi arsip | `archive_service_test.dart` |
| Antrean, checkpoint, dan pemulihan operasi | `operation_queue_test.dart`, `operation_job_test.dart`, `file_operation_resume_test.dart` |

## Build Android

```bash
flutter build apk --debug       # APK debug
flutter build apk --release     # APK rilis
flutter build appbundle --release  # AAB untuk distribusi
```

Artefak APK tersedia di `build/app/outputs/flutter-apk/`.

## Batasan yang diketahui

Dicatat secara eksplisit agar ekspektasi jelas dan arah pengembangan berikutnya terukur:

- **Pencarian** masih memfilter folder aktif di memori; pencarian rekursif asinkron belum
  tersedia.
- **Antrean** dipulihkan secara eksplisit lewat aksi *Resume* setelah proses mati; belum
  ada auto-resume atau eksekusi di isolate terpisah untuk arsip berukuran besar.
- **Akses folder terbatas** belum memakai Storage Access Framework (SAF), sehingga
  distribusi lewat Play Store masih perlu penyesuaian kebijakan.
- **Hapus berkas bersifat permanen** — belum ada trash/undo.
- **Arsip:** hanya ekstraksi RAR (tanpa pembuatan RAR), belum ada 7z/tar.

Rencana dan detail teknis tiap butir ada di bagian *Known limitations and next steps* pada
[spesifikasi](docs/SUPER_FILE_EXPLORER_SPEC.md#8-known-limitations-and-next-steps).

## Lisensi

Dikembangkan untuk penggunaan pribadi dan eksperimen manajemen berkas tingkat lanjut di
Android. Belum ada lisensi distribusi yang diberikan.
