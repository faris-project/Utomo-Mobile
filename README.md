# Utomo Mobile

Aplikasi Sales Distribution Intelligence untuk Juragan Atap – Utomodeck:
peta customer, sebaran, penetrasi pasar, omzet per wilayah, potensi pasar, dan
monitoring sales. Multi-cabang; 1 perusahaan = 1 project Supabase.

**Stack:** Flutter (app + web) · Supabase (Postgres/PostGIS, Auth, RLS) · Cloudflare (hosting web, DNS)

## Struktur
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
