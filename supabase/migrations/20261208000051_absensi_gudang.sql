-- K-005 A-012: Inventory dan Kurir (miles) memakai absensi harian. Hanya clock_in yang
-- membatasi peran; clock_out dan kebijakan baca absensi tidak bergantung pada peran.
-- Peran akses menentukan perilaku kode, jadi tetap daftar di fungsi (CLAUDE.md, aturan 5).
create or replace function clock_in(
  p_lat double precision, p_lng double precision, p_akurasi numeric,
  p_waktu_perangkat timestamptz, p_mock boolean
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  me profiles%rowtype;
  lok geography := st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography;
  hasil uuid;
begin
  select * into me from profiles where id = auth.uid() and aktif;
  if not found or me.role not in ('sales', 'supervisor', 'branch_manager', 'inventory', 'miles') then
    raise exception 'Peran Anda tidak memakai absensi';
  end if;
  if me.cabang_id is null then raise exception 'Akun belum punya cabang'; end if;
  insert into absensi (user_id, cabang_id, masuk_lokasi, masuk_akurasi, masuk_tanda)
  values (me.id, me.cabang_id, lok, p_akurasi,
          periksa_lokasi(me.id, lok, p_akurasi, p_waktu_perangkat, p_mock))
  returning id into hasil;
  return hasil;
exception when unique_violation then
  raise exception 'Anda sudah clock in hari ini';
end $$;
