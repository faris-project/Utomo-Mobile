-- Jenis cuti sebagai data (cuti, sakit, izin, melahirkan, menikah, duka) dan jatah per karyawan.
-- Jatah bawaan ada di jenis_cuti.jatah (kosong = tanpa jatah, mis. sakit dan izin). Kebijakan khusus
-- satu karyawan disimpan hanya bila berbeda dari bawaan (jatah_cuti_khusus); saldo tidak disimpan,
-- dihitung dari pengajuan_cuti. Yang mengatur: Owner dan HR pusat untuk jenis dan bawaan; Owner dan
-- HR sesuai cakupan untuk jatah khusus karyawan (tidak boleh untuk dirinya sendiri).
-- Menggantikan versi produksi yang dibuat di luar repo: profiles.jatah_cuti, atur_jatah_cuti, saldo_cuti.
-- shortcut: jatah berlaku per tahun kalender (tahun mulai pengajuan) untuk semua jenis, termasuk
-- menikah dan duka yang sebenarnya per kejadian; pecah per kejadian bila HR butuh.

create table jenis_cuti (
  kode        text primary key check (kode ~ '^[a-z_]{2,20}$'),
  nama        text not null check (length(trim(nama)) > 0),
  jatah       int check (jatah between 0 and 366),
  maks_mundur int not null default 0 check (maks_mundur between 0 and 60),
  urutan      int not null default 0,
  aktif       boolean not null default true
);

-- Jatah dalam hari kerja (Senin sampai Sabtu). Melahirkan 78 = tiga bulan; menikah 3 dan duka 2
-- mengikuti batas minimal UU Ketenagakerjaan. HR boleh menyesuaikan.
insert into jenis_cuti (kode, nama, jatah, maks_mundur, urutan) values
  ('cuti', 'Cuti tahunan', 12, 0, 1),
  ('sakit', 'Sakit', null, 7, 2),
  ('izin', 'Izin', null, 7, 3),
  ('melahirkan', 'Cuti melahirkan', 78, 0, 4),
  ('menikah', 'Cuti menikah', 3, 0, 5),
  ('duka', 'Cuti duka', 2, 7, 6);

create table jatah_cuti_khusus (
  profile_id uuid not null references profiles (id) on delete cascade,
  kode       text not null references jenis_cuti (kode),
  jatah      int not null check (jatah between 0 and 366),
  primary key (profile_id, kode)
);

-- Kolom ini dibuat di produksi di luar repo; di sini dipastikan ada supaya migrasi jalan di database baru.
alter table profiles add column if not exists jatah_cuti int not null default 12;

-- Jatah per karyawan dari produksi (kolom 12 bawaan) pindah jadi pengecualian bila bukan 12.
insert into jatah_cuti_khusus (profile_id, kode, jatah)
  select id, 'cuti', jatah_cuti from profiles where jatah_cuti is distinct from 12 and jatah_cuti is not null;

alter table pengajuan_cuti drop constraint pengajuan_cuti_jenis_check;
alter table pengajuan_cuti add constraint pengajuan_cuti_jenis_fkey foreign key (jenis) references jenis_cuti (kode);

drop function if exists atur_jatah_cuti(uuid, int);
drop function if exists sisa_cuti(uuid, int);
drop function if exists saldo_cuti(uuid, int);
alter table profiles drop column jatah_cuti;

alter table jenis_cuti enable row level security;
alter table jatah_cuti_khusus enable row level security;
revoke all on jenis_cuti, jatah_cuti_khusus from anon;
revoke insert, update, delete on jenis_cuti, jatah_cuti_khusus from authenticated;
grant select on jenis_cuti, jatah_cuti_khusus to authenticated;

create policy jenis_cuti_select on jenis_cuti for select to authenticated using (true);
create policy jatah_cuti_khusus_select on jatah_cuti_khusus for select to authenticated
  using (profile_id = auth.uid() or private.owner_aktif() or private.hr_lihat_profil(profile_id));

-- Jatah efektif: pengecualian karyawan bila ada, kalau tidak bawaan jenis. Kosong = tanpa jatah.
create function private.jatah_efektif(p_profile uuid, p_kode text) returns int
language sql stable security definer set search_path = public as $$
  select case when j.jatah is null then null else coalesce(k.jatah, j.jatah) end
  from jenis_cuti j left join jatah_cuti_khusus k on k.kode = j.kode and k.profile_id = p_profile
  where j.kode = p_kode
$$;

create function private.terpakai_cuti(p_profile uuid, p_kode text, p_tahun int) returns int
language sql stable security definer set search_path = public as $$
  select coalesce(sum(hari), 0)::int from pengajuan_cuti
   where profile_id = p_profile and jenis = p_kode and status in ('menunggu', 'disetujui')
     and extract(year from mulai) = p_tahun
$$;

-- Saldo semua jenis yang berjatah bagi satu orang.
create function saldo_cuti(p_profile uuid default null, p_tahun int default null)
returns table (kode text, nama text, jatah int, terpakai int, sisa int, khusus boolean)
language plpgsql stable security definer set search_path = public as $$
declare
  uid uuid := coalesce(p_profile, auth.uid());
  th int := coalesce(p_tahun, extract(year from (now() at time zone 'Asia/Jakarta'))::int);
begin
  if uid is distinct from auth.uid() and not (private.owner_aktif() or private.pemutus_cuti(uid) or private.hr_lihat_profil(uid)) then
    raise exception 'Tidak boleh melihat sisa cuti ini';
  end if;
  return query
  select j.kode, j.nama, private.jatah_efektif(uid, j.kode), private.terpakai_cuti(uid, j.kode, th),
         private.jatah_efektif(uid, j.kode) - private.terpakai_cuti(uid, j.kode, th),
         exists (select 1 from jatah_cuti_khusus k where k.profile_id = uid and k.kode = j.kode)
  from jenis_cuti j
  where j.aktif and j.jatah is not null
  order by j.urutan;
end $$;

-- Sisa satu jenis (bawaan 'cuti'); dipakai kartu sisa cuti.
create function sisa_cuti(p_profile uuid default null, p_tahun int default null, p_kode text default 'cuti')
returns int language sql stable security definer set search_path = public as $$
  select s.sisa from saldo_cuti(p_profile, p_tahun) s where s.kode = p_kode
$$;

create or replace function ajukan_cuti(p_jenis text, p_mulai date, p_selesai date, p_alasan text) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  me profiles%rowtype;
  jn jenis_cuti%rowtype;
  hr_ int;
  jatah_ int;
  hari_ini date := (now() at time zone 'Asia/Jakarta')::date;
  rid uuid;
begin
  select * into me from profiles where id = auth.uid() and aktif;
  if me.id is null then raise exception 'Akun tidak aktif'; end if;
  if me.role = 'owner' then raise exception 'Owner tidak mengajukan cuti'; end if;
  select * into jn from jenis_cuti where kode = p_jenis and aktif;
  if jn.kode is null then raise exception 'Jenis cuti tidak dikenal'; end if;
  if p_mulai is null or p_selesai is null or p_selesai < p_mulai then raise exception 'Periksa tanggal mulai dan selesai'; end if;
  jatah_ := private.jatah_efektif(me.id, jn.kode);
  -- jenis berjatah dibatasi jatahnya; jenis tanpa jatah paling lama 31 hari per pengajuan
  if jatah_ is null and p_selesai - p_mulai > 30 then raise exception 'Satu pengajuan paling lama 31 hari'; end if;
  if coalesce(trim(p_alasan), '') = '' then raise exception 'Isi alasan'; end if;
  if p_mulai < hari_ini - jn.maks_mundur then
    raise exception '%', case when jn.maks_mundur = 0 then jn.nama || ' tidak bisa diajukan untuk tanggal yang sudah lewat'
                              else jn.nama || ' hanya bisa dicatat sampai ' || jn.maks_mundur || ' hari ke belakang' end;
  end if;
  hr_ := private.hari_kerja(p_mulai, p_selesai);
  if hr_ = 0 then raise exception 'Rentang itu tidak berisi hari kerja'; end if;
  if exists (select 1 from pengajuan_cuti where profile_id = me.id and status in ('menunggu', 'disetujui')
              and mulai <= p_selesai and selesai >= p_mulai) then
    raise exception 'Tanggalnya bertabrakan dengan pengajuan lain';
  end if;
  if jatah_ is not null and jatah_ - private.terpakai_cuti(me.id, jn.kode, extract(year from p_mulai)::int) < hr_ then
    raise exception 'Sisa % tidak cukup (%)', lower(jn.nama),
      jatah_ - private.terpakai_cuti(me.id, jn.kode, extract(year from p_mulai)::int);
  end if;
  insert into pengajuan_cuti (profile_id, jenis, mulai, selesai, hari, alasan)
  values (me.id, jn.kode, p_mulai, p_selesai, hr_, trim(p_alasan)) returning id into rid;
  return rid;
end $$;

-- HR pusat dan Owner: tambah atau ubah jenis cuti dan jatah bawaannya (p_jatah kosong = tanpa jatah).
create function atur_jenis_cuti(p_kode text, p_nama text, p_jatah int, p_maks_mundur int, p_aktif boolean default true)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not (private.owner_aktif() or private.hr_pusat()) then
    raise exception 'Hanya Owner atau HR pusat yang mengatur jenis cuti';
  end if;
  if p_kode is null or p_kode !~ '^[a-z_]{2,20}$' then raise exception 'Kode jenis 2 sampai 20 huruf kecil'; end if;
  if coalesce(trim(p_nama), '') = '' then raise exception 'Isi nama jenis cuti'; end if;
  if p_jatah is not null and p_jatah not between 0 and 366 then raise exception 'Jatah 0 sampai 366 hari'; end if;
  if p_maks_mundur is null or p_maks_mundur not between 0 and 60 then raise exception 'Batas mundur 0 sampai 60 hari'; end if;
  insert into jenis_cuti (kode, nama, jatah, maks_mundur, aktif, urutan)
    values (p_kode, trim(p_nama), p_jatah, p_maks_mundur, coalesce(p_aktif, true),
            (select coalesce(max(urutan), 0) + 1 from jenis_cuti))
  on conflict (kode) do update
    set nama = excluded.nama, jatah = excluded.jatah, maks_mundur = excluded.maks_mundur, aktif = excluded.aktif;
  -- jenis yang tak lagi berjatah tidak boleh meninggalkan pengecualian
  if p_jatah is null then delete from jatah_cuti_khusus where kode = p_kode; end if;
end $$;

-- Kebijakan khusus satu karyawan; p_jatah kosong menghapus pengecualian (kembali ke bawaan).
create function atur_jatah_karyawan(p_profile uuid, p_kode text, p_jatah int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_profile = auth.uid() and not private.owner_aktif() then
    raise exception 'Jatah cuti sendiri tidak bisa diubah sendiri';
  end if;
  if not (private.owner_aktif() or private.hr_lihat_profil(p_profile)) then
    raise exception 'Hanya HR yang berwenang atas karyawan ini yang mengatur jatah cuti';
  end if;
  if not exists (select 1 from profiles where id = p_profile) then raise exception 'Karyawan tidak ditemukan'; end if;
  if not exists (select 1 from jenis_cuti where kode = p_kode and jatah is not null) then
    raise exception 'Jenis itu tidak berjatah';
  end if;
  if p_jatah is null then
    delete from jatah_cuti_khusus where profile_id = p_profile and kode = p_kode;
  else
    if p_jatah not between 0 and 366 then raise exception 'Jatah 0 sampai 366 hari'; end if;
    insert into jatah_cuti_khusus (profile_id, kode, jatah) values (p_profile, p_kode, p_jatah)
    on conflict (profile_id, kode) do update set jatah = excluded.jatah;
  end if;
end $$;

-- Rekap: kolom cuti = semua jenis disetujui selain sakit dan izin (cuti tahunan, melahirkan, menikah, duka, ...).
create or replace function rekap_kehadiran(p_bulan date) returns table (
  profile_id uuid, nama text, role user_role, cabang_nama text,
  hari_kerja int, hadir int, cuti int, sakit int, izin int, alpa int, perlu_tinjau int, terlambat int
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
      from pengajuan_cuti p where p.profile_id = t.id and p.jenis not in ('sakit', 'izin') and p.status = 'disetujui'
       and p.mulai <= akhir and p.selesai >= awal), 0),
    coalesce((select sum(private.hari_kerja(greatest(p.mulai, awal), least(p.selesai, akhir)))::int
      from pengajuan_cuti p where p.profile_id = t.id and p.jenis = 'sakit' and p.status = 'disetujui'
       and p.mulai <= akhir and p.selesai >= awal), 0),
    coalesce((select sum(private.hari_kerja(greatest(p.mulai, awal), least(p.selesai, akhir)))::int
      from pengajuan_cuti p where p.profile_id = t.id and p.jenis = 'izin' and p.status = 'disetujui'
       and p.mulai <= akhir and p.selesai >= awal), 0),
    (select count(*)::int from generate_series(greatest(awal, t.created_at::date), batas, interval '1 day') d
      where extract(dow from d) <> 0
        and not exists (select 1 from hari_libur h where h.tanggal = d::date)
        and not exists (select 1 from absensi a where a.user_id = t.id and a.tanggal = d::date)
        and not exists (select 1 from pengajuan_cuti p where p.profile_id = t.id and p.status = 'disetujui'
                         and d::date between p.mulai and p.selesai)),
    (select count(*)::int from absensi a where a.user_id = t.id and a.tanggal between awal and akhir
        and (cardinality(a.masuk_tanda) > 0 or cardinality(a.keluar_tanda) > 0)),
    (select count(*)::int from absensi a where a.user_id = t.id and a.tanggal between awal and akhir
        and c.id is not null
        and (a.masuk_at at time zone 'Asia/Jakarta')::time > c.jam_masuk + make_interval(mins => c.toleransi_menit))
  from profiles t left join cabang c on c.id = t.cabang_id
  where t.aktif and t.role <> 'owner'
    and (private.owner_aktif() or private.hr_lihat_profil(t.id) or private.lihat_tim(t.id))
  order by c.nama nulls first, t.nama;
end $$;

revoke all on function private.jatah_efektif(uuid, text), private.terpakai_cuti(uuid, text, int) from public, anon;
grant execute on function private.jatah_efektif(uuid, text), private.terpakai_cuti(uuid, text, int) to authenticated;
revoke all on function saldo_cuti(uuid, int), sisa_cuti(uuid, int, text), ajukan_cuti(text, date, date, text),
  atur_jenis_cuti(text, text, int, int, boolean), atur_jatah_karyawan(uuid, text, int) from public, anon;
grant execute on function saldo_cuti(uuid, int), sisa_cuti(uuid, int, text), ajukan_cuti(text, date, date, text),
  atur_jenis_cuti(text, text, int, int, boolean), atur_jatah_karyawan(uuid, text, int) to authenticated;
