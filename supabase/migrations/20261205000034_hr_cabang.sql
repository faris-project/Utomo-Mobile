-- HR cabang. Peran 'hr' yang punya cabang_id hanya mengelola karyawan cabangnya; tanpa cabang_id
-- adalah HR pusat yang mengelola semua cabang dan karyawan tanpa cabang (Owner, RM, HR pusat).
-- Menyetujui perubahan jabatan atau cabang hanya HR pusat, karena menembus batas cabang.
-- Kebijakan lama menganggap semua peran selain owner dan manajemen "milik cabangnya", jadi
-- HR cabang dikeluarkan dari cabang_visible supaya tidak ikut melihat stok dan harga cabang.

create or replace function private.cabang_visible(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles p
    where p.id = auth.uid() and p.aktif
      and (   (p.role = 'owner')
           or (p.role = 'manajemen'
               and exists (select 1 from rm_cabang r where r.rm_id = p.id and r.cabang_id = c))
           or (p.role not in ('owner', 'manajemen', 'hr') and p.cabang_id = c))
  )
$$;

create function private.owner_aktif() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and aktif and role = 'owner')
$$;
grant execute on function private.owner_aktif() to authenticated;

create function private.hr_pusat() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and aktif and role = 'hr' and cabang_id is null)
$$;

-- HR (pusat atau cabang) berwenang atas orang di cabang c. c kosong = Owner, RM, HR pusat.
create function private.hr_lingkup(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles me
    where me.id = auth.uid() and me.aktif and me.role = 'hr'
      and (me.cabang_id is null or (c is not null and me.cabang_id = c))
  )
$$;

create function private.hr_lihat_profil(p_profile uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles t where t.id = p_profile and private.hr_lingkup(t.cabang_id))
$$;
grant execute on function private.hr_pusat(), private.hr_lingkup(uuid), private.hr_lihat_profil(uuid) to authenticated;

-- ---------------------------------------------------------------- baca
drop policy profiles_hr_select on profiles;
create policy profiles_hr_select on profiles for select to authenticated
  using (private.hr_lingkup(cabang_id));

drop policy karyawan_hr_select on karyawan_hr;
create policy karyawan_hr_select on karyawan_hr for select to authenticated
  using (profile_id = auth.uid() or private.owner_aktif() or private.hr_lihat_profil(profile_id));
drop policy karyawan_profil_select on karyawan_profil;
create policy karyawan_profil_select on karyawan_profil for select to authenticated
  using (profile_id = auth.uid() or private.owner_aktif() or private.hr_lihat_profil(profile_id));
drop policy permintaan_ubah_hr_select on permintaan_ubah_hr;
create policy permintaan_ubah_hr_select on permintaan_ubah_hr for select to authenticated
  using (profile_id = auth.uid() or diajukan_oleh = auth.uid()
         or private.owner_aktif() or private.hr_lihat_profil(profile_id));

-- ---------------------------------------------------------------- fungsi
create or replace function isi_data_hr(p_profile uuid, p_data jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare k text; v text;
begin
  if not exists (select 1 from profiles where id = p_profile) then raise exception 'Karyawan tidak ditemukan'; end if;
  if not (private.owner_aktif() or private.hr_lihat_profil(p_profile)) then
    raise exception 'Hanya HR yang berwenang atas karyawan ini boleh mengisi data HR';
  end if;
  if jsonb_typeof(p_data) is distinct from 'object' then raise exception 'Isi data yang akan disimpan'; end if;
  for k, v in select key, value #>> '{}' from jsonb_each(p_data) loop
    if k in ('jabatan', 'cabang_id') or private.tipe_kolom_hr(k) is null then
      raise exception 'Kolom % tidak bisa diisi di sini', k;
    end if;
    if private.nilai_hr(p_profile, k) is not null then
      raise exception '% sudah terisi; ubah lewat permintaan perubahan', k;
    end if;
    perform private.terapkan_nilai_hr(p_profile, k, private.periksa_nilai_hr(k, v));
  end loop;
end $$;

create or replace function ajukan_ubah_hr(p_profile uuid, p_kolom text, p_nilai text, p_alasan text) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  me profiles%rowtype;
  baru text;
  lama text;
  rid uuid;
  lewati boolean;
begin
  select * into me from profiles where id = auth.uid() and aktif;
  if me.id is null then raise exception 'Akun tidak aktif'; end if;
  if not exists (select 1 from profiles where id = p_profile) then raise exception 'Karyawan tidak ditemukan'; end if;
  if not (me.id = p_profile or (me.role = 'hr' and private.hr_lihat_profil(p_profile))) then
    raise exception 'Hanya yang bersangkutan atau HR yang berwenang boleh mengajukan perubahan';
  end if;
  if me.role = 'owner' and me.id = p_profile then
    raise exception 'Minta HR mengajukan perubahan data Owner';
  end if;
  if me.role = 'hr' and me.cabang_id is not null and me.id <> p_profile and p_kolom in ('jabatan', 'cabang_id') then
    raise exception 'Perubahan jabatan atau cabang diajukan oleh HR pusat';
  end if;
  if coalesce(trim(p_alasan), '') = '' then raise exception 'Isi alasan perubahan'; end if;
  baru := private.periksa_nilai_hr(p_kolom, p_nilai);
  lama := private.nilai_hr(p_profile, p_kolom);
  if lama is not distinct from baru then raise exception 'Nilainya sama dengan yang sekarang'; end if;
  -- HR yang mengajukan dianggap sudah melewati tahap HR, kecuali HR cabang untuk jabatan atau cabang.
  lewati := me.role = 'hr' and (me.cabang_id is null or p_kolom not in ('jabatan', 'cabang_id'));
  begin
    insert into permintaan_ubah_hr (profile_id, kolom, nilai_lama, nilai_baru, alasan, status, diajukan_oleh, hr_oleh, hr_at)
    values (p_profile, p_kolom, lama, baru, trim(p_alasan),
            case when lewati then 'menunggu_owner' else 'menunggu_hr' end, me.id,
            case when lewati then me.id end, case when lewati then now() end)
    returning id into rid;
  exception when unique_violation then
    raise exception 'Sudah ada permintaan perubahan % yang menunggu', p_kolom;
  end;
  return rid;
end $$;

create or replace function putuskan_ubah_hr(p_id uuid, p_setuju boolean, p_catatan text default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  me profiles%rowtype;
  r permintaan_ubah_hr%rowtype;
begin
  select * into me from profiles where id = auth.uid() and aktif;
  select * into r from permintaan_ubah_hr where id = p_id for update;
  if me.id is null or r.id is null then raise exception 'Permintaan tidak ditemukan'; end if;
  if p_setuju is null then raise exception 'Pilih setuju atau tolak'; end if;
  if r.status not in ('menunggu_hr', 'menunggu_owner') then raise exception 'Permintaan ini sudah diputuskan'; end if;
  if r.diajukan_oleh = me.id then raise exception 'Pengaju tidak boleh memutuskan permintaannya sendiri'; end if;
  if not p_setuju and coalesce(trim(p_catatan), '') = '' then raise exception 'Isi alasan penolakan'; end if;

  if r.status = 'menunggu_hr' then
    if me.role <> 'hr' then raise exception 'Giliran HR memutuskan permintaan ini'; end if;
    if not private.hr_lihat_profil(r.profile_id) then raise exception 'Karyawan ini di luar cabang Anda'; end if;
    if me.cabang_id is not null and r.kolom in ('jabatan', 'cabang_id') then
      raise exception 'Perubahan jabatan atau cabang diputuskan HR pusat';
    end if;
    if p_setuju then
      update permintaan_ubah_hr set status = 'menunggu_owner', hr_oleh = me.id, hr_at = now() where id = r.id;
    else
      update permintaan_ubah_hr set status = 'ditolak', hr_oleh = me.id, hr_at = now(), catatan = trim(p_catatan) where id = r.id;
    end if;
    return;
  end if;

  if me.role <> 'owner' then raise exception 'Giliran Owner memutuskan permintaan ini'; end if;
  if not p_setuju then
    update permintaan_ubah_hr set status = 'ditolak', owner_oleh = me.id, owner_at = now(), catatan = trim(p_catatan) where id = r.id;
    return;
  end if;
  if private.nilai_hr(r.profile_id, r.kolom) is distinct from r.nilai_lama then
    raise exception 'Data sudah berubah sejak diajukan; ajukan ulang';
  end if;
  perform private.terapkan_nilai_hr(r.profile_id, r.kolom, r.nilai_baru);
  update permintaan_ubah_hr set status = 'disetujui', owner_oleh = me.id, owner_at = now(),
         catatan = nullif(trim(p_catatan), '') where id = r.id;
end $$;

create or replace function atur_akun_aktif(p_profile uuid, p_aktif boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not private.peran_hr() then raise exception 'Hanya HR yang boleh mengatur akun karyawan'; end if;
  if p_profile = auth.uid() then raise exception 'Tidak bisa mengubah akun sendiri'; end if;
  if exists (select 1 from profiles where id = p_profile and role = 'owner') then
    raise exception 'Akun Owner tidak diatur dari sini';
  end if;
  if not private.hr_lihat_profil(p_profile) then raise exception 'Karyawan ini di luar cabang Anda'; end if;
  if exists (select 1 from profiles where id = p_profile and role = 'hr') and not private.hr_pusat() then
    raise exception 'Akun HR hanya diatur HR pusat';
  end if;
  update profiles set aktif = coalesce(p_aktif, true) where id = p_profile;
  if not found then raise exception 'Karyawan tidak ditemukan'; end if;
end $$;

-- ---------------------------------------------------------------- foto profil
create function private.lihat_foto_profil(p_name text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare pid uuid := (string_to_array(p_name, '/'))[1]::uuid;
begin
  return pid = auth.uid() or private.owner_aktif() or private.hr_lihat_profil(pid);
exception when others then
  return false;
end $$;
grant execute on function private.lihat_foto_profil(text) to authenticated;

drop policy foto_profil_baca on storage.objects;
create policy foto_profil_baca on storage.objects for select to authenticated
  using (bucket_id = 'foto-profil' and private.lihat_foto_profil(name));
