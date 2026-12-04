#!/usr/bin/env bash
# Menjalankan migrasi + seed + uji di Postgres lokal (butuh PostGIS).
# Pakai: PGHOST=... PGPORT=... PGUSER=postgres ./supabase/tests/run_local.sh
set -euo pipefail
cd "$(dirname "$0")/.."
DB="utomo_test_$$"
psql -d postgres -qc "create database $DB"
trap 'psql -d postgres -qc "drop database if exists $DB"' EXIT
export PGDATABASE=$DB
psql -v ON_ERROR_STOP=1 -q -f tests/00_stub_supabase.sql
for f in migrations/*.sql seed.sql; do psql -v ON_ERROR_STOP=1 -q -f "$f" >/dev/null; done
psql -v ON_ERROR_STOP=1 -q -f tests/10_rls_analisa.sql
psql -v ON_ERROR_STOP=1 -q -f tests/20_pesanan.sql
psql -v ON_ERROR_STOP=1 -q -f tests/30_stok.sql
psql -v ON_ERROR_STOP=1 -q -f tests/40_absensi.sql
