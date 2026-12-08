# Utomo Mobile

Aplikasi Sales Distribution Intelligence untuk Juragan Atap – Utomodeck:
peta customer, sebaran, penetrasi pasar, omzet per wilayah, potensi pasar, dan
monitoring sales. Multi-cabang; 1 perusahaan = 1 project Supabase.

**Stack:** Flutter (app + web) · Supabase (Postgres/PostGIS, Auth, RLS) · Cloudflare (hosting web, DNS)

## Struktur
- `app/` — aplikasi Flutter (Android, iOS, web). Mode demo bila tanpa konfigurasi Supabase.
- `supabase/migrations/` — skema, RLS, fungsi analisa (`analisa_wilayah`, `monitoring_sales`, `customer_perlu_kunjungan`, view `customers_peta`)
- `supabase/seed.sql` — data TIRUAN Purbalingga (`is_dummy = true`); titik pusat kecamatan hanya perkiraan kasar
- `supabase/tests/` — uji RLS dan analisa di Postgres lokal

## Uji lokal (butuh PostgreSQL + PostGIS)
```bash
PGHOST=<host/socket> PGPORT=5432 PGUSER=postgres ./supabase/tests/run_local.sh
```
`00_stub_supabase.sql` hanya untuk Postgres lokal, jangan dijalankan di project Supabase.

## Catatan keamanan
- Anon key di app tidak rahasia; keamanan ada di login + RLS.
- `service_role` key dan token Cloudflare tidak boleh masuk repo.

## Menjalankan app
```bash
cd app
flutter run -d chrome                       # mode DEMO (data tiruan, tanpa server)
flutter run -d chrome \
  --dart-define=SUPABASE_URL=https://<project>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<anon/publishable key>   # mode nyata
flutter test && flutter analyze
flutter build web --release                                # CanvasKit dari CDN gstatic; deploy menyalin build tanpa folder canvaskit
```
Catatan: `flutter_map` dipin `<8.3` karena `flutter_map_marker_cluster` 8.2.2 belum
kompatibel dengan versi di atasnya. Tile OpenStreetMap publik hanya untuk uji coba;
untuk produksi pakai penyedia tile yang sesuai kebijakan penggunaannya.
