-- Tahap 4 SOP gagal kirim: percobaan kirim dengan bukti, pengajuan pulang ke sales, keputusan sales.
-- Gagal kirim tidak lagi ditandai kurir sekali ketuk: kurir mencatat percobaan (foto, GPS, waktu,
-- alasan dari daftar), setelah 3 percobaan yang dihitung ia mengajukan pulang, lalu sales pemilik
-- pesanan memutuskan batalkan, tunda, atau tolak (tolak memberi satu percobaan tambahan, paling
-- banyak 2 kali). Batas waktu otomatis dan pengaturannya oleh BM menyusul di tahap 5.

alter table cabang add column batas_pulang_jam int not null default 3
  check (batas_pulang_jam between 1 and 12);

create table percobaan_kirim (
  id         uuid primary key default gen_random_uuid(),
  stop_id    uuid not null references pengiriman_stop (id),
  pesanan_id uuid not null references pesanan (id),
  nomor      int not null,
  alasan     text not null check (alasan in (
    'toko_tutup', 'penerima_tidak_ada', 'alamat_salah', 'customer_menolak', 'kendala_internal')),
  -- Kendala kendaraan atau cuaca bukan salah customer, jadi tidak dihitung sebagai percobaan.
  dihitung   boolean not null,
  foto_path  text not null check (length(foto_path) > 0),
  lat        double precision not null check (lat between -90 and 90),
  lng        double precision not null check (lng between -180 and 180),
  jarak_m    numeric(10, 1),
  waktu      timestamptz not null default now(),
  created_by uuid not null default auth.uid() references profiles (id),
  unique (stop_id, nomor)
);
create index percobaan_kirim_pesanan_idx on percobaan_kirim (pesanan_id);

create table permintaan_pulang (
  id          uuid primary key default gen_random_uuid(),
  stop_id     uuid not null references pengiriman_stop (id),
  pesanan_id  uuid not null references pesanan (id),
  cabang_id   uuid not null references cabang (id),
  status      text not null default 'menunggu' check (status in ('menunggu', 'batalkan', 'tunda', 'ditolak')),
  diajukan_oleh uuid not null references profiles (id),
  batas_at    timestamptz not null,
  catatan     text,
  diputus_oleh uuid references profiles (id),
  diputus_at  timestamptz,
  created_at  timestamptz not null default now()
);
create unique index permintaan_pulang_menunggu on permintaan_pulang (stop_id) where status = 'menunggu';
create index permintaan_pulang_pesanan_idx on permintaan_pulang (pesanan_id);

create function private.lihat_pesanan(p_pesanan uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from pesanan p where p.id = p_pesanan and private.lihat_customer(p.cabang_id, p.sales_id))
$$;

create function private.kurir_stop(p_stop uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from pengiriman_stop s join pengiriman g on g.id = s.pengiriman_id
                  where s.id = p_stop and g.kurir_id = auth.uid())
$$;

create function private.gudang_stop(p_stop uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from pengiriman_stop s join pengiriman g on g.id = s.pengiriman_id
                  where s.id = p_stop and private.stok_tulis(g.cabang_id))
$$;

alter table percobaan_kirim enable row level security;
alter table permintaan_pulang enable row level security;
create policy percobaan_select on percobaan_kirim for select to authenticated
  using (private.lihat_pesanan(pesanan_id) or private.kurir_stop(stop_id) or private.gudang_stop(stop_id));
create policy permintaan_select on permintaan_pulang for select to authenticated
  using (private.lihat_pesanan(pesanan_id) or private.kurir_stop(stop_id) or private.gudang_stop(stop_id));
revoke all on percobaan_kirim, permintaan_pulang from anon;
revoke insert, update, delete on percobaan_kirim, permintaan_pulang from authenticated;
grant select on percobaan_kirim, permintaan_pulang to authenticated;

-- ---------------------------------------------------------------- penyimpanan bukti foto
insert into storage.buckets (id, name, public) values ('bukti-kirim', 'bukti-kirim', false)
  on conflict (id) do nothing;

-- Jalur berkas: <pengiriman_id>/<stop_id>/<nama>. Kurir hanya menulis ke tujuannya sendiri.
create function private.bukti_boleh_tulis(p_path text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from pengiriman_stop s join pengiriman g on g.id = s.pengiriman_id
     where g.id::text = split_part(p_path, '/', 1)
       and s.id::text = split_part(p_path, '/', 2)
       and g.kurir_id = auth.uid())
$$;

create function private.bukti_boleh_baca(p_path text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from percobaan_kirim k
     where k.foto_path = p_path
       and (private.lihat_pesanan(k.pesanan_id) or private.kurir_stop(k.stop_id) or private.gudang_stop(k.stop_id)))
$$;

create policy bukti_kirim_tulis on storage.objects for insert to authenticated
  with check (bucket_id = 'bukti-kirim' and private.bukti_boleh_tulis(name));
create policy bukti_kirim_baca on storage.objects for select to authenticated
  using (bucket_id = 'bukti-kirim' and (private.bukti_boleh_tulis(name) or private.bukti_boleh_baca(name)));

-- ---------------------------------------------------------------- fungsi
create function private.percobaan_diizinkan(p_stop uuid) returns int
language sql stable security definer set search_path = public as $$
  select 3 + (select count(*)::int from permintaan_pulang where stop_id = p_stop and status = 'ditolak')
$$;

-- Retur dibuat dari barang yang masih di truk; dipakai semua jalur gagal kirim.
create function private.buat_retur(p_stop uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  s pengiriman_stop%rowtype;
  rid uuid;
begin
  select * into s from pengiriman_stop where id = p_stop;
  insert into retur_barang (stop_id, pesanan_id, cabang_id)
  select s.id, s.pesanan_id, o.cabang_id from pesanan o where o.id = s.pesanan_id
  returning id into rid;
  insert into retur_item (retur_id, produk_id, qty)
  select rid, i.produk_id, i.qty_siap from pesanan_item i
   where i.pesanan_id = s.pesanan_id and i.qty_siap > 0;
end $$;

-- Terkirim saja; gagal kirim kini lewat catat_percobaan, ajukan_pulang, dan putuskan_pulang.
create or replace function selesaikan_stop(p_stop uuid, p_terkirim boolean, p_catatan text default null)
returns void
language plpgsql security definer set search_path = public as $$
declare
  s pengiriman_stop%rowtype;
  p pengiriman%rowtype;
begin
  if p_terkirim is null then raise exception 'Hasil pengiriman harus terkirim atau gagal'; end if;
  if not p_terkirim then
    raise exception 'Gagal kirim dicatat lewat percobaan kirim, lalu ajukan pulang ke sales';
  end if;
  select * into s from pengiriman_stop where id = p_stop;
  select * into p from pengiriman where id = s.pengiriman_id;
  if not found or p.kurir_id <> auth.uid() or not private.kurir_aktif() then
    raise exception 'Tujuan ini bukan tugas Anda';
  end if;
  if p.status = 'selesai' then raise exception 'Pengiriman sudah selesai'; end if;
  if p.status <> 'berangkat' then raise exception 'Pengiriman belum berangkat'; end if;
  if s.status <> 'menunggu' then raise exception 'Tujuan ini sudah diselesaikan'; end if;
  if exists (select 1 from permintaan_pulang where stop_id = s.id and status = 'menunggu') then
    raise exception 'Pengajuan pulang menunggu keputusan sales';
  end if;

  update pengiriman_stop
     set status = 'terkirim', catatan = nullif(trim(p_catatan), ''), selesai_at = now()
   where id = p_stop;
  perform private.catat_omzet_terkirim(s.pesanan_id);

  if not exists (select 1 from pengiriman_stop where pengiriman_id = p.id and status = 'menunggu') then
    update pengiriman set status = 'selesai', selesai_at = now() where id = p.id;
  end if;
end $$;

create function catat_percobaan(
  p_stop uuid, p_alasan text, p_foto text, p_lat double precision, p_lng double precision
) returns int
language plpgsql security definer set search_path = public as $$
declare
  s pengiriman_stop%rowtype;
  p pengiriman%rowtype;
  n int;
  hitung int;
  lokasi_c geography;
  jarak numeric;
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
  if p_alasan is null or p_alasan not in (
       'toko_tutup', 'penerima_tidak_ada', 'alamat_salah', 'customer_menolak', 'kendala_internal') then
    raise exception 'Pilih alasan dari daftar';
  end if;
  if p_foto is null or p_foto not like p.id::text || '/' || s.id::text || '/%' then
    raise exception 'Foto bukti harus diunggah ke tujuan ini';
  end if;
  if p_lat is null or p_lng is null then raise exception 'Lokasi GPS wajib'; end if;

  select count(*) filter (where dihitung), count(*) into hitung, n from percobaan_kirim where stop_id = s.id;
  if n >= 20 then raise exception 'Terlalu banyak catatan untuk tujuan ini'; end if;
  if hitung >= private.percobaan_diizinkan(s.id) and p_alasan <> 'kendala_internal' then
    raise exception 'Batas percobaan tercapai; ajukan pulang ke sales';
  end if;

  select c.lokasi into lokasi_c from pesanan o join customers c on c.id = o.customer_id where o.id = s.pesanan_id;
  jarak := case when lokasi_c is null then null
    else round(st_distance(st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography, lokasi_c)::numeric, 1) end;

  insert into percobaan_kirim (stop_id, pesanan_id, nomor, alasan, dihitung, foto_path, lat, lng, jarak_m)
  values (s.id, s.pesanan_id, n + 1, p_alasan, p_alasan <> 'kendala_internal', p_foto, p_lat, p_lng, jarak);
  return hitung + case when p_alasan <> 'kendala_internal' then 1 else 0 end;
end $$;

create function ajukan_pulang(p_stop uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  s pengiriman_stop%rowtype;
  p pengiriman%rowtype;
  hitung int;
  jam int;
  cid uuid;
  pid uuid;
begin
  select * into s from pengiriman_stop where id = p_stop for update;
  select * into p from pengiriman where id = s.pengiriman_id;
  if not found or p.kurir_id <> auth.uid() or not private.kurir_aktif() then
    raise exception 'Tujuan ini bukan tugas Anda';
  end if;
  if p.status <> 'berangkat' then raise exception 'Pengiriman belum berangkat'; end if;
  if s.status <> 'menunggu' then raise exception 'Tujuan ini sudah diselesaikan'; end if;
  if exists (select 1 from permintaan_pulang where stop_id = s.id and status = 'menunggu') then
    raise exception 'Pengajuan pulang sudah dikirim';
  end if;
  select count(*) filter (where dihitung) into hitung from percobaan_kirim where stop_id = s.id;
  if hitung < private.percobaan_diizinkan(s.id)
     and not exists (select 1 from percobaan_kirim where stop_id = s.id and not dihitung) then
    raise exception 'Belum boleh pulang: baru % dari % percobaan', hitung, private.percobaan_diizinkan(s.id);
  end if;
  select c.id, c.batas_pulang_jam into cid, jam from cabang c where c.id = p.cabang_id;
  insert into permintaan_pulang (stop_id, pesanan_id, cabang_id, diajukan_oleh, batas_at)
  values (s.id, s.pesanan_id, cid, auth.uid(), now() + make_interval(hours => jam))
  returning id into pid;
  -- Penolakan sudah dipakai habis: kurir pulang tanpa persetujuan, pesanan ditunda.
  if (select count(*) from permintaan_pulang where stop_id = s.id and status = 'ditolak') >= 2 then
    perform private.terapkan_pulang(pid, 'tunda', null, 'Batas penolakan sales habis');
  end if;
  return pid;
end $$;

create function private.terapkan_pulang(p_permintaan uuid, p_keputusan text, p_oleh uuid, p_catatan text)
returns void
language plpgsql security definer set search_path = public as $$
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

  select 'Gagal kirim: ' || replace(k.alasan, '_', ' ') into alasan
    from percobaan_kirim k where k.stop_id = s.id order by k.nomor desc limit 1;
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
end $$;

-- Sales pemilik pesanan memutuskan; Owner boleh menggantikan bila sales tidak bisa dihubungi.
create function putuskan_pulang(p_permintaan uuid, p_keputusan text, p_catatan text default null)
returns void
language plpgsql security definer set search_path = public as $$
declare
  me profiles%rowtype;
  r permintaan_pulang%rowtype;
  o pesanan%rowtype;
  alasan text;
begin
  select * into me from profiles where id = auth.uid() and aktif;
  select * into r from permintaan_pulang where id = p_permintaan for update;
  if me.id is null or r.id is null then raise exception 'Pengajuan pulang tidak ditemukan'; end if;
  select * into o from pesanan where id = r.pesanan_id for update;
  if not (me.role = 'owner' or (me.role = 'sales' and o.sales_id = me.id)) then
    raise exception 'Hanya sales pemilik pesanan yang memutuskan';
  end if;
  if r.status <> 'menunggu' then raise exception 'Pengajuan ini sudah diputuskan'; end if;
  if p_keputusan is null or p_keputusan not in ('batalkan', 'tunda', 'tolak') then
    raise exception 'Pilih batalkan, tunda, atau tolak';
  end if;

  if p_keputusan = 'tolak' then
    if coalesce(trim(p_catatan), '') = '' then raise exception 'Isi alasan penolakan'; end if;
    if (select count(*) from permintaan_pulang where stop_id = r.stop_id and status = 'ditolak') >= 2 then
      raise exception 'Batas penolakan sudah dipakai; pilih batalkan atau tunda';
    end if;
    update permintaan_pulang
       set status = 'ditolak', catatan = trim(p_catatan), diputus_oleh = me.id, diputus_at = now()
     where id = r.id;
    return;
  end if;

  perform private.terapkan_pulang(r.id, p_keputusan, me.id, p_catatan);
end $$;

revoke all on function catat_percobaan(uuid, text, text, double precision, double precision) from public, anon;
revoke all on function ajukan_pulang(uuid) from public, anon;
revoke all on function putuskan_pulang(uuid, text, text) from public, anon;
grant execute on function catat_percobaan(uuid, text, text, double precision, double precision) to authenticated;
grant execute on function ajukan_pulang(uuid) to authenticated;
grant execute on function putuskan_pulang(uuid, text, text) to authenticated;
