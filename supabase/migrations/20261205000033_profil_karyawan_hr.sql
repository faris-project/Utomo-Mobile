-- Profil karyawan dan peran HR.
-- Data dua jenis:
--   karyawan_profil: data diri yang dilengkapi karyawan sendiri (kontak, alamat, kontak darurat, foto).
--   karyawan_hr    : data kepegawaian dan identitas resmi. Nomor ID karyawan, nama lengkap, dan
--                    semua data HR lainnya paten: HR mengisi sekali, perubahan berikutnya lewat
--                    permintaan yang disetujui HR lalu Owner. Jabatan, cabang, dan nama tampilan
--                    di profiles ikut dikunci dengan cara yang sama.
-- HR memakai peran 'hr': satu orang untuk semua cabang, tanpa cabang, tanpa akses ke data
-- penjualan, stok, pesanan, atau customer (semua kebijakan lama menolak peran yang tidak dikenal).

alter table profiles drop constraint cabang_wajib_untuk_admin_sales;
alter table profiles add constraint cabang_wajib_untuk_admin_sales
  check (role in ('owner', 'manajemen', 'hr') or cabang_id is not null);

create table karyawan_hr (
  profile_id    uuid primary key references profiles (id) on delete cascade,
  nomor_id      text unique check (nomor_id is null or length(trim(nomor_id)) > 0),
  nama_lengkap  text check (nama_lengkap is null or length(trim(nama_lengkap)) > 0),
  jenis_kelamin text check (jenis_kelamin in ('L', 'P')),
  tanggal_lahir date,
  nik_ktp       text check (nik_ktp ~ '^[0-9]{16}$'),
  tanggal_masuk date,
  status_kerja  text check (status_kerja in ('tetap', 'kontrak', 'percobaan', 'magang', 'berhenti')),
  bank          text,
  rekening_no   text,
  rekening_nama text,
  npwp          text,
  bpjs_kesehatan text,
  bpjs_ketenagakerjaan text,
  updated_at    timestamptz not null default now()
);

create table karyawan_profil (
  profile_id      uuid primary key references profiles (id) on delete cascade,
  no_hp           text,
  whatsapp        text,
  email_pribadi   text,
  alamat          text,
  foto_path       text,
  darurat_nama    text,
  darurat_hubungan text,
  darurat_no      text,
  pendidikan      text,
  ukuran_seragam  text,
  updated_at      timestamptz not null default now()
);

create table permintaan_ubah_hr (
  id           uuid primary key default gen_random_uuid(),
  profile_id   uuid not null references profiles (id) on delete cascade,
  kolom        text not null,
  nilai_lama   text,
  nilai_baru   text not null,
  alasan       text not null check (length(trim(alasan)) > 0),
  status       text not null default 'menunggu_hr'
               check (status in ('menunggu_hr', 'menunggu_owner', 'disetujui', 'ditolak')),
  diajukan_oleh uuid not null references profiles (id),
  hr_oleh      uuid references profiles (id),
  hr_at        timestamptz,
  owner_oleh   uuid references profiles (id),
  owner_at     timestamptz,
  catatan      text,
  created_at   timestamptz not null default now()
);
create unique index permintaan_ubah_hr_aktif on permintaan_ubah_hr (profile_id, kolom)
  where status in ('menunggu_hr', 'menunggu_owner');
create index permintaan_ubah_hr_status_idx on permintaan_ubah_hr (status, created_at desc);

-- ---------------------------------------------------------------- akses baca
create function private.peran_hr() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and aktif and role = 'hr')
$$;
create function private.hr_atau_owner() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and aktif and role in ('hr', 'owner'))
$$;
grant execute on function private.peran_hr() to authenticated;
grant execute on function private.hr_atau_owner() to authenticated;

alter table karyawan_hr enable row level security;
alter table karyawan_profil enable row level security;
alter table permintaan_ubah_hr enable row level security;

create policy karyawan_hr_select on karyawan_hr for select to authenticated
  using (profile_id = auth.uid() or private.hr_atau_owner());
create policy karyawan_profil_select on karyawan_profil for select to authenticated
  using (profile_id = auth.uid() or private.hr_atau_owner());
create policy permintaan_ubah_hr_select on permintaan_ubah_hr for select to authenticated
  using (profile_id = auth.uid() or diajukan_oleh = auth.uid() or private.hr_atau_owner());
-- HR perlu melihat daftar semua karyawan.
create policy profiles_hr_select on profiles for select to authenticated
  using (private.peran_hr());

revoke all on karyawan_hr, karyawan_profil, permintaan_ubah_hr from anon;
revoke insert, update, delete on karyawan_hr, karyawan_profil, permintaan_ubah_hr from authenticated;
grant select on karyawan_hr, karyawan_profil, permintaan_ubah_hr to authenticated;

-- ---------------------------------------------------------------- kunci di profiles
-- Hanya permintaan dari app (peran authenticated atau anon) yang dikunci. Pengubahan lewat SQL
-- editor, service, dan fungsi security definer milik migrasi ini tidak.
create function private.kunci_data_hr() returns trigger
language plpgsql as $$
begin
  if current_user in ('authenticated', 'anon')
     and coalesce(current_setting('app.hr_sistem', true), '') <> '1'
     and (new.nama, new.role, new.cabang_id) is distinct from (old.nama, old.role, old.cabang_id) then
    raise exception 'Nama, jabatan, dan cabang hanya bisa diubah lewat permintaan yang disetujui HR dan Owner';
  end if;
  return new;
end $$;
create trigger profiles_kunci_data_hr before update on profiles
  for each row execute function private.kunci_data_hr();

-- ---------------------------------------------------------------- pembantu
-- Kolom data HR dan tipenya. 'jabatan' dan 'cabang_id' ada di profiles.
create function private.tipe_kolom_hr(p_kolom text) returns text
language sql immutable as $$
  select case p_kolom
    when 'tanggal_lahir' then 'date' when 'tanggal_masuk' then 'date'
    when 'nomor_id' then 'text' when 'nama_lengkap' then 'text' when 'jenis_kelamin' then 'text'
    when 'nik_ktp' then 'text' when 'status_kerja' then 'text' when 'bank' then 'text'
    when 'rekening_no' then 'text' when 'rekening_nama' then 'text' when 'npwp' then 'text'
    when 'bpjs_kesehatan' then 'text' when 'bpjs_ketenagakerjaan' then 'text'
    when 'jabatan' then 'jabatan' when 'cabang_id' then 'cabang'
  end
$$;

-- Nilai sekarang sebagai teks (kosong bila belum diisi).
create function private.nilai_hr(p_profile uuid, p_kolom text) returns text
language plpgsql stable security definer set search_path = public as $$
declare v text; t text := private.tipe_kolom_hr(p_kolom);
begin
  if t is null then raise exception 'Kolom % tidak dikenal', p_kolom; end if;
  if t = 'jabatan' then select role::text into v from profiles where id = p_profile;
  elsif t = 'cabang' then select cabang_id::text into v from profiles where id = p_profile;
  else execute format('select %I::text from karyawan_hr where profile_id = $1', p_kolom) into v using p_profile;
  end if;
  return v;
end $$;

-- Rapikan dan periksa nilai baru. Mengembalikan teks yang siap disimpan.
create function private.periksa_nilai_hr(p_kolom text, p_nilai text) returns text
language plpgsql stable set search_path = public as $$
declare v text := trim(coalesce(p_nilai, '')); t text := private.tipe_kolom_hr(p_kolom);
begin
  if t is null then raise exception 'Kolom % tidak dikenal', p_kolom; end if;
  if v = '' then raise exception 'Nilai baru wajib diisi'; end if;
  if length(v) > 200 then raise exception 'Nilai terlalu panjang'; end if;
  if t = 'date' then
    if v !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Tanggal harus berformat YYYY-MM-DD'; end if;
    begin perform v::date; exception when others then raise exception 'Tanggal harus berformat YYYY-MM-DD'; end;
  elsif t = 'jabatan' then
    begin perform v::user_role; exception when others then raise exception 'Jabatan tidak dikenal'; end;
  elsif t = 'cabang' then
    if not exists (select 1 from cabang where id::text = v) then raise exception 'Cabang tidak ditemukan'; end if;
  end if;
  if p_kolom = 'jenis_kelamin' and v not in ('L', 'P') then raise exception 'Jenis kelamin L atau P'; end if;
  if p_kolom = 'nik_ktp' and v !~ '^[0-9]{16}$' then raise exception 'NIK KTP harus 16 digit'; end if;
  if p_kolom = 'status_kerja' and v not in ('tetap', 'kontrak', 'percobaan', 'magang', 'berhenti') then
    raise exception 'Status kerja tidak dikenal';
  end if;
  return v;
end $$;

-- Tulis satu nilai ke tempatnya. Hanya dipanggil dari fungsi di bawah.
create function private.terapkan_nilai_hr(p_profile uuid, p_kolom text, p_nilai text) returns void
language plpgsql security definer set search_path = public as $$
declare t text := private.tipe_kolom_hr(p_kolom);
begin
  perform set_config('app.hr_sistem', '1', true);
  if t = 'jabatan' then
    begin
      update profiles set role = p_nilai::user_role where id = p_profile;
    exception when check_violation then
      raise exception 'Jabatan itu butuh cabang; ubah cabang dulu';
    end;
  elsif t = 'cabang' then
    begin
      update profiles set cabang_id = p_nilai::uuid where id = p_profile;
    exception when check_violation then
      raise exception 'Peran ini butuh cabang';
    end;
  else
    insert into karyawan_hr (profile_id) values (p_profile) on conflict do nothing;
    begin
      execute format('update karyawan_hr set %I = $1::%s, updated_at = now() where profile_id = $2', p_kolom, t)
        using p_nilai, p_profile;
    exception when unique_violation then
      raise exception 'Nomor ID karyawan sudah dipakai karyawan lain';
    end;
    if p_kolom = 'nama_lengkap' then update profiles set nama = p_nilai where id = p_profile; end if;
  end if;
  perform set_config('app.hr_sistem', '', true);
end $$;

-- ---------------------------------------------------------------- fungsi untuk app
-- HR (atau Owner) mengisi data HR yang masih kosong. Yang sudah terisi tidak bisa ditimpa.
create function isi_data_hr(p_profile uuid, p_data jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare k text; v text;
begin
  if not private.hr_atau_owner() then raise exception 'Hanya HR yang boleh mengisi data HR'; end if;
  if not exists (select 1 from profiles where id = p_profile) then raise exception 'Karyawan tidak ditemukan'; end if;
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

-- Karyawan mengajukan perubahan data HR miliknya; HR mengajukan untuk siapa pun.
create function ajukan_ubah_hr(p_profile uuid, p_kolom text, p_nilai text, p_alasan text) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  me profiles%rowtype;
  baru text;
  lama text;
  rid uuid;
begin
  select * into me from profiles where id = auth.uid() and aktif;
  if me.id is null then raise exception 'Akun tidak aktif'; end if;
  if not (me.id = p_profile or me.role = 'hr') then
    raise exception 'Hanya yang bersangkutan atau HR yang boleh mengajukan perubahan';
  end if;
  if me.role = 'owner' and me.id = p_profile then
    raise exception 'Minta HR mengajukan perubahan data Owner';
  end if;
  if not exists (select 1 from profiles where id = p_profile) then raise exception 'Karyawan tidak ditemukan'; end if;
  if coalesce(trim(p_alasan), '') = '' then raise exception 'Isi alasan perubahan'; end if;
  baru := private.periksa_nilai_hr(p_kolom, p_nilai);
  lama := private.nilai_hr(p_profile, p_kolom);
  if lama is not distinct from baru then raise exception 'Nilainya sama dengan yang sekarang'; end if;
  begin
    insert into permintaan_ubah_hr (profile_id, kolom, nilai_lama, nilai_baru, alasan, status, diajukan_oleh, hr_oleh, hr_at)
    values (p_profile, p_kolom, lama, baru, trim(p_alasan),
            case when me.role = 'hr' then 'menunggu_owner' else 'menunggu_hr' end, me.id,
            case when me.role = 'hr' then me.id end, case when me.role = 'hr' then now() end)
    returning id into rid;
  exception when unique_violation then
    raise exception 'Sudah ada permintaan perubahan % yang menunggu', p_kolom;
  end;
  return rid;
end $$;

-- Tahap 1: HR. Tahap 2: Owner. Pengaju tidak memutuskan permintaannya sendiri.
create function putuskan_ubah_hr(p_id uuid, p_setuju boolean, p_catatan text default null) returns void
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

-- Karyawan melengkapi data dirinya sendiri; nilai kosong menghapus isian.
create function simpan_profil_saya(p_data jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare k text; v text;
begin
  if not exists (select 1 from profiles where id = auth.uid() and aktif) then raise exception 'Akun tidak aktif'; end if;
  if jsonb_typeof(p_data) is distinct from 'object' then raise exception 'Isi data yang akan disimpan'; end if;
  insert into karyawan_profil (profile_id) values (auth.uid()) on conflict do nothing;
  for k, v in select key, nullif(trim(value #>> '{}'), '') from jsonb_each(p_data) loop
    if k not in ('no_hp', 'whatsapp', 'email_pribadi', 'alamat', 'foto_path', 'darurat_nama',
                 'darurat_hubungan', 'darurat_no', 'pendidikan', 'ukuran_seragam') then
      raise exception 'Kolom % tidak bisa diubah sendiri', k;
    end if;
    if length(coalesce(v, '')) > 300 then raise exception 'Isian % terlalu panjang', k; end if;
    if k = 'foto_path' and v is not null and v not like auth.uid()::text || '/%' then
      raise exception 'Foto harus diunggah ke folder sendiri';
    end if;
    execute format('update karyawan_profil set %I = $1, updated_at = now() where profile_id = $2', k)
      using v, auth.uid();
  end loop;
end $$;

-- HR menonaktifkan atau mengaktifkan akun (karyawan keluar atau kembali).
create function atur_akun_aktif(p_profile uuid, p_aktif boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not private.peran_hr() then raise exception 'Hanya HR yang boleh mengatur akun karyawan'; end if;
  if p_profile = auth.uid() then raise exception 'Tidak bisa mengubah akun sendiri'; end if;
  if exists (select 1 from profiles where id = p_profile and role = 'owner') then
    raise exception 'Akun Owner tidak diatur dari sini';
  end if;
  update profiles set aktif = coalesce(p_aktif, true) where id = p_profile;
  if not found then raise exception 'Karyawan tidak ditemukan'; end if;
end $$;

revoke all on function isi_data_hr(uuid, jsonb), ajukan_ubah_hr(uuid, text, text, text),
  putuskan_ubah_hr(uuid, boolean, text), simpan_profil_saya(jsonb), atur_akun_aktif(uuid, boolean)
  from public, anon;
grant execute on function isi_data_hr(uuid, jsonb), ajukan_ubah_hr(uuid, text, text, text),
  putuskan_ubah_hr(uuid, boolean, text), simpan_profil_saya(jsonb), atur_akun_aktif(uuid, boolean)
  to authenticated;
revoke all on function private.nilai_hr(uuid, text), private.terapkan_nilai_hr(uuid, text, text) from public, anon, authenticated;

-- ---------------------------------------------------------------- foto profil
insert into storage.buckets (id, name, public) values ('foto-profil', 'foto-profil', false)
  on conflict (id) do nothing;
create policy foto_profil_tulis on storage.objects for insert to authenticated
  with check (bucket_id = 'foto-profil' and (storage.foldername(name))[1] = auth.uid()::text);
create policy foto_profil_ganti on storage.objects for update to authenticated
  using (bucket_id = 'foto-profil' and (storage.foldername(name))[1] = auth.uid()::text);
create policy foto_profil_hapus on storage.objects for delete to authenticated
  using (bucket_id = 'foto-profil' and (storage.foldername(name))[1] = auth.uid()::text);
create policy foto_profil_baca on storage.objects for select to authenticated
  using (bucket_id = 'foto-profil'
         and ((storage.foldername(name))[1] = auth.uid()::text or private.hr_atau_owner()));
