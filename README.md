# Nex File

Nex File adalah aplikasi pengelola berkas berbasis Flutter yang ditujukan
terutama untuk Android. Aplikasi ini menyediakan tampilan satu panel maupun dua
panel, sehingga berkas bisa dijelajahi dan dikelola tanpa sering berpindah
folder. Proyek juga memiliki kerangka target Flutter untuk desktop dan web;
fitur akses penyimpanan dan integrasi native saat ini berfokus pada Android.

<p align="center">
  <img src="assets/icon/icon.png" alt="Ikon aplikasi Nex File" width="160">
</p>

## Fitur

- Menjelajahi penyimpanan internal dan lokasi umum; tampilan panel dapat berupa
  daftar atau grid.
- Mode satu panel dan dua panel responsif dengan navigasi, riwayat, breadcrumb,
  pengurutan, serta seleksi berkas per panel.
- Operasi berkas: salin, pindahkan, hapus, ganti nama, dan buat folder.
- Membuat arsip ZIP serta melihat isi dan mengekstrak arsip ZIP/RAR.
- Opsi tujuan ekstraksi dan kebijakan saat nama berkas berbenturan.
- Antrean operasi berurutan yang disimpan di penyimpanan aplikasi, checkpoint,
  progres, serta jeda dan lanjutkan untuk operasi yang didukung.
- Filter cepat untuk folder yang sedang dibuka, pemilih lokasi, dan tema terang
  maupun gelap.
- Berbagi beberapa berkas melalui Android `FileProvider`.

## Struktur proyek

```text
.
├── android/                 Konfigurasi Android dan kode native Kotlin
├── assets/icon/             Ikon master aplikasi
├── docs/                    Spesifikasi teknis dan batasan versi
├── ios/                     Konfigurasi target iOS Flutter
├── lib/
│   ├── app.dart             Konfigurasi MaterialApp dan tema
│   ├── main.dart            Entry point aplikasi
│   ├── core/                Utilitas, tema, akses penyimpanan, dan platform
│   └── features/
│       ├── explorer/        Navigasi folder, state panel, dan UI explorer
│       ├── operations/      Operasi berkas, arsip, dan antrean
│       └── permissions/     Gate izin akses penyimpanan
├── linux/                   Runner Linux
├── macos/                   Runner dan aset macOS
├── test/                    Unit test dan widget test
├── web/                     Runner, manifest, dan ikon web
├── windows/                 Runner Windows
├── analysis_options.yaml    Aturan analisis Dart
└── pubspec.yaml             Metadata, dependensi, dan konfigurasi Flutter
```

### Gambaran arsitektur

Kode aplikasi dikelompokkan berdasarkan fitur dengan pemisahan tanggung jawab
ringan:

- **Explorer** mengelola daftar folder, navigasi, seleksi, dan state kedua panel.
- **Operations** menangani perubahan berkas dan arsip. Controller mengoordinasi
  progres dan antrean; layanan data menjalankan operasi filesystem.
- **Core** berisi komponen lintas fitur seperti tema, utilitas path, akses
  penyimpanan, serta komunikasi dengan layanan native Android.
- **Permissions** mengatur pemeriksaan dan permintaan akses penyimpanan.

State dan dependency injection menggunakan Riverpod. Akses filesystem utama
menggunakan `dart:io`; ekstraksi RAR dan integrasi notifikasi/berbagi memakai
komponen native Android.

## Menjalankan aplikasi

Pastikan Flutter SDK tersedia, lalu jalankan dari root proyek:

```bash
flutter pub get
flutter devices
flutter run -d <android-device>
```

Pada Android, berikan izin **All files access** saat diminta agar aplikasi dapat
mengelola berkas secara penuh. Android 11 ke atas mengatur izin ini melalui
halaman pengaturan sistem.

## Pengembangan dan pengujian

```bash
flutter analyze
flutter test
flutter run -d <android-device>
```

Test yang tersedia mencakup state panel, tampilan explorer, operasi arsip,
checkpoint pekerjaan, serta pemulihan dan antrean operasi.

## Build Android

Build debug:

```bash
flutter build apk --debug
```

Build rilis:

```bash
flutter build apk --release
flutter build appbundle --release
```

Hasil APK berada di `build/app/outputs/flutter-apk/`, sedangkan Android App
Bundle berada di `build/app/outputs/bundle/`.

## Batasan saat ini

- Pencarian/filter hanya berlaku pada folder yang sedang dibuka, bukan pencarian
  rekursif.
- Pekerjaan yang terhenti karena proses aplikasi mati tidak otomatis dilanjutkan;
  pekerjaan tersimpan dan dapat dilanjutkan dari antrean bila didukung.
- Akses melalui Storage Access Framework untuk `Android/data` dan `Android/obb`
  belum tersedia.
- Kata sandi arsip terenkripsi tidak disimpan dalam data antrean, sehingga perlu
  dimasukkan kembali bila pekerjaan tersebut perlu dijalankan ulang.
- Runner iOS, desktop, dan web tersedia, tetapi aplikasi dan integrasi native
  saat ini belum memiliki dukungan fitur setara Android.

Lihat [spesifikasi teknis](docs/SUPER_FILE_EXPLORER_SPEC.md) untuk rincian
arsitektur, alur antarmuka, dan batasan implementasi.
