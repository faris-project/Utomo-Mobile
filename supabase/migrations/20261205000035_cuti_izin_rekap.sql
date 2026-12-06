-- HRIS inti, tahap 1: cuti, sakit, izin dan rekap kehadiran bulanan.
-- Yang memutuskan: atasan langsung (profiles.atasan_id), BM cabang untuk semua orang di cabangnya,
-- Owner untuk siapa pun kecuali dirinya. Pengaju tidak memutuskan sendiri. HR membaca dan merekap
-- (cakupan pusat atau cabang), tidak memutuskan, supaya pencatat dan pemberi izin tidak satu orang.
-- Jatah cuti 12 hari kerja per tahun kalender; hari kerja = Senin sampai Sabtu.
-- shortcut: pengajuan yang melewati pergantian tahun dihitung seluruhnya ke tahun mulai; pecah per tahun bila perlu.

create function private.hari_kerja(p_mulai date, p_selesai date) returns int
language sql immutable as $$
  select count(*)::int from generate_series(p_mulai, p_selesai, interval '1 day') d
  where extract(dow from d) <> 0
$$;

create table pengajuan_cuti (
  id          uuid primary key default gen_random_uuid(),
  profile_id  uuid not null references profiles (id),
  jenis       text not null check (jenis in ('cuti', 'sakit', 'izin')),
  mulai       date not null,
  selesai     date not null,
  hari        int not null check (hari > 0),
  alasan      text not null check (length(trim(alasan)) > 0),
  status      text not null default 'menunggu' check (status in ('menunggu', 'disetujui', 'ditolak', 'dibatalkan')),
  pemutus_id  uuid references profiles (id),
  diputus_at  timestamptz,
  catatan     text,
  created_at  timestamptz not null default now(),
  check (selesai >= mulai)
);
create index pengajuan_cuti_profile_idx on pengajuan_cuti (profile_id, mulai desc);
create index pengajuan_cuti_status_idx on pengajuan_cuti (status, mulai);

alter table pengajuan_cuti enable row level security;
revoke all on pengajuan_cuti from anon;
revoke insert, update, delete on pengajuan_cuti from authenticated;
grant select on pengajuan_cuti to authenticated;

-- Siapa boleh memutuskan pengajuan milik target.
create function private.pemutus_cuti(p_target uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles me, profiles t
    where me.id = auth.uid() and me.aktif and t.id = p_target and t.id <> me.id
      and (me.role = 'owner'
           or (me.role = 'branch_manager' and t.cabang_id = me.cabang_id and t.role <> 'owner')
           or t.atasan_id = me.id)
  )
$$;
grant execute on function private.pemutus_cuti(uuid) to authenticated;

create policy pengajuan_cuti_select on pengajuan_cuti for select to authenticated
  using (profile_id = auth.uid() or private.pemutus_cuti(profile_id)
         or private.owner_aktif() or private.hr_lihat_profil(profile_id));

create function sisa_cuti(p_profile uuid default null, p_tahun int default null) returns int
language plpgsql stable security definer set search_path = public as $$
declare
  uid uuid := coalesce(p_profile, auth.uid());
  th int := coalesce(p_tahun, extract(year from (now() at time zone 'Asia/Jakarta'))::int);
begin
  if uid is distinct from auth.uid() and not (private.owner_aktif() or private.pemutus_cuti(uid) or private.hr_lihat_profil(uid)) then
    raise exception 'Tidak boleh melihat sisa cuti ini';
  end if;
  return 12 - coalesce((
    select sum(hari) from pengajuan_cuti
     where profile_id = uid and jenis = 'cuti' and status in ('menunggu', 'disetujui')
       and extract(year from mulai) = th), 0)::int;
end $$;

create function ajukan_cuti(p_jenis text, p_mulai date, p_selesai date, p_alasan text) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  me profiles%rowtype;
  hr_ int;
  hari_ini date := (now() at time zone 'Asia/Jakarta')::date;
  rid uuid;
begin
  select * into me from profiles where id = auth.uid() and aktif;
  if me.id is null then raise exception 'Akun tidak aktif'; end if;
  if me.role = 'owner' then raise exception 'Owner tidak mengajukan cuti'; end if;
  if p_jenis not in ('cuti', 'sakit', 'izin') then raise exception 'Jenis harus cuti, sakit, atau izin'; end if;
  if p_mulai is null or p_selesai is null or p_selesai < p_mulai then raise exception 'Periksa tanggal mulai dan selesai'; end if;
  if p_selesai - p_mulai > 30 then raise exception 'Satu pengajuan paling lama 31 hari'; end if;
  if coalesce(trim(p_alasan), '') = '' then raise exception 'Isi alasan'; end if;
  if p_jenis = 'cuti' and p_mulai < hari_ini then raise exception 'Cuti tidak bisa diajukan untuk tanggal yang sudah lewat'; end if;
  if p_jenis <> 'cuti' and p_mulai < hari_ini - 7 then raise exception 'Sakit atau izin hanya bisa dicatat sampai 7 hari ke belakang'; end if;
  hr_ := private.hari_kerja(p_mulai, p_selesai);
  if hr_ = 0 then raise exception 'Rentang itu tidak berisi hari kerja'; end if;
  if exists (select 1 from pengajuan_cuti where profile_id = me.id and status in ('menunggu', 'disetujui')
              and mulai <= p_selesai and selesai >= p_mulai) then
    raise exception 'Tanggalnya bertabrakan dengan pengajuan lain';
  end if;
  if p_jenis = 'cuti' and sisa_cuti(me.id, extract(year from p_mulai)::int) < hr_ then
    raise exception 'Sisa cuti tidak cukup (%)', sisa_cuti(me.id, extract(year from p_mulai)::int);
  end if;
  insert into pengajuan_cuti (profile_id, jenis, mulai, selesai, hari, alasan)
  values (me.id, p_jenis, p_mulai, p_selesai, hr_, trim(p_alasan)) returning id into rid;
  return rid;
end $$;

create function putuskan_cuti(p_id uuid, p_setuju boolean, p_catatan text default null) returns void
language plpgsql security definer set search_path = public as $$
declare r pengajuan_cuti%rowtype;
begin
  select * into r from pengajuan_cuti where id = p_id for update;
  if r.id is null then raise exception 'Pengajuan tidak ditemukan'; end if;
  if p_setuju is null then raise exception 'Pilih setuju atau tolak'; end if;
  if r.status <> 'menunggu' then raise exception 'Pengajuan ini sudah diputuskan'; end if;
  if not private.pemutus_cuti(r.profile_id) then raise exception 'Anda bukan pemutus pengajuan ini'; end if;
  if not p_setuju and coalesce(trim(p_catatan), '') = '' then raise exception 'Isi alasan penolakan'; end if;
  update pengajuan_cuti
     set status = case when p_setuju then 'disetujui' else 'ditolak' end,
         pemutus_id = auth.uid(), diputus_at = now(), catatan = nullif(trim(p_catatan), '')
   where id = r.id;
end $$;

-- Pengaju membatalkan yang masih menunggu, atau yang disetujui tapi belum dimulai.
create function batalkan_cuti(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r pengajuan_cuti%rowtype;
begin
  select * into r from pengajuan_cuti where id = p_id for update;
  if r.id is null or r.profile_id <> auth.uid() then raise exception 'Pengajuan tidak ditemukan'; end if;
  if r.status not in ('menunggu', 'disetujui') then raise exception 'Pengajuan ini sudah selesai diproses'; end if;
  if r.status = 'disetujui' and r.mulai <= (now() at time zone 'Asia/Jakarta')::date then
    raise exception 'Yang sudah dimulai tidak bisa dibatalkan; hubungi atasan';
  end if;
  update pengajuan_cuti set status = 'dibatalkan', diputus_at = now() where id = r.id;
end $$;

-- Rekap kehadiran satu bulan untuk orang-orang dalam cakupan pemanggil (Owner semua, HR sesuai
-- cakupan, BM cabangnya, supervisor timnya). Alpa dihitung sampai hari ini, hari Minggu tidak dihitung.
create function rekap_kehadiran(p_bulan date) returns table (
  profile_id uuid, nama text, role user_role, cabang_nama text,
  hari_kerja int, hadir int, cuti int, sakit int, izin int, alpa int, perlu_tinjau int
)
language plpgsql stable security definer set search_path = public as $$
declare
  awal date := date_trunc('month', p_bulan)::date;
  akhir date := (date_trunc('month', p_bulan) + interval '1 month - 1 day')::date;
  batas date := least(akhir, (now() at time zone 'Asia/Jakarta')::date);
begin
  if p_bulan is null then raise exception 'Pilih bulan'; end if;
  if private.my_role() is null or private.my_role() in ('sales', 'inventory', 'miles', 'manajemen') then
    raise exception 'Tidak boleh melihat rekap kehadiran';
  end if;
  return query
  select t.id, t.nama, t.role, c.nama,
    private.hari_kerja(greatest(awal, t.created_at::date), akhir),
    (select count(*)::int from absensi a where a.user_id = t.id and a.tanggal between awal and akhir),
    coalesce((select sum(private.hari_kerja(greatest(p.mulai, awal), least(p.selesai, akhir)))::int
      from pengajuan_cuti p where p.profile_id = t.id and p.jenis = 'cuti' and p.status = 'disetujui'
       and p.mulai <= akhir and p.selesai >= awal), 0),
    coalesce((select sum(private.hari_kerja(greatest(p.mulai, awal), least(p.selesai, akhir)))::int
      from pengajuan_cuti p where p.profile_id = t.id and p.jenis = 'sakit' and p.status = 'disetujui'
       and p.mulai <= akhir and p.selesai >= awal), 0),
    coalesce((select sum(private.hari_kerja(greatest(p.mulai, awal), least(p.selesai, akhir)))::int
      from pengajuan_cuti p where p.profile_id = t.id and p.jenis = 'izin' and p.status = 'disetujui'
       and p.mulai <= akhir and p.selesai >= awal), 0),
    (select count(*)::int from generate_series(greatest(awal, t.created_at::date), batas, interval '1 day') d
      where extract(dow from d) <> 0
        and not exists (select 1 from absensi a where a.user_id = t.id and a.tanggal = d::date)
        and not exists (select 1 from pengajuan_cuti p where p.profile_id = t.id and p.status = 'disetujui'
                         and d::date between p.mulai and p.selesai)),
    (select count(*)::int from absensi a where a.user_id = t.id and a.tanggal between awal and akhir
        and (cardinality(a.masuk_tanda) > 0 or cardinality(a.keluar_tanda) > 0))
  from profiles t left join cabang c on c.id = t.cabang_id
  where t.aktif and t.role <> 'owner'
    and (private.owner_aktif() or private.hr_lihat_profil(t.id) or private.lihat_tim(t.id))
  order by c.nama nulls first, t.nama;
end $$;

revoke all on function sisa_cuti(uuid, int), ajukan_cuti(text, date, date, text), putuskan_cuti(uuid, boolean, text),
  batalkan_cuti(uuid), rekap_kehadiran(date) from public, anon;
grant execute on function sisa_cuti(uuid, int), ajukan_cuti(text, date, date, text), putuskan_cuti(uuid, boolean, text),
  batalkan_cuti(uuid), rekap_kehadiran(date) to authenticated;
