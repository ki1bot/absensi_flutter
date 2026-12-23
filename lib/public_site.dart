import 'package:material_ui/material_ui.dart';

import 'ui.dart';

class PublicSite extends StatelessWidget {
  const PublicSite({super.key, required this.account});

  final Widget account;

  void openAccount(BuildContext context) {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => account));
  }

  void openPage(BuildContext context, String title, List<Widget> children) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PageBody(title, children, maxWidth: 760),
      ),
    );
  }

  Widget item(IconData icon, String title, String body) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon, color: brandColor),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: Text(body),
  );

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;

    return PageBody(
      'Absensi Siswa',
      [
        Text(
          'Catat kedatangan siswa dengan kartu QR.',
          style: type.headlineLarge?.copyWith(fontWeight: FontWeight.w700),
        ),

        Text(
          'Kelola data siswa, pindai kartu di gerbang, '
          'dan pantau catatan masuk dari satu sistem.',
          style: type.titleMedium,
        ),

        Text(
          'Saat ini tersedia untuk pilot absensi masuk. '
          'Absensi pulang dan layanan berlangganan '
          'masih dalam pengembangan.',
          style: type.bodyMedium,
        ),

        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: () => openAccount(context),
            child: const Text('Masuk atau daftar sekolah'),
          ),
        ),

        const SizedBox(height: 20),

        Text('Fitur yang tersedia', style: type.titleLarge),

        Panel(
          child: Column(
            children: [
              item(
                Icons.groups_outlined,
                'Data siswa',
                'Impor, cari, dan perbarui daftar siswa.',
              ),

              const Divider(),

              item(
                Icons.qr_code_scanner,
                'Absensi masuk',
                'Kartu QR unik dan pemindaian '
                    'dengan validasi server.',
              ),

              const Divider(),

              item(
                Icons.family_restroom_outlined,
                'Akses wali',
                'Lihat catatan masuk anak yang '
                    'telah ditautkan.',
              ),

              const Divider(),

              item(
                Icons.receipt_long_outlined,
                'Laporan harian',
                'Periksa waktu masuk dan '
                    'ekspor laporan Excel.',
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            OutlinedButton(
              onPressed: () => openPage(context, 'Rencana harga', [
                const Text(
                  'Usulan paket sesuai rancangan '
                  'produk. Belum berlaku sebagai '
                  'layanan aktif.',
                ),

                const Panel(child: Text('Free Trial · Rp0 / 7 hari')),

                const Panel(
                  child: Text(
                    'Standard · Rp25.000 / '
                    '30 hari per sekolah',
                  ),
                ),

                const Text(
                  'Pembayaran dan aktivasi '
                  'langganan belum tersedia.',
                ),
              ]),
              child: const Text('Rencana harga'),
            ),

            OutlinedButton(
              onPressed: () => openPage(context, 'Bantuan', [
                const Text(
                  'Administrator: daftar sekolah, '
                  'verifikasi email, impor daftar '
                  'siswa, terbitkan kartu, lalu '
                  'buka sesi masuk.',
                ),

                const Text(
                  'Petugas: daftarkan akun, '
                  'verifikasi email, dan berikan '
                  'UID kepada administrator '
                  'sekolah untuk memperoleh akses.',
                ),

                const Text(
                  'Orang tua: minta administrator '
                  'sekolah menautkan akun Anda '
                  'dengan anak yang sesuai.',
                ),

                const Text(
                  'Jika hasil pindai belum '
                  'terkonfirmasi, periksa catatan '
                  'server sebelum memindai ulang.',
                ),
              ]),
              child: const Text('Bantuan'),
            ),
          ],
        ),
      ],

      actions: [
        TextButton(
          onPressed: () => openAccount(context),
          child: const Text('Masuk'),
        ),
      ],

      maxWidth: 1000,
    );
  }
}
