-- Tahap 3 SOP gagal kirim: barang gagal kirim pulang dulu, stok bertambah hanya setelah
-- inventory menerima dan memeriksa. Barang rusak masuk karantina, tidak menambah stok.
-- Menggantikan pengembalian stok otomatis di selesaikan_stop.

create table retur_barang (
  id          uuid primary key default gen_random_uuid(),
  stop_id     uuid not null unique references pengiriman_stop (id),
  pesanan_id  uuid not null references pesanan (id),
  cabang_id   uuid not null references cabang (id),
  status      text not null default 'dalam_perjalanan' check (status in ('dalam_perjalanan', 'diterima')),
  catatan     text,
  diterima_oleh uuid references profiles (id),
  diterima_at timestamptz,
  created_at  timestamptz not null default now()
);
create index retur_barang_cabang_idx on retur_barang (cabang_id, status);

create table retur_item (
  id         uuid primary key default gen_random_uuid(),
  retur_id   uuid not null references retur_barang (id) on delete cascade,
  produk_id  uuid not null references produk (id),
  qty        numeric(12, 2) not null check (qty > 0),
  qty_baik   numeric(12, 2) check (qty_baik >= 0),
  qty_rusak  numeric(12, 2) check (qty_rusak >= 0),
  unique (retur_id, produk_id)
);

create table stok_karantina (
  id         uuid primary key default gen_random_uuid(),
  cabang_id  uuid not null references cabang (id),
  produk_id  uuid not null references produk (id),
  retur_id   uuid not null references retur_barang (id),
  qty        numeric(12, 2) not null check (qty > 0),
  catatan    text,
  created_by uuid not null default auth.uid() references profiles (id),
  created_at timestamptz not null default now()
);
create index stok_karantina_cabang_idx on stok_karantina (cabang_id, created_at desc);

alter table retur_barang enable row level security;
alter table retur_item enable row level security;
alter table stok_karantina enable row level security;

create policy retur_select on retur_barang for select to authenticated
  using (private.stok_tulis(cabang_id)
      or exists (select 1 from pengiriman_stop s join pengiriman g on g.id = s.pengiriman_id
                  where s.id = stop_id and g.kurir_id = auth.uid()));
create policy retur_item_select on retur_item for select to authenticated
  using (exists (select 1 from retur_barang r where r.id = retur_id));
create policy karantina_select on stok_karantina for select to authenticated
  using (private.stok_tulis(cabang_id));

revoke all on retur_barang, retur_item, stok_karantina from anon;
revoke insert, update, delete on retur_barang, retur_item, stok_karantina from authenticated;
grant select on retur_barang, retur_item, stok_karantina to authenticated;

create function private.retur_menunggu(p_pesanan uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from retur_barang where pesanan_id = p_pesanan and status = 'dalam_perjalanan')
$$;

-- Pesanan dengan barang yang masih di jalan atau pulang tidak bisa dibatalkan dari gudang.
create or replace function private.pesanan_di_jalan(p_pesanan uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select private.retur_menunggu(p_pesanan) or exists (
    select 1 from pengiriman_stop s join pengiriman g on g.id = s.pengiriman_id
     where s.pesanan_id = p_pesanan and s.status = 'menunggu' and g.status = 'berangkat')
$$;

-- Gagal kirim: barang tetap tercatat di truk dan menunggu diterima inventory.
create or replace function selesaikan_stop(p_stop uuid, p_terkirim boolean, p_catatan text default null)
returns void
language plpgsql security definer set search_path = public as $$
declare
  s pengiriman_stop%rowtype;
  p pengiriman%rowtype;
  rid uuid;
begin
  if p_terkirim is null then raise exception 'Hasil pengiriman harus terkirim atau gagal'; end if;
  select * into s from pengiriman_stop where id = p_stop;
  select * into p from pengiriman where id = s.pengiriman_id;
  if not found or p.kurir_id <> auth.uid() or not private.kurir_aktif() then
    raise exception 'Tujuan ini bukan tugas Anda';
  end if;
  if p.status = 'selesai' then raise exception 'Pengiriman sudah selesai'; end if;
  if p.status <> 'berangkat' then raise exception 'Pengiriman belum berangkat'; end if;
  if s.status <> 'menunggu' then raise exception 'Tujuan ini sudah diselesaikan'; end if;
  if not p_terkirim and coalesce(trim(p_catatan), '') = '' then
    raise exception 'Isi alasan bila gagal dikirim';
  end if;

  update pengiriman_stop
     set status = case when p_terkirim then 'terkirim'::stop_status else 'gagal'::stop_status end,
         catatan = nullif(trim(p_catatan), ''), selesai_at = now()
   where id = p_stop;

  if p_terkirim then
    perform private.catat_omzet_terkirim(s.pesanan_id);
  else
    insert into retur_barang (stop_id, pesanan_id, cabang_id)
    select s.id, s.pesanan_id, o.cabang_id from pesanan o where o.id = s.pesanan_id
    returning id into rid;
    insert into retur_item (retur_id, produk_id, qty)
    select rid, i.produk_id, i.qty_siap from pesanan_item i
     where i.pesanan_id = s.pesanan_id and i.qty_siap > 0;
  end if;

  if not exists (select 1 from pengiriman_stop where pengiriman_id = p.id and status = 'menunggu') then
    update pengiriman set status = 'selesai', selesai_at = now() where id = p.id;
  end if;
end $$;

-- Inventory menerima barang pulang. p_items: [{"produk_id": "...", "baik": n, "rusak": n}, ...]
-- harus mencakup semua barang retur dan baik + rusak sama dengan jumlah yang dibawa pulang.
create function terima_retur(p_retur uuid, p_items jsonb, p_catatan text default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  r retur_barang%rowtype;
  it retur_item%rowtype;
  x jsonb;
  baik numeric;
  rusak numeric;
  total_rusak numeric := 0;
begin
  select * into r from retur_barang where id = p_retur for update;
  if not found or not private.gudang_tulis(r.cabang_id) then
    raise exception 'Retur tidak ditemukan';
  end if;
  if r.status <> 'dalam_perjalanan' then raise exception 'Retur ini sudah diterima'; end if;
  if jsonb_typeof(p_items) is distinct from 'array' then raise exception 'Isi hasil pemeriksaan barang'; end if;

  for it in select * from retur_item where retur_id = r.id loop
    select e into x from jsonb_array_elements(p_items) e where e ->> 'produk_id' = it.produk_id::text limit 1;
    if x is null then raise exception 'Barang retur belum lengkap diperiksa'; end if;
    baik := coalesce((x ->> 'baik')::numeric, 0);
    rusak := coalesce((x ->> 'rusak')::numeric, 0);
    if baik < 0 or rusak < 0 then raise exception 'Jumlah tidak boleh negatif'; end if;
    if baik + rusak <> it.qty then
      raise exception 'Jumlah baik + rusak harus sama dengan yang dibawa pulang (%)', it.qty;
    end if;
    total_rusak := total_rusak + rusak;
    update retur_item set qty_baik = baik, qty_rusak = rusak where id = it.id;
    if baik > 0 then
      insert into stok_mutasi (cabang_id, produk_id, jenis, qty, pesanan_id, catatan)
      values (r.cabang_id, it.produk_id, 'masuk', baik, r.pesanan_id, 'Retur diterima, kondisi baik');
    end if;
    if rusak > 0 then
      insert into stok_karantina (cabang_id, produk_id, retur_id, qty, catatan)
      values (r.cabang_id, it.produk_id, r.id, rusak, nullif(trim(p_catatan), ''));
    end if;
  end loop;
  if total_rusak > 0 and coalesce(trim(p_catatan), '') = '' then
    raise exception 'Isi catatan kondisi barang rusak';
  end if;

  update retur_barang
     set status = 'diterima', catatan = nullif(trim(p_catatan), ''), diterima_oleh = auth.uid(), diterima_at = now()
   where id = r.id;

  -- Penyiapan direset tanpa menambah stok lagi: stok sudah dihitung dari hasil periksa di atas.
  perform set_config('app.alur_sistem', '1', true);
  update pesanan_item set qty_siap = null, siap_at = null where pesanan_id = r.pesanan_id;
  update pesanan set siap_at = null, siap_oleh = null where id = r.pesanan_id;
  perform set_config('app.alur_sistem', '', true);
end $$;

-- Dua jalur lain yang bisa mengembalikan stok tidak boleh jalan selama barang masih pulang.
create or replace function batalkan_siap(p_pesanan uuid, p_alasan text) returns void
language plpgsql security definer set search_path = public as $$
declare o pesanan%rowtype;
begin
  select * into o from pesanan where id = p_pesanan for update;
  if not found or not private.gudang_tulis(o.cabang_id) then
    raise exception 'Pesanan tidak ditemukan';
  end if;
  if o.siap_at is null then raise exception 'Pesanan belum dikonfirmasi siap angkut'; end if;
  if private.retur_menunggu(o.id) then
    raise exception 'Barang pesanan ini masih dalam perjalanan pulang; terima barangnya dulu';
  end if;
  if exists (select 1 from pengiriman_stop where pesanan_id = o.id and status <> 'gagal') then
    raise exception 'Pesanan sudah masuk pengiriman; batalkan pengirimannya dulu';
  end if;
  if coalesce(trim(p_alasan), '') = '' then raise exception 'Isi alasan'; end if;
  perform private.kembalikan_stok(o.id, 'Batal siap angkut: ' || trim(p_alasan));
end $$;

create or replace function buat_pengiriman(p_kurir uuid, p_pesanan uuid[], p_catatan text default null)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  me  profiles%rowtype;
  cab uuid;
  pid uuid;
  jml int;
begin
  select * into me from profiles where id = auth.uid() and aktif;
  if not found or me.role not in ('owner', 'inventory') then
    raise exception 'Tidak boleh membuat pengiriman';
  end if;

  select cabang_id into cab from profiles where id = p_kurir and role = 'miles' and aktif;
  if cab is null then raise exception 'Kurir tidak ditemukan atau tidak aktif'; end if;
  if me.role <> 'owner' and me.cabang_id is distinct from cab then
    raise exception 'Kurir ini bukan di cabang Anda';
  end if;

  if coalesce(array_length(p_pesanan, 1), 0) = 0 then
    raise exception 'Pilih minimal satu pesanan';
  end if;
  select count(*) into jml from pesanan
    where id = any (p_pesanan) and status = 'disetujui' and cabang_id = cab;
  if jml <> array_length(p_pesanan, 1) then
    raise exception 'Hanya pesanan disetujui di cabang kurir yang bisa dikirim';
  end if;
  if exists (select 1 from pesanan where id = any (p_pesanan) and siap_at is null) then
    raise exception 'Ada pesanan yang belum dikonfirmasi siap angkut oleh inventory';
  end if;
  if exists (select 1 from retur_barang where pesanan_id = any (p_pesanan) and status = 'dalam_perjalanan') then
    raise exception 'Ada pesanan yang barangnya masih dalam perjalanan pulang';
  end if;
  if exists (select 1 from pengiriman_stop where pesanan_id = any (p_pesanan) and status <> 'gagal') then
    raise exception 'Ada pesanan yang sudah masuk pengiriman lain';
  end if;

  insert into pengiriman (cabang_id, kurir_id, catatan)
  values (cab, p_kurir, nullif(trim(p_catatan), '')) returning id into pid;
  insert into pengiriman_stop (pengiriman_id, pesanan_id, urutan)
  select pid, x.id, x.n from unnest(p_pesanan) with ordinality as x (id, n);
  return pid;
end $$;

revoke all on function terima_retur(uuid, jsonb, text) from public, anon;
grant execute on function terima_retur(uuid, jsonb, text) to authenticated;
