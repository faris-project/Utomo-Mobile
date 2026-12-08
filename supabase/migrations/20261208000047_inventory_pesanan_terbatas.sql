-- Inventory hanya melihat pesanan yang perlu ia tangani di gudang dan customer dari pesanan itu,
-- tidak lagi semua customer dan pesanan cabangnya. Pola sama dengan 042 (kurir).
-- Pesanan terlihat: disetujui (perlu disiapkan, siap angkut, terkirim), atau dibatalkan
-- yang barangnya pernah keluar gudang (ada mutasi stok), supaya retur dan riwayat stok terbaca.

create function private.adalah_inventory() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and aktif and role = 'inventory')
$$;

create function private.inventory_lihat_pesanan(p_pesanan uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from pesanan p
    where p.id = p_pesanan
      and (p.status = 'disetujui'
           or (p.status = 'dibatalkan'
               and exists (select 1 from stok_mutasi m where m.pesanan_id = p.id)))
  )
$$;

create function private.inventory_lihat_customer(p_customer uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from pesanan p where p.customer_id = p_customer and private.inventory_lihat_pesanan(p.id)
  )
$$;

create or replace function private.lihat_customer(c uuid, pemegang uuid, cid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select case
    when private.adalah_kurir()
      then private.lihat_customer(c, pemegang) and private.kurir_lihat_customer(cid)
    when private.adalah_inventory()
      then private.lihat_customer(c, pemegang) and private.inventory_lihat_customer(cid)
    else private.lihat_customer(c, pemegang) end
$$;

create or replace function private.lihat_pesanan_baris(c uuid, pemegang uuid, pid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select case
    when private.adalah_kurir()
      then private.lihat_customer(c, pemegang) and private.kurir_lihat_pesanan(pid)
    when private.adalah_inventory()
      then private.lihat_customer(c, pemegang) and private.inventory_lihat_pesanan(pid)
    else private.lihat_customer(c, pemegang) end
$$;

grant execute on function private.adalah_inventory(), private.inventory_lihat_pesanan(uuid),
  private.inventory_lihat_customer(uuid) to authenticated;
