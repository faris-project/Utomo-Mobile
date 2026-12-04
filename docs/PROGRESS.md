# Progress Proyek — Utomo Mobile

Diperbarui: 2026-12-04 · Branch: `claude/adoring-keller-olfp1f` · Repo: `faris-project/utomo-mobile`

Aplikasi **Sales Distribution Intelligence** untuk **Juragan Atap – Utomodeck** (distribusi atap:
C-Truss, Spandex, Bondex, reng, screw). Tahap sekarang: **uji coba di Purbalingga**.

---

## 1. Keputusan yang sudah disepakati

| Topik | Keputusan |
|---|---|
| Pendekatan | Build aplikasi sendiri (bukan Zoho/Qontak/Maptive/My Maps) |
| Framework | **Flutter** (Android, iOS, web dari satu codebase) |
| Backend | **Supabase** (Postgres + PostGIS, Auth, RLS). Fastify **tidak dipakai** |
| Hosting web & DNS | **Cloudflare** (Pages + DNS), akun terpisah dari Supabase |
| Model deployment | **1 perusahaan = 1 project Supabase** (1 database, 1 set key) |
| Multi-cabang | Cabang bisa ditambah dari dalam app; data dibatasi per cabang lewat RLS |
| Uji coba | Cabang Purbalingga (18 kecamatan) |
| Offline | Diinginkan (sales di area sinyal lemah) — **belum dibangun** |
| Integrasi SAP | Ditunda. SAP = program internal klien; dibahas nanti |
| Potensi wilayah | Klien punya datanya; app yang menghasilkan ringkasan/analisa |

**Catatan keamanan:** anon/publishable key ada di dalam app dan tidak rahasia. Keamanan
sebenarnya ada di login + RLS. `service_role` key dan token Cloudflare tidak boleh masuk repo.

## 2. Enam modul inti (cakupan)

1. **Peta customer** — toko bangunan, distributor, subdistributor, aplikator, kontraktor, proyek
2. **Sebaran customer** — wilayah ramai vs kosong
3. **Penetrasi pasar** — kecamatan tergarap vs belum
4. **Omzet per wilayah** — kontribusi penjualan terbesar
5. **Potensi pasar** — wilayah yang perlu tambah sales/subdistributor
6. **Monitoring sales** — siapa pegang customer, frekuensi kunjungan, hasil penjualan

## 3. Yang sudah dibangun

### Database (`supabase/`)
- `migrations/…01_schema.sql` — cabang, wilayah (kabupaten/kecamatan), cakupan cabang, profiles (role), customers (PostGIS), potensi_wilayah, penjualan, kunjungan. Trigger: kecamatan otomatis dari koordinat; check-in valid bila ≤ 100 m.
- `migrations/…02_rls.sql` — role **owner / manajemen / admin / sales**. Owner & manajemen lihat semua cabang (manajemen read-only); admin & sales terbatas ke cabangnya; hanya owner membuat cabang; anon tidak punya akses.
- `migrations/…03_analisa.sql` — `analisa_wilayah`, `monitoring_sales`, `customer_perlu_kunjungan`, view `customers_peta`.
- `migrations/…04_customers_lengkap.sql` — view customer lengkap (nama kecamatan + lat/lng) untuk app.
- `seed.sql` — **data tiruan** Purbalingga (400 customer, `is_dummy = true`, omzet 6 bulan).
- `tests/` — uji RLS + analisa + kontrak app–database; `run_local.sh` menjalankannya di Postgres lokal.

**Rumus analisa (tebakan awal, perlu disesuaikan dengan klien):**
- Penetrasi = customer aktif ÷ potensi target × 100%
- Status: tergarap ≥ 60%, berkembang ≥ 25%, selain itu belum tergarap
- Skor prioritas = 60% × (1 − penetrasi) + 40% × (potensi ÷ potensi tertinggi), skala 0–100

### Aplikasi Flutter (`app/`)
- **Peta** (flutter_map + OpenStreetMap, marker cluster), filter kategori/status/kecamatan
- **Customer**: daftar + pencarian, detail, form tambah (ambil GPS), check-in kunjungan
- **Dashboard analisa**: kartu ringkasan, prioritas ekspansi dengan kalimat insight otomatis, grafik omzet, tabel semua kecamatan
- **Monitoring sales**: kunjungan, kunjungan valid, customer sudah/belum dikunjungi, omzet
- **Role-aware menu**: sales hanya Peta + Customer; role lain juga Analisa + Sales
- Responsif: NavigationRail (lebar) / bottom navigation (sempit)
- Dua implementasi data di balik satu antarmuka `Repository`:
  - `DemoRepository` — data tiruan di memori (mode default)
  - `SupabaseRepository` — dipakai bila `SUPABASE_URL` + `SUPABASE_ANON_KEY` diberikan lewat `--dart-define`

## 4. Hasil pengujian

| Pengujian | Hasil |
|---|---|
| `flutter analyze` | Bersih |
| `flutter test` | 21 tes lulus (logika demo, parsing respons Supabase, filter, alur widget/role) |
| Uji SQL (`supabase/tests`) | Lulus: visibilitas per role, penulisan ditolak lintas cabang, sales tak bisa naikkan role, anon ditolak, check-in 100 m, analisa tak bocor lintas cabang, kontrak EWKT + view |
| Build web | Sukses; halaman dilihat langsung di browser headless |

**Bug yang ditemukan lewat pengujian dan sudah diperbaiki:**
- Trigger kecamatan menimpa `kecamatan_id` dengan NULL saat polygon belum ada.
- Tes "ditolak lintas cabang" awalnya bisa lulus karena alasan salah (hasil `NULL`); diperbaiki dan divalidasi dengan uji mutasi.
- `flutter_map` ≥ 8.3 tidak kompatibel dengan `flutter_map_marker_cluster` 8.2.2 → app tidak bisa dibuild; `flutter_map` dipin `>=8.2.2 <8.3.0`.
- Tombol Keluar melempar `CircularDependencyError`.

## 5. Yang belum terbukti / belum ada

**Belum terbukti**
- Belum pernah diuji terhadap **project Supabase asli**. SQL teruji di Postgres lokal (stub `auth`), app teruji di mode demo.
- Belum dicoba di **Android/iOS** (hanya web + tes). Izin lokasi di `AndroidManifest`/`Info.plist` belum diatur.
- Latar peta (tile OpenStreetMap) tidak terlihat di screenshot karena sandbox memblokirnya.
- `supabase_flutter` menandai `anonKey` deprecated; kode memakai `publishableKey`. Belum diuji apakah key anon lama diterima di parameter itu.
- Tampilan role **sales** hanya diuji lewat tes widget, belum dilihat visual.

**Belum dibangun**
- Peta wilayah berwarna (choropleth) — butuh GeoJSON batas kecamatan (sumber & lisensi belum dicek). Titik pusat kecamatan di seed hanya **perkiraan kasar**.
- Mode offline + sinkronisasi
- Layar tambah/kelola cabang, kelola user
- Import Excel (customer, penjualan, potensi wilayah)
- Notifikasi, laporan ekspor
- Integrasi SAP

**Catatan produksi**
- Tile OSM publik hanya untuk uji coba; produksi butuh penyedia tile sesuai kebijakan penggunaan.
- Bobot skor, ambang status, dan data demo adalah asumsi awal.

## 6. Cara menjalankan

```bash
git clone --branch claude/adoring-keller-olfp1f https://github.com/faris-project/utomo-mobile.git "/home/faris/Projects/Utomo Mobile"
cd "/home/faris/Projects/Utomo Mobile/app"
flutter pub get
flutter run -d chrome        # mode DEMO
flutter test && flutter analyze
```

Mode nyata:

```bash
flutter run -d chrome \
  --dart-define=SUPABASE_URL=https://<project>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<anon/publishable key>
```

Uji SQL lokal (butuh PostgreSQL + PostGIS):

```bash
PGHOST=<host/socket> PGPORT=5432 PGUSER=postgres ./supabase/tests/run_local.sh
```

## 7. Langkah berikutnya (usulan)

1. Buat project Supabase uji coba (mis. `utomodeck-purbalingga-trial`) di akun yang benar → jalankan 4 migrasi (+ seed) → buat user owner pertama + baris `profiles` → uji alur nyata dari app.
2. Konfirmasi akun Cloudflare yang benar sebelum menyentuhnya; deploy web ke Cloudflare Pages.
3. Cari GeoJSON batas kecamatan Purbalingga (cek lisensi) → peta choropleth.
4. Layar tambah cabang + kelola user; import Excel.
5. Offline + sinkronisasi.

## 8. Pertanyaan terbuka

- Akun Cloudflare mana yang dipakai (nama/ID) agar tidak salah akun?
- Bobot skor prioritas dan ambang penetrasi — sesuai klien?
- Sumber data potensi per kecamatan dari klien (format, cakupan)?
- Cakupan setelah Purbalingga: cabang mana saja, dan berapa user?
- Kapan integrasi SAP dibutuhkan, dan data apa yang perlu ditarik/dikirim?
