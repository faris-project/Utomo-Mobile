-- Hak dasar untuk role authenticated. Supabase baru tidak lagi memberi hak ini
-- otomatis pada tabel buatan SQL; tanpa ini login gagal dengan error 42501.
-- Batas data per role/cabang tetap dijaga RLS (migrasi 2), bukan oleh grant ini.

grant usage on schema public to authenticated;

grant select, insert, update, delete on all tables in schema public to authenticated;

alter default privileges in schema public
  grant select, insert, update, delete on tables to authenticated;
