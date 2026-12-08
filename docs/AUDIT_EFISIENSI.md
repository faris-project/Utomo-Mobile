# Audit efisiensi dan keamanan: database, backend, front end

Tanggal: 2026-12-07. Jenis: audit baca-saja oleh `flutter-architect`. Tidak ada kode, migrasi, atau produksi yang diubah.

## Cara membaca

- Semua temuan berasal dari **membaca kode**. Belum ada `EXPLAIN ANALYZE`, ukuran bundel, atau waktu muat yang diukur ulang. Angka bundel terakhir yang tercatat: `main.dart.js` 3.585.078 byte (PROGRESS, 2026-12-04, sebelum pdf/printing/mobile_scanner/image_picker masuk), CanvasKit sekitar 7 MB dari CDN Google.
- **Web live saat ini mode demo** (`DemoRepository`, data tiruan; PROGRESS baris 506-510, versi `09f7656a`). Presentasi besok lewat web live tidak menyentuh Supabase, jadi temuan database di bawah tidak memengaruhi demo kecuali presentasi memakai build dengan `SUPABASE_URL`.
- Tingkat: **Tinggi** (bisa terlihat klien atau merusak data), **Sedang**, **Rendah**.
- **KRUSIAL / MIGRASI PRODUKSI** = perlu migrasi ke Supabase produksi. Hanya ditandai, tidak diterapkan. Itu keputusan pemilik lewat `pm` (Telegram). Sebelum migrasi apa pun: bandingkan skema produksi dengan `supabase/migrations` (migrasi 036, 037, 038, 041 sendiri mencatat definisi yang dibuat di produksi di luar repo), lalu uji SQL di produksi dalam transaksi yang di-rollback.

---

## Bagian 1. Aman dikerjakan malam ini tanpa migrasi produksi

Urut prioritas. Semua hanya menyentuh `app/` atau cara build. Deploy tetap butuh persetujuan pemilik.

### B-001 (Tinggi) Perintah build web bertentangan dengan cara deploy: risiko layar putih
- Lokasi: `README.md:33` dan `.claude/agents/qa-reviewer.md:16` memakai `flutter build web --release --no-web-resources-cdn` (CanvasKit dibundel lokal). `PROGRESS.md:342` dan `PROGRESS.md:92`: deploy menyalin build **tanpa folder `canvaskit`**.
- Dampak: bila hasil build `--no-web-resources-cdn` di-deploy dengan cara PROGRESS, app meminta `canvaskit/*.wasm` dari server sendiri, mendapat 404, dan berhenti di layar putih.
- Perbaikan terkecil: untuk deploy malam ini pakai `flutter build web --release` (CanvasKit dari CDN) persis seperti `PROGRESS.md:342`. Selaraskan `README.md:33` dan langkah qa-reviewer supaya satu cara saja. Setelah deploy, cek di tab Network bahwa `canvaskit.wasm` dimuat dari `gstatic.com` dengan status 200.
- Risiko: tidak ada pada kode; hanya disiplin build.
- Migrasi produksi: tidak.

### B-002 (Tinggi untuk kesan pertama) Layar kosong selama unduhan awal
- Lokasi: `app/web/index.html:47-57` (body hanya berisi `flutter_bootstrap.js`), tidak ada `preconnect`.
- Dampak: di koneksi seluler, pengguna melihat halaman putih kosong selama `main.dart.js` (lebih dari 3,5 MB) dan CanvasKit (sekitar 7 MB) diunduh. Ini yang paling mudah dinilai "lambat" oleh klien.
- Perbaikan terkecil: (1) `<link rel="preconnect" href="https://www.gstatic.com" crossorigin>` di `<head>`; (2) indikator muat HTML/CSS polos (logo + teks "Memuat...") di `<body>`, dihapus di `onEntrypointLoaded` lewat skrip bootstrap kustom (`{{flutter_js}}`, `{{flutter_build_config}}`, lalu `_flutter.loader.load({onEntrypointLoaded: async (e) => { const r = await e.initializeEngine(); document.getElementById('muat')?.remove(); await r.runApp(); }})`). Ikuti warna di `docs/DESIGN.md`.
- Risiko: rendah. Uji di Chrome dengan throttling "Slow 4G" bahwa indikator hilang setelah frame pertama.
- Migrasi produksi: tidak.

### B-003 (Sedang) Filter kantor di Pesanan mengunduh ulang seluruh customer
- Lokasi: `app/lib/providers.dart:167-181` memanggil `repository.customers()` (hingga 5000 baris, `supabase_repository.dart:94`) hanya untuk tahu cabang tiap pesanan; `Pesanan` tidak punya `cabangId` (`app/lib/models/models.dart:772-790`), padahal tabel `pesanan` punya `cabang_id`.
- Dampak: tiap Owner/RM mengganti filter kantor, satu permintaan customer penuh tambahan (dan RLS per baris di server, lihat B-016).
- Perbaikan terkecil: tambah `cabang_id` ke `_kolomPesanan` (`supabase_repository.dart:487-491`), field opsional `cabangId` di `Pesanan` dan `fromJson`, lalu saring `p.cabangId == cabang` di provider. `DemoRepository` mengisi `cabangId` dengan bentuk yang sama.
- Risiko: rendah; tes provider dan demo perlu menyesuaikan.
- Migrasi produksi: tidak.

### B-004 (Sedang) Filter kantor di Customer disaring di klien setelah unduh semua
- Lokasi: `app/lib/providers.dart:58-70`, `app/lib/data/supabase_repository.dart:87-96`.
- Dampak: provider sudah mengunduh ulang tiap filter berubah, tapi selalu semua cabang (hingga 5000 baris dengan kolom lengkap) lalu dibuang di klien.
- Perbaikan terkecil: parameter opsional `cabangId` di `Repository.customers`, diteruskan sebagai `.eq('cabang_id', cabangId)`; demo menyaring dengan cara yang sama. Hasil untuk `cabang == null` tidak berubah.
- Risiko: rendah. Beranda Owner (`dashboard_manajemen.dart:549-580`) memakai `customersProvider` untuk peta cabang customer; pastikan tetap benar saat filter aktif.
- Migrasi produksi: tidak.

### B-005 (Sedang, bug) Filter kantor di Analisa tidak berlaku di mode Supabase
- Lokasi: `app/lib/providers.dart:183-193` menyaring `w.cabangId`, tapi `WilayahStat.fromJson` (`app/lib/models/models.dart:515-526`) tidak pernah mengisi `cabangId` dan `analisa_wilayah` tidak mengembalikan cabang. `supabase_repository.dart:264` hanya mengirim `p_cabang` dari profil, bukan dari filter.
- Dampak: Owner/RM memilih satu kantor, angka Analisa tetap semua kantor. Di demo terlihat benar, di produksi salah.
- Perbaikan terkecil: teruskan `cabangFilterProvider` ke `analisaWilayah(cabangId: ...)` dan kirim sebagai `p_cabang` (fungsi SQL sudah mendukungnya, `20261204000003_analisa.sql:20,44,51,65`). Saringan klien di provider boleh tetap untuk demo.
- Risiko: rendah.
- Migrasi produksi: tidak.

### B-006 (Sedang) Foto karyawan: alamat bertanda tangan dibuat ulang tiap build, per baris
- Lokasi: `app/lib/ui/profil_page.dart:558-559` (`FutureBuilder` dengan `future:` dibuat di `build`); dipakai di daftar `app/lib/ui/karyawan_page.dart:169`, yang dibangun sekaligus (`ListView(children: ...)` di `karyawan_page.dart:63` dan `for` di `:157`, hingga 500 karyawan, `supabase_repository.dart:821`).
- Dampak: tiap rebuild (mengetik di pencarian, kembali ke layar) memanggil `createSignedUrl` untuk setiap karyawan berfoto, dan karena token berubah, gambar diunduh ulang. N+1 permintaan HTTP.
- Perbaikan terkecil: `FutureProvider.family<String?, String>` per path sebagai cache (alamat berlaku 600 detik, `supabase_repository.dart:845`), dan daftar memakai `ListView.builder`/`DaftarKartu` seperti Customer.
- Risiko: rendah; cache perlu dibuang sebelum 600 detik (mis. `ref.keepAlive` dengan timer 9 menit).
- Migrasi produksi: tidak.

### B-007 (Tinggi untuk kebenaran angka) Dashboard dan retensi dihitung dari 300 pesanan terbaru
- Lokasi: `app/lib/data/supabase_repository.dart:694` (`.limit(300)`), dipakai `RingkasanPesanan.hitung` (`app/lib/ui/dashboard_manajemen.dart:63-68`), `belanjaProvider` (`app/lib/providers.dart:142-146`), dan hitungan per status di `pesanan_list.dart:61-81`.
- Dampak: setelah pesanan lebih dari 300, tren omzet, KPI, per cabang/provinsi, dan status retensi customer terpotong tanpa tanda. Tidak terlihat di demo (pesanan sedikit).
- Malam ini: tidak diubah. Cukup pastikan sumber data presentasi punya kurang dari 300 pesanan, atau jangan menyebut angka dashboard sebagai total bila ada lebih. Menaikkan limit menambah beban RLS (B-016) dan bukan perbaikan.
- Perbaikan permanen: RPC agregat di server (B-018).
- Migrasi produksi: tidak untuk pemeriksaan; ya untuk perbaikan permanen.

### B-008 (Sedang, bug) "Absensi hari ini" salah zona waktu
- Lokasi: `app/lib/data/supabase_repository.dart:168-175`: `gte('masuk_at', '${hari}T00:00:00')` tanpa zona dibaca server sebagai UTC, yaitu 07:00 WIB.
- Dampak: clock-in antara 00:00 dan 07:00 WIB tidak terbaca sebagai hari ini; tombol bisa salah keadaan.
- Perbaikan terkecil: `.eq('tanggal', <tanggal WIB>)`; kolom `tanggal` sudah diisi WIB di server (`20261204000016_absensi_tim.sql:97`) dan punya indeks unik `(user_id, tanggal)`.
- Risiko: rendah.
- Migrasi produksi: tidak.

### B-009 (Rendah) Pencarian customer menyaring ulang tiap ketikan
- Lokasi: `app/lib/ui/filter_bar.dart:78` mengubah `filterProvider` tiap karakter; `customersTerfilterProvider` (`providers.dart:256-261`) memfilter hingga 5000 item dan membangun ulang daftar.
- Perbaikan terkecil: tunda 250 ms dengan `Timer` di widget sebelum `n.set(...)`.
- Risiko: rendah. Migrasi produksi: tidak.

### B-010 (Rendah) Thumbnail 56 px mendekode foto bukti penuh
- Lokasi: `app/lib/ui/gagal_kirim.dart:496-503` (`Image.network` tanpa `cacheWidth`; foto diunggah sampai 1600 px, `gagal_kirim.dart:18`).
- Perbaikan terkecil: `cacheWidth: (56 * MediaQuery.devicePixelRatioOf(context)).round()`.
- Risiko: rendah. Migrasi produksi: tidak.

### B-011 (Rendah, ukur dulu) Riwayat absensi tim tanpa saringan yang memakai indeks
- Lokasi: `app/lib/data/supabase_repository.dart:230-238`: `neq('user_id', me)` + urut `masuk_at`, sisanya diserahkan ke RLS `private.lihat_tim` per baris (`20261204000016_absensi_tim.sql:111-112`).
- Dampak: untuk Owner/BM, server mengevaluasi seluruh tabel absensi sebelum mengambil 200 baris. Kecil sekarang, tumbuh per hari kerja.
- Perbaikan terkecil (bila terukur lambat): untuk BM/supervisor tambahkan `inFilter('user_id', idTim)` seperti `riwayatKunjungan` (`supabase_repository.dart:245-250`). Jangan menambah batas tanggal tanpa keputusan karena itu mengurangi data yang terlihat.
- Migrasi produksi: tidak.

---

## Bagian 2. Perlu migrasi produksi (KRUSIAL, hanya ditandai)

Urut prioritas. Satu perubahan = satu migrasi baru; fungsi yang diganti disalin dulu dari definisi produksi.

### B-012 (Tinggi, keamanan data) Klien bisa mengubah `pesanan.total` dan `pesanan.cabang_id` langsung
- Lokasi: policy `pesanan_update` (`20261204000019_pesanan_kunjungan_per_tim.sql:14-22`) mengizinkan sales memperbarui pesanannya selama draft/diajukan; trigger `cek_transisi_pesanan` (`20261205000028_omzet_terkirim_dan_pembatalan.sql:10-47`) menjaga `tahap_setuju`, `siap_at`, `kode`, `terkirim_at`, tapi **tidak** `total` dan `cabang_id`; `pesanan_identitas` hanya menyala pada `update of customer_id` (`20261204000007_pesanan.sql:60-62`).
- Dampak: lewat API (PATCH `/rest/v1/pesanan`), sales dapat menulis `total` sembarang; nilai itu yang dicatat sebagai omzet saat terkirim (`...028_...sql:75-78`) dan yang dilihat penyetuju. Sales juga bisa memindahkan `cabang_id` ke kantor lain. Melemahkan pemisahan tugas.
- Perbaikan terkecil: di `cek_transisi_pesanan`, selalu set `new.total := coalesce((select sum(subtotal) from pesanan_item where pesanan_id = new.id), 0)` dan `new.cabang_id := (select cabang_id from customers where id = new.customer_id)`. Trigger `hitung_total_pesanan` tetap bekerja karena hasilnya sama.
- Risiko: pesanan yang sudah ada dengan `total` berbeda dari jumlah item perlu dicek dulu (`select id from pesanan p where total <> (select coalesce(sum(subtotal),0) from pesanan_item where pesanan_id = p.id)`), sebelum migrasi.
- **KEPUTUSAN DIPERLUKAN:** (a) terapkan perbaikan trigger saja; (b) trigger + audit data lama dan perbaiki omzet `penjualan` bila ada selisih; (c) tunda. Rekomendasi: (b), audit baca-saja dulu.

### B-013 (Tinggi bila terbukti) `spatial_ref_sys` kemungkinan bisa ditulis user login
- Lokasi: `20261204000005_grants.sql:7` memberi `select, insert, update, delete on all tables in schema public` ke `authenticated`, termasuk tabel PostGIS `spatial_ref_sys` yang tidak ber-RLS (bila pemiliknya role yang menjalankan migrasi).
- Dampak: user mana pun yang login bisa menghapus baris SRID 4326 lewat PostgREST; semua cast `geography`/`geometry` (customer, kunjungan, absensi) lalu gagal.
- Pemeriksaan baca-saja di produksi: `select has_table_privilege('authenticated', 'public.spatial_ref_sys', 'DELETE');`
- Perbaikan terkecil: `revoke insert, update, delete, truncate on public.spatial_ref_sys from authenticated, anon;`
- Catatan proses: `...005_grants.sql:9-10` (default privileges) membuat setiap tabel baru langsung bisa ditulis sampai RLS dinyalakan. Semua 40 tabel di repo sudah ber-RLS (dicek), tapi qa-reviewer perlu memeriksa ini di tiap migrasi baru.
- **KEPUTUSAN DIPERLUKAN:** jalankan pemeriksaan di produksi lalu revoke bila `true`. Rekomendasi: ya, ini tidak mengubah perilaku app.

### B-014 (Sedang, keamanan data) BM dan supervisor bisa MENGHAPUS profil lewat API
- Lokasi: `profiles_bm_write` (`20261204000013_role_gudang_akses.sql:3-8`) dan `profiles_supervisor_write` (`20261204000010_role_hirarki.sql:48-50`) berbentuk `for all`, termasuk DELETE. App tidak pernah menghapus profil (`simpanPengguna` hanya update, `supabase_repository.dart:435-448`).
- Dampak: penghapusan profil ikut menghapus berantai `karyawan_hr`, `karyawan_profil`, `jatah_cuti_khusus`, `sandi_sementara` (`...033_...sql:16,34`, `...037_...sql:30`, `...041_...sql:11`), dan tidak tercatat di `log_akun` (trigger hanya insert/update, `...041_...sql:58`).
- Perbaikan terkecil: ganti kedua policy `for all` menjadi `for update` (dan `for insert` bila memang dibutuhkan selain `tambah_profil`), sehingga DELETE profil hanya Owner.
- Risiko: periksa apakah ada alur yang mengandalkan INSERT langsung oleh BM (seharusnya lewat `tambah_profil`).
- **KEPUTUSAN DIPERLUKAN:** (a) cabut DELETE untuk BM/supervisor; (b) biarkan. Rekomendasi: (a).

### B-015 (Sedang, integritas KPI) Waktu kunjungan ditentukan klien
- Lokasi: `kunjungan_insert` (`20261204000002_rls.sql:122-125`) dan trigger `set_kunjungan_validasi` (`20261204000016_absensi_tim.sql:168-186`) tidak menimpa `waktu`.
- Dampak: sales bisa mengirim kunjungan bertanggal mundur atau maju lewat API untuk menaikkan "kunjungan valid 30 hari" di monitoring.
- Perbaikan terkecil: di trigger, `if auth.uid() is not null then new.waktu := now(); end if;` (impor/seed tanpa login tidak terpengaruh).
- **KEPUTUSAN DIPERLUKAN:** setuju dipaksa waktu server? Rekomendasi: ya.

### B-016 (Tinggi, kinerja) RLS memanggil 2 sampai 4 fungsi `security definer` per baris
- Lokasi: `customers_select` (`20261207000042_kurir_customer_terbatas.sql:83-85`) dan `pesanan_select` (`:86-88`) memanggil `lihat_customer(c, pemegang, id)` yang memanggil `adalah_kurir()` lalu `lihat_customer(c, pemegang)`, masing-masing membaca `profiles`; `penjualan_select` (`20261204000002_rls.sql:109-111`) memanggil `cabang_visible` lewat subquery ke `customers` yang juga terkena RLS; `pesanan_item_select` (`20261204000007_pesanan.sql:179-180`) mengulang RLS pesanan per item; banyak policy memanggil `private.owner_aktif()`, `private.my_role()`, `private.hr_atau_owner()` tanpa dibungkus. Migrasi 039 (`...039_...sql:22-31`) hanya membungkus `auth.uid()` di schema `public`.
- Dampak: fungsi `security definer` tidak di-inline planner, jadi setiap baris memanggilnya; filter cabang juga tidak bisa memakai indeks `customers_cabang_idx`/`customers_sales_idx`. Daftar Pesanan (300 baris dengan relasi customer, item, pembatalan) dan `analisa_wilayah` (penjualan x customers) paling terdampak. Ini sumber lambat terbesar di mode produksi.
- Perbaikan terkecil, bertahap: (1) bungkus semua pemanggilan fungsi tanpa argumen baris: `(select private.adalah_kurir())`, `(select private.owner_aktif())`, `(select private.my_role())`, `(select private.my_cabang())`, dll., supaya dihitung sekali per query (initPlan); (2) tulis ulang `customers_select`/`pesanan_select` sebagai ekspresi langsung, misalnya `(select private.my_role()) = 'owner' or (cabang_id = (select private.my_cabang()) and ...)`, supaya planner bisa memakai indeks.
- Risiko: tinggi karena menyentuh aturan akses semua peran. Wajib: `EXPLAIN ANALYZE` sebelum/sesudah per peran, uji `supabase/tests` per peran, di produksi dalam transaksi yang di-rollback.
- **KEPUTUSAN DIPERLUKAN:** (a) tahap 1 saja (pembungkusan, isi aturan tidak berubah); (b) tahap 1 + 2; (c) tunda sampai ada pengukuran. Rekomendasi: (c) ukur dulu dengan `EXPLAIN ANALYZE` di produksi (baca-saja), lalu (a).

### B-017 (Sedang, indeks) `pengiriman_stop(pesanan_id)` hanya punya indeks parsial
- Lokasi: `20261204000021_pengiriman.sql:38` (unik parsial `where status <> 'gagal'`). Kueri tanpa saringan status itu: `private.kurir_lihat_pesanan` (`...042_...sql:42-51`, dipanggil per baris customer/pesanan untuk kurir), `private.pesanan_di_jalan` (`...029_...sql:63-68`).
- Dampak: pemindaian penuh `pengiriman_stop` per baris yang dilihat kurir; tumbuh dengan riwayat pengiriman.
- Perbaikan terkecil: `create index concurrently pengiriman_stop_pesanan_idx on pengiriman_stop (pesanan_id);` (di luar transaksi).
- Risiko: rendah; hanya biaya tulis kecil.
- Ditandai migrasi produksi (rendah risiko, tetap persetujuan pemilik).

### B-018 (Sedang) Agregat dashboard di server (pasangan B-007)
- Lokasi: perhitungan di klien `dashboard_manajemen.dart:63-98`, `providers.dart:142-146`.
- Perbaikan: satu RPC `ringkasan_pesanan(p_cabang, p_bulan)` `security invoker` yang mengembalikan hitungan per status, tren 6 bulan, dan tanggal belanja terakhir per customer; app memakainya untuk angka, daftar tetap 300.
- Risiko: sedang (fitur baru di server); demo repository perlu bentuk yang sama.
- Migrasi produksi: ya.

### B-019 (Sedang, aturan CLAUDE.md #1/#2) `rekap_kehadiran` menulis keras jenis cuti dan hari libur mingguan
- Lokasi: `20261207000037_jenis_cuti.sql:204-210` (`p.jenis not in ('sakit','izin')`, `= 'sakit'`, `= 'izin'`), `:213` dan `20261207000036_libur_jam_kerja.sql:27` (`extract(dow) <> 0`, Minggu libur). Juga 8 subquery per orang dan `generate_series` per orang (`...037_...sql:200-222`).
- Dampak: jenis cuti baru (mis. melahirkan) masuk kolom "cuti" tanpa bisa diatur; mengubah hari kerja butuh migrasi. Kinerja masih wajar untuk puluhan karyawan.
- Perbaikan terkecil: kolom `kelompok_rekap` di `jenis_cuti` (cuti/sakit/izin), hari libur mingguan sebagai baris `kebijakan`; rekap membaca keduanya.
- Migrasi produksi: ya (fungsi produksi berbeda dari repo pernah terjadi, salin dulu).

### B-020 (Sedang, aturan CLAUDE.md #2) Angka kebijakan literal di badan fungsi
Tabel `kebijakan` (`...042_...sql:7-19`) sudah ada dan cocok sebagai tempatnya. Daftar:
- Radius kunjungan valid 100 m: `20261204000016_absensi_tim.sql:180`.
- Akurasi buruk > 100 m, selisih jam HP 120 detik, jendela 12 jam, lompatan > 1000 m dan > 150 km/jam: `20261204000017_periksa_lokasi_fix.sql:21,24,30-34,40`.
- Jatah percobaan kirim 3: `20261205000030_percobaan_kirim.sql:102`; batas 20 catatan: `20261207000038_alasan_gagal_status_kerja.sql:106`; batas penolakan sales 2: `...030_...sql:231,301`.
- Pengajuan tanpa jatah paling lama 31 hari: `20261207000037_jenis_cuti.sql:120`.
- Ambang penetrasi 60/25 dan bobot skor 0,6/0,4: `20261204000003_analisa.sql:24-25,98-99` (sudah jadi pertanyaan terbuka di PROGRESS bagian 8).
- Tidak dianggap pelanggaran: batas login 8 kali/15 menit (`...040_...sql:28`, parameter keamanan), panjang minimal alasan (validasi).
- Migrasi produksi: ya, per kelompok fungsi.

### B-021 (Rendah, aturan CLAUDE.md #1/#7/#9) Kategori customer masih enum
- Lokasi: `20261204000001_schema.sql:9-12` (`customer_kategori`), `app/lib/models/models.dart:95` (`enum Kategori`), dipakai `customers`, `potensi_wilayah`, `analisa_wilayah`.
- Dampak: menambah kategori butuh migrasi dan rilis app.
- Perbaikan: tabel referensi + FK lewat migrasi tersendiri yang memindahkan data dulu (aturan #9). Bukan untuk malam ini.

### B-022 (Rendah, aturan CLAUDE.md #3) Setelan per cabang sebagai kolom di `cabang`
- Lokasi: `cabang.batas_pulang_jam` (`...030_...sql:7-8`, batas 1-12 juga di `...031_...sql:17`), `cabang.jam_masuk` dan `toleransi_menit` (`...036_...sql:20-22`).
- Perbaikan: bawaan di `kebijakan`, pengecualian per cabang di tabel jarang `(cabang_id, kode, nilai)`. Rendah; catat saja.

### B-023 (Rendah, kinerja) Total pesanan dihitung ulang per baris item
- Lokasi: `20261204000007_pesanan.sql:111-124` (trigger `after ... for each row`). `simpan_pesanan` menghapus lalu memasukkan semua item (`...008_...sql:32-37`): N item = 2N update `pesanan` + 2N trigger transisi.
- Perbaikan: trigger tingkat statement dengan transition table, atau hitung sekali di akhir `simpan_pesanan`. Gabungkan dengan B-012.

### B-024 (Rendah, ukur dulu) `stok_cabang` menjumlah seluruh riwayat
- Lokasi: `20261204000024_persetujuan_dan_penyiapan.sql:257-273`: "dipesan" = semua item pesanan disetujui sepanjang masa + semua mutasi berpesanan, per produk.
- Dampak: tumbuh linear dengan riwayat; sesuai aturan #4 (tidak menyimpan turunan) selama belum terukur lambat.
- Perbaikan bila terukur: batasi ke pesanan `disetujui and siap_at is null`; perlu uji kesetaraan karena retur rusak (`...029_...sql:143-150`) membuat dua rumus bisa berbeda.

### B-025 (Rendah, kinerja) `monitoring_sales` memakai cast pada kolom berindeks
- Lokasi: `20261204000003_analisa.sql:138` (`k.waktu::date between p_dari and p_sampai`).
- Perbaikan: `k.waktu >= p_dari and k.waktu < p_sampai + 1` supaya `kunjungan_sales_idx (sales_id, waktu desc)` terpakai.

### B-026 (Rendah, indeks) Pemrosesan pengajuan pulang tiap menit
- Lokasi: `20261205000031_batas_pulang_otomatis.sql:31-33,45` mencari `status = 'menunggu' and batas_at <= now()` tiap menit; indeks yang ada hanya `(stop_id) where status = 'menunggu'` (`...030_...sql:42`).
- Perbaikan: `create index ... on permintaan_pulang (batas_at) where status = 'menunggu';`. Tabel kecil, jadi rendah.

### B-027 (Rendah, keamanan) Fungsi harga bisa membaca harga cabang lain
- Lokasi: `harga_kampanye`, `harga_berlaku`, `harga_batas` berjenis `security definer` dan dapat dipanggil `authenticated` dengan `p_cabang` sembarang (`20261204000011_harga_cabang.sql:36-59,142-143`).
- Dampak: sales kantor A dapat membaca harga dan kampanye kantor B lewat RPC.
- Perbaikan: tambahkan `and private.cabang_visible(p_cabang)` atau jadikan `security invoker`; trigger harga tetap aman karena berjalan sebagai definer.
- **KEPUTUSAN DIPERLUKAN:** apakah harga antar cabang dianggap rahasia? Rekomendasi: ya, batasi.

### B-028 (Rendah, keamanan) `email_login`: penguncian username dan isi tabel oleh anonim
- Lokasi: `20261207000040_login_username_aman.sql:26-47`.
- Dampak: siapa pun bisa mengunci login-username seseorang 15 menit dengan 8 sandi salah (login email tetap jalan, sudah dicatat sebagai shortcut), dan menambah baris `percobaan_login` tanpa batas per jam. Fungsi juga menjadi jalur tebak sandi di luar pembatasan Supabase Auth (dibatasi 8/15 menit per username).
- Perbaikan: batas tambahan per IP di edge atau CAPTCHA Supabase Auth bila dipakai publik. Tidak mendesak untuk uji coba.

### B-029 (Rendah, keamanan) Bucket penyimpanan tanpa batas ukuran dan jenis berkas
- Lokasi: `bukti-kirim` (`20261205000030_percobaan_kirim.sql:73-74`), `foto-profil` (`20261205000033_profil_karyawan_hr.sql:333-334`).
- Perbaikan: `update storage.buckets set file_size_limit = ..., allowed_mime_types = '{image/jpeg,image/png,image/webp}'`.

### B-030 (Rendah, kinerja) Policy storage memanggil `auth.uid()` per baris
- Lokasi: `20261205000033_profil_karyawan_hr.sql:335-343`, `20261205000034_hr_cabang.sql:180-192`; migrasi 039 hanya memproses schema `public`.
- Perbaikan: bungkus `(select auth.uid())`. Dampak kecil (jumlah objek sedikit).

---

## Yang sudah baik (tidak perlu disentuh)
- Semua 40 tabel di repo menyalakan RLS; tulis ke tabel alur hanya lewat fungsi (`revoke insert, update, delete`).
- Daftar besar memakai builder malas (`DaftarKartu` dengan `itemBuilder` di Customer dan Pesanan); halaman hanya dibangun saat menunya aktif (`home_shell.dart:215`).
- Query daftar umumnya sudah ber-limit (pesanan 300, pengiriman 100, retur 100, absensi 200, kunjungan 100, log akun 100, karyawan 500, cuti 300); relasi diambil dalam satu permintaan (embed PostgREST), bukan N+1 HTTP.
- Foto diperkecil sebelum unggah (`gagal_kirim.dart:18-19`, `profil_page.dart:20-21`).
- Dropdown alasan gagal, status kerja, jenis cuti, jenis peringatan sudah dibaca dari tabel referensi lewat provider (`providers.dart:361-385`).

## Tidak diperiksa atau belum diukur
- Ukuran `main.dart.js` dan font saat ini (alat audit tidak bisa membaca ukuran berkas); tiga berkas Inter TTF (`app/assets/fonts/`) diunduh semua saat mulai, subset Latin bisa menghemat bila terukur besar.
- `EXPLAIN ANALYZE` di produksi untuk B-016, B-017, B-024.
- Konfigurasi schema yang diekspos PostgREST: pastikan `private` tidak ikut diekspos (fungsi `private.*` diberi `execute` ke `authenticated`).
- Isi `docs/DESIGN.md` untuk B-002 belum dibaca; dev wajib membacanya sebelum membuat indikator muat.
- Skema produksi belum dibandingkan dengan `supabase/migrations`.
