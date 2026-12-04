-- Alur pesanan baru:
--   1. Persetujuan 3 tingkat: BM -> RM -> Owner (RM = peran 'manajemen' yang sudah ada di enum:
--      tanpa cabang, melihat semua cabang). Pesanan baru 'disetujui' setelah tingkat 3.
--   2. Inventory menyiapkan barang: scan QR produk di rak (jenis) + input jumlah (harus sama
--      dengan pesanan), lalu konfirmasi "siap angkut". Saat itu stok gudang berkurang.
--   3. Hanya pesanan siap angkut yang bisa masuk pengiriman.
--   4. Kurir mencocokkan muatan: kode pesanan + daftar barang dan jumlah (harus sama persis).
--   5. Terkirim tidak lagi menyentuh stok. Gagal kirim setelah berangkat mengembalikan stok
--      dan pesanan harus disiapkan lagi.

-- ---------------------------------------------------------------- kolom dan tabel
alter table pesanan
  add column tahap_setuju smallint not null default 0 check (tahap_setuju between 0 and 2),
  add column siap_at   timestamptz,
  add column siap_oleh uuid references profiles (id);

alter table pesanan_item
  add column qty_siap numeric(12, 2),
  add column siap_at  timestamptz;

create table pesanan_persetujuan (
  id         uuid primary key default gen_random_uuid(),
  pesanan_id uuid not null references pesanan (id) on delete cascade,
  tingkat    smallint not null check (tingkat between 1 and 3),
  oleh       uuid not null references profiles (id),
  hasil      text not null check (hasil in ('setuju', 'tolak')),
  catatan    text,
  created_at timestamptz not null default now()
);
create index pesanan_persetujuan_idx on pesanan_persetujuan (pesanan_id, created_at);

alter table pesanan_persetujuan enable row level security;
create policy persetujuan_select on pesanan_persetujuan for select to authenticated
  using (exists (select 1 from pesanan p where p.id = pesanan_id));
revoke all on pesanan_persetujuan from anon;
revoke insert, update, delete on pesanan_persetujuan from authenticated;

-- ---------------------------------------------------------------- penjaga kolom alur
-- Kolom alur (tahap, siap, qty_siap) hanya boleh berubah lewat fungsi di bawah ini, yang
-- menyalakan bendera app.alur_sistem selama transaksinya.
create or replace function cek_transisi_pesanan() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  peran  user_role := private.my_role();
  sistem boolean := coalesce(current_setting('app.alur_sistem', true), '') = '1';
begin
  new.updated_at := now();
  if not sistem and (
       new.tahap_setuju is distinct from old.tahap_setuju
    or new.siap_at is distinct from old.siap_at
    or new.siap_oleh is distinct from old.siap_oleh
    or new.kode is distinct from old.kode) then
    raise exception 'Kolom alur pesanan hanya berubah lewat fungsi persetujuan atau penyiapan';
  end if;

  if new.status is not distinct from old.status then
    if old.status in ('disetujui', 'ditolak') and not sistem then
      raise exception 'Pesanan % tidak bisa diubah lagi', old.status;
    end if;
    return new;
  end if;

  if old.status in ('draft', 'diajukan') and new.status in ('draft', 'diajukan') then
    if old.tahap_setuju > 0 and not sistem then
      raise exception 'Pesanan sudah mulai disetujui, tidak bisa ditarik';
    end if;
    return new;
  end if;
  if old.status = 'diajukan' and new.status in ('disetujui', 'ditolak') and sistem then
    return new;
  end if;
  raise exception 'Perubahan status % -> % tidak diizinkan untuk peran %',
    old.status, new.status, peran;
end $$;

create or replace function cek_item_pesanan() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  pid    uuid := coalesce(new.pesanan_id, old.pesanan_id);
  st     pesanan_status;
  tahap  smallint;
  sistem boolean := coalesce(current_setting('app.alur_sistem', true), '') = '1';
begin
  select status, tahap_setuju into st, tahap from pesanan where id = pid;
  if not sistem then
    if st is not null and st not in ('draft', 'diajukan') then
      raise exception 'Item pesanan % tidak bisa diubah', st;
    end if;
    if st = 'diajukan' and tahap > 0 then
      raise exception 'Item pesanan tidak bisa diubah setelah mulai disetujui';
    end if;
    if tg_op <> 'DELETE' and (new.qty_siap is not null or new.siap_at is not null) then
      raise exception 'Kolom penyiapan hanya berubah lewat fungsi penyiapan';
    end if;
  end if;
  return coalesce(new, old);
end $$;

-- ---------------------------------------------------------------- persetujuan 3 tingkat
create function setujui_pesanan(p_id uuid, p_setuju boolean, p_catatan text default null)
returns void
language plpgsql security definer set search_path = public as $$
declare
  me      profiles%rowtype;
  o       pesanan%rowtype;
  tingkat int;
  ok      boolean;
begin
  if p_setuju is null then raise exception 'Pilih setuju atau tolak'; end if;
  select * into me from profiles where id = auth.uid() and aktif;
  select * into o from pesanan where id = p_id for update;
  if not found or me.id is null then raise exception 'Pesanan tidak ditemukan'; end if;
  if o.status <> 'diajukan' then
    raise exception 'Pesanan % tidak sedang menunggu persetujuan', o.status;
  end if;

  tingkat := o.tahap_setuju + 1;
  ok := case tingkat
          when 1 then me.role = 'branch_manager' and me.cabang_id = o.cabang_id
          when 2 then me.role = 'manajemen'
          else me.role = 'owner'
        end;
  if not ok then
    raise exception 'Giliran persetujuan tingkat % (%), bukan peran Anda', tingkat,
      case tingkat when 1 then 'BM' when 2 then 'RM' else 'Owner' end;
  end if;
  if not p_setuju and coalesce(trim(p_catatan), '') = '' then
    raise exception 'Isi alasan penolakan';
  end if;

  perform set_config('app.alur_sistem', '1', true);
  insert into pesanan_persetujuan (pesanan_id, tingkat, oleh, hasil, catatan)
  values (o.id, tingkat, me.id, case when p_setuju then 'setuju' else 'tolak' end, nullif(trim(p_catatan), ''));
  if not p_setuju then
    update pesanan set status = 'ditolak' where id = o.id;
  elsif tingkat < 3 then
    update pesanan set tahap_setuju = tingkat where id = o.id;
  else
    update pesanan set status = 'disetujui' where id = o.id;
  end if;
  perform set_config('app.alur_sistem', '', true);
end $$;

-- ---------------------------------------------------------------- penyiapan oleh inventory
-- Scan QR rak memberi p_kode (kode produk); jumlah diketik dan harus sama dengan pesanan.
create function siapkan_item(p_item uuid, p_kode text, p_qty numeric) returns void
language plpgsql security definer set search_path = public as $$
declare
  i  pesanan_item%rowtype;
  o  pesanan%rowtype;
  pr produk%rowtype;
  k  text := upper(trim(coalesce(p_kode, '')));
begin
  select * into i from pesanan_item where id = p_item;
  select * into o from pesanan where id = i.pesanan_id for update;
  if not found or not private.stok_tulis(o.cabang_id) then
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

-- Konfirmasi siap angkut: semua barang sudah dicocokkan, stok gudang berkurang.
create function konfirmasi_siap(p_pesanan uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  o      pesanan%rowtype;
  kurang record;
begin
  select * into o from pesanan where id = p_pesanan for update;
  if not found or not private.stok_tulis(o.cabang_id) then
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

-- Mengembalikan stok dan mereset penyiapan (dipakai gagal kirim dan batalkan_siap).
create function private.kembalikan_stok(p_pesanan uuid, p_catatan text) returns void
language plpgsql security definer set search_path = public as $$
declare o pesanan%rowtype;
begin
  select * into o from pesanan where id = p_pesanan;
  if o.siap_at is null then return; end if;
  insert into stok_mutasi (cabang_id, produk_id, jenis, qty, pesanan_id, catatan)
  select o.cabang_id, i.produk_id, 'masuk', i.qty_siap, o.id, p_catatan
    from pesanan_item i where i.pesanan_id = o.id and i.qty_siap > 0;
  perform set_config('app.alur_sistem', '1', true);
  update pesanan_item set qty_siap = null, siap_at = null where pesanan_id = o.id;
  update pesanan set siap_at = null, siap_oleh = null where id = o.id;
  perform set_config('app.alur_sistem', '', true);
end $$;

-- Batal siap angkut (barang rusak, salah ambil): stok kembali, harus disiapkan ulang.
create function batalkan_siap(p_pesanan uuid, p_alasan text) returns void
language plpgsql security definer set search_path = public as $$
declare o pesanan%rowtype;
begin
  select * into o from pesanan where id = p_pesanan for update;
  if not found or not private.stok_tulis(o.cabang_id) then
    raise exception 'Pesanan tidak ditemukan';
  end if;
  if o.siap_at is null then raise exception 'Pesanan belum dikonfirmasi siap angkut'; end if;
  if exists (select 1 from pengiriman_stop where pesanan_id = o.id and status <> 'gagal') then
    raise exception 'Pesanan sudah masuk pengiriman; batalkan pengirimannya dulu';
  end if;
  if coalesce(trim(p_alasan), '') = '' then raise exception 'Isi alasan'; end if;
  perform private.kembalikan_stok(o.id, 'Batal siap angkut: ' || trim(p_alasan));
end $$;

-- ---------------------------------------------------------------- stok: dipesan
-- Dipesan = qty pesanan disetujui dikurangi yang sudah keluar (keluar negatif, kembali positif).
create or replace function stok_cabang(p_cabang uuid) returns table (
  produk_id uuid, saldo numeric, dipesan numeric
)
language sql stable security invoker set search_path = public as $$
  select p.id,
         coalesce((select sum(m.qty) from stok_mutasi m
                   where m.cabang_id = p_cabang and m.produk_id = p.id), 0),
         greatest(
           coalesce((select sum(i.qty) from pesanan_item i join pesanan o on o.id = i.pesanan_id
                     where o.cabang_id = p_cabang and o.status = 'disetujui' and i.produk_id = p.id), 0)
           + coalesce((select sum(m.qty) from stok_mutasi m
                       where m.cabang_id = p_cabang and m.produk_id = p.id
                         and m.pesanan_id is not null), 0), 0)
  from produk p
  where p.aktif
  order by p.nama
$$;

-- ---------------------------------------------------------------- pengiriman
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
  if not found or me.role not in ('owner', 'branch_manager', 'supervisor', 'inventory') then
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

-- Kurir mencocokkan muatan: kode pesanan + [{produk_id, qty}] harus sama persis dengan yang
-- dikonfirmasi inventory.
drop function ambil_stop(uuid, text);
create function ambil_stop(p_pengiriman uuid, p_kode text, p_muatan jsonb default null)
returns void
language plpgsql security definer set search_path = public as $$
declare
  p     pengiriman%rowtype;
  st    pengiriman_stop%rowtype;
  k     text := upper(trim(p_kode));
  salah record;
begin
  select * into p from pengiriman where id = p_pengiriman;
  if not found or p.kurir_id <> auth.uid() or not private.kurir_aktif() then
    raise exception 'Pengiriman ini bukan tugas Anda';
  end if;
  if p.status <> 'disiapkan' then raise exception 'Pengiriman sudah berangkat'; end if;

  select s.* into st
    from pengiriman_stop s join pesanan o on o.id = s.pesanan_id
   where s.pengiriman_id = p.id and s.status = 'menunggu' and o.kode = k;
  if not found then raise exception 'Kode % tidak ada di pengiriman ini', k; end if;
  if st.diambil_at is not null then raise exception 'Pesanan % sudah diambil', k; end if;

  if p_muatan is null or jsonb_typeof(p_muatan) <> 'array' or jsonb_array_length(p_muatan) = 0 then
    raise exception 'Centang barang dan isi jumlah yang dimuat';
  end if;
  with harap as (
    select produk_id, sum(qty_siap) as q from pesanan_item where pesanan_id = st.pesanan_id group by produk_id
  ), isi as (
    select (e ->> 'produk_id')::uuid as produk_id, sum((e ->> 'qty')::numeric) as q
      from jsonb_array_elements(p_muatan) e group by 1
  )
  select coalesce(h.produk_id, i.produk_id) as pid, h.q as harap, i.q as isi
    into salah
    from harap h full join isi i on i.produk_id = h.produk_id
   where h.q is distinct from i.q
   limit 1;
  if found then
    raise exception 'Muatan % tidak cocok: seharusnya %, Anda isi %',
      coalesce((select nama from produk where id = salah.pid), 'tak dikenal'),
      coalesce(salah.harap, 0), coalesce(salah.isi, 0);
  end if;

  update pengiriman_stop set diambil_at = now() where id = st.id;
end $$;

-- Berangkat: stok sudah berkurang saat siap angkut, jadi tidak diperiksa lagi di sini.
create or replace function berangkat_pengiriman(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  p pengiriman%rowtype;
begin
  select * into p from pengiriman where id = p_id;
  if not found
     or not ((p.kurir_id = auth.uid() and private.kurir_aktif()) or private.stok_tulis(p.cabang_id)) then
    raise exception 'Pengiriman tidak ditemukan';
  end if;
  if p.status <> 'disiapkan' then raise exception 'Pengiriman sudah berangkat'; end if;
  if exists (select 1 from pengiriman_stop where pengiriman_id = p.id and status = 'menunggu' and diambil_at is null) then
    raise exception 'Masih ada pesanan yang belum dimuat';
  end if;
  update pengiriman set status = 'berangkat', berangkat_at = now() where id = p_id;
end $$;

-- Terkirim hanya menutup tujuan. Gagal mengembalikan stok dan mereset penyiapan pesanan.
create or replace function selesaikan_stop(p_stop uuid, p_terkirim boolean, p_catatan text default null)
returns void
language plpgsql security definer set search_path = public as $$
declare
  s pengiriman_stop%rowtype;
  p pengiriman%rowtype;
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

  if not p_terkirim then
    perform private.kembalikan_stok(s.pesanan_id, 'Gagal kirim, barang kembali');
  end if;

  if not exists (select 1 from pengiriman_stop where pengiriman_id = p.id and status = 'menunggu') then
    update pengiriman set status = 'selesai', selesai_at = now() where id = p.id;
  end if;
end $$;

-- Pembatalan: bila sudah berangkat, barang di truk kembali ke gudang; bila belum, pesanan
-- tetap siap angkut.
create or replace function batalkan_pengiriman(p_pengiriman uuid, p_alasan text) returns void
language plpgsql security definer set search_path = public as $$
declare
  p pengiriman%rowtype;
  s record;
begin
  select * into p from pengiriman where id = p_pengiriman;
  if not found or not private.stok_tulis(p.cabang_id) then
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

-- ---------------------------------------------------------------- hak akses fungsi
revoke execute on function setujui_pesanan(uuid, boolean, text), siapkan_item(uuid, text, numeric),
  konfirmasi_siap(uuid), batalkan_siap(uuid, text), ambil_stop(uuid, text, jsonb)
  from public, anon;
grant execute on function setujui_pesanan(uuid, boolean, text), siapkan_item(uuid, text, numeric),
  konfirmasi_siap(uuid), batalkan_siap(uuid, text), ambil_stop(uuid, text, jsonb)
  to authenticated;
