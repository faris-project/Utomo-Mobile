-- Alasan gagal kirim dan status kerja karyawan menjadi tabel referensi (aturan di CLAUDE.md).
-- alasan_gagal.dihitung menggantikan tebakan 'kendala_internal' di kode: alasan yang tidak dihitung
-- tidak memakai jatah percobaan. percobaan_kirim.dihitung tetap tersimpan per kejadian (salinan saat
-- dicatat), jadi mengubah kebijakan nanti tidak mengubah riwayat. Yang mengatur: alasan gagal kirim
-- hanya Owner; status kerja Owner dan HR pusat. Menonaktifkan tidak menghapus, riwayat tetap terbaca.

create table alasan_gagal (
  kode     text primary key check (kode ~ '^[a-z_]{2,30}$'),
  nama     text not null check (length(trim(nama)) > 0),
  dihitung boolean not null default true,
  urutan   int not null default 0,
  aktif    boolean not null default true
);
insert into alasan_gagal (kode, nama, dihitung, urutan) values
  ('toko_tutup', 'Toko tutup', true, 1),
  ('penerima_tidak_ada', 'Penerima tidak ada', true, 2),
  ('alamat_salah', 'Alamat salah atau tidak ketemu', true, 3),
  ('customer_menolak', 'Customer menolak barang', true, 4),
  ('kendala_internal', 'Kendala kendaraan atau cuaca', false, 5);

create table daftar_status_kerja (
  kode   text primary key check (kode ~ '^[a-z_]{2,30}$'),
  nama   text not null check (length(trim(nama)) > 0),
  urutan int not null default 0,
  aktif  boolean not null default true
);
insert into daftar_status_kerja (kode, nama, urutan) values
  ('tetap', 'Tetap', 1), ('kontrak', 'Kontrak', 2), ('percobaan', 'Percobaan', 3),
  ('magang', 'Magang', 4), ('berhenti', 'Berhenti', 5);

alter table percobaan_kirim drop constraint percobaan_kirim_alasan_check;
alter table percobaan_kirim add constraint percobaan_kirim_alasan_fkey foreign key (alasan) references alasan_gagal (kode);
alter table karyawan_hr drop constraint karyawan_hr_status_kerja_check;
alter table karyawan_hr add constraint karyawan_hr_status_kerja_fkey foreign key (status_kerja) references daftar_status_kerja (kode);

alter table alasan_gagal enable row level security;
alter table daftar_status_kerja enable row level security;
revoke all on alasan_gagal, daftar_status_kerja from anon;
revoke insert, update, delete on alasan_gagal, daftar_status_kerja from authenticated;
grant select on alasan_gagal, daftar_status_kerja to authenticated;
create policy alasan_gagal_select on alasan_gagal for select to authenticated using (true);
create policy daftar_status_kerja_select on daftar_status_kerja for select to authenticated using (true);

create function atur_alasan_gagal(p_kode text, p_nama text, p_dihitung boolean, p_aktif boolean default true)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not private.owner_aktif() then raise exception 'Hanya Owner yang mengatur alasan gagal kirim'; end if;
  if p_kode is null or p_kode !~ '^[a-z_]{2,30}$' then raise exception 'Kode alasan 2 sampai 30 huruf kecil'; end if;
  if coalesce(trim(p_nama), '') = '' then raise exception 'Isi nama alasan'; end if;
  if p_dihitung is null then raise exception 'Pilih apakah dihitung sebagai percobaan'; end if;
  insert into alasan_gagal (kode, nama, dihitung, aktif, urutan)
    values (p_kode, trim(p_nama), p_dihitung, coalesce(p_aktif, true), (select coalesce(max(urutan), 0) + 1 from alasan_gagal))
  on conflict (kode) do update set nama = excluded.nama, dihitung = excluded.dihitung, aktif = excluded.aktif;
end $$;

create function atur_status_kerja(p_kode text, p_nama text, p_aktif boolean default true)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not (private.owner_aktif() or private.hr_pusat()) then
    raise exception 'Hanya Owner atau HR pusat yang mengatur status kerja';
  end if;
  if p_kode is null or p_kode !~ '^[a-z_]{2,30}$' then raise exception 'Kode status 2 sampai 30 huruf kecil'; end if;
  if coalesce(trim(p_nama), '') = '' then raise exception 'Isi nama status kerja'; end if;
  insert into daftar_status_kerja (kode, nama, aktif, urutan)
    values (p_kode, trim(p_nama), coalesce(p_aktif, true), (select coalesce(max(urutan), 0) + 1 from daftar_status_kerja))
  on conflict (kode) do update set nama = excluded.nama, aktif = excluded.aktif;
end $$;

revoke all on function atur_alasan_gagal(text, text, boolean, boolean), atur_status_kerja(text, text, boolean) from public, anon;
grant execute on function atur_alasan_gagal(text, text, boolean, boolean), atur_status_kerja(text, text, boolean) to authenticated;

-- Fungsi di bawah disalin dari definisi produksi; hanya daftar yang ditulis keras diganti dengan tabel.
CREATE OR REPLACE FUNCTION public.catat_percobaan(p_stop uuid, p_alasan text, p_foto text, p_lat double precision, p_lng double precision)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  s pengiriman_stop%rowtype;
  p pengiriman%rowtype;
  n int;
  hitung int;
  lokasi_c geography;
  jarak numeric;
  al alasan_gagal%rowtype;
begin
  select * into s from pengiriman_stop where id = p_stop for update;
  select * into p from pengiriman where id = s.pengiriman_id;
  if not found or p.kurir_id <> auth.uid() or not private.kurir_aktif() then
    raise exception 'Tujuan ini bukan tugas Anda';
  end if;
  if p.status <> 'berangkat' then raise exception 'Pengiriman belum berangkat'; end if;
  if s.status <> 'menunggu' then raise exception 'Tujuan ini sudah diselesaikan'; end if;
  if exists (select 1 from permintaan_pulang where stop_id = s.id and status = 'menunggu') then
    raise exception 'Pengajuan pulang menunggu keputusan sales';
  end if;
  select * into al from alasan_gagal where kode = p_alasan and aktif;
  if al.kode is null then raise exception 'Pilih alasan dari daftar'; end if;
  if p_foto is null or p_foto not like p.id::text || '/' || s.id::text || '/%' then
    raise exception 'Foto bukti harus diunggah ke tujuan ini';
  end if;
  if p_lat is null or p_lng is null then raise exception 'Lokasi GPS wajib'; end if;

  select count(*) filter (where dihitung), count(*) into hitung, n from percobaan_kirim where stop_id = s.id;
  if n >= 20 then raise exception 'Terlalu banyak catatan untuk tujuan ini'; end if;
  if hitung >= private.percobaan_diizinkan(s.id) and al.dihitung then
    raise exception 'Batas percobaan tercapai; ajukan pulang ke sales';
  end if;

  select c.lokasi into lokasi_c from pesanan o join customers c on c.id = o.customer_id where o.id = s.pesanan_id;
  jarak := case when lokasi_c is null then null
    else round(st_distance(st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography, lokasi_c)::numeric, 1) end;

  insert into percobaan_kirim (stop_id, pesanan_id, nomor, alasan, dihitung, foto_path, lat, lng, jarak_m)
  values (s.id, s.pesanan_id, n + 1, p_alasan, al.dihitung, p_foto, p_lat, p_lng, jarak);
  return hitung + case when al.dihitung then 1 else 0 end;
end $function$;

CREATE OR REPLACE FUNCTION private.terapkan_pulang(p_permintaan uuid, p_keputusan text, p_oleh uuid, p_catatan text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  r permintaan_pulang%rowtype;
  o pesanan%rowtype;
  s pengiriman_stop%rowtype;
  p pengiriman%rowtype;
  alasan text;
begin
  select * into r from permintaan_pulang where id = p_permintaan for update;
  select * into o from pesanan where id = r.pesanan_id for update;
  select * into s from pengiriman_stop where id = r.stop_id for update;
  select * into p from pengiriman where id = s.pengiriman_id;
  if s.status <> 'menunggu' then raise exception 'Tujuan ini sudah diselesaikan'; end if;

  select 'Gagal kirim: ' || lower(a.nama) into alasan
    from percobaan_kirim k join alasan_gagal a on a.kode = k.alasan
   where k.stop_id = s.id order by k.nomor desc limit 1;
  update permintaan_pulang
     set status = p_keputusan, catatan = nullif(trim(p_catatan), ''), diputus_oleh = p_oleh, diputus_at = now()
   where id = r.id;
  update pengiriman_stop
     set status = 'gagal', catatan = coalesce(alasan, 'Gagal kirim'), selesai_at = now()
   where id = s.id;
  perform private.buat_retur(s.id);

  if p_keputusan = 'batalkan' then
    insert into pesanan_pembatalan (pesanan_id, diajukan_oleh, alasan, status, diputus_oleh, catatan, diputus_at)
    values (o.id, r.diajukan_oleh, coalesce(alasan, 'Gagal kirim'), 'disetujui', p_oleh,
            nullif(trim(p_catatan), ''), now());
    perform set_config('app.alur_sistem', '1', true);
    update pesanan set status = 'dibatalkan' where id = o.id;
    perform set_config('app.alur_sistem', '', true);
  end if;

  if not exists (select 1 from pengiriman_stop where pengiriman_id = p.id and status = 'menunggu') then
    update pengiriman set status = 'selesai', selesai_at = now() where id = p.id;
  end if;
end $function$;

CREATE OR REPLACE FUNCTION private.periksa_nilai_hr(p_kolom text, p_nilai text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public'
AS $function$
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
  if p_kolom = 'status_kerja' and not exists (select 1 from daftar_status_kerja where kode = v and aktif) then
    raise exception 'Status kerja tidak dikenal';
  end if;
  return v;
end $function$;
