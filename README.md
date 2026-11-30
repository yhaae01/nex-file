# Nex File

Nex File adalah aplikasi pengelola berkas modern berbasis Flutter yang ditujukan terutama untuk platform Android. Aplikasi ini kini dilengkapi dengan **Dashboard Awal** cerdas berbasis kategori & pemantauan kapasitas penyimpanan, serta **File Explorer** canggih dengan mode satu panel (*Single-Pane*) maupun dua panel (*Dual/Split-Pane*) untuk produktivitas maksimal.

<p align="center">
  <img src="assets/icon/icon.png" alt="Ikon aplikasi Nex File" width="160">
</p>

---

## Fitur Utama

### 1. Dashboard & Pemantauan Penyimpanan
- **Deteksi Storage Real-time:** Menampilkan kartu penyimpanan untuk **Internal Storage** dan **External SD Card** (bila terpasang) menggunakan API native Android (`StatFs` dan `StorageManager`).
- **Indikator Kapasitas & Penggunaan:** Menampilkan teks kapasitas `Sisa: XX.XX GB / XXX GB` dan *progress bar* visual dengan indikator warna dinamis.
- **Navigasi Cepat:** Men-tap kartu penyimpanan langsung membuka File Explorer pada *root path* volume tersebut.

### 2. Grouping Kategori Berkas & Kustomisasi Fleksibel
- **Kategori Bawaan:** Pengelompokan instan berkas **Images**, **Videos**, **Music**, **Documents**, **Aplikasi (APK)**, dan **Archives**, lengkap dengan jumlah item di masing-masing kategori.
- **Tampilan Daftar File Kategori:** Membuka kategori menampilkan seluruh berkas terkait dengan pencarian nama, pengurutan (waktu, ukuran, nama), aksi pembukaan, pembagian, serta fitur **Buka di Folder (Reveal in Explorer)**.
- **Atur / Kustomisasi Kategori:**
  - Sembunyikan atau tampilkan kategori bawaan maupun custom.
  - Ubah urutan tampilan kategori (*drag & drop*).
  - Tambah kategori custom baru (nama, daftar ekstensi, folder cakupan opsional, dan pilihan ikon).
  - Konfigurasi tersimpan secara persisten di penyimpanan lokal aplikasi (`dashboard_categories.json`).

### 3. Dukungan Instalasi Berkas APK, XAPK, dan APKM
- **Package Installer Native:** Membuka file APK langsung memicu Package Installer resmi Android tanpa gagal diam-diam.
- **Sesuai Standar Android Modern:**
  - Mendeklarasikan izin `REQUEST_INSTALL_PACKAGES`.
  - Menggunakan Content URI via `FileProvider` dengan konfigurasi jalur lengkap (`root-path`, `external-path`, `files-path`, `cache-path`).
  - Dilengkapi verifikasi izin sumber tidak dikenal (`canRequestPackageInstalls()`) dengan pengarahan otomatis ke pengaturan sistem Android jika belum aktif.
- **Dukungan Split APK Bundles (XAPK / APKM):** Instalasi berkas multi-APK / *split APK bundles* menggunakan native Android `PackageInstaller.Session`.

### 4. File Explorer Dual-Pane & Manajemen Berkas
- **Mode Single & Split Pane:** Jelajahi dua folder sekaligus secara berdampingan untuk transfer berkas antar panel secara cepat.
- **Operasi Berkas Lengkap:** Salin, pindahkan, hapus, ganti nama, buat folder, serta kompresi ZIP dan ekstraksi ZIP/RAR.
- **Antrean Operasi Latar Belakang:** Antrean operasi berurutan dengan checkpoint, progres, foreground service, serta kemampuan jeda dan lanjutkan.
- **Berbagi Berkas:** Kirim satu atau banyak berkas sekaligus melalui Android Share Sheet.

---

## Struktur Proyek

```text
.
├── android/                 Konfigurasi Android, FileProvider, dan handler native Kotlin
├── assets/icon/             Ikon master aplikasi
├── docs/                    Spesifikasi teknis dan catatan arsitektur
├── ios/                     Konfigurasi target iOS Flutter
├── lib/
│   ├── app.dart             Konfigurasi MaterialApp, tema, dan root gate
│   ├── main.dart            Entry point aplikasi
│   ├── core/                Utilitas, tema, platform channel, dan layanan izin
│   └── features/
│       ├── dashboard/       Dashboard, model kategori, repository, dan UI kustomisasi
│       ├── explorer/        Navigasi folder, dual-pane state, dan UI file explorer
│       ├── operations/      Operasi berkas, ekstraksi arsip, dan antrean pekerjaan
│       └── permissions/     Gate izin akses penyimpanan penuh (All Files Access)
├── linux/                   Runner Linux
├── macos/                   Runner macOS
├── test/                    Unit test dan widget test
├── web/                     Runner dan manifest web
├── windows/                 Runner Windows
├── analysis_options.yaml    Aturan linting Dart
└── pubspec.yaml             Metadata dependensi Flutter
```

---

## Menjalankan Aplikasi

Pastikan Flutter SDK (>= 3.13.5 / Flutter 3.47+) telah terpasang.

1. **Unduh dependensi:**
   ```bash
   flutter pub get
   ```

2. **Jalankan di perangkat atau emulator Android:**
   ```bash
   flutter devices
   flutter run -d <device-id>
   ```

3. **Izin Penyimpanan:**
   Saat pertama kali dibuka di Android 11 ke atas, berikan izin **All files access** (*Kelola semua berkas*) agar aplikasi dapat mengelola penyimpanan perangkat secara penuh.
   Saat menginstal file APK untuk pertama kalinya, izinkan **Install unknown apps** (*Instal aplikasi tidak dikenal*) pada halaman Pengaturan yang diarahkan oleh aplikasi.

---

## Pengujian dan Kualitas Kode

Menjalankan analisis statis:
```bash
flutter analyze
```

Menjalankan seluruh unit test dan widget test:
```bash
flutter test
```

Pengujian mencakup:
- Pemetaan dan kecocokan ekstensi kategori berkas (`dashboard_category_test.dart`).
- Rendering Dashboard, kartu storage, dan navigasi kategori (`dashboard_screen_test.dart`).
- State panel explorer, seleksi berkas, dan filter (`pane_state_test.dart`, `explorer_screen_test.dart`).
- Kompresi dan ekstraksi arsip (`archive_service_test.dart`).
- Antrean operasi, checkpoint, dan pemulihan operasi (`operation_queue_test.dart`, `file_operation_resume_test.dart`).

---

## Build Android

Build APK Debug:
```bash
flutter build apk --debug
```

Build APK Rilis:
```bash
flutter build apk --release
```

Build Android App Bundle (AAB):
```bash
flutter build appbundle --release
```

Berkas APK hasil build berada di direktori `build/app/outputs/flutter-apk/`.

---

## Lisensi & Catatan

Aplikasi ini dikembangkan untuk penggunaan pribadi dan eksperimen file management tingkat lanjut di Android menggunakan Flutter.
