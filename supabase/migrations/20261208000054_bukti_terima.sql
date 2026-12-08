-- Bukti terima (rancangan 052, bagian 054). Satu tujuan pengiriman punya satu bukti: tanda tangan
-- layar (PNG + nama penerima) atau foto lembar surat jalan bertanda tangan basah. Bukti tidak bisa
-- diubah atau dihapus. Status Terkirim di pengiriman_stop butuh bukti yang sesuai dengan
-- pesanan.aturan_terima (053), dari jalur mana pun.
-- Berkas memakai bucket 'bukti-kirim' (030): jalur <pengiriman_id>/<stop_id>/terima-<ms>.png|jpg.
-- Bucket itu tidak punya policy update/delete, jadi berkas tidak bisa ditimpa atau dihapus lewat API.

create table bukti_terima (
  id            uuid primary key default gen_random_uuid(),
  stop_id       uuid not null unique references pengiriman_stop (id),
  pesanan_id    uuid not null references pesanan (id),
  -- Nilai ini menentukan percabangan di terima_stop dan trigger, jadi check (bukan tabel referensi).
  metode        text not null check (metode in ('layar', 'basah')),
  nama_penerima text,
  ttd_path      text,
  foto_path     text,
  waktu         timestamptz not null,
  lat           double precision check (lat between -90 and 90),
  lng           double precision check (lng between -180 and 180),
  jarak_m       numeric(10, 1),
  dibuat_oleh   uuid not null default auth.uid() references profiles (id),
  created_at    timestamptz not null default now(),
  check ((metode = 'layar' and ttd_path is not null and length(trim(coalesce(nama_penerima, ''))) > 0 and foto_path is null)
      or (metode = 'basah' and foto_path is not null and ttd_path is null)),
  check ((lat is null) = (lng is null))
);
create index bukti_terima_pesanan_idx on bukti_terima (pesanan_id);

alter table bukti_terima enable row level security;
create policy bukti_terima_select on bukti_terima for select to authenticated
  using (private.lihat_pesanan(pesanan_id) or private.kurir_stop(stop_id) or private.gudang_stop(stop_id));
revoke all on bukti_terima from anon;
revoke insert, update, delete on bukti_terima from authenticated;
grant select on bukti_terima to authenticated;

-- Menutup jalur fungsi security definer di masa depan: baris bukti tidak pernah berubah.
create function private.bukti_terima_tetap() returns trigger
language plpgsql as $$
begin
  raise exception 'Bukti terima tidak bisa diubah atau dihapus';
end $$;
create trigger bukti_terima_tetap before update or delete on bukti_terima
  for each row execute function private.bukti_terima_tetap();
create trigger bukti_terima_tetap_truncate before truncate on bukti_terima
  for each statement execute function private.bukti_terima_tetap();

-- Hak baca berkas: ditambah berkas bukti terima, untuk yang boleh membaca barisnya.
create or replace function private.bukti_boleh_baca(p_path text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from percobaan_kirim k
     where k.foto_path = p_path
       and (private.lihat_pesanan(k.pesanan_id) or private.kurir_stop(k.stop_id) or private.gudang_stop(k.stop_id)))
  or exists (
    select 1 from bukti_terima b
     where p_path in (b.foto_path, b.ttd_path)
       and (private.lihat_pesanan(b.pesanan_id) or private.kurir_stop(b.stop_id) or private.gudang_stop(b.stop_id)))
$$;

-- Terkirim wajib berbukti. Aturan kosong (pesanan belum terkunci siap angkut, atau data lama yang
-- tidak terisi oleh 053) ditolak juga: tidak ada jalur Terkirim tanpa bukti.
create function private.cek_stop_terkirim() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  a text;
begin
  if new.status <> 'terkirim' or (tg_op = 'UPDATE' and old.status = 'terkirim') then
    return new;
  end if;
  select aturan_terima into a from pesanan where id = new.pesanan_id;
  if a is null then
    raise exception 'Terkirim butuh bukti terima, tetapi aturan tanda tangan pesanan belum terkunci';
  end if;
  if not exists (select 1 from bukti_terima b
                  where b.stop_id = new.id and (b.metode = 'basah' or a = 'bebas')) then
    raise exception 'Terkirim butuh bukti terima sesuai aturan pesanan';
  end if;
  return new;
end $$;
create trigger pengiriman_stop_terkirim_berbukti before insert or update of status on pengiriman_stop
  for each row execute function private.cek_stop_terkirim();

-- Kurir yang ditugaskan menyimpan bukti, lalu tujuan ditutup lewat selesaikan_stop (030) apa adanya.
create function terima_stop(
  p_stop uuid, p_metode text, p_nama text, p_ttd text, p_foto text,
  p_waktu timestamptz, p_lat double precision, p_lng double precision, p_catatan text default null
) returns void
language plpgsql security definer set search_path = public as $$
declare
  s pengiriman_stop%rowtype;
  g pengiriman%rowtype;
  o pesanan%rowtype;
  awal text;
  jalur text;
  lokasi_c geography;
  jarak numeric;
  lat_s double precision := p_lat;
  lng_s double precision := p_lng;
begin
  select * into s from pengiriman_stop where id = p_stop for update;
  select * into g from pengiriman where id = s.pengiriman_id;
  if not found or g.kurir_id <> auth.uid() or not private.kurir_aktif() then
    raise exception 'Tujuan ini bukan tugas Anda';
  end if;
  if g.status = 'selesai' then raise exception 'Pengiriman sudah selesai'; end if;
  if g.status <> 'berangkat' then raise exception 'Pengiriman belum berangkat'; end if;
  if s.status <> 'menunggu' then raise exception 'Tujuan ini sudah diselesaikan'; end if;
  if exists (select 1 from permintaan_pulang where stop_id = s.id and status = 'menunggu') then
    raise exception 'Pengajuan pulang menunggu keputusan sales';
  end if;

  select * into o from pesanan where id = s.pesanan_id for update;
  if o.status <> 'disetujui' then raise exception 'Pesanan tidak lagi berstatus disetujui'; end if;
  if o.aturan_terima is null then
    raise exception 'Aturan tanda tangan belum terkunci; hubungi inventory';
  end if;
  if p_metode is null or p_metode not in ('layar', 'basah') then
    raise exception 'Pilih metode tanda tangan layar atau basah';
  end if;
  if p_metode = 'layar' and o.aturan_terima <> 'bebas' then
    raise exception 'Pesanan ini wajib tanda tangan basah%',
      case when o.aturan_terima = 'basah_materai' then ' di atas materai' else '' end;
  end if;

  jalur := case p_metode when 'layar' then p_ttd else p_foto end;
  awal := g.id::text || '/' || s.id::text || '/';
  if p_metode = 'layar' then
    if p_foto is not null then raise exception 'Tanda tangan layar tidak disertai foto lembar'; end if;
    if length(trim(coalesce(p_nama, ''))) = 0 then raise exception 'Isi nama penerima'; end if;
  elsif p_ttd is not null then
    raise exception 'Tanda tangan basah dibuktikan dengan foto lembar, bukan gambar layar';
  end if;
  if jalur is null or left(jalur, length(awal)) <> awal then
    raise exception 'Berkas bukti harus diunggah ke tujuan ini';
  end if;
  if not exists (select 1 from storage.objects where bucket_id = 'bukti-kirim' and name = jalur) then
    raise exception 'Berkas bukti belum terunggah';
  end if;

  if lat_s is null or lng_s is null then lat_s := null; lng_s := null; end if;
  if lat_s is not null then
    select c.lokasi into lokasi_c from customers c where c.id = o.customer_id;
    jarak := case when lokasi_c is null then null
      else round(st_distance(st_setsrid(st_makepoint(lng_s, lat_s), 4326)::geography, lokasi_c)::numeric, 1) end;
  end if;

  -- Jam HP yang maju dipotong ke waktu server; waktu sebelum berangkat dinaikkan ke saat berangkat.
  insert into bukti_terima (stop_id, pesanan_id, metode, nama_penerima, ttd_path, foto_path,
                            waktu, lat, lng, jarak_m, dibuat_oleh)
  values (s.id, s.pesanan_id, p_metode, nullif(trim(p_nama), ''),
          case when p_metode = 'layar' then p_ttd end, case when p_metode = 'basah' then p_foto end,
          greatest(g.berangkat_at, least(coalesce(p_waktu, now()), now())),
          lat_s, lng_s, jarak, auth.uid());

  perform selesaikan_stop(p_stop, true, p_catatan);
end $$;

revoke all on function terima_stop(uuid, text, text, text, text, timestamptz, double precision, double precision, text)
  from public, anon;
grant execute on function terima_stop(uuid, text, text, text, text, timestamptz, double precision, double precision, text)
  to authenticated;
