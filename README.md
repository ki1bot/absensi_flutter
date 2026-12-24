# Absensi Siswa 1.2

Satu aplikasi Flutter Android untuk admin sekolah, guru, kepala sekolah, petugas, wali dan Super Admin. Siswa membawa kartu QR fisik. Backend menggunakan Firebase Authentication, Firestore, Cloud Functions dan Firebase Cloud Messaging.

**Perhatian untuk instalasi pilot.** Versi ini memindahkan akses data ke API. Jangan menerbitkan aturan Firestore baru secara terpisah ke proyek lama. Klien pilot akan kehilangan akses. Lakukan simulasi migrasi, verifikasi data dan siapkan rollback terlebih dahulu. Lihat [panduan teknis](TECH_STACK.md) dan [hasil uji](VERIFIKASI.md).

## Menjalankan Android secara lokal

Siapkan Flutter dengan Dart 3.14.4 atau lebih baru yang kompatibel, Android SDK, JDK 21+, Node 22 dan npm. Jalankan dari root proyek. Buka emulator Android dengan kamera virtual, lalu lihat ID perangkat melalui `flutter devices`.

```sh
flutter pub get
npm --prefix functions ci
npm --prefix rules-test ci
ANDROID_SERIAL=emulator-5554 bash scripts/local.sh demo
```

Sesuaikan ID perangkat. Skrip menyalakan emulator Auth dan Firestore untuk proyek `demo-absensi`, API lokal serta Flutter. Tunggu sampai terminal menampilkan akun sintetis enam peran. Kredensial hanya berlaku untuk sesi pengujian tersebut. Tautan email uji muncul di terminal lokal. Gunakan intent ADB yang diarahkan ke aplikasi untuk tautan domain lokal yang tidak dipublikasikan. Jangan gunakan email, kartu atau data siswa asli. FCM perangkat tidak aktif di mode ini. Saat menutup dan membuka ulang emulator Firebase, keluar dari sesi lama bila diminta.

Untuk menjalankan API dan aplikasi di terminal terpisah, gunakan `bash scripts/local.sh server` lalu `flutter run -d emulator-5554 --flavor local`. Mode emulator hanya tersedia untuk debug dan memakai host Android Emulator 10.0.2.2. Build biasa memerlukan API cloud yang telah dikonfigurasi untuk proyek Firebase Android.

Lihat [panduan staging](STAGING.md) untuk Firebase Hosting, Android App Links, SMTP dan FCM.

## Panduan singkat

1. **Daftar sekolah.** Isi sekolah, nama administrator, jam masuk dan email. Baca ketentuan, setujui dan kirim formulir. Buka tautan sekali pakai dari email dalam 15 menit, lalu buat kata sandi di aplikasi. Trial berjalan sejak aktivasi. Gunakan Reset kata sandi bila sudah punya akun.
2. **Siapkan tahun dan jadwal.** Buka Akun → Akademik. Aktifkan tahun ajaran, tambahkan kelas dan periksa jam masuk, toleransi, batas masuk, pulang, zona, hari sekolah dan hari libur. Sesudah ada entri atau sesi ditutup manual, perubahan jadwal berlaku esok hari.
3. **Isi siswa.** Gunakan Siswa → Tambah siswa atau Impor Excel. Unduh templat, pertahankan NIS dan NISN sebagai teks dan gunakan kode kelas aktif. Perbaiki konflik melalui laporan kesalahan. Berkas maksimal 5 MB dan 5.000 baris data. Ulangi berkas yang sama bila jaringan terputus di tengah impor. Baris identik dilewati. Email wali pada berkas hanya menjadi isian awal.
4. **Siapkan kartu.** Di daftar siswa, pilih kelas dan buka Kartu QR sesuai filter. Simpan PDF atau cetak. Di detail siswa, lihat QR atau terbitkan ulang kartu hilang. Kartu lama langsung dicabut. Bagikan kartu hanya kepada penerima yang sah. Arsipkan siswa yang keluar. Untuk siswa yang diaktifkan kembali, terbitkan kartu baru.
5. **Berikan akses.** Buka Akun → Pengguna dan wali. Untuk guru, pilih tahun dan kelas serta izin pindai atau koreksi. Untuk wali, buka detail siswa → Wali dan undangan. Verifikasi identitas penerima di sekolah. Penerima mendaftar dengan alamat yang diundang, masuk, lalu memilih Terima undangan. Kode undangan berlaku 48 jam. Akun yang sudah masuk sekolah lain dapat membuka Akun → Ganti sekolah atau terima undangan.
6. **Pindai.** Dari Beranda, pilih Pindai kartu dan mode Masuk atau Pulang. Pastikan identitas di layar cocok dengan siswa. Tunggu konfirmasi server. Bila koneksi bermasalah, pilih Periksa kembali di server. Selama gangguan berkepanjangan catat waktu dengan prosedur sekolah dan minta admin merekonsiliasi data. Jangan menganggap layar memuat sebagai bukti berhasil.
7. **Koreksi dan laporan.** Pilih siswa pada Absensi, isi waktu setempat atau pilih izin, sakit atau pembatalan, lalu masukkan alasan. Admin dapat mencatat pulang tanpa masuk sebagai pengecualian. Periksa Akun → Audit. Di Laporan pilih tanggal acuan, periode, kelas, nama atau NIS dan status, lalu Ekspor Excel. Minggu dimulai Senin. Simpan berkas di lokasi yang hanya dapat dibuka petugas berwenang.
8. **Pantau anak.** Wali dapat mengizinkan notifikasi, membuka Riwayat, atau memilih pemberitahuan untuk melihat catatan anak. Nama dan waktu tidak ditampilkan pada layar terkunci. Bila akses keliru segera minta admin mencabut hubungan.
9. **Langganan.** Di Akun → Langganan, lihat sisa layanan dan petunjuk pembayaran, kemudian masukkan referensi transfer. Super Admin mencocokkan bukti pembayaran secara terpisah, lalu memverifikasi atau menolak dengan alasan. Setelah kedaluwarsa, admin masih dapat membaca dan mengekspor riwayat serta mengajukan perpanjangan.

## Pengujian

Jalankan perintah berikut secara bergantian dengan emulator demo yang sudah dihentikan.

```sh
flutter analyze
flutter test
bash scripts/local.sh test
bash scripts/local.sh load
flutter build apk --debug
flutter build appbundle --release
```

Pada uji aturan, pesan `PERMISSION_DENIED` memang diharapkan. Perhatikan status akhir skrip. Build release tanpa konfigurasi penandatanganan menghasilkan paket unsigned. Jangan distribusikan paket unsigned atau debug kepada pengguna produksi.
