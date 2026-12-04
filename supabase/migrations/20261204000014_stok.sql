-- Stok per cabang sebagai buku mutasi: hanya ditambah, tidak diubah atau dihapus.
--   masuk   : barang diterima (qty > 0)
--   keluar  : barang dimuat untuk pengiriman (qty < 0), terkait pesanan
--   koreksi : hasil opname, selisih bertanda (+/-)
-- Saldo = jumlah mutasi. "Dipesan" = qty pesanan disetujui yang belum dikeluarkan.

create type mutasi_jenis as enum ('masuk', 'keluar', 'koreksi');

create table stok_mutasi (
  id         uuid primary key default gen_random_uuid(),
  cabang_id  uuid not null references cabang (id),
  produk_id  uuid not null references produk (id),
  jenis      mutasi_jenis not null,
  qty        numeric(12, 2) not null,
  catatan    text,
  pesanan_id uuid references pesanan (id),
  created_by uuid not null default auth.uid() references profiles (id),
  created_at timestamptz not null default now(),
  constraint qty_sesuai_jenis check (
    qty <> 0 and ((jenis = 'masuk' and qty > 0) or (jenis = 'keluar' and qty < 0) or jenis = 'koreksi')
  )
);
create index stok_mutasi_cari_idx on stok_mutasi (cabang_id, produk_id, created_at desc);

create function private.stok_tulis(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles p
    where p.id = auth.uid() and p.aktif
      and (p.role = 'owner'
           or (p.role in ('branch_manager', 'supervisor', 'inventory') and p.cabang_id = c))
  )
$$;
grant execute on function private.stok_tulis(uuid) to authenticated;

alter table stok_mutasi enable row level security;
create policy stok_select on stok_mutasi for select to authenticated
  using (private.cabang_visible(cabang_id));
create policy stok_insert on stok_mutasi for insert to authenticated
  with check (private.stok_tulis(cabang_id) and created_by = auth.uid()
              and jenis in ('masuk', 'koreksi'));
-- 'keluar' hanya lewat fungsi pengiriman (tahap berikutnya), bukan input langsung.

grant select, insert on stok_mutasi to authenticated;
revoke all on stok_mutasi from anon;

-- Stok semua produk di satu cabang (security invoker: RLS tetap berlaku).
create function stok_cabang(p_cabang uuid) returns table (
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
                       where m.cabang_id = p_cabang and m.produk_id = p.id and m.jenis = 'keluar'
                         and m.pesanan_id is not null), 0), 0)
  from produk p
  where p.aktif
  order by p.nama
$$;
revoke execute on function stok_cabang(uuid) from public, anon;
grant execute on function stok_cabang(uuid) to authenticated;
