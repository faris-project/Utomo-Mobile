# Audit presentasi Utomo Mobile (mode demo, web)

Tanggal: 2026-12-07. Sasaran: https://utomo-mobile.farisofficial22.workers.dev/ (build web demo, data tiruan). Penguji: scenario-tester. Tidak ada kode diubah, tidak ada commit, tidak ada data produksi disentuh.

## Cakupan dan batas

Diuji lewat Chrome, klik langsung:
- Inventory: Beranda, Stok (terima barang, hitung stok, label QR, detail produk), Pesanan, siapkan barang, Pengiriman (buat pengiriman), Cuti (ajukan).
- Sales: Beranda (clock in, keputusan pulang), Customer (tambah, detail, cari, check-in, Retensi), Pesanan baru, ubah pesanan.
- Kurir: Beranda, Pengiriman (muat via ketik kode, berangkat, terkirim, sheet gagal kirim), Pesanan.
- Supervisor: Beranda, Pesanan, Analisa (Wilayah, Sales), Kelola (Kelola user).
- BM: Beranda, setujui dan tolak pesanan.
- RM: Beranda, setujui pesanan, Analisa (Wilayah, Sales).
- Owner: Beranda (seluruh kartu), setujui pesanan, Kelola, Data karyawan, terbitkan surat peringatan.
- HR pusat: Beranda, Kehadiran, Cuti (Saya dan Semua).
- Ponsel 360 px lewat iframe 360 px (jendela Chrome tidak bisa lebih sempit dari 500 px): Owner, Kurir, HR. Lebar 688 px (mode rail) untuk semua peran di atas.

Tidak diuji: HR cabang (tidak ada kartu login terpisah di demo), tombol Ambil foto (kamera) dan Scan QR, Kebijakan HR (sudah dicek sesi lalu), keputusan cuti oleh BM/Owner/Supervisor, pesanan ditolak lalu diajukan ulang oleh sales, mode nyata (Supabase), izin lokasi ditolak, offline, layar lebar di atas 1000 px. Semua temuan di bawah berasal dari demo; yang bersumber dari data demo diberi tanda (DATA).

Waktu muat: halaman 200 OK sekitar 0,7 detik, `main.dart.js` 1,3 MB (tanpa kompres, `max-age=0`); aplikasi tampil sekitar 3 sampai 4 detik. Console: tidak ada error. Ambil lokasi GPS di formulir customer butuh sekitar 10 detik (spinner tanpa teks).

## Temuan

Keparahan: BLOKIR = berisiko menggagalkan presentasi; SEDANG = terlihat dan mengganggu; KECIL = kosmetik.

| ID | Peran | Layar | Langkah | Keparahan | Saran |
|---|---|---|---|---|---|
| A-001 | Inventory (juga HR, Owner untuk cuti) | Cuti dan izin, dialog Ajukan | Login Inventory, menu profil, Cuti dan izin, ketuk Ajukan saat pertama kali. Kolom Jenis abu-abu dan tidak bisa dipilih; Batal lalu Ajukan lagi baru terisi. Penyebab: `_FormCutiState._daftar` memakai `ref.read(jenisCutiProvider).value` sekali, tanpa menunggu provider selesai (`cuti_page.dart` sekitar baris 372). | SEDANG (BLOKIR bila cuti didemokan dan klik pertama gagal) | Gunakan `ref.watch`, atau tampilkan spinner sampai `jenisCutiProvider` selesai; jangan buka dialog sebelum daftar ada. |
| A-002 | Owner | Beranda, Perbandingan cabang | Login Owner, gulir ke Perbandingan cabang. Nama cabang tampil `mlg`, `cbn`, `smn` (kode huruf kecil), hanya Purbalingga bernama utuh. Kartu "Macet" menulis "(menunggu rm)" huruf kecil. | SEDANG | Tampilkan nama cabang dan label peran (RM) dari tabel; (DATA) isi nama cabang demo. |
| A-003 | Owner | Beranda | Judul "Semua cabang (1)" pada render pertama (lebar 688), lalu 4 cabang pada Perbandingan cabang dan "Semua cabang (4)" pada layar ponsel. Hitungan cabang tidak konsisten antar layar. Chip filter cabang muncul di ponsel tapi tidak di lebar 688. | SEDANG | Samakan sumber hitungan; pastikan filter cabang konsisten di semua lebar. |
| A-004 | RM, BM, Owner | Beranda | Cabang yang sama (Purbalingga) menunjukkan angka beda: BM "Rp 5,1 jt, 3 pesanan terkirim", Sales "Rp 3,9 jt", RM dan Owner "Rp 29,4 jt, 6 pesanan, Pesanan masuk 8 (Rp 37,1 jt)", Kurir dan Inventory "Rp 3,9 jt dari 10 pesanan diputuskan". Analisa memuat "Omzet 6 bulan Rp 14,5 M" dan "30 hari terakhir" pada judul yang sama. Klien yang membandingkan layar akan melihat selisih. | SEDANG (DATA) | Seragamkan data demo supaya jumlah turun konsisten dari Owner ke RM ke BM ke Sales; atau jelaskan cakupan angka. |
| A-005 | Sales, BM, Owner | Analisa, tab Sales | Chip Omzet, Kunjungan, Retensi hanya mengganti urutan; baris tetap menampilkan omzet dan "67% customer dikunjungi" yang sama. Judul "30 hari terakhir" bertentangan dengan keterangan "penjualan 6 bulan". Ketuk baris sales hanya membuka "Tidak ada customer yang perlu dihubungi". | SEDANG | Isi tiap chip dengan metrik masing-masing (jumlah kunjungan, customer terlambat); perbaiki judul periode; detail sales tampilkan omzet dan kunjungan, bukan hanya retensi. |
| A-006 | Sales, Supervisor, BM | Customer > Retensi, Beranda kartu Retensi | Seluruh bucket kosong: Terlambat 0, Jatuh tempo 0, Sesuai 0, "Belum pernah order" 92 sampai 435. Fitur retensi (nilai jual utama) tampak kosong. Sales 100 customer dengan 60 aktif, tapi 92 "belum pernah order". | SEDANG (DATA) | Seed riwayat order demo untuk beberapa customer agar ada Terlambat, Jatuh tempo, Sesuai. |
| A-007 | Owner, BM | Beranda, grafik omzet per bulan (BM) | Grafik BM hanya satu batang bulan ini ("bulan sebelumnya tanpa omzet"), lima bulan lain kosong. Grafik Owner dan RM penuh. | SEDANG (DATA) | Isi riwayat omzet demo untuk BM. |
| A-008 | Semua peran | Daftar pesanan, pengiriman (360 px) | Di 360 px nama customer terpotong parah: "[DUMMY] Su…", "Toko …", tanggal "26 Nov 2026 · …", status memakan setengah lebar. Pengiriman: "Kurir · 3 tuj…". Info utama sulit dibaca di ponsel, perangkat sasaran. | SEDANG | Pada lebar sempit taruh status di baris kedua atau tumpuk nilai; beri 2 baris untuk nama customer. |
| A-009 | Semua | Nama customer demo | Semua nama diawali "[DUMMY]" (mis. "[DUMMY] Toko Bangunan 12"); nama kurir "Kurir" dan "Kurir 2"; "Kurir: Kurir"; profil "Inventory / Inventory", "Branch Manager (BM) / Branch Manager (BM)"; riwayat "BM (Branch Manager (BM)) menyetujui" (tanda kurung ganda). Terlihat tidak siap di depan klien. | SEDANG (DATA) | Ganti seed demo dengan nama realistis; perbaiki label peran ganda (cukup "BM" atau nama peran, bukan keduanya). |
| A-010 | Kurir | Beranda, Pesanan | Kurir melihat angka omzet perusahaan "Rp 3,9 jt terkirim bulan ini", status pesanan seluruh cabang (Draft, Diajukan, Disetujui) dan tab Pesanan berisi 15 pesanan termasuk "Menunggu BM" dan nilai total Rp 28,7 jt. Di database nyata migrasi 042 membatasi kurir; demo menampilkan sebaliknya. Klien yang menguji peran kurir akan menilai ini kebocoran data. | SEDANG | Sembunyikan kartu Pesanan dan Customer di beranda kurir; filter daftar Pesanan kurir ke pesanan pengiriman miliknya, juga di demo. |
| A-011 | Inventory | Beranda | Inventory melihat kartu Pesanan (Draft, Diajukan, Ditolak), Customer 240 aktif dan potensi Rp 5,8 M/bulan. Tidak relevan untuk gudang. | KECIL | Beranda inventory fokus pada antrean gudang dan stok kurang. |
| A-012 | Inventory, Kurir, Owner | Absensi | Sales, Supervisor, BM punya kartu Absensi (Clock in) di beranda; Inventory, Kurir, Owner, RM tidak. Kehadiran karyawan gudang dan kurir tidak tercatat padahal HR merekap kehadiran 20 karyawan. | SEDANG | KEPUTUSAN DIPERLUKAN: apakah absensi berlaku untuk semua peran lapangan (kurir, inventory)? Jika ya, tambah kartu Clock in. |
| A-013 | Inventory | Stok > Terima barang, Hitung stok | Jumlah hanya lewat tombol +/-, tidak bisa mengetik angka (menerima 100 batang = 99 ketukan). Area atas kosong dan besar (kamera web tidak tampil). Snackbar "Barang masuk tersimpan: 1 produk." tetap tampil di layar Hitung stok yang dibuka sesudahnya. | SEDANG | Beri kolom angka pada jumlah; bersihkan snackbar saat pindah layar (`clearSnackBars`). |
| A-014 | Inventory | Stok | C-Truss tampil "-75 batang" sebagai angka besar tanpa penjelasan; label "Kurang untuk pe…" terpotong (lebar 688). Pesanan pertama di daftar "Perlu disiapkan" (C-Truss 150) tidak bisa dikonfirmasi karena stok 87; pesan error benar ("Stok C-Truss kurang: butuh 150, tersedia 87") tapi jalur ke pembelian atau PO tidak ada. Pada demo klik pertama yang mencolok adalah jalan buntu. | SEDANG | Tampilkan "Kurang 75 batang" dengan warna; arahkan demo ke pesanan yang bisa diselesaikan (mis. urutkan PSN-0008 lebih atas), atau tambah stok demo C-Truss. |
| A-015 | Inventory | Siapkan barang | Baris pertama tiap pesanan sudah berstatus "cocok" sebelum dipindai (PSN-0009 C-Truss 150; PSN-0008 Spandex 7). Data demo membawa `qtySiap` terisi; membuat langkah "scan lalu ketik jumlah" tidak terlihat jelas. | KECIL (DATA) | Kosongkan `qtySiap` di seed demo. |
| A-016 | Inventory, Owner | Pengiriman | Dua baris pengiriman tampak identik ("Kurir · 1 tujuan", 7 Des 2026) karena tidak ada nama kurir atau customer di kartu daftar. Setelah Buat pengiriman, tidak ada konfirmasi dan sulit menemukan baris baru. | SEDANG | Tampilkan nama kurir dan nama customer tujuan pertama di kartu; snackbar "Pengiriman dibuat". |
| A-017 | Inventory, Sales | Cuti | Sesudah pengajuan "Menunggu", sisa jatah langsung berkurang (12 jadi 11) padahal belum disetujui. HR pusat membuka tab Cuti > Semua melihat pengajuan tapi tanpa tombol Setujui atau Tolak (hanya Owner, BM, Supervisor yang bisa memutuskan, `bisaPutusCuti`). Inventory tidak punya Supervisor, jadi siapa memutuskan cutinya? | SEDANG | KEPUTUSAN DIPERLUKAN: siapa pemutus cuti untuk Inventory dan Kurir (BM?). Tampilkan keterangan "menunggu BM" di baris pengajuan. Jelaskan di UI mengapa jatah turun. |
| A-018 | Sales | Detail pesanan | Pesanan sudah diajukan "Menunggu BM" masih punya tombol Ubah; sales bisa mengubah jumlah 1 menjadi 20 (Rp 150 rb menjadi Rp 3 jt) setelah BM menerimanya di antrean, tanpa jejak perubahan di riwayat. Tidak ada tombol Batalkan pesanan untuk sales; status "Dibatalkan" selalu 0. | SEDANG | KEPUTUSAN DIPERLUKAN: kunci edit setelah diajukan atau catat revisi di riwayat; tambah aksi Batalkan oleh pemilik pesanan (selama belum disetujui). |
| A-019 | Sales | Pesanan baru, ubah | Jumlah negatif diterima di kolom (total tampil "Rp -750.000"); pengaman ada saat simpan tetapi pesan error "Isi jumlah" menyesatkan untuk nilai 0 atau negatif. Pesan kesalahan "Pilih produk" dan "Isi harga" tetap tampil setelah kolom diisi. | KECIL | Pesan "Jumlah harus lebih dari 0"; hapus error saat kolom berubah; blokir tanda minus pada input. |
| A-020 | Sales | Customer baru | Nama toko sangat panjang dan karakter khusus diterima dan tampil terpotong dengan elipsis (baik). Tetapi alamat otomatis terisi "Kec. Kaligondang" padahal kolom kosong; alamat detail customer mengulang kecamatan ("Kec. Pengadegan, Purbalingga, Kec. Pengadegan"). | KECIL | Perbaiki format alamat; jangan menyalin kecamatan sebagai alamat. |
| A-021 | Sales | Customer | Kotak cari tetap berisi kata kunci lama setelah pindah tab dan kembali; angka strip (Customer 1, Aktif 0) ikut terfilter sehingga terlihat seperti data hilang. Tab Retensi terbuka dengan sub-tab sebelumnya sehingga klik di daftar tidak mengenai apa-apa. | KECIL | Reset pencarian saat meninggalkan tab; tampilkan chip "Hapus filter". |
| A-022 | Sales | Beranda, pengajuan pulang | Sesudah "Tunda dan jadwalkan ulang" tidak ada konfirmasi (kartu hilang begitu saja) dan tidak ada pilihan tanggal jadwal ulang. Batas jawab 01:33 jam dini hari tidak masuk akal bagi sales yang bekerja siang. | SEDANG | Beri dialog pilih tanggal dan snackbar; hitung batas jawab dalam jam kerja. |
| A-023 | Kurir | Detail pengiriman | "Terkirim" cukup satu ketukan, tanpa foto bukti, tanda tangan, atau scan QR serah terima; SOP gagal kirim ada tetapi bukti terkirim tidak ada. Pesan muatan salah membocorkan angka benar ("seharusnya 7, Anda isi 3"), sehingga pengecekan buta tidak berfungsi. | SEDANG | KEPUTUSAN DIPERLUKAN: bukti serah terima wajib (foto atau nama penerima)? Ubah pesan menjadi "Jumlah tidak cocok". |
| A-024 | Kurir, Inventory | Status pesanan | Setelah Kurir menekan Berangkat, status pesanan di daftar tetap "Siap angkut" (bukan "Dalam pengiriman"). Setelah terkirim, "Terkirim" baru tampil. Ada celah status yang terlihat oleh sales dan klien. | SEDANG | Tambah status "Dalam pengiriman" pada pesanan saat pengiriman berangkat. |
| A-025 | Owner | Navigasi | Owner tidak punya tab Stok (bar bawah ponsel hanya Beranda, Customer, Pesanan, Pengiriman, Lainnya: Analisa dan Kelola). Kartu "Gudang dan pengiriman" ada di beranda, tetapi tidak bisa membuka stok. RM tidak punya Stok, Pengiriman, Kelola. Sebaliknya BM dan Supervisor punya Stok. | SEDANG | KEPUTUSAN DIPERLUKAN: apakah Owner dan RM perlu melihat stok (baca saja)? Klien mengharap "seluruh proses dari genggaman tangan". |
| A-026 | BM, RM, Owner | Persetujuan pesanan | Pesanan Rp 3 jt harus lewat tiga tingkat (BM, RM, Owner). Pesanan lama menunggu 12 sampai 13 hari ("macet") tanpa pengingat atau eskalasi; pesanan Rp 150 rb pun melewati rantai yang sama? Ambang nilai tidak terlihat. | KECIL | KEPUTUSAN DIPERLUKAN: tetapkan ambang nilai per tingkat persetujuan; tampilkan "menunggu X hari" di daftar. Kata "masuk ke omzet bulan ini" pada dialog Owner bertentangan dengan definisi "omzet terkirim". |
| A-027 | Owner, HR | Data karyawan | Seluruh 20 karyawan "Data HR 0 dari 13", "Data HR belum lengkap 20"; beranda HR "0 dari 20 punya data HR lengkap". Daftar tampak kosong; detail penuh "Belum diisi". Bagian Penggajian hanya bank dan rekening; tidak ada slip atau komponen gaji. | SEDANG (DATA) | Isi minimal 5 karyawan demo secara lengkap, dengan satu surat peringatan aktif sebagai contoh. |
| A-028 | Owner, HR | Surat peringatan | Jenis SP3 bisa diterbitkan langsung tanpa SP1 atau SP2 sebelumnya; tidak ada keluaran cetak atau PDF surat, tanda terima karyawan, atau pengingat masa berlaku. Karyawan hanya membaca di Profil saya. | SEDANG | KEPUTUSAN DIPERLUKAN: wajib berurutan SP1 ke SP3? Tambah ekspor PDF dengan nomor surat. |
| A-029 | HR | Kehadiran | Tabel di lebar 688 px terpotong ke kanan (kolom Hadir sampai Tinjau butuh gulir horizontal); nama ganda "Branch Manager (BM) (Branch Manager (BM))"; "Hari kerja 27" dan "Hadir 6" identik untuk semua orang (DATA). Hanya "Salin sebagai CSV"; tidak ada Excel atau PDF. | KECIL | Layout kartu pada lebar di bawah 760 px (sudah ada di 360 px); variasikan data demo. |
| A-030 | HR | Beranda HR | Beranda HR hanya tiga kartu (karyawan aktif, permintaan menunggu, kelengkapan data). Tidak ada pengajuan cuti menunggu, ringkasan hadir atau alpa hari ini, atau surat peringatan aktif. Pengingat kalender libur tidak tampil (kalender 2027 sudah terisi). | KECIL | Tambah kartu "Cuti menunggu" dan "Hadir hari ini". |
| A-031 | Supervisor | Kelola > Kelola user | Pengantar halaman: "Akun login dibuat dulu di Supabase Authentication". Admin yang ingin menambah karyawan baru harus ke dashboard Supabase, bukan dari genggaman. Pilihan peran Supervisor hanya Sales (benar). | SEDANG | KEPUTUSAN DIPERLUKAN: tambah pembuatan akun dari app (Edge Function) atau jelaskan prosesnya ke klien. |
| A-032 | Semua | Peramban | Tautan langsung ke jalur (`/pesanan/123`) menghasilkan 404 halaman kosong dari server; refresh di halaman mana pun (mode demo) mengembalikan ke layar login dan mengatur ulang seluruh data demo. | KECIL | Aktifkan fallback SPA di Worker; beri tahu presenter jangan refresh selama demo. |
| A-033 | Semua | Pemuatan | `main.dart.js` 1,3 MB dengan `cache-control: max-age=0, must-revalidate`; butuh sekitar 3 sampai 4 detik sampai layar login; layar kosong putih selama pemuatan tanpa indikator. | KECIL | Tampilkan splash berlogo di `index.html`; pastikan jaringan venue stabil, muat halaman sebelum presentasi. |
| A-034 | Owner | Beranda | "Siap angkut, belum dijadwalkan: 30" sedangkan daftar pesanan siap angkut hanya 3 di Purbalingga; angka lintas cabang tanpa penjelasan. "Perlu disiapkan: tertua 8 hari lalu". | KECIL (DATA) | Beri label cakupan "semua cabang". |
| A-035 | Supervisor | Analisa dan Pesanan | Supervisor melihat satu pesanan menunggu BM sebagai pembaca saja, tanpa riwayat atau peran jelas (halaman detail tanpa aksi). | KECIL | Tampilkan siapa dan kapan pesanan menunggu. |

## Alur ujung-ke-ujung yang berhasil

- Pesanan: Sales buat customer (nama panjang, emoji, tanda HTML, GPS) dan pesanan, ajukan; BM setujui; RM setujui; Owner setujui ("Pesanan disetujui penuh", status "Perlu disiapkan"); Inventory siapkan dan konfirmasi (stok berkurang dan QR terbit); Inventory buat pengiriman; Kurir muat dengan ketik kode (salah kode ditolak, jumlah salah ditolak), berangkat, tandai terkirim. Tidak ditemukan blokir pada jalur ini.
- Penolakan oleh BM wajib alasan dan tercatat di riwayat. Setujui memiliki dialog konfirmasi dan klik ganda tidak menggandakan.
- Cuti: pengajuan tercatat, tampil di HR (Semua). Keputusan belum dicoba.
- Surat peringatan: Owner menerbitkan; HR tidak diuji.
- Check-in sales: "Check-in valid (0 m dari customer)"; hasilnya tidak terlihat di layar riwayat kunjungan mana pun.
- Tidak ada overflow merah/kuning Flutter dan tidak ada error console. Layar 360 px untuk Owner, Kurir, dan HR tidak overflow (kecuali A-008).

## Proses bisnis yang belum tercakup app

1. Pembelian dan penerimaan barang dari pemasok (PO, tagihan pemasok); stok kurang tidak punya jalur pengadaan.
2. Pembayaran dan piutang: pesanan tidak mencatat metode bayar, termin, tagihan, pelunasan, atau retur uang. Harga tampil di Kurir tetapi tidak ada penagihan (COD).
3. Retur dan penukaran barang, serta barang rusak (penyesuaian stok di luar hitung stok).
4. Faktur, surat jalan, dan dokumen cetak (nota, surat peringatan PDF, rekap kehadiran PDF).
5. Penggajian: slip gaji, lembur, tunjangan, potongan, BPJS (hanya nomor BPJS dan bank disimpan).
6. Perekrutan, kontrak kerja, mutasi cabang, dan pemutusan hubungan kerja (hanya status kerja).
7. Target dan insentif sales; komisi.
8. Riwayat kunjungan sales (check-in tidak punya daftar atau foto kunjungan).
9. Notifikasi dan pengingat (push untuk persetujuan, cuti, SP); belum terlihat di demo web.
10. Pembuatan akun dari app (saat ini lewat Supabase Authentication).
11. Pengelolaan kampanye atau promosi harga di sisi pembaca (ada di Pengaturan produk, tidak diuji).
12. Stok per gudang atau antar-cabang (transfer stok).
13. Pelaporan bulanan terjadwal ke Owner (ekspor Excel/PDF); hanya CSV kehadiran.
14. Pengajuan lembur, dinas luar, dan koreksi absensi.

## Saran urutan perbaikan sebelum presentasi

1. A-001 (dialog cuti pertama kali kosong): perbaikan satu baris, paling mungkin terlihat.
2. A-009, A-002, A-004, A-006, A-007, A-027 (data demo: nama, cabang, retensi, riwayat omzet, data karyawan): ganti seed, tanpa mengubah logika.
3. A-014 dan A-015: pastikan jalur pesanan yang didemokan bisa diselesaikan (C-Truss tidak cukup stok).
4. A-008 (360 px) dan A-010 (kebocoran informasi untuk Kurir).
5. A-024, A-016, A-013, A-022 (status dan konfirmasi).

Catatan untuk presenter: jangan refresh halaman (data demo reset dan kembali ke login); jangan pilih pesanan PSN-0009 (C-Truss) untuk demo gudang; gunakan PSN-0008 dan PSN-0013.

KEPUTUSAN DIPERLUKAN: A-012 (absensi semua peran?), A-017 (pemutus cuti Inventory/Kurir), A-018 (edit dan batalkan pesanan setelah diajukan), A-023 (bukti serah terima), A-025 (Owner/RM melihat stok), A-026 (ambang persetujuan), A-028 (urutan SP), A-031 (pembuatan akun dari app).
