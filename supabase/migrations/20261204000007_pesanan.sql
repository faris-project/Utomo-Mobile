-- Pesanan sales: katalog produk, pesanan, dan baris item.
-- Alur status: draft -> diajukan -> disetujui | ditolak.
-- Sales mengubah pesanannya selama draft/diajukan; admin cabang yang menyetujui.

create type pesanan_status as enum ('draft', 'diajukan', 'disetujui', 'ditolak');

create table produk (
  id            uuid primary key default gen_random_uuid(),
  kode          text not null unique,
  nama          text not null,
  satuan        text not null,
  harga_default numeric(18, 2) not null check (harga_default >= 0),
  aktif         boolean not null default true
);

create table pesanan (
  id          uuid primary key default gen_random_uuid(),
  customer_id uuid not null references customers (id),
  sales_id    uuid not null references profiles (id),
  cabang_id   uuid not null references cabang (id),
  tanggal     date not null default current_date,
  status      pesanan_status not null default 'draft',
  catatan     text,
  total       numeric(18, 2) not null default 0,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index pesanan_sales_idx on pesanan (sales_id, tanggal desc);
create index pesanan_cabang_status_idx on pesanan (cabang_id, status);
create index pesanan_customer_idx on pesanan (customer_id);

create table pesanan_item (
  id         uuid primary key default gen_random_uuid(),
  pesanan_id uuid not null references pesanan (id) on delete cascade,
  produk_id  uuid not null references produk (id),
  qty        numeric(12, 2) not null check (qty > 0),
  harga      numeric(18, 2) not null check (harga >= 0),
  subtotal   numeric(18, 2) generated always as (qty * harga) stored
);
create index pesanan_item_pesanan_idx on pesanan_item (pesanan_id);

-- ---------------------------------------------------------------- trigger
-- cabang_id dan sales_id mengikuti customer/pemanggil, bukan input klien.
create function set_pesanan_identitas() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  select c.cabang_id into new.cabang_id from customers c where c.id = new.customer_id;
  if new.cabang_id is null then
    raise exception 'Customer tidak ditemukan';
  end if;
  if tg_op = 'INSERT' then
    new.sales_id := auth.uid();
    new.status := 'draft';
    new.total := 0;
  end if;
  new.updated_at := now();
  return new;
end $$;

create trigger pesanan_identitas
before insert or update of customer_id on pesanan
for each row execute function set_pesanan_identitas();

-- Aturan transisi status. Sales: draft <-> diajukan. Admin cabang/owner: diajukan -> disetujui|ditolak.
create function cek_transisi_pesanan() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  peran user_role := private.my_role();
begin
  new.updated_at := now();
  if new.status is not distinct from old.status then
    if old.status in ('disetujui', 'ditolak') then
      raise exception 'Pesanan % tidak bisa diubah lagi', old.status;
    end if;
    return new;
  end if;

  if old.status in ('draft', 'diajukan') and new.status in ('draft', 'diajukan') then
    return new;
  end if;
  if old.status = 'diajukan' and new.status in ('disetujui', 'ditolak')
     and private.cabang_managed(old.cabang_id) then
    return new;
  end if;
  raise exception 'Perubahan status % -> % tidak diizinkan untuk peran %',
    old.status, new.status, peran;
end $$;

create trigger pesanan_transisi
before update on pesanan
for each row execute function cek_transisi_pesanan();

-- Item hanya boleh berubah saat pesanan masih draft/diajukan.
create function cek_item_pesanan() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  pid uuid := coalesce(new.pesanan_id, old.pesanan_id);
  st  pesanan_status;
begin
  select status into st from pesanan where id = pid;
  if st is not null and st not in ('draft', 'diajukan') then
    raise exception 'Item pesanan % tidak bisa diubah', st;
  end if;
  return coalesce(new, old);
end $$;

create trigger pesanan_item_cek
before insert or update or delete on pesanan_item
for each row execute function cek_item_pesanan();

create function hitung_total_pesanan() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  pid uuid := coalesce(new.pesanan_id, old.pesanan_id);
begin
  update pesanan p
  set total = coalesce((select sum(subtotal) from pesanan_item where pesanan_id = pid), 0)
  where p.id = pid;
  return null;
end $$;

create trigger pesanan_item_total
after insert or update or delete on pesanan_item
for each row execute function hitung_total_pesanan();

-- Pesanan disetujui masuk ke omzet bulanan yang dibaca dashboard Analisa.
create function catat_penjualan_dari_pesanan() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'disetujui' and old.status is distinct from 'disetujui' then
    insert into penjualan (customer_id, periode, omzet)
    values (new.customer_id, date_trunc('month', new.tanggal)::date, new.total)
    on conflict (customer_id, periode)
    do update set omzet = penjualan.omzet + excluded.omzet;
  end if;
  return null;
end $$;

create trigger pesanan_ke_penjualan
after update of status on pesanan
for each row execute function catat_penjualan_dari_pesanan();

-- ---------------------------------------------------------------- RLS
alter table produk       enable row level security;
alter table pesanan      enable row level security;
alter table pesanan_item enable row level security;

create policy produk_select on produk for select to authenticated using (true);
create policy produk_write on produk for all to authenticated
  using (private.my_role() = 'owner') with check (private.my_role() = 'owner');

-- Lihat: sales hanya miliknya; admin/owner/manajemen mengikuti cabang.
create policy pesanan_select on pesanan for select to authenticated
  using (
    (private.my_role() = 'sales' and sales_id = auth.uid())
    or (private.my_role() <> 'sales' and private.cabang_visible(cabang_id))
  );

create policy pesanan_insert on pesanan for insert to authenticated
  with check (private.cabang_writable(
    (select c.cabang_id from customers c where c.id = customer_id)));

create policy pesanan_update on pesanan for update to authenticated
  using (
    (sales_id = auth.uid() and status in ('draft', 'diajukan'))
    or private.cabang_managed(cabang_id)
  )
  with check (
    (sales_id = auth.uid() and status in ('draft', 'diajukan'))
    or private.cabang_managed(cabang_id)
  );

create policy pesanan_delete on pesanan for delete to authenticated
  using (
    (sales_id = auth.uid() and status = 'draft')
    or private.cabang_managed(cabang_id)
  );

create policy pesanan_item_select on pesanan_item for select to authenticated
  using (exists (select 1 from pesanan p where p.id = pesanan_id));
create policy pesanan_item_write on pesanan_item for all to authenticated
  using (exists (select 1 from pesanan p where p.id = pesanan_id
                 and ((p.sales_id = auth.uid() and p.status in ('draft', 'diajukan'))
                      or private.cabang_managed(p.cabang_id))))
  with check (exists (select 1 from pesanan p where p.id = pesanan_id
                      and ((p.sales_id = auth.uid() and p.status in ('draft', 'diajukan'))
                           or private.cabang_managed(p.cabang_id))));

grant select, insert, update, delete on produk, pesanan, pesanan_item to authenticated;
revoke all on produk, pesanan, pesanan_item from anon;

-- ---------------------------------------------------------------- seed katalog
-- Harga tiruan untuk uji coba; ganti dengan daftar harga klien.
insert into produk (kode, nama, satuan, harga_default) values
  ('CTRUSS', 'C-Truss', 'batang', 85000),
  ('SPANDEX', 'Spandex', 'lembar', 120000),
  ('BONDEX', 'Bondex', 'lembar', 150000),
  ('RENG', 'Reng', 'batang', 22000),
  ('SCREW', 'Screw', 'dus', 65000);
