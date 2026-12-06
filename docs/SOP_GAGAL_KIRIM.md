# SOP gagal kirim, retur, dan pembatalan pesanan

Disepakati dengan Faris pada 2026-12-05. Status: tahap 1 dan 2 sudah berjalan di produksi (migrasi 027 dan 028); tahap 3 berjalan di produksi (migrasi 029); tahap 4 berjalan di produksi (migrasi 030); tahap 5 berjalan di produksi (migrasi 031). Yang sudah ada di sistem
dicatat di bagian "Keadaan sekarang".

## Keputusan

| Hal | Keputusan |
|---|---|
| Percobaan kirim | Maksimal 3 kali per pengiriman ke satu tujuan. Tiap percobaan wajib bukti: foto lokasi, titik GPS, dan waktu (otomatis). |
| Ajukan pulang | Setelah percobaan ke-3 gagal, kurir mengajukan pulang ke sales pemilik pesanan. |
| Keputusan sales | Setuju pulang dengan memilih nasib pesanan: **batalkan** atau **tunda** (kembali ke antrean inventory untuk dijadwalkan ulang). Atau menolak. |
| Sales menolak | Kurir mendapat satu percobaan tambahan, jam batas waktu dimulai ulang, lalu kurir mengajukan pulang lagi. Ada batas jumlah penolakan supaya kurir tidak tertahan terus. |
| Batas waktu | Dihitung sejak kurir mengajukan pulang. Diatur BM per cabang, bawaan 3 jam. Habis tanpa jawaban sales: pesanan batal otomatis dan kurir boleh pulang. |
| Barang pulang | Barang berstatus "dalam perjalanan pulang". Stok bertambah hanya setelah inventory menerima retur (cek jumlah dan kondisi). Yang rusak masuk karantina dan tidak menambah stok. |
| Omzet | Diakui saat **Terkirim**. Disetujui penuh dihitung sebagai pesanan masuk. Gagal dan batal tidak perlu menarik omzet. |
| Pembatalan pesanan yang sudah disetujui penuh | Diajukan sales atau supervisor dengan alasan wajib, diputus BM cabang. Yang mengajukan tidak boleh memutuskan sendiri. Setelah berangkat, pembatalan lewat jalur retur. |

## Alur gagal kirim

1. Kurir tiba di tujuan dan mencatat percobaan 1 (foto, GPS, waktu, alasan dari daftar).
2. Percobaan 2 dan 3 dengan cara yang sama.
3. Kurir mengajukan pulang. Jam batas waktu mulai. Sales menerima permintaan.
4. Sales memutuskan:
   - Setuju, batalkan: pesanan batal, kurir pulang.
   - Setuju, tunda: pesanan kembali ke "perlu disiapkan" setelah retur diterima, kurir pulang.
   - Menolak: satu percobaan tambahan, kembali ke langkah 3.
5. Tidak ada jawaban sampai batas waktu: pesanan batal otomatis, kurir boleh pulang.
6. Kurir sampai gudang. Inventory menerima retur per barang: jumlah baik, jumlah rusak.
7. Stok bertambah sebesar jumlah baik. Jumlah rusak masuk karantina.

Alasan percobaan dipilih dari daftar, tidak diketik bebas: toko tutup, penerima tidak ada, alamat salah atau
tidak ketemu, customer menolak, kendala kendaraan atau cuaca. Kendala internal (kendaraan, cuaca) tidak
dihitung sebagai percobaan.

## Keadaan sekarang (per migrasi 026)

- Gagal ditandai kurir dengan teks alasan bebas, tanpa bukti dan tanpa percobaan berulang.
- Stok langsung dicatat masuk saat ditandai gagal, padahal barang masih di truk.
- Omzet dicatat ke `penjualan` saat pesanan disetujui penuh (trigger `pesanan_ke_penjualan`) dan tidak pernah
  ditarik bila gagal atau batal.
- Pesanan disetujui tidak bisa dibatalkan; status pesanan hanya draft, diajukan, disetujui, ditolak.

## Tahap pengerjaan

Urut menurut ketergantungan. Tiap tahap satu atau beberapa migrasi bernomor, dengan tes SQL dan tes Flutter.

1. **Omzet saat terkirim.** Ubah trigger `penjualan`, sesuaikan data lama (pesanan disetujui yang belum
   terkirim ditarik dari `penjualan`), sesuaikan label di dashboard dan Analisa.
2. **Pembatalan pesanan disetujui oleh BM.** Status `dibatalkan`, pembatalan reservasi stok bila sudah
   disiapkan, riwayat dengan alasan dan pelaku.
3. **Terima retur oleh inventory.** Status tujuan "dalam perjalanan pulang", form terima retur (baik dan
   rusak), karantina, stok bertambah hanya dari jumlah baik. Menggantikan pengembalian stok otomatis saat gagal.
4. **Percobaan kirim dan ajukan pulang.** Tabel percobaan dengan foto (penyimpanan Storage), GPS, waktu, alasan.
   Permintaan pulang, keputusan sales, penolakan dengan percobaan tambahan.
5. **Batas waktu otomatis.** Pengaturan jam per cabang oleh BM, pekerjaan terjadwal di database (pg_cron) untuk
   pembatalan otomatis.

## Keputusan tambahan (2026-12-05)

- Sales boleh menolak pengajuan pulang paling banyak 2 kali; setelah itu kurir boleh pulang tanpa persetujuan.
- BM mengatur batas waktu antara 1 dan 12 jam per cabang (bawaan 3 jam).

## Belum diputuskan

- Notifikasi ke sales saat kurir mengajukan pulang. Aplikasi belum punya push; sementara sales melihat
  permintaan di Beranda. Perlu keputusan bila batas waktu pendek.
- Pembayaran (tunai di tempat, piutang) belum dimodelkan. Customer yang menolak bayar saat ini hanya bisa
  ditangani sebagai gagal kirim.
- Kamera di HP belum teruji; bukti foto bergantung padanya.

## Tahap 4 sebagaimana dibangun (migrasi 030)

- `catat_percobaan`: alasan dari daftar, foto di bucket privat `bukti-kirim` (jalur `pengiriman/stop/berkas`, hanya kurir tujuan itu yang menulis), GPS wajib, jarak ke customer dihitung bila customer punya titik lokasi. Kendala kendaraan atau cuaca tidak dihitung.
- `ajukan_pulang`: boleh bila percobaan terhitung sudah 3 (ditambah 1 per penolakan sales) atau ada catatan kendala internal, supaya kurir yang kendaraannya mogok tidak tertahan. Batas jawab = jam batas cabang (`cabang.batas_pulang_jam`, bawaan 3, rentang 1 sampai 12).
- `putuskan_pulang`: sales pemilik pesanan atau Owner. Batalkan = pesanan `dibatalkan` dengan riwayat pembatalan; tunda = pesanan tetap disetujui dan kembali ke antrean setelah retur diterima; tolak wajib beralasan, paling banyak 2 kali. Setelah 2 penolakan, pengajuan berikutnya langsung ditunda otomatis tanpa pemutus.
- Gagal kirim sekali ketuk (`selesaikan_stop(..., false)`) tidak lagi diterima.
- Belum ada: notifikasi ke sales, kompres foto di sisi server.

## Tahap 5 sebagaimana dibangun (migrasi 031)

- `atur_batas_pulang(cabang, jam)`: Owner atau BM cabang itu, 1 sampai 12 jam. Berlaku untuk pengajuan berikutnya; pengajuan yang sudah berjalan memakai batas saat diajukan. Di app: menu akun BM, "Batas jawab pulang".
- `private.proses_pulang_kadaluarsa()` dijalankan pg_cron tiap menit (`pulang-kadaluarsa`): pengajuan menunggu yang lewat `batas_at` dibatalkan lewat jalur yang sama dengan keputusan sales (pesanan dibatalkan, tujuan gagal, retur dibuat), tanpa pemutus. Satu pengajuan yang gagal diproses tidak menghentikan yang lain.
- Ekstensi `pg_cron` diaktifkan oleh migrasi ini.
