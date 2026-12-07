-- HRIS tahap 2: kalender libur, jam masuk per cabang, hitungan terlambat di rekap.
-- Catatan: bagian ini sudah ada di produksi sebelum masuk repo (diterapkan dari luar sesi ini);
-- berkas ini disalin dari definisi produksi supaya repo dan database sama. Aman dijalankan ulang.
-- Libur tidak dihitung sebagai hari kerja (jatah cuti, alpa). Terlambat = absen masuk (WIB) lewat
-- jam_masuk + toleransi cabang pemilik profil. Kalender libur dikelola Owner atau HR pusat dan
-- sengaja dimulai kosong (tanggal libur bergeser tiap tahun, diisi dari app).

create table if not exists hari_libur (
  tanggal    date primary key,
  nama       text not null check (length(btrim(nama)) > 0),
  dibuat_oleh uuid not null default auth.uid() references profiles (id),
  created_at timestamptz not null default now()
);
alter table hari_libur enable row level security;
drop policy if exists hari_libur_select on hari_libur;
create policy hari_libur_select on hari_libur for select to authenticated using (true);
grant select on hari_libur to authenticated;
revoke all on hari_libur from anon;

alter table cabang
  add column if not exists jam_masuk time not null default '08:00',
  add column if not exists toleransi_menit int not null default 15 check (toleransi_menit between 0 and 120);

create or replace function private.hari_kerja(p_mulai date, p_selesai date) returns int
language sql stable as $$
  select count(*)::int from generate_series(p_mulai, p_selesai, interval '1 day') d
  where extract(dow from d) <> 0 and not exists (select 1 from hari_libur h where h.tanggal = d::date)
$$;

create or replace function atur_hari_libur(p_tanggal date, p_nama text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not (private.owner_aktif() or private.hr_pusat()) then
    raise exception 'Hanya Owner atau HR pusat yang mengatur hari libur';
  end if;
  if p_tanggal is null then raise exception 'Pilih tanggal'; end if;
  if coalesce(trim(p_nama), '') = '' then raise exception 'Isi nama hari libur'; end if;
  if exists (select 1 from hari_libur where tanggal = p_tanggal) then
    raise exception 'Tanggal itu sudah ada di kalender libur';
  end if;
  insert into hari_libur (tanggal, nama) values (p_tanggal, trim(p_nama));
end $$;

create or replace function hapus_hari_libur(p_tanggal date) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not (private.owner_aktif() or private.hr_pusat()) then
    raise exception 'Hanya Owner atau HR pusat yang mengatur hari libur';
  end if;
  delete from hari_libur where tanggal = p_tanggal;
  if not found then raise exception 'Hari libur tidak ditemukan'; end if;
end $$;

create or replace function atur_jam_kerja(p_cabang uuid, p_jam_masuk time, p_toleransi int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not (private.owner_aktif() or private.hr_pusat()) then
    raise exception 'Hanya Owner atau HR pusat yang mengatur jam kerja';
  end if;
  if p_jam_masuk is null or p_toleransi is null or p_toleransi not between 0 and 120 then
    raise exception 'Isi jam masuk dan toleransi 0 sampai 120 menit';
  end if;
  update cabang set jam_masuk = p_jam_masuk, toleransi_menit = p_toleransi where id = p_cabang;
  if not found then raise exception 'Cabang tidak ditemukan'; end if;
end $$;

-- Rekap: kolom terlambat bertambah, alpa tidak menghitung libur.
drop function if exists rekap_kehadiran(date);
create function rekap_kehadiran(p_bulan date) returns table (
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

revoke all on function atur_hari_libur(date, text), hapus_hari_libur(date), atur_jam_kerja(uuid, time, int),
  rekap_kehadiran(date) from public, anon;
grant execute on function atur_hari_libur(date, text), hapus_hari_libur(date), atur_jam_kerja(uuid, time, int),
  rekap_kehadiran(date) to authenticated;
