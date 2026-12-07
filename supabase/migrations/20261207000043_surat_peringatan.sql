-- Surat peringatan karyawan. Jenis dan masa berlakunya tabel referensi (diatur Owner atau HR pusat);
-- surat adalah tabel kejadian yang hanya ditulis lewat fungsi. Status "masih berlaku" dihitung
-- dari tanggal + masa berlaku jenis, tidak disimpan.

create table jenis_peringatan (
  kode        text primary key check (kode ~ '^[a-z0-9_]{2,30}$'),
  nama        text not null check (length(trim(nama)) > 0),
  berlaku_hari int not null check (berlaku_hari between 1 and 3650),
  urutan      int not null default 0,
  aktif       boolean not null default true
);
insert into jenis_peringatan (kode, nama, berlaku_hari, urutan) values
  ('sp1', 'Surat Peringatan 1', 180, 1),
  ('sp2', 'Surat Peringatan 2', 180, 2),
  ('sp3', 'Surat Peringatan 3', 180, 3);

create table surat_peringatan (
  id             uuid primary key default gen_random_uuid(),
  profile_id     uuid not null references profiles (id),
  jenis          text not null references jenis_peringatan (kode),
  tanggal        date not null default current_date,
  alasan         text not null check (length(trim(alasan)) >= 10),
  diterbitkan_oleh uuid not null references profiles (id),
  dibuat_at      timestamptz not null default now(),
  dibatalkan_at  timestamptz,
  dibatalkan_oleh uuid references profiles (id),
  alasan_batal   text
);
create index surat_peringatan_profile on surat_peringatan (profile_id, tanggal desc);

alter table jenis_peringatan enable row level security;
alter table surat_peringatan enable row level security;
revoke all on jenis_peringatan, surat_peringatan from anon;
revoke insert, update, delete on jenis_peringatan, surat_peringatan from authenticated;
grant select on jenis_peringatan, surat_peringatan to authenticated;
create policy jenis_peringatan_select on jenis_peringatan for select to authenticated using (true);
create policy surat_peringatan_select on surat_peringatan for select to authenticated
  using (profile_id = (select auth.uid()) or private.owner_aktif() or private.hr_lihat_profil(profile_id));

create function private.bisa_terbitkan_peringatan(p_profile uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select p_profile <> auth.uid()
     and (private.owner_aktif() or private.hr_lihat_profil(p_profile))
$$;
grant execute on function private.bisa_terbitkan_peringatan(uuid) to authenticated;

create function terbitkan_peringatan(p_profile uuid, p_jenis text, p_alasan text, p_tanggal date default current_date)
returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  if not private.bisa_terbitkan_peringatan(p_profile) then
    raise exception 'Anda tidak berwenang menerbitkan peringatan untuk karyawan ini';
  end if;
  if not exists (select 1 from profiles where id = p_profile and aktif) then
    raise exception 'Karyawan tidak aktif';
  end if;
  if not exists (select 1 from jenis_peringatan where kode = p_jenis and aktif) then
    raise exception 'Pilih jenis peringatan dari daftar';
  end if;
  if coalesce(length(trim(p_alasan)), 0) < 10 then raise exception 'Alasan minimal 10 karakter'; end if;
  if p_tanggal is null or p_tanggal > current_date then raise exception 'Tanggal tidak boleh di masa depan'; end if;
  insert into surat_peringatan (profile_id, jenis, tanggal, alasan, diterbitkan_oleh)
    values (p_profile, p_jenis, p_tanggal, trim(p_alasan), auth.uid()) returning id into v;
  return v;
end $$;

create function batalkan_peringatan(p_id uuid, p_alasan text)
returns void language plpgsql security definer set search_path = public as $$
declare s surat_peringatan%rowtype;
begin
  select * into s from surat_peringatan where id = p_id for update;
  if not found then raise exception 'Surat tidak ditemukan'; end if;
  if not private.bisa_terbitkan_peringatan(s.profile_id) then
    raise exception 'Anda tidak berwenang membatalkan peringatan ini';
  end if;
  if s.dibatalkan_at is not null then raise exception 'Surat sudah dibatalkan'; end if;
  if coalesce(length(trim(p_alasan)), 0) < 5 then raise exception 'Isi alasan pembatalan'; end if;
  update surat_peringatan set dibatalkan_at = now(), dibatalkan_oleh = auth.uid(), alasan_batal = trim(p_alasan)
    where id = p_id;
end $$;

create function atur_jenis_peringatan(p_kode text, p_nama text, p_berlaku_hari int, p_aktif boolean default true)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not (private.owner_aktif() or private.hr_pusat()) then
    raise exception 'Hanya Owner atau HR pusat yang mengatur jenis peringatan';
  end if;
  if p_kode is null or p_kode !~ '^[a-z0-9_]{2,30}$' then raise exception 'Kode 2 sampai 30 huruf kecil atau angka'; end if;
  if coalesce(trim(p_nama), '') = '' then raise exception 'Isi nama jenis'; end if;
  if p_berlaku_hari is null or p_berlaku_hari not between 1 and 3650 then raise exception 'Masa berlaku 1 sampai 3650 hari'; end if;
  insert into jenis_peringatan (kode, nama, berlaku_hari, aktif, urutan)
    values (p_kode, trim(p_nama), p_berlaku_hari, coalesce(p_aktif, true), (select coalesce(max(urutan), 0) + 1 from jenis_peringatan))
  on conflict (kode) do update set nama = excluded.nama, berlaku_hari = excluded.berlaku_hari, aktif = excluded.aktif;
end $$;

revoke all on function terbitkan_peringatan(uuid, text, text, date), batalkan_peringatan(uuid, text),
  atur_jenis_peringatan(text, text, int, boolean) from public, anon;
grant execute on function terbitkan_peringatan(uuid, text, text, date), batalkan_peringatan(uuid, text),
  atur_jenis_peringatan(text, text, int, boolean) to authenticated;
