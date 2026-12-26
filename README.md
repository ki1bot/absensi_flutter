# Absensi Siswa

Absensi Siswa merupakan aplikasi mobile untuk membantu sekolah mengelola kehadiran siswa menggunakan kartu QR Code. Sistem menyediakan pencatatan masuk dan pulang, pengelolaan data akademik, laporan kehadiran, serta informasi kehadiran bagi orang tua atau wali.

Aplikasi dikembangkan menggunakan Flutter dan Firebase dengan konsep multi-tenant sehingga beberapa sekolah dapat menggunakan layanan yang sama tanpa berbagi data.

## Informasi Aplikasi

| Informasi     | Keterangan          |
| ------------- | ------------------- |
| Nama aplikasi | Absensi Siswa       |
| Versi         | 1.2.0+2             |
| Platform      | Android             |
| Bahasa        | Dart dan JavaScript |
| Framework     | Flutter             |
| Backend       | Firebase            |
| Database      | Cloud Firestore     |
| Developer     | Rifqi Susanto       |

## Fitur

- Registrasi sekolah dan aktivasi akun melalui email.
- Login dan pemulihan kata sandi.
- Pengelolaan pengguna berdasarkan role.
- Pengelolaan tahun ajaran, kelas, dan kalender sekolah.
- Pengelolaan siswa dan orang tua atau wali.
- Impor data siswa melalui Excel.
- Penerbitan, penggantian, dan pencetakan kartu QR Code.
- Absensi masuk dan pulang.
- Deteksi keterlambatan.
- Koreksi kehadiran dengan alasan.
- Riwayat dan laporan kehadiran.
- Ekspor laporan ke Excel.
- Notifikasi kehadiran kepada orang tua.
- Masa uji coba dan pengelolaan langganan.
- Administrasi platform dan audit aktivitas.

Fitur yang terdapat dalam source code tetap harus melalui pengujian sebelum digunakan pada lingkungan production.

## Pengguna

Aplikasi menyediakan enam jenis pengguna:

1. Admin sekolah.
2. Kepala sekolah.
3. Guru.
4. Petugas absensi.
5. Orang tua atau wali.
6. Super Admin.

Siswa tidak memerlukan akun aplikasi. Kehadiran dicatat melalui kartu QR Code yang dipindai oleh petugas sekolah.

## Teknologi

- Flutter dan Dart.
- Material UI.
- Firebase Authentication.
- Cloud Firestore.
- Cloud Functions for Firebase.
- Firebase Cloud Messaging.
- Firebase Hosting untuk kebutuhan Android App Links.
- Node.js.
- Nodemailer.

Firebase Hosting tidak digunakan sebagai website produk maupun dashboard administrasi.

## Persyaratan Development

Siapkan perangkat dengan:

- Flutter SDK yang mendukung Dart 3.14.4.
- Android SDK dan Android Emulator.
- JDK yang kompatibel dengan Gradle project.
- Node.js 22.
- npm.
- Firebase CLI.
- Python 3 untuk utilitas konfigurasi staging.

Periksa instalasi Flutter:

```sh
flutter doctor -v
flutter devices
```

## Instalasi Dependensi

Jalankan dari root project.

```sh
flutter pub get
npm --prefix functions ci
npm --prefix rules-test ci
```

## Menjalankan Aplikasi Lokal

Gunakan emulator Android dan proyek Firebase sintetis agar pengujian tidak melibatkan data sekolah asli.

```sh
ANDROID_SERIAL=emulator-5554 bash scripts/local.sh demo
```

Sesuaikan ID emulator dengan hasil flutter devices.

Untuk menjalankan server pengembangan dan Flutter secara terpisah:

Terminal pertama:

```sh
bash scripts/local.sh server
```

Terminal kedua:

```sh
flutter run -d emulator-5554 --flavor local
```

Flavor local menggunakan Firebase Authentication dan Firestore Emulator. Notifikasi FCM perangkat dinonaktifkan pada mode ini.

## Pengujian

```sh
flutter analyze
flutter test
bash scripts/local.sh test
bash scripts/local.sh load
```

Jalankan pengujian dengan emulator lain yang menggunakan port terkait dalam keadaan berhenti.

## Build Android

Build APK debug:

```sh
flutter build apk --debug --flavor production
```

Build Android App Bundle:

```sh
flutter build appbundle --release --flavor production
```

Build release memerlukan konfigurasi penandatanganan Android yang valid sebelum didistribusikan kepada pengguna.
