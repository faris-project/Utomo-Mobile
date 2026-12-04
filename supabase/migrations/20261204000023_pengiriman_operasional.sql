-- Menutup celah operasional pengiriman yang ditemukan simulasi (supabase/tests/60_skenario_operasional.sql):
--   * berangkat memeriksa stok (saldo dikurangi muatan yang masih di jalan)
--   * kurir nonaktif / sudah bukan kurir tidak bisa mengambil, berangkat, atau menutup tujuan
--   * selesaikan_stop menolak hasil NULL dan membedakan pesan "sudah selesai"
--   * ganti_kurir (sebelum berangkat) dan batalkan_pengiriman (sebelum atau sesudah berangkat)
--   * pesanan disetujui tidak bisa dihapus (omzetnya sudah tercatat); kode pesanan tidak bisa diganti

create function private.kurir_aktif() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and aktif and role = 'miles')
$$;
grant execute on function private.kurir_aktif() to authenticated;

-- ---------------------------------------------------------------- ambil
create or replace function ambil_stop(p_pengiriman uuid, p_kode text) returns void
language plpgsql security definer set search_path = public as $$
declare
  p  pengiriman%rowtype;
  st pengiriman_stop%rowtype;
  k  text := upper(trim(p_kode));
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

  update pengiriman_stop set diambil_at = now() where id = st.id;
end $$;

-- ---------------------------------------------------------------- berangkat
-- Stok tersedia = saldo gudang dikurangi barang pengiriman lain yang sudah berangkat tetapi
-- belum terkirim. Kunci per cabang supaya dua pengiriman tidak lolos bersamaan.
create or replace function berangkat_pengiriman(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  p pengiriman%rowtype;
  kurang record;
begin
  select * into p from pengiriman where id = p_id;
  if not found
     or not ((p.kurir_id = auth.uid() and private.kurir_aktif()) or private.stok_tulis(p.cabang_id)) then
    raise exception 'Pengiriman tidak ditemukan';
  end if;
  if p.status <> 'disiapkan' then raise exception 'Pengiriman sudah berangkat'; end if;
  if exists (select 1 from pengiriman_stop where pengiriman_id = p.id and status = 'menunggu' and diambil_at is null) then
    raise exception 'Masih ada pesanan yang belum diambil';
  end if;

  perform pg_advisory_xact_lock(hashtext(p.cabang_id::text));

  with butuh as (
    select i.produk_id, sum(i.qty) as qty
      from pengiriman_stop s join pesanan_item i on i.pesanan_id = s.pesanan_id
     where s.pengiriman_id = p.id and s.status = 'menunggu'
     group by i.produk_id
  ), di_jalan as (
    select i.produk_id, sum(i.qty) as qty
      from pengiriman g
      join pengiriman_stop s on s.pengiriman_id = g.id and s.status = 'menunggu'
      join pesanan_item i on i.pesanan_id = s.pesanan_id
     where g.cabang_id = p.cabang_id and g.status = 'berangkat'
     group by i.produk_id
  )
  select pr.nama, b.qty as butuh,
         coalesce((select sum(m.qty) from stok_mutasi m
                    where m.cabang_id = p.cabang_id and m.produk_id = b.produk_id), 0)
           - coalesce(j.qty, 0) as tersedia
    into kurang
    from butuh b
    join produk pr on pr.id = b.produk_id
    left join di_jalan j on j.produk_id = b.produk_id
   where b.qty > coalesce((select sum(m.qty) from stok_mutasi m
                            where m.cabang_id = p.cabang_id and m.produk_id = b.produk_id), 0)
                 - coalesce(j.qty, 0)
   order by pr.nama
   limit 1;
  if found then
    raise exception 'Stok % kurang: butuh %, tersedia %', kurang.nama, kurang.butuh, greatest(kurang.tersedia, 0);
  end if;

  update pengiriman set status = 'berangkat', berangkat_at = now() where id = p_id;
end $$;

-- ---------------------------------------------------------------- selesaikan tujuan
create or replace function selesaikan_stop(p_stop uuid, p_terkirim boolean, p_catatan text default null)
returns void
language plpgsql security definer set search_path = public as $$
declare
  s pengiriman_stop%rowtype;
  p pengiriman%rowtype;
  o pesanan%rowtype;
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

  -- Barang sudah di tangan customer; bila saldo gudang ternyata kurang, saldo menjadi negatif
  -- dan selisihnya terlihat saat hitung stok.
  if p_terkirim then
    select * into o from pesanan where id = s.pesanan_id;
    insert into stok_mutasi (cabang_id, produk_id, jenis, qty, pesanan_id, catatan)
    select o.cabang_id, i.produk_id, 'keluar', -i.qty, o.id, 'Pengiriman'
      from pesanan_item i where i.pesanan_id = o.id;
  end if;

  if not exists (select 1 from pengiriman_stop where pengiriman_id = p.id and status = 'menunggu') then
    update pengiriman set status = 'selesai', selesai_at = now() where id = p.id;
  end if;
end $$;

-- ---------------------------------------------------------------- ganti kurir
create function ganti_kurir(p_pengiriman uuid, p_kurir uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  p pengiriman%rowtype;
begin
  select * into p from pengiriman where id = p_pengiriman;
  if not found or not private.stok_tulis(p.cabang_id) then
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

-- ---------------------------------------------------------------- batalkan pengiriman
-- Tujuan yang belum selesai menjadi gagal dengan alasan pembatalan, sehingga pesanannya bebas
-- dijadwalkan ulang. Tujuan yang sudah terkirim tidak disentuh.
create function batalkan_pengiriman(p_pengiriman uuid, p_alasan text) returns void
language plpgsql security definer set search_path = public as $$
declare
  p pengiriman%rowtype;
begin
  select * into p from pengiriman where id = p_pengiriman;
  if not found or not private.stok_tulis(p.cabang_id) then
    raise exception 'Pengiriman tidak ditemukan';
  end if;
  if p.status = 'selesai' then raise exception 'Pengiriman sudah selesai'; end if;
  if coalesce(trim(p_alasan), '') = '' then raise exception 'Isi alasan pembatalan'; end if;

  update pengiriman_stop
     set status = 'gagal', catatan = 'Dibatalkan: ' || trim(p_alasan), selesai_at = now()
   where pengiriman_id = p.id and status = 'menunggu';
  update pengiriman set status = 'selesai', selesai_at = now() where id = p.id;
end $$;

revoke execute on function ganti_kurir(uuid, uuid), batalkan_pengiriman(uuid, text) from public, anon;
grant execute on function ganti_kurir(uuid, uuid), batalkan_pengiriman(uuid, text) to authenticated;

-- ---------------------------------------------------------------- pesanan
-- Pesanan disetujui sudah masuk omzet dan stok "dipesan"; menghapusnya akan menyisakan omzet.
drop policy pesanan_delete on pesanan;
create policy pesanan_delete on pesanan for delete to authenticated
  using (
    (sales_id = auth.uid() and status = 'draft')
    or (private.cabang_managed(cabang_id) and status <> 'disetujui')
  );

create function cek_kode_pesanan() returns trigger
language plpgsql as $$
begin
  if new.kode is distinct from old.kode then
    raise exception 'Kode pesanan tidak bisa diubah';
  end if;
  return new;
end $$;
create trigger pesanan_kode_tetap
before update of kode on pesanan
for each row execute function cek_kode_pesanan();
