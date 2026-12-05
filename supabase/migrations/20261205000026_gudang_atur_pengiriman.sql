-- Hanya tim inventory (dan owner) yang menyiapkan pesanan dan mengatur pengiriman.
-- Sebelumnya BM dan supervisor ikut lolos lewat private.stok_tulis (yang tetap dipakai
-- untuk mutasi stok). Fungsi di bawah sama dengan versi sebelumnya; yang berubah hanya
-- pemeriksaan peran.

create function private.gudang_tulis(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles p
    where p.id = auth.uid() and p.aktif
      and (p.role = 'owner' or (p.role = 'inventory' and p.cabang_id = c))
  )
$$;
grant execute on function private.gudang_tulis(uuid) to authenticated;

create or replace function ganti_kurir(p_pengiriman uuid, p_kurir uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  p pengiriman%rowtype;
begin
  select * into p from pengiriman where id = p_pengiriman;
  if not found or not private.gudang_tulis(p.cabang_id) then
    raise exception 'Pengiriman tidak ditemukan';
  end if;
  if p.status <> 'disiapkan' then
    raise exception 'Kurir hanya bisa diganti sebelum berangkat; bila sudah jalan, batalkan pengiriman';
  end if;
  if not exists (select 1 from profiles where id = p_kurir and role = 'miles' and aktif and cabang_id = p.cabang_id) then
    raise exception 'Kurir tidak ditemukan atau tidak aktif di cabang ini';
  end if;
  update pengiriman set kurir_id = p_kurir where id = p.id;
  update pengiriman_stop set diambil_at = null where pengiriman_id = p.id and status = 'menunggu';
end $$;

create or replace function siapkan_item(p_item uuid, p_kode text, p_qty numeric) returns void
language plpgsql security definer set search_path = public as $$
declare
  i  pesanan_item%rowtype;
  o  pesanan%rowtype;
  pr produk%rowtype;
  k  text := upper(trim(coalesce(p_kode, '')));
begin
  select * into i from pesanan_item where id = p_item;
  select * into o from pesanan where id = i.pesanan_id for update;
  if not found or not private.gudang_tulis(o.cabang_id) then
    raise exception 'Barang tidak ditemukan';
  end if;
  if o.status <> 'disetujui' then raise exception 'Pesanan belum disetujui penuh'; end if;
  if o.siap_at is not null then raise exception 'Pesanan sudah dikonfirmasi siap angkut'; end if;

  select * into pr from produk where id = i.produk_id;
  if k = '' then raise exception 'Scan QR di rak dulu'; end if;
  if k <> upper(pr.kode) then
    raise exception 'Yang discan % bukan %', k, pr.nama;
  end if;
  if p_qty is null or p_qty <= 0 then raise exception 'Isi jumlah barang'; end if;
  if p_qty <> i.qty then
    raise exception 'Jumlah % harus sama dengan pesanan (%)', p_qty, i.qty;
  end if;

  perform set_config('app.alur_sistem', '1', true);
  update pesanan_item set qty_siap = p_qty, siap_at = now() where id = p_item;
  perform set_config('app.alur_sistem', '', true);
end $$;

create or replace function konfirmasi_siap(p_pesanan uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  o      pesanan%rowtype;
  kurang record;
begin
  select * into o from pesanan where id = p_pesanan for update;
  if not found or not private.gudang_tulis(o.cabang_id) then
    raise exception 'Pesanan tidak ditemukan';
  end if;
  if o.status <> 'disetujui' then raise exception 'Pesanan belum disetujui penuh'; end if;
  if o.siap_at is not null then raise exception 'Pesanan sudah dikonfirmasi siap angkut'; end if;
  if not exists (select 1 from pesanan_item where pesanan_id = o.id) then
    raise exception 'Pesanan tidak punya barang';
  end if;
  if exists (select 1 from pesanan_item where pesanan_id = o.id and qty_siap is distinct from qty) then
    raise exception 'Masih ada barang yang belum dicocokkan';
  end if;

  perform pg_advisory_xact_lock(hashtext(o.cabang_id::text));
  select pr.nama, sum(i.qty) as butuh,
         coalesce((select sum(m.qty) from stok_mutasi m
                    where m.cabang_id = o.cabang_id and m.produk_id = i.produk_id), 0) as ada
    into kurang
    from pesanan_item i join produk pr on pr.id = i.produk_id
   where i.pesanan_id = o.id
   group by pr.nama, i.produk_id
  having sum(i.qty) > coalesce((select sum(m.qty) from stok_mutasi m
                                 where m.cabang_id = o.cabang_id and m.produk_id = i.produk_id), 0)
   order by pr.nama
   limit 1;
  if found then
    raise exception 'Stok % kurang: butuh %, tersedia %', kurang.nama, kurang.butuh, greatest(kurang.ada, 0);
  end if;

  insert into stok_mutasi (cabang_id, produk_id, jenis, qty, pesanan_id, catatan)
  select o.cabang_id, i.produk_id, 'keluar', -i.qty, o.id, 'Siap angkut'
    from pesanan_item i where i.pesanan_id = o.id;

  perform set_config('app.alur_sistem', '1', true);
  update pesanan set siap_at = now(), siap_oleh = auth.uid() where id = o.id;
  perform set_config('app.alur_sistem', '', true);
end $$;

create or replace function batalkan_siap(p_pesanan uuid, p_alasan text) returns void
language plpgsql security definer set search_path = public as $$
declare o pesanan%rowtype;
begin
  select * into o from pesanan where id = p_pesanan for update;
  if not found or not private.gudang_tulis(o.cabang_id) then
    raise exception 'Pesanan tidak ditemukan';
  end if;
  if o.siap_at is null then raise exception 'Pesanan belum dikonfirmasi siap angkut'; end if;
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
  if exists (select 1 from pengiriman_stop where pesanan_id = any (p_pesanan) and status <> 'gagal') then
    raise exception 'Ada pesanan yang sudah masuk pengiriman lain';
  end if;

  insert into pengiriman (cabang_id, kurir_id, catatan)
  values (cab, p_kurir, nullif(trim(p_catatan), '')) returning id into pid;
  insert into pengiriman_stop (pengiriman_id, pesanan_id, urutan)
  select pid, x.id, x.n from unnest(p_pesanan) with ordinality as x (id, n);
  return pid;
end $$;

create or replace function berangkat_pengiriman(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  p pengiriman%rowtype;
begin
  select * into p from pengiriman where id = p_id;
  if not found
     or not ((p.kurir_id = auth.uid() and private.kurir_aktif()) or private.gudang_tulis(p.cabang_id)) then
    raise exception 'Pengiriman tidak ditemukan';
  end if;
  if p.status <> 'disiapkan' then raise exception 'Pengiriman sudah berangkat'; end if;
  if exists (select 1 from pengiriman_stop where pengiriman_id = p.id and status = 'menunggu' and diambil_at is null) then
    raise exception 'Masih ada pesanan yang belum dimuat';
  end if;
  update pengiriman set status = 'berangkat', berangkat_at = now() where id = p_id;
end $$;

create or replace function batalkan_pengiriman(p_pengiriman uuid, p_alasan text) returns void
language plpgsql security definer set search_path = public as $$
declare
  p pengiriman%rowtype;
  s record;
begin
  select * into p from pengiriman where id = p_pengiriman;
  if not found or not private.gudang_tulis(p.cabang_id) then
    raise exception 'Pengiriman tidak ditemukan';
  end if;
  if p.status = 'selesai' then raise exception 'Pengiriman sudah selesai'; end if;
  if coalesce(trim(p_alasan), '') = '' then raise exception 'Isi alasan pembatalan'; end if;

  for s in select pesanan_id from pengiriman_stop where pengiriman_id = p.id and status = 'menunggu' loop
    if p.status = 'berangkat' then
      perform private.kembalikan_stok(s.pesanan_id, 'Pengiriman dibatalkan, barang kembali');
    end if;
  end loop;
  update pengiriman_stop
     set status = 'gagal', catatan = 'Dibatalkan: ' || trim(p_alasan), selesai_at = now()
   where pengiriman_id = p.id and status = 'menunggu';
  update pengiriman set status = 'selesai', selesai_at = now() where id = p.id;
end $$;

