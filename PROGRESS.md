# Progress Proyek: Utomo Mobile

Diperbarui: 2026-12-07 (entri terbaru di bagian bawah). Branch: `main`.

Aplikasi **Sales Distribution Intelligence** untuk **Juragan Atap – Utomodeck** (distribusi atap:
C-Truss, Spandex, Bondex, reng, screw). Tahap sekarang: uji coba di Purbalingga.

## 1. Keputusan yang sudah disepakati

| Topik | Keputusan |
|---|---|
| Framework | Flutter (Android, iOS, web dari satu codebase) |
| Backend | Supabase (Postgres + PostGIS, Auth, RLS) |
| Hosting web | Cloudflare (service `utomo-mobile`, upload langsung dari build) |
| Model deployment | 1 perusahaan = 1 project Supabase |
| Multi-cabang | Data dibatasi per cabang lewat RLS |
| Uji coba | Cabang Purbalingga (18 kecamatan) |
| Login | Username atau email + password (owner uji: username `sudo`). Mode demo: tombol per peran |
| Peran | Owner > Branch Manager > Supervisor > Sales |
| Harga | Batas bawah per produk (Owner), harga per cabang (BM), kampanye boleh di bawah batas |
| Navigasi | Beranda, Customer, Pesanan, Analisa (tab Sales di dalamnya); peta dihapus |
| Tampilan | Minimalis: satu warna merek (merah logo), titik berwarna + teks gelap untuk status, kartu datar, filter satu baris |
| Pesanan | Berisi daftar produk. Alur draft → diajukan → disetujui/ditolak. Admin cabang yang menyetujui |
| Offline | Diinginkan, belum dibangun |
| SAP | Ditunda |

## 2. Yang sudah ada

### Database (`supabase/migrations`, semua sudah dijalankan di Supabase uji coba)
1. `01_schema`: cabang, wilayah, profiles, customers (PostGIS), potensi, penjualan, kunjungan.
2. `02_rls`: role owner / manajemen / admin / sales dan pembatasan per cabang.
3. `03_analisa`: fungsi analisa wilayah, monitoring sales, customer perlu kunjungan.
4. `04_customers_lengkap`: view customer untuk app.
5. `05_grants`: hak dasar role `authenticated` (tanpa ini login gagal error 42501).
6. `06_username`: kolom `username` dan fungsi `email_dari_username`.
7. `07_pesanan`: tabel produk, pesanan, pesanan_item; trigger total otomatis, aturan transisi status, catat ke `penjualan` saat disetujui; RLS; seed 5 produk (harga tiruan).
8. `08_simpan_pesanan`: fungsi `simpan_pesanan`, menyimpan pesanan beserta itemnya dalam satu transaksi.
9. `09_role_enum` dan 10. `10_role_hirarki`: peran `branch_manager` dan `supervisor` (ganti nama `admin`).
11. `11_harga_cabang`: `produk.harga_minimum`, tabel `harga_cabang` dan `kampanye`, trigger cek harga pesanan.

Migrasi 001-011 sudah diterapkan ke Supabase uji coba.

`seed.sql`: 400 customer dummy Purbalingga (`is_dummy = true`) dan omzet 6 bulan.

### Aplikasi Flutter (`app/`)
- Login dengan username atau email.
- **Sales**: menu Customer, Pesanan, dan Peta. Customer yang dimuat hanya milik sales itu.
- **Pesanan**: buat dari baris customer atau tombol Pesanan baru; pilih produk, jumlah, harga; total otomatis; simpan draft atau ajukan; ubah selama draft/diajukan; hapus draft.
- **Admin/owner**: menu Pesanan (awal: yang diajukan), setujui atau tolak dengan konfirmasi. Pesanan disetujui terkunci.
- Beranda dashboard, Customer, Analisa (termasuk tab Sales) untuk peran analisa. Peta sudah dihapus. Halaman dibangun hanya saat dibuka (sebelumnya semua dibangun sekaligus saat login).
- Izin lokasi dan internet untuk Android/iOS sudah ditambahkan.

### Online
- Web: https://utomo-mobile.farisofficial22.workers.dev/ (akun Cloudflare Farisofficial22). Versi online sudah memuat fitur pesanan (dicek: `main.dart.js` 3.833.786 byte berisi `simpan_pesanan` dan "Customer saya"). Alur login dan pesanan di versi online belum dicoba.

## 3. Hasil pengujian

| Pengujian | Hasil |
|---|---|
| `flutter analyze` | Bersih |
| `flutter test` | 34 tes lulus (dijalankan ulang 2026-12-04 setelah clone), termasuk alur sales buat pesanan lalu admin menyetujui |
| SQL pesanan (`supabase/tests/20_pesanan.sql`) | Lulus di Supabase uji coba, dalam transaksi yang di-rollback |
| 2026-12-08 K-013 + migrasi 050 | Batal pemilik hanya tahap 0 (048); draft kosong tak bisa diajukan dan insert pesanan harus draft (050). Rollback gabungan 045..050 + seluruh tes + G30/G31: 778 skenario, hanya G17 gagal; tak ada data tersisa. `flutter test` 248 lulus |
| Uji `simpan_pesanan` (buat, ubah, item kosong, sales lain) | Lulus di Supabase uji coba, di-rollback; data uji tidak tersisa |
| Login nyata ke Supabase dengan username | Berhasil (dicoba pemilik proyek) |

## 4. Yang belum terbukti atau belum ada

- **Performa belum diukur.** Penyebab berat di bagian 5 berasal dari membaca kode. Belum ada angka sebelum/sesudah.
- Fitur pesanan belum dicoba dengan akun sales dan admin sungguhan. Akun itu harus dibuat pemilik proyek di Authentication (password tidak dibuat Claude).
- Skrip `supabase/tests/run_local.sh` belum dijalankan ulang (tidak ada `psql` di mesin pengembangan ini). Stub `auth.users` sudah ditambah kolom `email`.
- Belum dicoba di Android/iOS, hanya web dan tes.
- Belum dibangun: mode offline, stok, peran Miles (pengiriman), kelola cabang dan user, import Excel, notifikasi, ekspor, SAP.

## 5. Catatan teknis dan risiko

- Penyebab berat yang ditemukan: semua halaman dibangun sekaligus (diperbaiki), semua customer cabang dimuat untuk sales (diperbaiki), mesin render CanvasKit sekitar 7 MB dari CDN Google (belum diubah), `main.dart.js` 3,66 MB sebelum fitur pesanan dan 3,83 MB sesudahnya.
- Pemisahan bundel dengan `deferred` pernah dicoba lalu dicabut: di mesin tes `loadLibrary` yang dipanggil ulang tidak selesai sehingga tes tidak andal, dan manfaatnya belum terukur. Bisa dicoba lagi bila ukuran bundel terbukti masalah.
- `email_dari_username` bisa dipanggil sebelum login, jadi siapa pun yang tahu sebuah username bisa mengetahui emailnya. Cukup untuk uji coba; untuk produksi ganti dengan email sintetis per username.
- Pesanan disetujui menambah omzet bulan itu di `penjualan`. Data omzet dummy dari seed tetap ada dan ikut terhitung.
- File `secreat` di folder proyek berisi teks mirip password. Sudah masuk `.gitignore` dan tidak pernah di-push, tapi sebaiknya dipindah keluar dari folder proyek.

## 6. Cara menjalankan

```bash
cd app
flutter pub get
flutter run -d chrome          # mode demo
flutter test && flutter analyze
```

Peta dan `flutter_map` sudah dihapus. Mode nyata: tambahkan `--dart-define=SUPABASE_URL=...` dan `--dart-define=SUPABASE_ANON_KEY=<publishable key>`.
Build web memakan 4 sampai 12 menit di mesin pengembangan ini. Folder `build/web/canvaskit` tidak perlu diunggah ke Cloudflare (aplikasi memuatnya dari CDN Google); zip upload dibuat tanpa folder itu supaya muat di alat upload.

## 7. Langkah berikutnya

1. Uji pesanan dan RLS per peran dengan login sungguhan (BM, supervisor, sales). Versi online masih mode demo.
2. Pemilik proyek membuat user uji; Claude membuat baris `profiles` dan username-nya.
3. Ukur performa nyata (waktu muat, ukuran unduhan) sebelum dan sesudah.
4. Layar kelola cabang dan user, import Excel.
5. Offline dan sinkronisasi.

## 8. Pertanyaan terbuka

- Daftar produk dan harga asli dari klien (seed sekarang harga tiruan).
- Bobot skor prioritas dan ambang penetrasi, sesuai klien atau tidak.
- Format data potensi per kecamatan dari klien.
- Cabang apa saja setelah Purbalingga, dan berapa user.
- Kapan integrasi SAP dibutuhkan.

---

## Catatan update

### 2026-12-04: pesanan sales, halaman awal sales, perbaikan login
- Perbaiki login: tambah migrasi 5 (hak dasar `authenticated`), karena Supabase baru tidak memberinya otomatis.
- Login memakai username (migrasi 6). Owner uji memakai username `sudo`.
- Tambah izin lokasi dan internet Android/iOS.
- Tambah fitur pesanan (migrasi 7 dan 8) dan halaman awal sales (Beranda).
- Kurangi beban awal: halaman dibangun saat dibuka, sales hanya memuat customer miliknya.
- Tes: 23 tes Flutter lulus, SQL pesanan lulus di Supabase uji coba.
- Build web baru sudah di-deploy ke Cloudflare dan dicek isinya.
- Belum selesai: uji dengan akun sales dan admin sungguhan, pengukuran performa, commit perubahan ini.

### 2026-12-04 (malam): audit tampilan antislop dan logo
- Audit tampilan (mode after) menghasilkan 26 temuan; semuanya dikerjakan. Daftar dan status per nomor: `anti-slop/audit-001-2026-12-04.md` dan `anti-slop/audit-001-tindak-lanjut-2026-12-04.md`.
- Logo Utomodeck dari pemilik dipakai di login, ikon Android/iOS/web, favicon, manifest, dan splash. Tema mengikuti merah logo.
- Navigasi sales jadi Customer, Pesanan, Peta. Filter jadi lembar bawah. Analisa tanpa grafik dan tabel (paket `fl_chart` dibuang). Tambah `url_launcher` (WhatsApp).
- `main.dart.js` 3.833.786 -> 3.585.078 byte (gzip 1.117.274 -> 1.038.505). Waktu muat belum diukur.
- Tes: `flutter analyze` bersih, 26 tes lulus. Dicek di Chrome (mode demo): login dan daftar customer sales.
- Belum: deploy build baru ke Cloudflare, commit, uji tampilan di Android/iOS, font lokal (butuh berkas font), berkas logo vektor dari klien.

### 2026-12-04 (malam): peta diringankan
- Pin jadi titik polos berwarna status (tanpa huruf kategori, tanpa label semantik per titik). Legenda jadi satu kartu statis berisi empat status. Kategori tetap ada di lembar detail.
- Peta dikunci di sekitar Purbalingga (zoom 9 sampai 17), tanpa rotasi, penyangga petak dikurangi, animasi klaster dimatikan, spiderfy dan poligon klaster dimatikan.
- Peta tetap dibangun hanya saat tab Peta dibuka. Tes: `flutter analyze` bersih, 26 tes lulus. Belum diukur di perangkat; belum di-build ulang, di-deploy, atau di-commit.

### 2026-12-04 (malam): detail customer, navigasi dan customer sewilayah
- Detail customer: baris "Lokasi" membuka Google Maps/aplikasi peta ke titik customer. Bagian baru "N customer lain di Kec. X": lima terdekat (yang tanpa lokasi di akhir), ketuk untuk membuka detailnya; "Lihat semua N" menerapkan filter kecamatan pada halaman di belakangnya.
- Tes: 28 lulus, `flutter analyze` bersih. Pengukuran petak peta dan waktu muat peta belum dilakukan (dibatalkan di tengah jalan). Belum di-build ulang, di-deploy, atau di-commit.

### 2026-12-04 (malam): Beranda dashboard
- Beranda jadi menu pertama untuk semua peran. Bagian: Pesanan (4 status, disetujui bulan ini, persen disetujui dari yang diputuskan), Customer (4 status, total, potensi), dan untuk peran analisa: Kinerja cabang (omzet 6 bulan, penetrasi, belum tergarap, 3 prioritas ekspansi) dan Kinerja sales (kunjungan valid 30 hari, 3 sales teratas).
- Semua angka bisa diketuk: status pesanan dan status customer membuka daftar tersaring, prioritas ekspansi membuka customer di kecamatan itu, angka kinerja pindah ke Analisa atau Sales.
- Navigasi antar menu sekarang memakai label (`navMenuProvider`), bukan nomor urut; tap kecamatan di Analisa tetap menuju Peta.
- Tes: 29 lulus, `flutter analyze` bersih (termasuk 6 tujuan di bottom nav lebar 360 tanpa overflow). Belum diukur di perangkat, belum di-deploy atau di-commit.

## 2026-12-04 — Tampilan lebih profesional (audit 002)
- Navigasi bawah jadi 5 tujuan; Sales pindah ke tab di dalam Analisa (Beranda "Kinerja sales" membuka tab itu).
- Beranda: satu angka utama per bagian + baris status rapat; bagian kosong jadi satu baris.
- Batang perbandingan abu-abu tipis (merah hanya untuk aksi); indikator tab aktif abu, label tebal.
- Prioritas ekspansi satu baris per kecamatan; penetrasi >100% diberi "(melebihi potensi)"; seed demo potensi tidak lagi di bawah jumlah aktif.
- Baris customer: nama semibold, status + potensi rata kanan. Kartu Sales jadi satu baris per sales.
- Chip DEMO dihapus dari AppBar (ada di menu akun); catatan data uji lebih singkat.
- Belum dikerjakan: 11 (font), 12 (AppBar ganda, perlu cek di perangkat). Belum commit/deploy. 30 tes lulus.

## 2026-12-04 — Hierarki peran: Owner > Branch Manager > Supervisor > Sales
- Enum `user_role`: `admin` diganti nama jadi `supervisor`, `branch_manager` ditambah (migrasi 009 dan 010). `manajemen` dihapus dari aplikasi; profil lamanya dinonaktifkan, nilai enum dibiarkan.
- Owner: semua cabang dan semua pengaturan. BM: satu cabang, atur katalog produk (SKU, harga, aktif), kelola supervisor dan sales cabangnya. Supervisor: setujui pesanan, kelola customer, kelola sales cabangnya. Sales: tetap.
- App: layar "Pengaturan produk" (menu akun, owner dan BM), `Repository.simpanProduk`, `UserRole.bisaAtur`.
- Belum: stock (tabel belum ada), pengaturan wilayah/potensi untuk BM (tetap owner), layar kelola user.
- **SQL belum dijalankan** (tidak ada psql di mesin ini); tes SQL diperbarui. 34 tes Flutter lulus. Belum commit.

## 2026-12-04 — Migrasi 001–010 diterapkan ke Supabase (utomo-mobile)
- Remote sudah berisi skema 001–008 tanpa riwayat; riwayat dicatat dengan `migration repair`, lalu 009 dan 010 didorong dengan `db push` (dijalankan pengguna).
- Terverifikasi baca-saja: enum `owner, manajemen, branch_manager, supervisor, sales`; kebijakan `profiles_bm_write` dan `profiles_supervisor_write` ada, `profiles_admin_write` hilang; 400 customer dan 1 owner utuh.
- Belum diuji: perilaku RLS per peran (tes SQL belum dijalankan), akun BM/supervisor/sales sungguhan belum ada.

## 2026-12-04 — Login uji coba lewat tombol peran
- Mode demo (tanpa `SUPABASE_URL`/`SUPABASE_ANON_KEY`): form username/password disembunyikan; layar login hanya menampilkan empat tombol "Masuk sebagai Owner / Branch Manager (BM) / Supervisor / Sales". Form password tetap muncul bila build memakai Supabase.
- Tes "validasi form login" dihapus (form tidak ada di mode demo, dan `AppConfig` konstanta saat kompilasi). 33 tes lulus.
- Akun trial Supabase (`akun-trial.txt`, tidak di git) tetap ada untuk menguji RLS sungguhan.

## 2026-12-04 — Harga per cabang, batas bawah, kampanye (migrasi 011)
- Aturan: batas bawah satu angka per produk untuk semua cabang (hanya Owner); BM mengatur harga cabangnya (>= batas bawah); harga pesanan mengikuti harga cabang dan tidak bisa diubah sales; di bawah batas bawah ditolak kecuali ada kampanye aktif buatan BM (harga kampanye boleh di bawah batas).
- DB (011): `produk.harga_minimum`, tabel `harga_cabang` dan `kampanye`, fungsi `harga_berlaku`/`harga_batas`/`katalog_cabang`, trigger cek harga pada `harga_cabang` dan `pesanan_item`. Tulis katalog global kini hanya Owner (BM tidak lagi menulis `produk`).
- App: Owner mengatur SKU, harga dasar, batas bawah; BM mengatur harga cabang dan kampanye; form pesanan menampilkan harga cabang (baca-saja).
- Nilai awal batas bawah produk yang ada = 90% harga dasar (tiruan), Owner perlu menggantinya.
- **Migrasi 011 belum diterapkan ke Supabase dan SQL belum dijalankan.** 35 tes Flutter lulus.

## Keputusan gudang dan pengiriman (belum dikerjakan)
- Barcode: belum ada di barang; dibuat dan dicetak sendiri.
- Peran Miles (tim pengiriman): satu driver memuat beberapa pesanan dan tujuan sekaligus (rute multi-tujuan). HP Android.

- Migrasi 011 diterapkan ke Supabase (2026-12-04). Uji di database (transaksi dibatalkan): harga dasar 85000, harga cabang 90000, kampanye 70000, batas 70000, dan harga di bawah batas bawah ditolak. Tabel `harga_cabang` dan `kampanye` tetap kosong. RLS per peran belum diuji dengan login sungguhan.

## 2026-12-04 — Peta dihapus, deploy ke Cloudflare
- Halaman Peta, provider area, `customersDiArea`, dan paket `flutter_map`/`flutter_map_marker_cluster` dihapus. Analisa → ketuk kecamatan kini membuka Customer tersaring. Bundel JS 3,58 → 3,36 MB.
- Deploy ke https://utomo-mobile.farisofficial22.workers.dev (mode demo, tombol peran). Versi: 9b77645a-076d-4dd3-9940-9cd91e6b4720.

## 2026-12-04 — Gudang tahap 1, peran Inventory/Miles, data lama, absensi, anti GPS palsu
- Peran baru Inventory dan Miles (hanya melihat customer/pesanan; tanpa Analisa); tombol masuk cepat ditambah. Migrasi 012–013.
- Gudang tahap 1 (migrasi 014): buku mutasi stok per cabang (masuk, koreksi; keluar disiapkan untuk pengiriman), `stok_cabang`, layar Stok, Terima barang dan Hitung stok (scan QR atau manual), label QR dicetak lewat PDF. Barcode dibuat sendiri (`UTM|KODE`). Bundel web naik ke ~4,05 MB (pdf, printing, scanner). Build Android `flutter build apk --debug` timeout 10 menit, BELUM terverifikasi.
- Data customer sistem lama (migrasi 015): kode_customer, desa, kota_kab, provinsi, kode_sls, sls, lokasi_gps (titik GPS lapangan, dipakai untuk validasi 100 m bila ada). `tools/impor_customer_lama.py` mengubah ekspor lama menjadi SQL impor (impor ulang aman). Kecamatan diturunkan dari koordinat.
- Absensi + tim (migrasi 016): clock in/out harian, `profiles.atasan_id`, `tim_saya()`, riwayat absensi dan kunjungan; supervisor melihat sales yang ditugaskan padanya, BM melihat seluruh cabang. Kartu clock in di Beranda; Riwayat dengan tab Saya/Tim.
- Anti GPS palsu: klien menolak mock location Android (`Position.isMocked`) dan mengirim akurasi + jam HP; server menolak flag mock dan menandai jam tidak cocok, akurasi buruk, lompatan lokasi (>150 km/jam). Check-in dengan jam/lompatan mencurigakan tersimpan tapi tidak dihitung valid. Belum ada Play Integrity (verifikasi perangkat), jadi klien termodifikasi/root masih bisa lolos dari flag mock.
- Migrasi 012–016 BELUM diterapkan ke Supabase; SQL dan tes SQL (30, 40) belum dijalankan. 41 tes Flutter lulus.

- Migrasi 012–017 diterapkan ke Supabase (2026-12-04). Migrasi 017 memperbaiki bug `periksa_lokasi` (`text[] || 'teks'` dibaca sebagai literal array) yang ketahuan saat uji.
- Uji RLS dengan akun trial sungguhan (transaksi dibatalkan, data tidak tersisa): clock in ganda ditolak, mock ditolak, lompatan lokasi ditandai, sales tidak bisa menambah SKU atau mencatat stok, supervisor hanya melihat absensi timnya, supervisor tidak bisa mengatur harga, BM tidak bisa menurunkan harga di bawah batas bawah atau mengubah batas bawah, stok masuk menambah saldo.
- Temuan: sales masih bisa membaca 400 customer cabangnya lewat RLS (pembatasan "milik sendiri" hanya di app).

## 2026-12-04 — Seed contoh, customer per tim, deploy
- `supabase/seed_contoh.sql` (aman diulang) dijalankan ke Supabase: kode/desa/SLS pada 400 customer dummy, 200 titik GPS lapangan, stok awal 5 produk (`[CONTOH]`), absensi 7 hari untuk sales/supervisor/BM trial (2 bertanda), 30 kunjungan `[CONTOH]` (22 valid, 1 bertanda), sales trial memegang 85 customer dan berada di bawah supervisor trial.
- Migrasi 018 (diterapkan): customer dibatasi per peran. Owner semua; BM satu cabang; supervisor miliknya + sales di bawahnya; sales miliknya; inventory/miles satu cabang (butuh alamat kirim). Customer tanpa sales hanya terlihat owner dan BM. Uji dengan akun trial: owner 400, BM 400, supervisor 85, sales 85; sales tidak bisa menambah customer tanpa `sales_id`. Fungsi analisa memakai security invoker, jadi angkanya ikut terbatas.
- Aplikasi: supervisor dan sales mengisi `sales_id` dirinya saat menambah customer (sebelumnya kosong untuk supervisor, kini akan ditolak RLS); mode demo mengikuti aturan yang sama.
- Deploy Cloudflare: https://utomo-mobile.farisofficial22.workers.dev
- Migrasi 019 (diterapkan): pesanan dan kunjungan memakai aturan yang sama dengan customer. Pesanan: owner semua, BM satu cabang, supervisor miliknya + timnya, sales miliknya, inventory/miles satu cabang (baca saja). Kunjungan: sendiri atau tim (`lihat_tim`). Supervisor hanya bisa menyetujui/mengubah pesanan timnya. Uji akun trial (transaksi dibatalkan): owner/BM 2 pesanan, supervisor/sales 1; supervisor mengubah pesanan BM = 0 baris, pesanan timnya = 1 baris. Demo mengikuti.
- Layar "Tim sales" (menu akun, untuk owner dan BM): atur sales berada di bawah supervisor mana (`profiles.atasan_id`). Diuji: BM bisa membaca dan mengubah atasan lewat RLS. Demo mengikuti. 43 tes lulus. Deploy ulang ke Cloudflare (versi 08d3cc1f).

## Catatan lanjut (per 2026-12-04, untuk sesi berikutnya)
Keadaan: migrasi 001–019 terpasang di Supabase (production). Commit terakhir belum di-push ke GitHub. Cloudflare sudah versi terbaru.

Belum dikerjakan, urut yang disarankan:
1. Push ke GitHub (`git push`), lalu uji layar Supabase mode (login nyata) di browser: Beranda, Stok, Riwayat, Tim sales per peran.
2. Akun trial Inventory dan Miles di Supabase belum ada (butuh password; tombol masuk cepat baru jalan di mode demo). Catat di `akun-trial.txt` (tidak di-commit).
3. Owner harus mengganti batas bawah harga placeholder (90% harga dasar) dengan angka sebenarnya.
4. Miles / pengiriman (belum dimulai): satu driver memuat banyak pesanan dan tujuan; rute multi-pemberhentian; tiba otomatis lewat geofence; jarak tempuh dari jejak GPS; bukti foto; stok "keluar" lewat scan saat muat. Pesanan sudah terlihat oleh Miles (baca saja); perlu status baru dan aturan RLS untuk Miles.
5. Impor customer sistem lama: skrip `tools/impor_customer_lama.py` siap, tapi belum dicoba dengan file asli. Minta contoh ekspornya.
6. Anti GPS palsu lapisan kuat: Play Integrity (butuh akun Google Cloud). Saat ini: tolak mock Android + tanda jam/akurasi/lompatan di server; klien root/modifikasi masih bisa lolos flag mock.
7. Build Android (`flutter build apk --debug`) belum terverifikasi (timeout 10 menit); izin kamera dan lokasi di HP belum teruji.
8. Customer tanpa sales hanya terlihat owner dan BM; pertimbangkan layar penugasan customer ke sales.
9. Font/logo vektor: keputusan tunda.

## 2026-12-04 — Layar Kelola user dan audit menu per peran
- Menu akun "Kelola user" untuk Owner, BM, dan Supervisor. Daftar user (nama, peran, cabang, username, status), ubah nama/username/peran/aktif, tambah user lewat email akun yang sudah dibuat di Authentication. Peran yang ditawarkan: Owner semua, BM supervisor/inventory/kurir/sales (sama dengan migrasi 013), Supervisor sales. Diri sendiri dan peran di atasnya tidak bisa dibuka.
- Migrasi 020 `tambah_profil` (security definer; semula bernomor 012, dinomori ulang setelah merge dengan migrasi 012–019 dari komputer lain): mencari akun di `auth.users` lewat email dan menambah baris `profiles`, dengan aturan hierarki yang sama seperti RLS. Pembuatan akun dan password tetap di Supabase Authentication.
- Audit menu per peran (dites): Owner/BM/Supervisor melihat Beranda, Customer, Pesanan, Analisa; Sales tanpa Analisa. Menu akun: Owner "Pengaturan produk", BM "Harga cabang" (sebelumnya sama-sama "Pengaturan produk"), Supervisor dan Sales tanpa pengaturan harga. Owner tidak lagi punya tombol Tambah customer (tanpa cabang, sebelumnya gagal saat disimpan).
- Peran `miles` ditampilkan sebagai "Kurir" (hanya label; nilai enum di database tetap `miles`).
- 53 tes Flutter lulus, `flutter analyze` bersih. Migrasi 020 diterapkan ke Supabase (2026-12-04): fungsi security definer, hanya `authenticated` yang boleh menjalankan. Belum diuji dengan login sungguhan. Belum di-commit.
- Batas: `tambah_profil` bisa menautkan akun mana pun yang belum punya profil bila emailnya diketahui; cukup untuk uji coba.

## 2026-12-04 — Pengiriman Kurir, tahap 1
- Alur: Inventory/Supervisor/BM/Owner menyusun pengiriman (satu kurir, beberapa pesanan disetujui, urutan tap = urutan tujuan). Kurir menekan Berangkat, lalu menutup tiap tujuan: Terkirim atau Gagal (alasan wajib). Pengiriman selesai otomatis bila semua tujuan tertutup. Menu "Pengiriman" untuk semua peran kecuali Sales; Navigasi membuka peta lewat alamat customer.
- Migrasi 021 (`pengiriman`, `pengiriman_stop`): tabel hanya bisa dibaca klien (RLS: kurir miliknya, owner/BM/supervisor/inventory cabangnya); tulis lewat fungsi `buat_pengiriman`, `berangkat_pengiriman`, `selesaikan_stop` (security definer, aturan peran dan transisi di dalamnya). Satu pesanan hanya di satu pengiriman yang tidak gagal; stop gagal membebaskan pesanannya untuk dijadwalkan ulang.
- Keputusan: stok "keluar" dicatat saat stop **terkirim** (bukan saat muat), supaya stop gagal tidak butuh pembalikan stok. Akibatnya barang yang sedang di jalan masih terhitung di saldo gudang. Saldo boleh jadi negatif bila stok kurang; ketahuan lewat Hitung stok.
- App: `pengiriman_page.dart` (daftar, detail tujuan, form buat), model `Pengiriman`/`PengirimanStop`, repository nyata dan demo. 56 tes Flutter lulus (alur data demo dan tampilan).
- Tes SQL `supabase/tests/50_pengiriman.sql` (cabang dan user sintetis, di-rollback; dijalankan ke Supabase bersama isi migrasi 021 dalam satu transaksi): lulus. Mencakup hak membuat per peran dan lintas cabang, tulis langsung ditolak, visibilitas (kurir, supervisor, sales, inventory cabang lain), anon ditolak, berangkat, terkirim mengeluarkan stok (100 jadi 90), gagal wajib alasan dan tidak mengubah stok, selesai otomatis, jadwal ulang pesanan gagal. Kurir terbukti bisa membaca pesanan dan customer tujuannya (dibutuhkan select bersarang di app). Asersi dicek sungguh bekerja dengan angka yang sengaja salah.
- Migrasi 021 diterapkan ke Supabase (2026-12-04); `anon` tidak bisa menjalankan fungsi, `authenticated` tidak bisa insert langsung. Tabel masih kosong. Belum dicoba lewat app dengan akun Kurir sungguhan (akun belum ada). Belum di-commit.
- Belum: batalkan pengiriman, ubah urutan setelah dibuat, bukti foto, tiba otomatis lewat geofence, jarak tempuh dari jejak GPS, scan saat muat.

## 2026-12-04 — Ambil barang dengan scan QR atau ketik kode (pengiriman tahap 2)
- Keputusan Faris: stok tetap dipotong saat **Terkirim**, bukan saat scan Diambil.
- Alur: tiap pesanan punya kode pendek `PSN-0001` (kolom `pesanan.kode`, dari sequence) dan QR berisi `UTM-PSN|<kode>`. Detail pesanan disetujui menampilkan QR, kode, dan tombol Cetak label (PDF). Kurir membuka pengirimannya yang berstatus Disiapkan, lalu mencocokkan tiap pesanan lewat **Scan QR** (halaman `ScanAmbilPage`, kamera) atau **Ketik kode** (bila QR tak terbaca). Tombol Berangkat baru aktif bila semua tujuan sudah diambil; gudang melihat "Menunggu kurir".
- Migrasi 022: `pesanan.kode` (unik, default dari `pesanan_kode_seq`, hak sequence untuk `authenticated`), `pengiriman_stop.diambil_at`, fungsi `ambil_stop(pengiriman, kode)` (hanya kurir pemilik, hanya saat Disiapkan, huruf besar/spasi dinormalkan, kode asing dan ganda ditolak), `berangkat_pengiriman` menolak bila ada yang belum diambil.
- Tes SQL `50_pengiriman.sql` diperluas (ambil oleh gudang/kurir lain ditolak, kode asing, ganda, sebagian lalu berangkat, ambil setelah berangkat, kode unik dan berformat); lulus ke Supabase dalam transaksi yang di-rollback. Tes itu menemukan bug: tanpa `grant usage on sequence`, user biasa gagal membuat pesanan baru. Sudah diperbaiki di 022.
- Temuan saat uji widget, sudah diperbaiki: controller dialog teks di-dispose sebelum animasi tutup selesai (dialog alasan gagal dan ketik kode), sekarang dimiliki State dialog; tombol Selesai di bawah halaman scan tertutup snackbar, diganti petunjuk teks.
- Sisi app: `ambilPesanan` di repository nyata dan demo, `Pesanan.kode`, `PengirimanStop.kode/diambil`, helper `isiLabelPesanan`/`kodePesananDariIsi`. 58 tes Flutter lulus (termasuk tes widget kurir: ketik kode asing ditolak, ketik huruf kecil, scan, berangkat).
- Migrasi 022 diterapkan ke Supabase (2026-12-04): kolom `kode` dan `diambil_at` ada, `anon` tidak bisa menjalankan `ambil_stop`, `authenticated` bisa. Kamera scan belum dicoba di perangkat (uji widget mematikan kamera); jalur ketik kode sudah teruji. Belum di-commit. Catatan: `pesanan.kode` masih bisa diubah sales pada draft lewat RLS update umum; dampaknya kecil (unik, hanya tampilan label).

- Deploy ke Cloudflare (2026-12-04, mode demo, tanpa folder `canvaskit` dan berkas `.map`): https://utomo-mobile.farisofficial22.workers.dev, versi `715d4d77-5a26-4e9f-bdba-c697f6ff7d3c`, asal commit `0efaa1f`. Sebelum deploy, versi live adalah `08d3cc1f` (tercatat). Dicek: `main.dart.js` live identik dengan build, memuat "Scan pesanan", "Ketik kode pesanan", "Cetak label". Deploy lewat `wrangler deploy --assets <salinan build> --name utomo-mobile`.

## 2026-12-04 — Simulasi operasional backend, migrasi 023, tombol Ganti kurir dan Batalkan
- `supabase/tests/60_skenario_operasional.sql`: 116 skenario (pesanan tak layak kirim, ambil barang, stok kurang/habis, penerima tidak ada, retry, kurir nonaktif, ganti kurir, pembatalan, hak akses, data tepi). Dijalankan ke Supabase dalam transaksi yang di-rollback. Putaran pertama 33 gagal; setelah migrasi 023, 0 gagal. Cara jalan: gabungkan migrasi baru + isi tes tanpa `begin;` pertama, lalu `supabase db query --remote --yes -f`. Laporan keluar lewat exception `LAPORAN`.
- Migrasi 023 (diterapkan ke Supabase 2026-12-04): berangkat memeriksa stok (saldo dikurangi muatan pengiriman lain yang masih di jalan, dikunci per cabang); kurir nonaktif/bukan kurir ditolak di ambil/berangkat/selesaikan; `selesaikan_stop` menolak hasil NULL; `ganti_kurir` (hanya Disiapkan, reset tanda diambil); `batalkan_pengiriman` (alasan wajib, tujuan belum selesai jadi gagal); pesanan disetujui tidak bisa dihapus; kode pesanan tak bisa diganti.
- Keputusan: stok boleh negatif saat tujuan ditutup Terkirim (barang sudah di customer); selisih terlihat di hitung stok.
- App: tombol "Ganti kurir" (hanya saat Disiapkan) dan "Batalkan pengiriman" di detail pengiriman untuk peran pengatur pengiriman; demo ikut aturan stok, ganti kurir, batal (tambah kurir demo "Kurir 2"). 59 tes lulus. Belum ada tes widget untuk dua tombol itu dan belum dilihat di Chrome.
- Belum ada: pembatalan pesanan yang sudah disetujui (perlu menarik omzet). Belum di-commit dan belum di-deploy web.

- Deploy Cloudflare (2026-12-04, mode demo): versi `7e894587-e7b8-409f-959b-47ea5f4ba411`, asal commit `e7ec5c3`; sebelumnya live `715d4d77` (tercatat). `main.dart.js` live identik dengan build.
- Dicek di Chrome (demo): QR + kode PSN di detail pesanan; supervisor melihat Ganti kurir/Batalkan, kurir tidak; Ganti kurir berfungsi dan bisa dikembalikan; kurir ketik kode huruf kecil diterima, berangkat; pengiriman kedua ditolak "Stok C-Truss kurang: butuh 60, tersedia 40". Dialog Batalkan belum dicoba di Chrome (hanya tes logika).

## 2026-12-04 — Alur baru: persetujuan 3 tingkat, penyiapan inventory, muatan kurir (migrasi 024 diterapkan 2026-12-04)
Permintaan Faris: persetujuan BM/AM -> RM -> Owner; setelah full approve otomatis ke inventory; inventory scan QR rak (jenis) + input jumlah, konfirmasi siap angkut, stok berkurang; masuk daftar pengantaran; kurir scan/ketik kode pesanan + centang barang dan jumlah yang terangkut.
Keputusan: RM = peran `manajemen` yang sudah ada di enum (tanpa cabang, lihat semua cabang; tidak perlu enum baru); AM tidak dibuat terpisah (= BM); Supervisor tidak ikut menyetujui lagi; stok keluar saat konfirmasi siap angkut (menggantikan keputusan "saat Terkirim"); QR per produk (isi = kode produk); jumlah harus sama persis dengan pesanan, di inventory maupun di kurir.
- Migrasi `20261204000024_persetujuan_dan_penyiapan.sql` (belum di Supabase): kolom `pesanan.tahap_setuju/siap_at/siap_oleh`, `pesanan_item.qty_siap/siap_at`, tabel `pesanan_persetujuan` (riwayat); fungsi `setujui_pesanan` (giliran BM, RM, Owner; tolak wajib alasan), `siapkan_item` (kode rak + jumlah), `konfirmasi_siap` (stok keluar, cek stok), `batalkan_siap`, `ambil_stop(pengiriman, kode, muatan jsonb)` (menggantikan versi 2 argumen), `buat_pengiriman` hanya untuk pesanan siap angkut; `berangkat_pengiriman` tidak cek stok lagi; Terkirim tidak menyentuh stok; gagal kirim / pembatalan setelah berangkat mengembalikan stok dan mereset penyiapan; kolom alur dijaga trigger (hanya lewat fungsi).
- Tes: `supabase/tests/60_skenario_operasional.sql` ditulis ulang (220 skenario, termasuk 3 tingkat persetujuan, scan rak, stok habis, muatan salah, gagal, batal, hak akses); lulus di Supabase dalam transaksi rollback bersama migrasi 024 (0 gagal, tidak ada sisa). `50_pengiriman.sql` dihapus (tercakup 60). `20_pesanan.sql` (tes lokal, butuh Postgres lokal) disesuaikan tetapi belum dijalankan.
- Migrasi 024 sudah di Supabase produksi (diverifikasi: 3 kolom, 4 fungsi, tabel riwayat ada).
- Sisi aplikasi selesai: setuju bertahap per giliran peran, peran RM (login demo `rm@demo`, Kelola user tanpa cabang), layar `penyiapan_page.dart` (scan/ketik kode rak + jumlah, konfirmasi dan batalkan siap angkut), saringan "Perlu disiapkan", QR pesanan hanya setelah siap angkut, checklist muatan kurir (`DialogMuatan`), `DialogTeks` dipindah ke `komponen.dart`. 61 tes Flutter lulus, analyze bersih.
- Belum: kamera scan rak/kurir di perangkat nyata; akun Inventory/Kurir/RM di Authentication; tampilan riwayat persetujuan; build web deploy tetap mode demo; bagan alur publik masih versi lama.
- Deploy a51ec2d2-4fee-4f98-bee0-02146263cf02 (2026-12-04, dari commit 92cb83f; menggantikan 7e894587). `main.dart.js` live identik dengan build. Dicek di Chrome: login RM tersedia, login BM, halaman Pesanan dengan saringan "Perlu disiapkan" tampil. Alur penuh (setuju 3 tingkat sampai muatan kurir) hanya diuji lewat tes Flutter, belum diklik manual.

## 2026-12-04 — RM mengelola beberapa BM (migrasi 025) dan data contoh demo
- Migrasi `20261204000025_rm_cabang.sql` diterapkan ke Supabase produksi: tabel `rm_cabang`, fungsi `atur_cabang_rm` (hanya Owner), `cabang_visible` membatasi RM ke cabang tugasnya (hanya Owner melihat semua), `setujui_pesanan` tingkat 2 mewajibkan cabang pesanan ada di tugas RM. Tes SQL 60: 231 skenario, 0 gagal (rollback). Belum ada akun RM di produksi, jadi tidak ada yang terdampak.
- Aplikasi: Kelola user, Owner membuka seorang RM lalu "Atur cabang yang dikelola". Demo hanya menyimpan penugasan (satu cabang).
- Seed demo: `DemoRepository(contoh: true)` (dipakai provider) memanggil `isiContoh()` yang mengisi pesanan lewat API repository: draft, menunggu BM/RM/Owner, ditolak di tingkat 1 dan 3, perlu disiapkan (sebagian cocok, stok kurang), siap angkut, pengiriman disiapkan / di jalan (terkirim, gagal, menunggu) / selesai. Tes memakai `DemoRepository()` kosong. Seed Supabase (`seed_contoh.sql`) sengaja tidak diberi pesanan: pesanan disetujui menulis omzet ke `penjualan` dan akun peran Inventory/Kurir/RM belum ada.

## 2026-12-05 — Penyiapan dan pengiriman hanya tim inventory, riwayat persetujuan tampil
- Temuan Faris: BM dan supervisor masih bisa mengatur pengiriman. Penyebabnya `private.stok_tulis` (BM, supervisor, inventory, owner) dipakai oleh fungsi penyiapan dan pengiriman.
- Migrasi `20261205000026_gudang_atur_pengiriman.sql` (diterapkan ke Supabase produksi 2026-12-05 oleh Faris; hasil perintahnya belum saya lihat): helper `private.gudang_tulis` (owner, atau inventory di cabangnya). `siapkan_item`, `konfirmasi_siap`, `batalkan_siap`, `buat_pengiriman`, `berangkat_pengiriman`, `ganti_kurir`, `batalkan_pengiriman` memakainya. Isi fungsi sama dengan versi 023/024, hanya pemeriksaan peran yang berubah. `stok_tulis` tetap untuk mutasi stok (BM/supervisor masih boleh terima barang dan opname). BM/supervisor tetap bisa melihat pengiriman cabangnya (baca saja).
- Alur sesuai permintaan: setuju BM, RM, Owner, lalu pesanan masuk inventory untuk disiapkan, inventory konfirmasi siap angkut, inventory yang menjadwalkan pengiriman ke kurir.
- App: `bisaSiapkan` dan `bisaAturPengiriman` = owner + inventory; demo menolak peran lain untuk buat/ganti kurir/batalkan.
- Riwayat persetujuan (nomor 6): model `Persetujuan`, `riwayatPersetujuan` di repository nyata (tabel `pesanan_persetujuan`) dan demo, bagian "Riwayat persetujuan" di detail pesanan (peran, nama, waktu, alasan tolak).
- Uji: `flutter analyze` bersih; 62 tes Flutter lulus (tambah satu tes peran + riwayat). Tes SQL 60 diubah (BM/supervisor ditolak buat pengiriman, siapkan, ganti kurir, batalkan) dan lulus di Supabase dalam transaksi rollback bersama migrasi 026: 237 skenario, 0 gagal (putaran pertama 5 gagal karena asumsi tes lama, bukan migrasi). Commit f44a1d2, belum di-push. Layar riwayat belum dilihat di Chrome; web live (a51ec2d2) belum memuat perubahan ini.

## 2026-12-05 — Beranda komprehensif per jenjang (belum di-commit, belum di-deploy)
- Permintaan Faris: makin tinggi jenjang, makin komprehensif dashboard defaultnya (helikopter view), sesuai cakupan; akses ke detail tetap ada.
- `ui/dashboard_manajemen.dart` menggantikan Beranda lama untuk Supervisor, BM, RM, Owner (`UserRole.dashboardKomprehensif`); Sales, Inventory, Kurir tetap Beranda lama. Hitungan murni di `models/ringkasan.dart` (omzet disetujui bulan ini vs periode sama bulan lalu, menunggu per tingkat, macet > 3 hari, perlu disiapkan, tren 6 bulan).
- Isi per jenjang: Supervisor = timnya (Perlu perhatian, Kinerja sales per sales dengan kunjungan dan clock in). BM = + Tim per supervisor, Gudang dan pengiriman (termasuk stok habis), Tren, Kinerja cabang (penetrasi, ekspansi). RM = cabang tugasnya dibandingkan (Perbandingan cabang), Tren, Kinerja cabang, Kinerja sales teratas. Owner = seperti RM + Gudang dan pengiriman. Kartu Pesanan dan Customer lama tetap di bagian "Rincian" untuk masuk ke daftar.
- Cabang pesanan diambil dari customernya (model Pesanan tidak punya cabang); tanpa migrasi.
- Batas: demo hanya punya satu cabang, jadi Perbandingan cabang cuma satu baris di demo. Angka omzet dari pesanan app (headline, perbandingan, tren) dan dari tabel penjualan (Kinerja sales, Kinerja cabang) berbeda sumber dan sudah diberi label. Clock in per sales dan struktur tim bergantung RLS; RM belum dicek dengan akun nyata (fungsi analisa `security invoker`, strukturTim kosong untuk RM).
- Uji: analyze bersih, 73 tes lulus (tes baru `test/dashboard_test.dart`: hitungan ringkasan, tiap jenjang di 360 dan 1200 px tanpa overflow). Dicek di Chrome (release, demo) hanya sebagai Owner di lebar sekitar 690 px; Supervisor, BM, RM belum dilihat langsung.
- Cek visual Chrome (release, demo) selesai untuk Owner, BM, Supervisor, RM. Temuan dan perbaikan: RM tidak punya menu Analisa padahal Kinerja cabang/sales di berandanya menuju ke sana (ketukan tak berpindah), sekarang `UserRole.bisaAnalisa` memuat RM (baca saja; fungsi analisa `security invoker`, dibatasi RLS cabang tugas RM, belum dicoba dengan akun RM nyata). Baris "Menunggu inventory menyiapkan" di Perlu perhatian hanya untuk Supervisor dan RM (BM dan Owner sudah punya bagian Gudang). 74 tes lulus. Belum di-commit.

## 2026-12-05 — SOP gagal kirim: tahap 1 (omzet saat terkirim) dan 2 (pembatalan), belum diterapkan
- Keputusan SOP di `docs/SOP_GAGAL_KIRIM.md` (3 percobaan dengan bukti foto + GPS + waktu, ajukan pulang ke sales, batas waktu per cabang, retur diterima inventory, omzet saat terkirim, pembatalan diputus BM). Tahap 3 sampai 5 belum dikerjakan.
- Migrasi `20261205000027_status_dibatalkan.sql` (hanya menambah nilai enum `dibatalkan`; harus diterapkan dan commit sendiri dulu karena nilai enum baru tidak bisa dipakai dalam transaksi yang sama) dan `20261205000028_omzet_terkirim_dan_pembatalan.sql` (belum di Supabase):
  - `pesanan.terkirim_at`; trigger `pesanan_ke_penjualan` dihapus, omzet masuk `penjualan` lewat `private.catat_omzet_terkirim` dari `selesaikan_stop` (bulan WIB saat terkirim). Data lama: tujuan yang sudah terkirim mendapat `terkirim_at`; omzet pesanan disetujui yang belum terkirim ditarik dari `penjualan`.
  - Pembatalan: tabel `pesanan_pembatalan`, fungsi `ajukan_pembatalan` (sales pemilik, supervisor timnya, BM cabangnya; hanya pesanan disetujui, belum berangkat, belum terkirim) dan `putuskan_pembatalan` (BM untuk pengaju sales/supervisor, RM untuk pengaju BM, Owner semua; pengaju tidak boleh memutuskan sendiri; menolak wajib alasan). Setuju: stok kembali bila sudah disiapkan, tujuan di pengiriman yang belum berangkat jadi gagal (pengiriman selesai bila tak ada tujuan lain), status `dibatalkan`. Pesanan dibatalkan tidak bisa dihapus.
- App: `PesananStatus.dibatalkan`, `Pesanan.terkirimAt/pembatalan/alasanBatal`, `ajukanPembatalan` dan `putuskanPembatalan` (Supabase dan demo), tombol dan keterangan di detail pesanan, antrean "Pembatalan menunggu keputusan Anda" di Perlu perhatian BM/RM/Owner. Dashboard: omzet, perbandingan, dan tren memakai pesanan terkirim; pesanan masuk (disetujui) ditampilkan terpisah. Beranda biasa: "terkirim bulan ini".
- Tes: analyze bersih, 77 tes Flutter lulus (tambah pembatalan, omzet saat terkirim). Tes SQL 60 diperluas (omzet saat terkirim di G5, grup G9 pembatalan) dan `20_pesanan.sql` disesuaikan, **belum dijalankan**. Urutan uji: terapkan 027 dulu, lalu jalankan 028 + tes 60 dalam transaksi rollback.
- Dampak: tabel `penjualan` (dibaca Analisa) sekarang hanya memuat pesanan yang sudah terkirim; angka Kinerja cabang/sales ikut bergeser setelah 028 diterapkan.

## 2026-12-05 — SOP gagal kirim: tahap 3 (retur diterima inventory), migrasi 029 sudah diterapkan
- Keputusan baru: sales boleh menolak pengajuan pulang maksimal 2 kali; BM mengatur batas waktu 1 sampai 12 jam (bawaan 3). Dipakai di tahap 4 dan 5.
- 027 dan 028 sudah diterapkan ke produksi dan diverifikasi (kolom `terkirim_at`, fungsi pembatalan, trigger lama hilang); commit `946c5e3` sudah di-push.
- Migrasi `20261205000029_retur_barang.sql`: gagal kirim tidak lagi mengembalikan stok. `selesaikan_stop` membuat `retur_barang` + `retur_item` (barang tetap tercatat di truk). `terima_retur(retur, items, catatan)` hanya untuk owner/inventory cabang: baik + rusak harus sama dengan yang dibawa, baik menambah stok, rusak masuk `stok_karantina` (catatan wajib), lalu penyiapan pesanan direset. Selama barang pulang: tidak bisa dijadwalkan ulang (`buat_pengiriman`), tidak bisa batal siap (`batalkan_siap`), tidak bisa diajukan atau diputus pembatalannya (`pesanan_di_jalan`).
- Tes SQL 60 diperluas (G5 disesuaikan, grup G10 baru): 300 skenario, 0 gagal, dijalankan sebagai transaksi rollback di produksi. Setelah itu 029 diterapkan ke produksi dan diverifikasi (tiga tabel dan `terima_retur` ada, retur masih kosong).
- App: model `ReturBarang`/`ReturItem`, `retur()` dan `terimaRetur()` (Supabase dan demo), bagian "Barang pulang, menunggu diterima" di halaman Pengiriman untuk gudang, dialog hitung baik/rusak. `siapKirimProvider` tidak menawarkan pesanan yang barangnya masih pulang. 77 tes Flutter lulus, analyze bersih.
- Belum ada: tampilan stok karantina di app (datanya tersimpan di `stok_karantina`; demo tidak mencatat karantina), tes widget untuk dialog terima retur, dan jejak foto/GPS (tahap 4).

## 2026-12-06 — Beranda: grafik interaktif dan tampilan lebih rapi, belum di-commit
- `lib/ui/grafik.dart` (baru, tanpa library tambahan, `pubspec` tidak berubah): `GrafikTren` (batang omzet terkirim 12 bulan, sentuh atau arahkan kursor untuk nilai dan selisih dari bulan sebelumnya), `DiagramAlur` (tahap pesanan, jumlah selalu tertulis, ketuk membuka daftar), `KartuAngka` (angka, perubahan dengan ikon panah, garis tren kecil), `BatangProporsi`, `KartuGrafik`.
- Beranda Supervisor, BM, RM, Owner: tiga kartu angka, grafik tren dan alur pesanan dua kolom di layar lebar (>= 760 px), lalu perlu perhatian dan perbandingan. Tren kini juga untuk Supervisor. Lebar maksimum 1100.
- Beranda peran lain (`lib/ui/beranda_peran.dart`): Sales melihat angka, tren, dan alur pesanannya sendiri; Inventory melihat antrean gudang; Kurir melihat tujuan pengirimannya.
- `RingkasanPesanan`: tren 12 bulan (`bulanTren`) dan `siapAngkut`. `docs/DESIGN.md` baru merangkum palet, tipografi, aturan grafik, dan tata letak.
- Tes: analyze bersih; tes Flutter bertambah (grafik, Beranda per peran operasional di 360 dan 1200 px).
- Belum dilihat langsung di browser: tangkapan layar Chrome kehabisan waktu pada build debug dan rilis, jadi jarak, label sumbu, dan tampilan akhir belum dinilai mata.
- Responsif: `test/responsif_test.dart` membuka Beranda tiap peran (7) di enam kondisi (320, 390, 360 dengan teks 150%, 768, 1280, 1920 px) dan menggulir sampai bawah; 42 tes lulus tanpa overflow. Ini pemeriksaan layout, bukan penilaian visual.

## 2026-12-06 — Daftar belanja dan retensi customer (belum di-commit, tanpa migrasi)
- Tujuan: sales dan supervisor sadar customer mana yang hampir atau sudah telat order. Dihitung di app dari pesanan yang boleh dibaca peran itu (RLS), jadi sales hanya melihat customernya, supervisor timnya, BM cabangnya. Tidak ada tabel baru.
- `models/belanja.dart`: pembelian = pesanan disetujui penuh (bukan dibatalkan); tanggal = terkirim bila ada, bila belum tanggal pesanan (data lama belum punya `terkirim_at`). Jeda order = rata-rata selisih hari antar order (minimal 2 order). Sesuai kebiasaan bila hari sejak order terakhir <= jeda, jatuh tempo sampai 1,5x jeda, lewat itu terlambat. Per produk: jumlah order, rata-rata jumlah, jeda sendiri, dan tanda lewat kebiasaan. "Order berisiko" = jumlah rata-rata nilai order customer yang terlambat, perkiraan kasar.
- UI: kartu "Retensi customer" di Beranda (Sales paling atas, Supervisor tepat setelah angka utama, BM/RM/Owner setelah grafik dengan peringkat sales terlambat); halaman Customer punya tab Retensi (filter status, filter sales untuk atasan, bawaan "Perlu dihubungi"); lembar daftar belanja per customer dengan batang posisi terhadap jeda, tombol WhatsApp berisi teks siap kirim, dan Pesan ulang (sales) yang mengisi form pesanan dengan jumlah biasa; detail customer memuat daftar belanja; halaman Sales bisa diurutkan menurut omzet/kunjungan/retensi dan ketuk untuk melihat customer yang perlu dihubungi.
- Tes: analyze bersih; tes baru untuk logika (7), alur UI (4 peran/kasus), dan layout 320/390/768 px.
- Belum: Stok, Pengiriman, Pesanan, Analisa belum disesuaikan; tampilan belum dinilai visual di browser.
- Stok dan Pengiriman (belum di-commit): Stok punya pencarian, filter kondisi (Semua, Habis, Kurang untuk pesanan, Cukup), batang stok relatif, dan lembar rincian per produk yang mendaftar pesanan disetujui yang menunggu barang itu (ketuk membuka pesanannya). Pengiriman punya filter status dengan jumlah dan bilah hasil tujuan (terkirim, gagal, belum selesai) per pengiriman. "Kurang untuk pesanan" = stok ada tapi lebih kecil dari yang sudah dipesan; belum ada batas stok minimum di data, jadi tidak ada status "menipis". Tes `stok_pengiriman_test.dart` di 320, 768, 1280 px; tes ini menemukan satu overflow di 320 px yang sudah diperbaiki.

## 2026-12-06 — Tahap 4 SOP gagal kirim (belum di-commit, migrasi 030 diterapkan ke produksi 2026-12-06)
- Migrasi `20261205000030_percobaan_kirim.sql`: tabel `percobaan_kirim` dan `permintaan_pulang`, kolom `cabang.batas_pulang_jam`, bucket `bukti-kirim`, fungsi `catat_percobaan`, `ajukan_pulang`, `putuskan_pulang`. Uji SQL: 335 skenario, 0 gagal (di produksi, transaksi di-rollback). Skenario G11 baru; G5 dan G10 disesuaikan ke jalur resmi.
- App: kurir mencatat percobaan (alasan, foto kamera, GPS) lalu mengajukan pulang; sales dan Owner memutuskan dari kartu "pengajuan pulang" di Beranda dengan bukti foto. `selesaikanStop` kini hanya untuk terkirim. Dependensi baru: `image_picker`.
- Urutan rilis: terapkan migrasi 030 dulu, baru build app (app lama masih memanggil `selesaikan_stop(false)` yang kini ditolak server).
- Belum diuji: kamera dan izin di HP nyata, unggah foto ke Storage sungguhan, tampilan visual.

## 2026-12-06 — Tahap 5 SOP gagal kirim (belum di-commit, migrasi 031 diterapkan ke produksi 2026-12-06)
- Migrasi `20261205000031_batas_pulang_otomatis.sql`: `atur_batas_pulang`, pemroses pengajuan kedaluwarsa, pekerjaan pg_cron tiap menit (mengaktifkan ekstensi pg_cron). Uji SQL: 354 skenario, 0 gagal (G12 baru; transaksi di-rollback).
- App: dialog "Batas jawab pulang" di menu akun BM. Demo memakai batas yang sama tapi tidak membatalkan otomatis.
- Belum teruji: pg_cron benar-benar menjalankan pekerjaan di produksi (uji memanggil fungsinya langsung). Setelah migrasi diterapkan, cek `select * from cron.job_run_details` beberapa menit kemudian.

## 2026-12-06 — Deploy web (mode demo)
- Versi baru `ae12a34e-a00c-4d98-b630-7bc686bc5a6e`, asal commit `512b591` (sudah di `origin/main`). `main.dart.js` live identik dengan build; memuat retensi, gagal kirim, dan batas jawab pulang.
- Sebelumnya live `cb70e83c-f117-45ff-bf85-446396490628` (2026-12-04 14:42 UTC) yang tidak tercatat. Dibandingkan sebelum menimpa: bundel itu sama dengan build commit `a26c8a1` (RM mengelola beberapa BM), beda hanya satu baris asal CanvasKit (CDN gstatic vs lokal), jadi tidak ada kode yang hilang. Versi sebelumnya lagi: `a51ec2d2`.
- Cara: build `flutter build web --release` (CanvasKit dari CDN), salin tanpa folder `canvaskit` dan berkas `.map`, `wrangler deploy --assets <salinan> --name utomo-mobile`.
- Web tetap mode demo (data tiruan, bukan Supabase produksi). Kamera foto bukti hanya ada di aplikasi HP.

## 2026-12-06 — Profil karyawan dan peran HR (migrasi 032 dan 033 diterapkan ke produksi)
- 032: nilai enum `hr`. 033: tabel `karyawan_hr` (data dikunci HR), `karyawan_profil` (data diri), `permintaan_ubah_hr`; fungsi `isi_data_hr`, `ajukan_ubah_hr`, `putuskan_ubah_hr` (HR lalu Owner), `simpan_profil_saya`, `atur_akun_aktif`; bucket `foto-profil`; trigger yang mengunci `profiles.nama`, `role`, `cabang_id` dari perubahan langsung lewat app. Uji SQL: 426 skenario, 0 gagal (G13 baru). Uji menemukan dan memperbaiki: tanggal `12/04/1995` terbaca MDY (kini hanya YYYY-MM-DD).
- App: Profil saya (menu akun, semua peran), peran HR (menu Beranda dan Karyawan, tanpa akses data bisnis), Owner membuka Data karyawan dari menu akun dan memutuskan tahap kedua. Atasan sengaja tidak dikunci (layar Tim sales BM tetap jalan). Dependensi: `image_picker` sudah ada. 208 tes Flutter lulus; tes login ditambah `ensureVisible` karena tombol demo jadi delapan.
- Belum: akun HR pertama (buat di Supabase Authentication, tautkan Owner lewat Kelola user dengan peran HR tanpa cabang); data HR karyawan yang ada masih kosong; foto profil dan unggah belum dicoba di perangkat nyata; web live belum memuat fitur ini.

## 2026-12-06 — Deploy web (profil karyawan dan HR)
- Versi baru `99aa09cb-fb6c-4c2a-85b1-fafeffc1e853`, asal commit `c0b4ea5` (sudah di `origin/main`); sebelumnya live `ae12a34e` (tercatat). `main.dart.js` live identik dengan build (SHA-256 sama) dan memuat Profil saya, Data karyawan, Ajukan perubahan.
- Mode demo (data tiruan). Cara sama seperti deploy `ae12a34e`.

## 2026-12-06 — HR cabang (migrasi 034, diterapkan ke produksi)
- Satu peran `hr`: `cabang_id` kosong = HR pusat (semua cabang), terisi = HR cabang (hanya karyawan cabangnya). Tidak ada nilai enum baru.
- 034: `cabang_visible` tidak lagi memuat peran hr (HR cabang tak melihat stok dan harga cabang); helper `hr_lingkup`, `hr_lihat_profil`, `hr_pusat`, `owner_aktif`; select `profiles`, `karyawan_hr`, `karyawan_profil`, `permintaan_ubah_hr`, dan foto profil dibatasi cakupan; `isi_data_hr`, `ajukan_ubah_hr`, `putuskan_ubah_hr`, `atur_akun_aktif` ditulis ulang dengan cakupan.
- Aturan: HR cabang mengisi data HR, mengajukan dan memutuskan tahap HR untuk karyawan cabangnya, serta menonaktifkan akun karyawan cabangnya. Perubahan jabatan dan cabang hanya diajukan dan diputuskan HR pusat (termasuk jabatan HR cabang itu sendiri). Akun HR lain hanya diatur HR pusat.
- Uji SQL (rollback, produksi): 462 skenario, 0 gagal (G14 baru, 36 asersi). 209 tes Flutter lulus.
- App: Kelola user, Owner memilih "Semua cabang (HR pusat)" atau satu cabang saat menambah HR (sebelumnya cabang wajib, jadi HR pusat tak bisa dibuat dari app); Beranda HR menampilkan cakupan; tombol Ajukan perubahan jabatan/cabang disembunyikan untuk HR cabang; demo punya `hrcabang@demo`.

## 2026-12-06 — HRIS inti tahap 1: cuti, izin, rekap kehadiran (migrasi 035, diterapkan ke produksi)
- 035: tabel `pengajuan_cuti`; fungsi `ajukan_cuti`, `putuskan_cuti`, `batalkan_cuti`, `sisa_cuti`, `rekap_kehadiran(bulan)`. Jatah cuti 12 hari kerja per tahun, hari kerja Senin-Sabtu. Sakit dan izin boleh dicatat sampai 7 hari ke belakang dan tidak memotong jatah; cuti tidak bisa tanggal lewat.
- Pemutus: atasan langsung, BM untuk semua orang di cabangnya, Owner untuk siapa pun. Pengaju tidak memutuskan sendiri. HR membaca dan merekap sesuai cakupan (pusat atau cabang), tidak memutuskan. HR pusat diputus Owner. Owner tidak mengajukan cuti.
- Rekap: hadir, cuti, sakit, izin, alpa (sampai hari ini, tanpa Minggu), jumlah absen perlu tinjau; dilihat Owner, HR, BM, supervisor sesuai cakupan; disalin sebagai CSV dari layar.
- Uji SQL (rollback, produksi): 495 skenario, 0 gagal (G15). Flutter: 213 tes lulus. Batas: pengajuan lintas tahun dihitung ke tahun mulai; belum ada kalender libur nasional, jam kerja, dan keterlambatan.
- App: menu akun "Cuti dan izin" (semua kecuali HR) dan "Rekap kehadiran" (Owner, BM, supervisor); menu HR bertambah Kehadiran dan Cuti.

## 2026-12-07 — HRIS tahap 2: libur nasional, jam masuk, terlambat (migrasi 036 = catatan produksi)
- Ditemukan: produksi SUDAH punya fitur ini sebelum masuk repo (diterapkan dari luar sesi ini, tidak ada di GitHub): tabel `hari_libur` (kosong), `atur_hari_libur`, `hapus_hari_libur`, `cabang.jam_masuk` (08:00) dan `toleransi_menit` (15), `atur_jam_kerja(p_cabang, p_jam_masuk, p_toleransi)`, `private.hari_kerja` melewati libur, `rekap_kehadiran` dengan kolom `terlambat`. Keputusan: ikuti versi produksi. Rancangan awal (`libur_nasional`, `tambah_libur`, BM mengatur jam) dibuang.
- `20261207000036_libur_jam_kerja.sql` kini salinan definisi produksi (aman dijalankan ulang, tidak perlu diterapkan). Aturan: libur dan jam kerja hanya Owner atau HR pusat; terlambat = absen masuk WIB lewat jam masuk + toleransi cabang pemilik profil; libur tidak dihitung hari kerja atau alpa. Kalender libur dimulai kosong.
- Uji SQL G16 (libur, jam kerja, terlambat) lulus: 517 skenario, 0 gagal, rollback di produksi.
- App: tombol "Hari libur" di Rekap kehadiran (semua boleh lihat, Owner dan HR pusat menambah/menghapus), kolom Terlambat di tabel, kartu, CSV. Tes Flutter lulus, analyze bersih.
- Belum: layar mengatur jam masuk cabang (produksi hanya mengizinkan Owner atau HR pusat, butuh pilihan cabang), demo belum menghitung libur di rekap. Perlu diselidiki: siapa atau sesi mana yang menerapkan perubahan produksi tanpa commit, kemungkinan ada pekerjaan lain yang belum di-push.

## 2026-12-07 — Sinkron GitHub, Flutter 3.50.2, catatan menjalankan tes
- Sinkron: `main` lokal di-fast-forward 25 commit dari `origin/main` (sampai HRIS tahap 1, migrasi 035), lalu dua commit HRIS tahap 2 ditambahkan dan di-push. Branch `claude/adoring-keller-olfp1f` di GitHub hanya berisi `docs/PROGRESS.md` lama, tidak dipakai.
- Flutter dinaikkan 3.50.1 ke 3.50.2 (`flutter upgrade`). `flutter pub get` mengubah `pubspec.lock` (`test_api` 0.7.15 ke 0.7.14); perubahan itu sengaja tidak di-commit.
- `/tmp` mesin pengembangan ini tmpfs 724 MB dan penuh saat `flutter test` mengompilasi semua tes, sehingga tes macet atau gagal dimuat ("No space left on device"). Jalankan dengan `TMPDIR=$HOME/.cache/flutter-tmp flutter test`. Hasil terakhir: 214 tes lulus, analyze bersih.
- Produksi punya perubahan yang pernah diterapkan tanpa commit (lihat entri HRIS tahap 2 di atas); sebelum menerapkan migrasi berikutnya, bandingkan dulu skema produksi dengan `supabase/migrations`.
- File yang berubah di working tree dan bukan dari pekerjaan ini (jangan di-commit tanpa dicek): `app/.metadata`, `app/analysis_options.yaml`, `app/devtools_options.yaml`, `app/linux/`.

## 2026-12-07 — Layar jam masuk cabang (tanpa migrasi)
- Tombol "Jam masuk" di Rekap kehadiran, hanya untuk Owner dan HR pusat (sama dengan aturan `atur_jam_kerja` di produksi). Dialog mendaftar cabang aktif dengan jam masuk dan toleransi; ubah lewat pemilih jam dan isian 0 sampai 120 menit. Setelah simpan, rekap dimuat ulang.
- Kode: `JamKerja` (`models/cuti.dart`), `jamKerja()` dan `aturJamKerja()` di repositori (Supabase membaca `cabang.jam_masuk`, `toleransi_menit`; demo menyimpan di memori), `jamKerjaProvider`.
- Tes: analyze bersih, 215 tes Flutter lulus (satu tes baru untuk hak akses dan batas toleransi). Belum dicoba di Supabase produksi atau dinilai di browser; demo belum menghitung libur di rekap.

## 2026-12-07 — Aturan tabel referensi dan rancangan jenis cuti (migrasi 037 ditulis, belum diuji dan belum diterapkan)
- `CLAUDE.md` baru di root repo memuat aturan skema: daftar nilai dan kebijakan jadi tabel referensi, pengecualian per orang disimpan jarang, saldo dihitung, HR punya fungsi `atur_*`. Status alur kerja dan peran akses tetap `check`/enum.
- `20261207000037_jenis_cuti.sql` (belum diterapkan, belum diuji): `jenis_cuti` (cuti, sakit, izin, melahirkan 78, menikah 3, duka 2 hari kerja), `jatah_cuti_khusus`, `saldo_cuti` per jenis, `ajukan_cuti` dan `rekap_kehadiran` membaca tabel, `atur_jenis_cuti` (Owner, HR pusat), `atur_jatah_karyawan` (Owner, HR sesuai cakupan, bukan diri sendiri). Menggantikan `profiles.jatah_cuti`, `atur_jatah_cuti`, `saldo_cuti` versi produksi yang ada di luar repo (data jatah yang bukan 12 dipindah jadi pengecualian).
- Tes SQL G17 (jenis, jatah khusus, hak HR, rekap, nonaktif) di `supabase/tests/60_skenario_operasional.sql`: 546 skenario, 0 gagal, dijalankan ke produksi bersama migrasi 037 dalam transaksi yang di-rollback (2026-12-07). Migrasi 037 BELUM diterapkan sungguhan. Putaran awal menemukan asumsi tes yang salah (tahun jatah, cabang u(9)), bukan cacat migrasi; G17 kini memakai tanggal tahun depan.
- App: `JenisCuti` kini data dari `jenis_cuti` (bukan enum); kartu sisa per jenis berjatah; formulir ajukan membaca jenis aktif dan batas mundur; Rekap kehadiran punya tombol "Jenis cuti" (Owner, HR pusat) dan ketuk nama karyawan untuk mengatur jatah khusus (Owner, HR). `saldoCuti`, `jenisCuti`, `aturJenisCuti`, `aturJatahKaryawan` di repositori (Supabase dan demo). 216 tes Flutter lulus, analyze bersih.
- Belum: SQL belum diuji dan migrasi belum diterapkan; angka jatah melahirkan 78, menikah 3, duka 2 masih usulan; rencana berikutnya migrasi 038 (alasan gagal kirim dan status kerja jadi tabel referensi).

## 2026-12-07 — Migrasi 037 diterapkan ke produksi, deploy web jenis cuti
- 037 diterapkan (setelah uji rollback 546 skenario, 0 gagal). Verifikasi produksi: `jenis_cuti` 6 baris (cuti 12, sakit dan izin tanpa jatah, melahirkan 78, menikah 3, duka 2), `jatah_cuti_khusus` kosong (semua jatah lama memang 12), kolom `profiles.jatah_cuti` dan fungsi `atur_jatah_cuti` sudah tidak ada, `saldo_cuti`, `sisa_cuti`, `atur_jenis_cuti`, `atur_jatah_karyawan` ada. Angka melahirkan, menikah, duka adalah usulan awal; pemilik menyerahkannya ke HR untuk diedit dari app.
- Deploy web versi `a969c5c3-df35-4392-830d-ff9fc6734d0a` (sebelumnya `99aa09cb-fb6c-4c2a-85b1-fafeffc1e853`), asal commit `58baa14` ditambah pembaruan catatan ini. Mode demo (data tiruan). Cara sama seperti deploy sebelumnya.
- Belum: jenis cuti dan jatah khusus belum dicoba lewat app yang tersambung ke Supabase produksi (web live memakai data demo); tampilan visual dialog belum dinilai di browser; migrasi 038 (alasan gagal kirim, status kerja) belum dikerjakan.

## 2026-12-07 — Migrasi 038: alasan gagal kirim dan status kerja jadi tabel referensi (diuji rollback, BELUM diterapkan)
- `20261207000038_alasan_gagal_status_kerja.sql`: tabel `alasan_gagal` (kode, nama, `dihitung`, aktif) menggantikan `check` dan tebakan `'kendala_internal'` di `catat_percobaan`; tabel `daftar_status_kerja` menggantikan `check` di `karyawan_hr` dan daftar di `periksa_nilai_hr`; `atur_alasan_gagal` (Owner), `atur_status_kerja` (Owner, HR pusat). `catat_percobaan`, `terapkan_pulang`, `periksa_nilai_hr` disalin dari definisi produksi lalu hanya daftar yang diganti. `percobaan_kirim.dihitung` tetap salinan per kejadian, jadi riwayat tidak berubah bila kebijakan diubah. Teks catatan gagal kirim memakai nama alasan huruf kecil ("Gagal kirim: toko tutup").
- Uji SQL G18 (19 skenario) ditambah; seluruh uji dijalankan bersama 038 ke produksi dalam transaksi rollback: 565 skenario, 0 gagal (G11 menguji ulang `catat_percobaan` lewat fungsi baru).
- App: `AlasanGagal` dan `StatusKerja` kini data (bukan enum); `catatPercobaan` menerima kode alasan; formulir gagal kirim dan isian HR membaca daftar dari tabel; menu akun: "Alasan gagal kirim" (Owner) dan "Status kerja" (Owner, HR pusat). 217 tes Flutter lulus, analyze bersih.
- Urutan rilis: terapkan 038 dulu, baru deploy app baru (app baru membaca tabel yang belum ada di produksi); app lama tetap jalan setelah 038.
- Belum: 038 belum diterapkan; web live belum memuat perubahan ini; `batasPercobaan` (3) dan `maksTolakPulang` (2) masih angka di kode Dart dan SQL (`percobaan_diizinkan`), kandidat tabel pengaturan berikutnya.

## 2026-12-07 — Migrasi 038 diterapkan; audit keamanan dan efisiensi database; 039 ditulis (belum diterapkan)
- 038 (alasan gagal kirim dan status kerja jadi tabel) diterapkan setelah uji rollback; produksi: `alasan_gagal` 5 baris, `daftar_status_kerja` 5 baris, dua FK baru, dua `check` lama hilang. Web live belum memuat perubahan app 038 (app baru perlu deploy; app lama tetap jalan).
- Audit baca-saja produksi: semua tabel `public` ber-RLS, tidak ada grant tabel ke `anon`, semua fungsi SECURITY DEFINER punya `search_path`, bucket `bukti-kirim` dan `foto-profil` privat dengan policy per berkas, view pelanggan memakai `security_invoker`.
- `20261207000039_indeks_policy_hak.sql` (BELUM diterapkan): 9 indeks untuk kolom FK yang dipakai join dan RLS; 16 policy memakai `(select auth.uid())` (isi aturan sama); fungsi trigger SECURITY DEFINER tidak lagi bisa dieksekusi anon, public, atau authenticated. Uji G19 ditambah; seluruh uji bersama 039 di produksi dalam rollback: 569 skenario, 0 gagal. Kolom audit (`created_by`, `oleh`) sengaja tanpa indeks.
- TEMUAN BELUM DIPERBAIKI: `email_dari_username(text)` bisa dipanggil tanpa login (anon). Siapa pun yang memegang kunci anon (ada di setiap build app) bisa menebak username dan mendapat email asli akunnya, juga mengetahui username mana yang ada dan aktif. Dua akun produksi memakai email asli (gmail), tiga memakai email sintetis `utomodeck.test`. Perlu keputusan pemilik sebelum diubah.
- Perlu dicek manual di dashboard Supabase: Settings > API > Exposed schemas harus hanya `public` (jangan `private`), karena fungsi pembantu di `private` dapat dieksekusi role `authenticated` untuk dipakai RLS.
- Belum: angka kebijakan yang masih di kode (`batasPercobaan` 3, `maksTolakPulang` 2, batas 31 hari pengajuan tanpa jatah).

## 2026-12-07 — 039 diterapkan; perbaikan login username (migrasi 040 diuji, BELUM diterapkan)
- 039 diterapkan ke produksi (persetujuan pemilik) dan terverifikasi: 0 policy `auth.uid()` mentah, 9 indeks ada, `anon` tak bisa mengeksekusi fungsi trigger, 56 policy.
- Pemilik memutuskan login tetap bisa memakai username atau email. `20261207000040_login_username_aman.sql`: `email_login(identitas, sandi)` menggantikan `email_dari_username`; email hanya dikembalikan bila sandi benar (diperiksa terhadap hash bcrypt di `auth.users`, akun harus aktif, tidak diblokir, email terkonfirmasi), sehingga email akun tidak bisa diintip dengan kunci anon. Karena pemeriksaan sandi terjadi di luar Supabase Auth, fungsi membatasi sendiri: 8 percobaan salah per username dalam 15 menit lalu selalu null (login lewat email tetap bisa, jadi tidak ada kunci total); waktu respons disamakan untuk akun yang tidak ada. Tabel `percobaan_login` tak terbaca anon maupun authenticated. Login dengan email tetap langsung ke Supabase Auth.
- Uji G20 (13 skenario) ditambah; seluruh uji bersama 040 di produksi dalam rollback: 582 skenario, 0 gagal. App: `login()` memakai `email_login`; 217 tes Flutter lulus, analyze bersih.
- Dampak saat 040 diterapkan: app Supabase yang sudah terpasang dengan versi lama kehilangan login username sampai diperbarui (login email tetap jalan). Web live memakai data demo, tidak terpengaruh. Batas: pembatasan per username, bukan per IP.
- Dashboard: Exposed schemas hanya `public` (dikonfirmasi pemilik).

## 2026-12-07 — Migrasi 040 diterapkan ke produksi (login username aman)
- 040 diterapkan (persetujuan pemilik) dan terverifikasi: `email_dari_username` sudah hilang, `email_login` ada (SECURITY DEFINER, bisa dipanggil anon), `percobaan_login` ber-RLS dan tak bisa dibaca anon maupun authenticated, tabel kosong.
- Belum dicoba end-to-end ke produksi dengan akun sungguhan (diuji lewat rollback: 582 skenario, 0 gagal). App Supabase terpasang versi lama kehilangan login username sampai diperbarui; login email tetap jalan. Web live (demo) tidak terpengaruh.
- Belum diperiksa: pengaturan Auth di dashboard (sign up, panjang minimum sandi, lupa sandi, konfirmasi email), sandi awal akun baru di Kelola user, MFA. Berkas `akun-trial.txt` dan `secreat` ada di `.gitignore` dan tidak pernah ter-commit.

## 2026-12-07 — Audit alur akun baru di Kelola user (hanya baca, belum ada perubahan)
- Alur: akun login (email dan sandi) dibuat manual di Supabase Authentication, lalu `tambah_profil(email, nama, username, peran, cabang)` menautkannya. Fungsi itu memeriksa peran dan cabang pemanggil (Owner semua; BM dan supervisor hanya cabangnya dan peran di bawahnya), mencari akun lewat email, dan gagal bila akun belum ada atau profil sudah ada. Menonaktifkan akun (`aktif = false`) langsung menutup akses data lewat RLS (`my_role()` mensyaratkan aktif); token lama tidak berguna untuk data.
- Celah: (1) tidak ada ganti sandi atau lupa sandi di app, jadi sandi awal buatan admin berlaku seterusnya; (2) akun nonaktif masih bisa login lewat email dan masuk ke cangkang app (datanya kosong karena RLS); login username sudah menolak akun nonaktif; (3) tidak ada jejak siapa membuat, menonaktifkan, atau mengubah peran, cabang, atau username akun; (4) pesan galat `tambah_profil` membuka apakah sebuah email sudah ada di Authentication (hanya terlihat oleh Owner, BM, supervisor); (5) username yang mirip peran (mis. "owner") tidak dilarang.
- Belum diperiksa: pengaturan Auth di dashboard (sign up, panjang minimum sandi, konfirmasi email, lupa sandi).

## 2026-12-07 — Keamanan akun A, B, C (migrasi 041 diuji rollback, BELUM diterapkan)
- A. Ganti sandi: `Profil saya > Ganti sandi` (sandi lama diperiksa ulang, baru minimal 12 karakter, harus beda). Akun baru dari `tambah_profil` mendapat penanda sandi sementara: hash sandi awal disimpan di tabel `sandi_sementara` (tertutup untuk semua role API), `harus_ganti_sandi()` memberi tahu app, dan `sandi_sudah_diganti()` hanya melepas penanda bila hash di `auth.users` memang sudah berubah. App menampilkan dialog ganti sandi yang tak bisa ditutup (hanya ganti atau keluar) setelah login. Akun yang sudah ada tidak diminta apa pun. Batas: penegakan ada di app; server membuktikan sandi berganti tetapi tidak menutup data sebelum diganti.
- B. Akun nonaktif ditolak di semua jalur login (`_loadProfile` mengakhiri sesi dan menampilkan "Akun dinonaktifkan"); login username sudah menolaknya sejak 040; sesi tersimpan yang nonaktif dianggap keluar.
- C. `log_akun` + trigger pada `profiles`: mencatat penambahan akun, perubahan nama, peran, cabang, username, status aktif (nilai lama dan baru, pelaku, waktu), dan sandi awal diganti. Dibaca Owner dan HR sesuai cakupan; tak bisa diubah lewat API. Menu akun "Riwayat akun" untuk Owner dan HR.
- Uji SQL G21 (24 skenario); seluruh uji bersama 041 di produksi dalam rollback: 605 skenario, 0 gagal. 219 tes Flutter lulus (satu tes baru untuk ganti sandi dan riwayat), analyze bersih.
- Urutan rilis: terapkan 041 dulu (app baru memanggil `harus_ganti_sandi` dan `sandi_sudah_diganti`), baru build dan deploy app.
- Belum: 041 belum diterapkan; ganti sandi belum dicoba dengan akun Supabase sungguhan; pengaturan Auth di dashboard (sign up, panjang minimum sandi, lupa sandi) belum diperiksa; tidak ada alur "lupa sandi" lewat email, jadi admin yang mengatur ulang sandi di dashboard dan akun itu tidak otomatis ditandai wajib ganti.

## 2026-12-07 — Migrasi 041 diterapkan, deploy web 2fd9e4e9
- 041 diterapkan (persetujuan pemilik) dan terverifikasi: `sandi_sementara` dan `log_akun` ada, trigger `profiles_log_akun` aktif, `authenticated` tak bisa membaca `sandi_sementara`, `anon` tak bisa membaca `log_akun` maupun memanggil `harus_ganti_sandi`; penanda dan log masih kosong (belum ada akun baru sejak itu).
- Web deploy `2fd9e4e9-f998-4561-a12d-0f2d29f57011` (sebelumnya `a969c5c3`), asal commit `9715b11`; `main.dart.js` live identik dengan build (SHA-256 sama) dan memuat Riwayat akun, Ganti sandi awal, Alasan gagal kirim, Jenis cuti baru. Mode demo (data tiruan): alur Supabase untuk ganti sandi dan jejak akun belum terlihat dari web.
- Belum dicoba dengan Supabase sungguhan: ganti sandi, dialog wajib ganti sandi untuk akun baru, riwayat akun, login username lewat `email_login`. Build app Android atau iOS dengan versi ini belum dibuat.

## 2026-12-07 — Penyegaran tampilan (arah B: bersih tapi berkarakter), audit 003 nomor 1, 2, 3, 4, 8
- Tema: latar halaman abu sangat muda dengan kartu putih berradius 16, kontrol radius 12, dialog dan lembar bawah radius 20, judul 22 tebal dengan jarak huruf rapat, tombol tinggi 48. Merah merek jadi aksen penanda aktif: pil nav dan rail merah muda dengan ikon merah, garis tab merah.
- Identitas: tanda logo U di app bar. Kartu omzet di Beranda manajemen jadi kartu gelap dengan angka putih 34 dan garis tren putih (parameter `utama` pada `KartuAngka`).
- Grafik omzet: bulan kosong sebelum pesanan pertama dibuang (sisa minimal enam bulan).
- Login mode uji: delapan tombol jadi kartu peran berikon di latar putih; teks "Masuk sebagai ..." tetap. Menu akun: ikon per item dan pemisah sebelum admin dan Keluar.
- Belum: font pilihan (butuh persetujuan berkas), batang progres dan baris nol di Retensi (nomor 6), tata letak lebar desktop, keadaan kosong, dan peran selain Owner belum dilihat di Chrome. 218 tes lulus, analyze bersih. Belum di-deploy.

## 2026-12-07 — Font Inter dan deploy web 450d6c5d
- Font Inter (Regular, SemiBold, Bold; sekitar 1,2 MB, lisensi OFL ikut di `app/assets/fonts/Inter-LICENSE.txt`) dipasang sebagai font seluruh app, diunduh dari rilis resmi rsms/inter v4.0 dengan persetujuan pemilik. Teks Inter lebih lebar dari Roboto; tes overflow lulus, dan Beranda Owner serta menu akun diperiksa di Chrome.
- Web deploy `450d6c5d-9a77-4ff2-9993-7bffae6eaaaa` (sebelumnya `2fd9e4e9`); `main.dart.js` live sama dengan build, font terlayani (200). Push ke GitHub dengan commit penyegaran.
- Belum dilihat di Chrome: HR, BM, Sales, Kurir, dialog baru, dan tampilan ponsel sungguhan dengan Inter.

## 2026-12-07 — Sisa audit 003: daftar berkartu, batang tenang, keadaan kosong berikon (belum di-deploy)
- Nomor 7: daftar Customer dan Pesanan jadi kartu putih berradius 16 di layar lebar (`KartuDaftar`); di ponsel tetap memenuhi lebar di atas latar putih, karena baris Customer tidak muat di 360 px bila diberi inset. Catatan: pembungkus `ColoredBox` merusak efek tinta ListTile, jadi dipakai `Material`.
- Nomor 6: `DiagramAlur` (Alur pesanan, Retensi customer) memakai lintasan abu muda di belakang batang; tahap bernilai nol hanya satu baris teks redup tanpa batang.
- Nomor 10: `StatusKosong` memakai ikon dalam lingkaran merek muda. Nomor 11: pita "Data uji coba" jadi kotak kuning lembut. Awalan [DUMMY] pada data demo dibiarkan.
- Belum: nomor 9 dan 12 (ikon nav diganti, tidak diubah karena ikon Material outline sudah cukup konsisten), chip filter Pesanan tetap bisa digulir. 218 tes lulus, analyze bersih; dicek di Chrome (Beranda, Customer, Pesanan). Belum di-deploy dan belum di-push.

## 2026-12-07 — Deploy web 1faf926e
- Web deploy `1faf926e-aaf5-4b4f-af69-129693b3886f` (sebelumnya `450d6c5d`) berisi sisa audit 003; `main.dart.js` live sama dengan build. Push ke GitHub bersama commit ini.

## 2026-12-07 — Kurir dan Inventory tanpa tab Customer; kurir membatasi customer dan WhatsApp per tujuan (migrasi 042 diuji rollback, belum diterapkan)
- App: Inventory dan Kurir tidak punya tab Customer (`UserRole.lihatCustomer`). Kurir melihat bagian "Customer yang baru diantar" di bawah daftar Pengiriman: customer dari tujuan yang selesai ia antar dalam N hari (N dari kebijakan `kurir_customer_hari`, bawaan 3). Setiap tujuan kurir punya tombol WhatsApp (pesan awal menyebut kode pesanan); tanpa nomor tombol mati.
- Migrasi 042 (diuji rollback di produksi: 626 skenario, 0 gagal, produksi tak berubah): tabel `kebijakan` (kode, nilai, minimum, maksimum, keterangan; baca semua yang login, tulis hanya lewat `atur_kebijakan` oleh Owner) dengan `kurir_customer_hari = 3`. Policy `customers_select` dan `pesanan_select` untuk kurir kini hanya tujuan aktif atau selesai dalam N hari, lewat fungsi `private.lihat_customer(c, pemegang, cid)` dan `private.lihat_pesanan_baris`. Sebelum ini kurir bisa membaca semua customer dan pesanan cabangnya lewat API. Riwayat pengiriman tetap terbaca; nama customer pada tujuan lama kosong.
- Belum: Inventory masih bisa membaca semua customer dan pesanan cabang di database (daftar pesanan gudang membawa nama customer lewat relasi, jadi perlu rancangan tersendiri); layar Owner untuk mengubah kebijakan; 042 belum diterapkan ke produksi (produksi belum punya akun kurir atau inventory). 218 tes lulus.

## 2026-12-07 — Demo multi-kantor dan filter per area untuk Owner dan RM (belum di-deploy)
- Seed demo (`DemoRepository(banyakCabang: true)`, dipakai app demo; tes lama tetap satu cabang): tiga kantor tambahan di provinsi berbeda: Cirebon (Jawa Barat), Malang (Jawa Timur), Sleman (DI Yogyakarta), masing-masing satu BM, dua sales, 24 customer, empat kecamatan, 10 pesanan terkirim dalam lima bulan, dengan skala omzet berbeda. Purbalingga diberi provinsi Jawa Tengah. `Cabang.provinsi` dan `WilayahStat.cabangId` ditambah (opsional; Supabase belum mengisinya).
- Filter kantor (`cabangFilterProvider`, chip "Semua kantor" dan satu chip per kantor) di Beranda, Customer, Pesanan, dan Analisa Wilayah, hanya untuk Owner dan RM saat ada lebih dari satu kantor; kembali ke semua kantor saat sesi berganti. Judul Beranda mengikuti kantor terpilih. Beranda Owner dan RM juga mendapat "Perbandingan provinsi" di bawah "Perbandingan cabang".
- Belum: tab Sales di Analisa tidak ikut filter (data sales tak membawa cabang); kartu pengajuan pulang Owner tidak ikut filter; filter belum berarti apa pun di mode Supabase sampai tabel cabang punya provinsi; HR dan peran cabang tetap melihat satu cabang. 222 tes lulus (4 baru), dicek di Chrome sebagai Owner (Beranda, Customer, Analisa, filter Malang).

## 2026-12-07 — Tab Kelola, tab Kebijakan HR, menu profil hanya urusan pribadi
- Menu profil (pojok kanan atas) kini hanya: Profil saya (info pribadi, ganti sandi), Cuti dan izin (kecuali HR, yang punya tabnya), Keluar. Belum ada pengaturan aplikasi, jadi tidak ditampilkan.
- Tab baru "Kelola" untuk Owner, BM, Supervisor, dikelompokkan per konteks: Produk dan harga, Tim dan akun, Karyawan dan kehadiran, Logistik (alasan gagal kirim, batas jawab pulang, kebijakan angka). Isi mengikuti peran.
- Tab baru "Kebijakan" untuk HR: Cuti dan kehadiran (jenis cuti dan jatah, jam masuk, hari libur), Karyawan (status kerja), Akun (riwayat). Tombol kebijakan di halaman Cuti dipindah ke sini.
- Dialog `DialogKebijakan` (Owner) untuk mengubah `kurir_customer_hari`; butuh migrasi 042.
- Bar bawah ponsel: lebih dari lima tujuan → empat tampil + "Lainnya".
- Belum: surat peringatan (fitur belum ada; perlu tabel dan alur sendiri), tab Karyawan HR masih daftar + permintaan ubah data. 222 tes lulus; belum dicek di Chrome.

## 2026-12-07 — Surat peringatan (migrasi 043 diuji rollback, belum diterapkan) dan migrasi 042 diterapkan
- Migrasi 042 (kurir hanya melihat customer yang ia antar, tabel `kebijakan`) diterapkan ke produksi setelah uji rollback; `kebijakan.kurir_customer_hari = 3`, policy `customers_select` dan `pesanan_select` terpasang.
- Migrasi 043 (diterapkan ke produksi 2026-12-07, diverifikasi: 3 jenis, 3 fungsi, 0 surat): tabel referensi `jenis_peringatan` (SP1 sampai SP3, masa berlaku 180 hari sebagai kolom), tabel kejadian `surat_peringatan`, fungsi `terbitkan_peringatan`, `batalkan_peringatan` (Owner dan HR sesuai cakupan, tidak untuk diri sendiri), `atur_jenis_peringatan` (Owner dan HR pusat). Status berlaku dihitung dari tanggal dan masa berlaku. Uji G23 (18 skenario); rollback di produksi: 645 skenario, 0 gagal.
- App: kartu "Surat peringatan" di detail karyawan (daftar, terbitkan, batalkan) untuk HR dan Owner; karyawan membaca suratnya sendiri lewat API (layar karyawan belum ada). Demo repository mengikuti. 223 tes lulus.
- Belum: layar untuk mengubah jenis peringatan (fungsinya ada), tampilan surat di Profil saya.

- Web demo di-deploy: versi 2ba5a5db (hash main.dart.js sama dengan build).

## 2026-12-07 — Layar jenis peringatan dan surat di Profil saya
- Kebijakan > Karyawan > "Jenis surat peringatan" (Owner dan HR pusat; Kelola > Karyawan untuk Owner lewat Kebijakan HR): tambah, ubah nama dan masa berlaku, nonaktifkan. Memakai `atur_jenis_peringatan`.
- Profil saya menampilkan surat peringatan milik karyawan sendiri (hanya baca, disembunyikan bila kosong).
- 224 tes lulus. Dicek di Chrome hanya sampai beranda HR (tab Kebijakan tampil); ekstensi Chrome terputus sebelum detail karyawan sempat dibuka. Belum di-deploy.
- Web demo di-deploy: versi 5724b60b (hash main.dart.js sama dengan build).

## 2026-12-07 — Libur nasional 2027 dan pengingat kalender kosong
- Migrasi 044 (diterapkan ke produksi, diuji rollback dan dijalankan ulang: 18 baris): 18 libur nasional 2027 menurut SKB 3 Menteri (15 September 2026). Sumber pemberitaan detik.com; belum dicocokkan dengan PDF resmi Kemenko PMK, jadi HR perlu memeriksa. Cuti bersama (8 hari, fakultatif untuk swasta) tidak dimasukkan; HR memutuskan lewat Kebijakan > Hari libur nasional.
- Beranda HR pusat dan Owner: kartu "Kalender libur <tahun> masih kosong" (tahun depan mulai November, selain itu tahun berjalan), ketuk untuk membuka daftar libur. 226 tes lulus. Belum di-deploy.
- Web demo di-deploy: versi a7e4edbb (hash main.dart.js sama dengan build).

## 2026-12-07 — Daftar tidak lagi sekadar list (Customer, Pesanan, Pengiriman, Stok, Karyawan, Cuti, Kelola)
- Komponen bersama di `komponen.dart`: `AvatarInisial`, `KartuBaris`, `DaftarKartu`, `StripAngka`. Tiap baris jadi kartu sendiri (tidak ada lagi kartu putih kosong memanjang), dengan strip angka kunci di atas daftar.
- Customer: customer, aktif, prospek, potensi per bulan; avatar berwarna menurut status. Pesanan: jumlah, nilai, menunggu; avatar menurut status. Pengiriman: pengiriman, berjalan, terkirim/tujuan; kartu dengan ikon kurir. Detail pengiriman: header kurir dan tiap tujuan berupa kartu bernomor berwarna menurut status. Stok: produk, kurang, habis; kartu per produk. Karyawan: kartu dengan bilah kelengkapan berwarna. Cuti: saldo per jenis dengan bilah. Kelola dan Kebijakan: ubin dua kolom di layar lebar.
- 226 tes lulus; satu tes kurir 320 px memakai tinggi layar 1800 karena kartu lebih tinggi. Dicek di Chrome: Owner (Customer, Pesanan, Pengiriman, Kelola), HR (Karyawan, detail, Kehadiran, Cuti, Kebijakan), BM (Beranda, Stok, Analisa, Kelola), Kurir (Beranda, Pesanan, Pengiriman, detail), Sales (Beranda, Customer, Pesanan). Belum dicek: Inventory, Supervisor, RM, Analisa tab Sales, detail pesanan dan detail customer. Belum di-deploy.
- Web demo di-deploy: versi 09f7656a (hash main.dart.js sama dengan build).

## 2026-12-07 — Ringkasan status akhir hari
- Migrasi 037 sampai 044 sudah diterapkan ke produksi. Tidak ada migrasi yang tertunda.
- Web demo terakhir di-deploy: versi 09f7656a, sama dengan `main` (commit 9e8ff3a). 226 tes lulus pada entri terakhir.
- Belum dicek di Chrome: Inventory, Supervisor, RM, Analisa tab Sales, detail pesanan, detail customer. Libur nasional 2027 perlu dicocokkan HR dengan PDF resmi.
- Belum ada layar karyawan untuk surat peringatan selain di Profil saya (hanya baca).
- Belum di-commit: `CLAUDE.md` (root), `app/pubspec.lock`, `.claude/`, `docs/KEPUTUSAN.md`, `tools/tanya_telegram.py` (setup tim agen). `docs/KEPUTUSAN.md` belum berisi keputusan; rekap pra-deploy masih kosong.

## 2026-12-07 — Audit efisiensi: bagian tanpa migrasi (B-001 sampai B-011)
- B-001: `README.md` dan `.claude/agents/qa-reviewer.md` memakai `flutter build web --release` (CanvasKit dari CDN), selaras dengan cara deploy.
- B-002: `app/web/index.html` (preconnect gstatic, indikator "Memuat..." berlogo) dan `app/web/flutter_bootstrap.js` baru (indikator dibuang setelah engine siap).
- B-003: `Pesanan.cabangId` (kolom `cabang_id` ditambah ke `_kolomPesanan`); `pesananProvider` menyaring langsung, tanpa mengunduh customer.
- B-004: `Repository.customers(cabangId:)` menyaring di server (`eq('cabang_id')`); `customersProvider` meneruskan filter kantor.
- B-005: `Repository.analisaWilayah(cabangId:)` mengirim `p_cabang` dari filter kantor (bukan hanya dari profil); `analisaProvider` meneruskannya.
- B-008: `absensiHariIni` memakai `.eq('tanggal', SupabaseRepository.tanggalWib())`; tes baru di `test/logic_test.dart`.
- B-009: pencarian customer ditunda 250 ms (`filter_bar.dart`). B-010: `cacheWidth` pada thumbnail bukti (`gagal_kirim.dart`).
- Dilewati: B-006 (menyentuh `profil_page.dart` dan `karyawan_page.dart`, berkas UI besar); B-007 (memang tidak diubah menurut audit); B-011 (audit: ukur dulu, dan `inFilter` mengubah cakupan data Owner).
- Hasil: `flutter analyze` bersih, 227 tes lulus, `flutter build web --release` sukses (bootstrap kustom ikut terbawa). Belum diuji: indikator muat di Chrome dengan throttling, filter kantor terhadap Supabase nyata (hanya demo), B-003/B-004/B-005 hanya terbukti lewat `multi_cabang_test` (demo). Belum di-deploy.

## 2026-12-08 — Migrasi 045 dan 046 (audit B-012, B-014): diuji rollback, BELUM diterapkan
- Skema produksi dibandingkan dulu: `cek_transisi_pesanan` dan policy `profiles_*_write` di produksi sama dengan repo (BM mengelola supervisor, inventory, miles, sales); 0 pesanan, jadi tidak ada data lama yang selisih.
- 045 `pesanan_total_cabang_terkunci` (B-012): trigger `cek_transisi_pesanan` selalu mengisi `total` dari jumlah item dan `cabang_id` dari customer; tulis langsung oleh sales tidak berefek. 046 `profil_tanpa_hapus_bm_supervisor` (B-014): policy `for all` BM dan supervisor dipecah jadi insert dan update (ekspresi sama); hapus profil hanya Owner. Jumlah profil yang terlihat per user produksi sama sebelum dan sesudah (4 user, 0 beda).
- Tes: grup G24 (7 skenario, pesanan) dan G25 (13 skenario, profil) di `supabase/tests/60_skenario_operasional.sql`. Dijalankan di produksi dalam transaksi rollback bersama 045+046: 666 skenario, 4 gagal, semuanya G17 (cuti menikah) dan sudah gagal juga tanpa 045/046 (tes bergantung tanggal hari kerja); tidak ada sisa data. Tes lokal 10 sampai 40 tidak dijalankan (tidak ada psql).
- B-013 (spatial_ref_sys) TIDAK dibuat migrasi: di produksi tabelnya milik `supabase_admin` dan grant tulis ke authenticated/anon dari `supabase_admin`; role `postgres` yang menjalankan migrasi bukan anggotanya, jadi REVOKE tidak berefek (terbukti di rollback). B-016 tidak dikerjakan: menyentuh aturan akses semua peran, data produksi kecil (400 customer, 0 pesanan) sehingga tak ada yang bisa diukur, dan pembungkusan fungsi tak bisa dibuktikan ekuivalen tanpa tes per peran; rekomendasi audit (ukur dulu) tetap berlaku.
- `tool/gabung_migrasi.sh` dan `supabase/semua_migrasi.sql` tidak ada di repo ini, jadi tidak dijalankan.

## 2026-12-08 — Paket 047 sampai 050, fase C dan D (belum diterapkan ke produksi)
- Migrasi baru, hanya diuji dalam satu transaksi ROLLBACK di produksi (045 sampai 050 + seluruh tes + G30/G31): 778 skenario, 4 gagal, semuanya G17 (cuti menikah, bergantung tanggal; dikenal). Tidak ada sisa data. 047 Inventory membaca pesanan gudang dan customer terkait saja; 048 pesanan diajukan terkunci dan `batalkan_pesanan` oleh pemilik hanya saat menunggu BM (K-013); 049 kolom `cabang.provinsi` (1 dari 1 cabang terisi otomatis); 050 trigger `cek_pesanan_ajukan` (insert harus draft, draft kosong tak bisa diajukan; celah dibuktikan G30).
- App: Batalkan dengan alasan, Provinsi kantor (Owner), DialogKebijakan dari keterangan dan min/max, peringatan SP berurutan, tab Sales dan kartu pengajuan pulang ikut filter kantor, data demo (Retensi, grafik BM, HR 5 karyawan + 1 SP, label cakupan, reset pencarian, ref.watch dialog cuti), perbaikan `siapKirimProvider` (tidak menghitung yang terkirim), form pesanan menangani produk nonaktif.
- qa-reviewer: LULUS. analyze 0 isu, 248 tes lulus, build web release sukses. Tes SQL lokal (`run_local.sh`) tidak dijalankan karena tidak ada Postgres lokal.
- Belum: G22 memakai `count < 14` (melemah, sebaiknya angka pasti); tes widget peringatan SP; pengecekan Chrome Inventory, Supervisor, RM, detail pesanan dan customer; RLS `profiles` untuk Owner/RM pada kueri cabang sales perlu dicek.

## 2026-12-08 — Verifikasi catatan Buku Panduan: tertahan (tanpa perubahan kode)
- Permintaan memeriksa panduan terhadap kode (menu per peran, A-025/A-012, rantai persetujuan 3 tingkat tanpa RM, isi Kelola Supervisor, revisi pesanan Ditolak, jatah cuti saat ditolak) tidak bisa dikerjakan: Bash ditolak izin untuk `pm` dan `flutter-dev`. Tidak ada berkas kode atau migrasi yang diubah, tidak ada tes dijalankan.
- Status tercatat migrasi 045 sampai 050: diuji rollback di produksi (778 skenario, 4 gagal G17 yang bergantung tanggal), belum diterapkan; lihat K-017 dan entri 2026-12-08 di atas. Perbandingan ulang dengan skema produksi tidak dilakukan (tidak menyentuh produksi).
- Lihat K-018 di docs/KEPUTUSAN.md.

## 2026-12-08 — K-005 A-025 dan A-012 diterapkan; temuan verifikasi panduan (belum commit)
- Temuan dari membaca kode dan SQL: `lihatStok` dan `bisaAbsen` belum memuat peran hasil K-005; tingkat 2 persetujuan macet untuk cabang tanpa RM tugasan (K-020, menunggu pemilik); pesanan Ditolak final, sales harus membuat pesanan baru; jatah cuti kembali saat ditolak (K-021); menu Kelola Supervisor hanya Rekap kehadiran dan Kelola user (peran Sales).
- Kode: Owner dan RM mendapat Stok baca-saja dengan `FilterCabang` (stokProvider memakai `cabangFilterProvider`; pesan "Pilih satu kantor" bila belum dipilih); `bisaAbsen` memuat Inventory dan Kurir. Migrasi baru `20261208000051_absensi_gudang.sql` (clock_in), tes tambahan di `supabase/tests/40_absensi.sql`. Belum diterapkan ke produksi.
- Diuji: `flutter analyze` bersih. TIDAK diuji: `flutter test` (perintah gabungan `cd` ditolak dan flutter test butuh cwd `app/`), tes SQL (tidak ada psql), tampilan Chrome. Belum ada tes Dart untuk `lihatStok`/`bisaAbsen`.
- Buku Panduan belum diperbarui; menunggu persetujuan pemilik setelah hasil ini.

## 2026-12-08 — Migrasi 052 dan 053 (surat jalan, bagian SQL) ditulis; BELUM dijalankan, BELUM diterapkan
- 052 `kebijakan_cabang`: kolom `kebijakan.per_cabang`, kode `ttd_layar_aktif` (1) dan `batas_materai_rupiah` (20000000), tabel `kebijakan_cabang` dan `kebijakan_log` (RLS, tulis hanya lewat fungsi), `private.nilai_kebijakan`, `atur_kebijakan` mencatat log, `atur_kebijakan_cabang` (Owner atau BM cabangnya).
- 053 `aturan_terima_pesanan`: `pesanan.aturan_terima`, `private.aturan_terima_hitung`, `aturan_ttd`, `konfirmasi_siap` mengunci sekali (`coalesce`), `cek_transisi_pesanan` dan `cek_pesanan_ajukan` menjaga kolom, isi awal pesanan siap-belum-terkirim.
- Keputusan pemilik dipakai: bukti terbaca seperti `percobaan_kirim`, BM mengatur cabangnya dengan log terbaca Owner, kunci lama dipertahankan saat siap ulang, pesanan siap-belum-terkirim ikut dikunci, tanpa prosedur hapus bukti. Migrasi 054 belum ditulis (dirilis bersama app).
- Tes: grup G32 dan G33 ditambah di `supabase/tests/60_skenario_operasional.sql`. TIDAK dijalankan (tidak ada psql/Postgres di mesin ini); belum ada bukti lulus. Tes Flutter tidak disentuh. `tool/gabung_migrasi.sh` tidak ada di proyek ini, jadi tidak dijalankan.
- Sebelum penerapan: bandingkan produksi dengan `supabase/migrations`, jalankan 60_skenario di produksi dalam transaksi rollback (pola K-017), dan laporkan jumlah baris isi awal 053.

## 2026-12-08 — Riwayat migrasi produksi disinkronkan; 052/053 lulus tes rollback di produksi
- Produksi (utomo-mobile) hanya mencatat migrasi 001-025 padahal skemanya sudah memuat 026-044 (perubahan lewat jalur lain). Tiap migrasi 026-044 dibuktikan dulu lewat objek penanda (tabel, fungsi, enum, kolom, data libur 2027), lalu ditandai `applied` dengan `supabase migration repair --remote --status applied`. Hanya baris `schema_migrations` yang berubah; skema dan data tidak tersentuh. Cara batal: `--status reverted` untuk versi yang sama.
- Hasil: 44 migrasi tercatat; 045-053 belum diterapkan (cek_transisi_pesanan produksi belum versi 045; 046 dan 047 juga belum ada). `supabase db push` sekarang hanya akan menerapkan 045-053.
- Tes SQL `60_skenario_operasional.sql` dijalankan di produksi dalam satu transaksi yang dibatalkan (045-053 lalu tes): 840 skenario, 0 gagal. Kegagalan awal berasal dari 046/047 yang belum terpasang, tes G33 yang memakai sales terhapus, dan dua tes yang rapuh (tanggal G17 jatuh di libur 2027, jumlah kebijakan di G22). Baris isi awal 053 di produksi: 0 (belum ada pesanan).
- Belum dilakukan: penerapan 045-053 ke produksi (menunggu persetujuan), migrasi 054, dan kode app untuk surat jalan.

## 2026-12-08 — Migrasi 045-053 diterapkan ke produksi (utomo-mobile)
- `supabase db push --remote` setelah dry-run: tepat 045 sampai 053 berurutan, tanpa seed dan roles, tanpa error. Riwayat produksi kini 53 dari 53.
- Diverifikasi (baca-saja): `pesanan.aturan_terima`, tabel `kebijakan_cabang` dan `kebijakan_log`, fungsi `aturan_ttd` dan `atur_kebijakan_cabang`, policy profil 046, fungsi inventory 047, `cabang.provinsi` 049. Kebijakan produksi: `batas_materai_rupiah=20000000`, `ttd_layar_aktif=1`, `kurir_customer_hari=3`. Pesanan 0, tidak ada data uji tersisa.
- Efek ke app lama: BM dan supervisor tidak bisa lagi menghapus profil (046); inventory hanya melihat customer dan pesanan gudangnya (047). Migrasi 054 (bukti terima, `terima_stop`) belum ditulis dan baru dirilis bersama app baru.
- Cara mundur: tidak ada rollback otomatis; lewat migrasi baru atau perbaikan per objek.

## 2026-12-08 — Migrasi 054 bukti terima: ditulis, BELUM diuji dan BELUM diterapkan
- Berkas: `supabase/migrations/20261208000054_bukti_terima.sql`, tes G34 dan G35 di `supabase/tests/60_skenario_operasional.sql`. Dasar: `docs/rancangan/RANCANGAN_052_surat_jalan.md` bagian 054.
- Isi: tabel `bukti_terima` (satu per tujuan, hak tulis dicabut, trigger menolak update/delete/truncate), `private.bukti_boleh_baca` diperluas, `terima_stop(...)` (kurir yang ditugaskan, aturan terkunci pesanan, berkas harus ada di `storage.objects`, lalu `selesaikan_stop`), trigger `pengiriman_stop_terkirim_berbukti` yang menolak Terkirim tanpa bukti sesuai `pesanan.aturan_terima` dari jalur mana pun. `aturan_terima` kosong ditolak juga (tanpa celah).
- Tes lama diubah: 9 pemanggilan `selesaikan_stop(true)` yang diharapkan berhasil (atau gagal karena "sudah selesai/diselesaikan") kini memakai helper `pg_temp.terkirim`: G5 (4 tempat plus 1 di percobaan ketiga), G6, G9, G22, G26. Yang diharapkan ERR sebelum trigger (G6 tujuan batal, G7, G11) dibiarkan.
- Belum teruji: tidak ada Postgres lokal di mesin ini, dan `00_stub_supabase.sql` tidak punya skema `storage`. Tes rollback di produksi menunggu persetujuan pemilik (menyisipkan `storage.objects` palsu di dalam transaksi). Jumlah skenario sebelum dan sesudah belum dibandingkan.
- 054 harus diterapkan bersama rilis app yang memakai `terima_stop`; app lama tidak bisa menutup Terkirim.

## 2026-12-08 — Surat jalan dan bukti terima: bagian app selesai (lokal, belum di-commit, 054 belum diterapkan)
- Data: model (`AturanTerima`, `MetodeTtd`, `BuktiTerima`, `Pesanan.aturanTerima`), `terimaStop` menggantikan `selesaikanStop` (Supabase dan demo), `buktiTerima`, `unduhBukti`, `aturanTtd`, `kebijakanCabang`, `aturKebijakanCabang`, provider baru.
- UI: `app/lib/ui/bukti_terima.dart` (kanvas tanda tangan, foto lembar basah), tombol Cetak surat jalan dan Cetak bukti terima di `pengiriman_page.dart`, `DialogTtdPenerima` dan sakelar di `DialogKebijakan` (`kelola_page.dart`).
- Tes: flutter-dev 261, lalu scenario-tester menambah `app/test/skenario/bukti_terima_ui_skenario_test.dart` (19 skenario; 3 gagal karena 2 bug demo: aturan tidak terisi di `buatPengiriman`, foto 0 byte sah). Kedua bug diperbaiki; setelah itu `flutter analyze` bersih dan `flutter test` 280 dari 280 lulus (laporan flutter-dev). Dua tes `app_test` lama diperbarui mengikuti K-019.
- Belum diuji: query Supabase baru, RPC `terima_stop` dari app terhadap database nyata, tombol cetak (`Printing.layoutPdf`), SQL 054 dan G34/G35 (belum dijalankan), tampilan di perangkat.
- Menunggu: persetujuan menerapkan 054 bersama rilis app, deploy web, commit. Hasil qa-reviewer dicatat terpisah bila tiba.
- qa-reviewer (bagian app): LULUS. `flutter analyze` bersih, `flutter test` 280 lulus, `flutter build web --release` berhasil (tanpa env.json). Temuan rendah: berkas yatim di bucket bila unggah sukses tetapi RPC gagal (diterima, bucket tanpa hapus). `kelola_page.dart` dan `bukti_terima.dart` hanya sebagian dibaca; kontras tidak dilihat di layar.

## 2026-12-08 — Deploy web demo (bukti terima dan surat jalan)
- Push `d39ea34` ke GitHub. Web demo di-deploy ke Cloudflare: versi `bd0ad4a7-820f-4497-9e6c-f77b0ee62f28`, sebelumnya live `09f7656a`. `main.dart.js` live identik dengan build (md5 sama, memuat "Cetak surat jalan"). Build tanpa `canvaskit` dan `.map`.
- Aturan `deny` untuk `wrangler deploy` dan `wrangler pages deploy` dihapus dari `.claude/settings.json` atas permintaan pemilik.
- Migrasi 054 belum diterapkan ke produksi; menunggu keputusan pemilik.

## 2026-12-08 — Perbaikan cetak bukti terima, seed tanda tangan, lembar tidak tertutup saat menggores
- Penyebab tombol Cetak bukti terima tidak bekerja: data contoh memakai 1 byte sebagai gambar tanda tangan, sehingga PDF gagal dibuat dan tombol diam. Seed kini memakai PNG tanda tangan yang sah. Tombol menampilkan pesan bila gambar tidak bisa dibuka.
- Seed baru: satu pesanan besar (di atas batas materai) bertanda tangan basah, satu pesanan kecil bertanda tangan layar, keduanya terkirim di pengiriman contoh. Tes `bukti_terima_seed_test.dart`.
- Lembar tanda tangan: `enableDrag: false`, jadi menggores ke bawah tidak menutup lembar.
- `flutter analyze` bersih, 281 tes lulus. Deploy web demo: versi `1bd58679-c46f-4072-9b92-4cf82e52ddae` (sebelumnya `bd0ad4a7`), `main.dart.js` live identik dengan build.

## 2026-12-09 — Migrasi 054 lulus tes rollback di produksi (belum diterapkan)
- Satu transaksi di produksi (utomo-mobile): 054 lalu `60_skenario_operasional.sql` (termasuk G34, G35 dan helper `terkirim`), diakhiri ROLLBACK. Hasil: 920 skenario, 0 gagal (sebelumnya 840 untuk 045-053; selisih 80 berasal dari G34 dan G35). Berkas `storage.objects` palsu hanya ada di dalam transaksi.
- Diperiksa sesudahnya (baca-saja): `bukti_terima` 0 tabel, fungsi `terima_stop` 0, pesanan 0, cabang dan user uji 0, berkas bucket `bukti-kirim` 0, riwayat migrasi tetap 53. Produksi tidak berubah.
- Cara menjalankan: `supabase db query --remote --yes -f <berkas>` (CLI 3.5.0 meminta `--yes` untuk SQL ke produksi; tanpa psql). Laporan keluar sebagai error 400 `LAPORAN: ...` karena sengaja memakai exception.
- Belum: penerapan 054 bersama rilis app (menunggu persetujuan pemilik). Tombol cetak asli dan RPC `terima_stop` dari app terhadap database nyata baru teruji setelah 054 terpasang.

## 2026-12-09 — Migrasi 054 diterapkan ke produksi (utomo-mobile)
- `supabase db push --remote --yes` setelah dry-run: hanya `20261208000054_bukti_terima.sql`, tanpa seed dan roles, tanpa error. Riwayat produksi kini 54 dari 54.
- Diverifikasi (baca-saja): tabel `bukti_terima` (0 baris), fungsi `terima_stop`, trigger `pengiriman_stop_terkirim_berbukti`. Pesanan 0.
- Efek: Terkirim hanya bisa lewat `terima_stop` atau jalur yang berbukti sesuai `aturan_terima`; app lama tidak bisa menutup Terkirim. Rilis app yang memakai `terima_stop` harus dipakai.
- Cara mundur: tidak ada rollback otomatis; lewat migrasi baru.
- Belum: RPC `terima_stop` dari app terhadap database nyata dan tombol cetak asli belum dicoba; commit catatan ini.

## 2026-12-09 — Uji terima_stop di Chrome (mode demo); seed pesanan besar di jalan; perbaikan lokasi menggantung
- Tes rollback di produksi dengan 054 terpasang: 920 skenario, 0 gagal, tanpa sisa data. Uji dari app dilakukan di mode demo (build web lokal, localhost), bukan di produksi: tidak ada akun kurir sungguhan.
- Seed demo: pesanan besar ketiga (`besarJalan`, Bondex 80 + Spandex 70, Rp 20,4 jt) ada di pengiriman D yang sedang berangkat, supaya jalur tanda tangan basah bisa dicoba. `logic_test` disesuaikan (Siap angkut 4, pilih pengiriman berangkat yang punya 3 tujuan).
- Chrome, Kurir: tujuan kecil (layar) diisi nama, digores, Simpan: Terkirim, tampil "Diterima ... tanda tangan layar" dan tombol Cetak bukti terima. Tujuan besar (materai): hanya Foto lembar, Simpan nonaktif tanpa foto. Tujuan dengan pengajuan pulang menunggu: Terkirim nonaktif.
- Bug ditemukan: `ambilLokasi()` di `_simpan` (bukti_terima.dart) tanpa batas waktu; izin lokasi Chrome berstatus `prompt` membuat dialog "Menyimpan..." menggantung. Diperbaiki dengan `.timeout(8 detik)` dan tes `lokasi tak pernah menjawab` (gagal tanpa perbaikan, lulus dengan perbaikan). Pemakai lain `ambilLokasi()` tanpa batas waktu: absensi_page, gagal_kirim, customer_detail (belum diubah).
- Belum teruji: unggah Foto lembar (pemilih berkas native tidak bisa dikendalikan dari otomasi), pratinjau cetak PDF, perangkat Android, RPC `terima_stop` dari app terhadap produksi.
- `flutter analyze` bersih; flutter test lulus. Belum di-commit, belum di-deploy.

## 2026-12-09 — Deploy web demo (seed pesanan besar di jalan, batas waktu lokasi)
- Commit `2867857`. Web demo di-deploy ke Cloudflare: versi `d5a3b2dc-38df-4e1f-bbbb-a71725c01a3a`, sebelumnya live `1bd58679` (sesuai catatan, tidak ada deploy tak tercatat). `main.dart.js` live identik dengan build (md5 sama). Build tanpa `canvaskit` dan `.map`.
- Belum di-push ke GitHub.

## 2026-12-09 — Omzet per cabang di Beranda RM dan Owner; panduan diperbarui; deploy web demo
- Beranda RM dan Owner: bagian "Omzet per cabang" (`_OmzetCabang` di `dashboard_manajemen.dart`) tepat di bawah grafik omzet bulanan. Satu `KartuAngka` per cabang: omzet terkirim bulan ini, persen vs periode sama bulan lalu, garis tren 6 bulan, diurut terbesar. Sentuh kartu menyaring Beranda ke cabang itu (`cabangFilterProvider`). Tidak tampil bila hanya satu cabang atau filter kantor aktif. Pengelompokan cabang dipakai bersama `_PerCabang` lewat `_pesananPerCabang`. "Perbandingan cabang" tetap ada.
- Tes: dua tes widget baru (Owner dan RM, demo multi-cabang). `flutter analyze` bersih, 284 tes lulus. Belum dilihat di Chrome.
- Panduan: `docs/PANDUAN_PENGGUNA.md` (RM, Owner, Kurir: bukti terima) dan artefak publik "Buku Panduan Utomo Mobile" (versi `1796787678-543f`: omzet per cabang, status bukti terima dan 054, catatan keakuratan).
- Deploy web demo: versi `8f19317f-35c8-4cfd-88b8-746e2d1ebd82`, sebelumnya `d5a3b2dc`. `main.dart.js` live identik dengan build (md5 `d959fb7d`); permintaan pertama sempat menerima salinan lama dari cache tepi.
- Permintaan berikut: audit dan perbaikan tampilan tablet dan PC (HP sudah baik) lewat agen `pm`.

## 2026-12-09 — Audit tampilan tablet dan PC
- Audit lewat Chrome gagal (jendela tidak bisa diubah ukurannya, tangkapan layar timeout). Gantinya: tes widget semua menu tiap peran di 768, 1024, 1280, 1920 px (tanpa overflow) dan render PNG Owner dengan font uji (kotak hitam, jadi lebar teks tidak representatif; tata letak terbaca).
- Diperbaiki: lembar bawah maks 640 px (`theme.dart`); tab Analisa tidak membentang selebar layar (`analisa_page.dart`).
- Tes baru: `app/test/responsif_menu_test.dart` (33 tes). Total 317 lulus, analyze bersih.
- Commit `af0b710`. Deploy web demo: versi `feb48309-a228-458a-961b-08b3f22d8260`, sebelumnya `8f19317f` (sesuai catatan). `main.dart.js` live identik dengan build (md5 `a1768117`). Build tanpa `canvaskit` dan `.map`; `wrangler deploy` kini butuh `--compatibility-date 2026-12-07`. Sebelum deploy: analyze bersih, 318 tes lulus. Belum di-push.

## 2026-12-12 — Tampilan dinamis dan interaktif (dari Company Mobile)
- Konsep yang sama dengan Company Mobile diterapkan di branch `tampilan-dinamis` (belum commit, belum merge, belum deploy): tema (transisi FadeForwards, InkSparkle, bayangan kartu tipis, radius 14, snackbar gelap), `Muncul`, `Sentuh`, `KartuHidup` menggantikan `Card` di halaman kerja, rangka muat berkedip, kartu angka utama bergradien, halaman muncul saat pindah menu, formulir login. Aturan di `docs/DESIGN.md`.
- `flutter analyze` bersih. Tes: 316 lulus, 2 gagal (`hr_test` "Sales mengajukan cuti dari menu akun" dan `logic_test` "supervisor demo tidak memutus cuti kurir"); keduanya juga gagal di `main` tanpa perubahan ini (dicek dengan stash), jadi sudah ada sebelumnya. Belum dilihat di browser.

## 2026-12-12 — Deploy tampilan dinamis
- Commit `2c16c76` digabung ke `main` (fast-forward) dan di-push; sebelum push `origin/main` sama dengan `main` lokal (`dbdab9e`), tidak ada bentrok. Branch `tampilan-dinamis` dipertahankan di lokal.
- Deploy web demo: versi `3826d369-037e-4004-af37-30ff23f4e6e5`, sebelumnya `feb48309` (sesuai catatan, tidak ada deploy tak tercatat). `main.dart.js` live identik dengan build (md5 `3b0e4c79`). Build tanpa `canvaskit` dan `.map`.
- Dua tes lama masih gagal (`hr_test` cuti dari menu akun, `logic_test` supervisor dan cuti kurir); sudah gagal sebelum perubahan ini.
