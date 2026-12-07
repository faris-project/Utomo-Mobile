-- HRIS tahap 2: hari libur nasional, jam masuk per cabang, hitungan terlambat di rekap.
-- Libur tidak dihitung sebagai hari kerja (jatah cuti, alpa). Terlambat = absen masuk (WIB) lewat
-- jam_masuk + toleransi cabang tempat absen dicatat.
-- shortcut: hanya libur tanggal tetap yang di-seed (1 Jan, 1 Mei, 1 Jun, 17 Agu, 25 Des); libur
-- yang bergeser tiap tahun (Idul Fitri, Nyepi, dll.) diisi HR pusat atau Owner lewat tambah_libur.

create table libur_nasional (
  tanggal date primary key,
  nama    text not null check (length(btrim(nama)) > 0)
);
alter table libur_nasional enable row level security;
create policy libur_select on libur_nasional for select to authenticated using (true);
grant select on libur_nasional to authenticated;
revoke all on libur_nasional from anon;

insert into libur_nasional (tanggal, nama)
select make_date(y, m, d), n
from generate_series(2026, 2027) y,
  (values (1, 1, 'Tahun Baru Masehi'), (5, 1, 'Hari Buruh'), (6, 1, 'Hari Lahir Pancasila'),
          (8, 17, 'Hari Kemerdekaan RI'), (12, 25, 'Hari Raya Natal')) t(m, d, n);

alter table cabang
  add column jam_masuk time not null default '08:00',
  add column toleransi_menit int not null default 15 check (toleransi_menit between 0 and 120);

-- Hari kerja = Senin sampai Sabtu yang bukan libur nasional. Tidak lagi immutable karena membaca tabel.
create or replace function private.hari_kerja(p_mulai date, p_selesai date) returns int
language sql stable as $$
  select count(*)::int from generate_series(p_mulai, p_selesai, interval '1 day') d
  where extract(dow from d) <> 0
    and not exists (select 1 from libur_nasional l where l.tanggal = d::date)
$$;

create function tambah_libur(p_tanggal date, p_nama text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not (private.owner_aktif() or private.hr_pusat()) then
    raise exception 'Hanya Owner atau HR pusat yang boleh mengatur hari libur';
  end if;
  if p_tanggal is null or p_nama is null or length(btrim(p_nama)) = 0 then
    raise exception 'Tanggal dan nama libur wajib diisi';
  end if;
  insert into libur_nasional (tanggal, nama) values (p_tanggal, btrim(p_nama))
  on conflict (tanggal) do update set nama = excluded.nama;
end $$;

create function hapus_libur(p_tanggal date) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not (private.owner_aktif() or private.hr_pusat()) then
    raise exception 'Hanya Owner atau HR pusat yang boleh mengatur hari libur';
  end if;
  delete from libur_nasional where tanggal = p_tanggal;
  if not found then raise exception 'Hari libur tidak ditemukan'; end if;
end $$;

create function atur_jam_kerja(p_cabang uuid, p_jam time, p_toleransi int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists (
    select 1 from profiles
     where id = auth.uid() and aktif
       and (role = 'owner' or (role = 'branch_manager' and cabang_id = p_cabang))
  ) and not private.hr_pusat() then
    raise exception 'Hanya Owner, HR pusat, atau BM cabang ini yang boleh mengatur jam kerja';
  end if;
  if p_jam is null or p_toleransi is null or p_toleransi not between 0 and 120 then
    raise exception 'Jam masuk wajib diisi, toleransi 0 sampai 120 menit';
  end if;
  update cabang set jam_masuk = p_jam, toleransi_menit = p_toleransi where id = p_cabang;
  if not found then raise exception 'Cabang tidak ditemukan'; end if;
end $$;

-- Rekap: kolom terlambat bertambah, alpa tidak menghitung libur.
drop function rekap_kehadiran(date);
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
        and not exists (select 1 from libur_nasional l where l.tanggal = d::date)
        and not exists (select 1 from absensi a where a.user_id = t.id and a.tanggal = d::date)
        and not exists (select 1 from pengajuan_cuti p where p.profile_id = t.id and p.status = 'disetujui'
                         and d::date between p.mulai and p.selesai)),
    (select count(*)::int from absensi a where a.user_id = t.id and a.tanggal between awal and akhir
        and (cardinality(a.masuk_tanda) > 0 or cardinality(a.keluar_tanda) > 0)),
    (select count(*)::int from absensi a join cabang ac on ac.id = a.cabang_id
      where a.user_id = t.id and a.tanggal between awal and akhir
        and (a.masuk_at at time zone 'Asia/Jakarta')::time > ac.jam_masuk + make_interval(mins => ac.toleransi_menit))
  from profiles t left join cabang c on c.id = t.cabang_id
  where t.aktif and t.role <> 'owner'
    and (private.owner_aktif() or private.hr_lihat_profil(t.id) or private.lihat_tim(t.id))
  order by c.nama nulls first, t.nama;
end $$;

revoke all on function tambah_libur(date, text), hapus_libur(date), atur_jam_kerja(uuid, time, int),
  rekap_kehadiran(date) from public, anon;
grant execute on function tambah_libur(date, text), hapus_libur(date), atur_jam_kerja(uuid, time, int),
  rekap_kehadiran(date) to authenticated;
