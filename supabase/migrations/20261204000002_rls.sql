-- Hak akses: role + cabang. Semua dicek di database (RLS), bukan di app.
--
--   owner      : akses semua cabang, kelola cabang, wilayah, potensi, user
--   manajemen  : lihat semua cabang (cabang_id kosong), hanya baca
--   admin      : kelola data & user di cabangnya sendiri
--   sales      : lihat data cabangnya, input customer dan kunjungan

create schema if not exists private;
grant usage on schema private to authenticated;

-- ---------------------------------------------------------------- helper
create function private.my_role() returns user_role
language sql stable security definer set search_path = public as $$
  select role from profiles where id = auth.uid() and aktif
$$;

create function private.my_cabang() returns uuid
language sql stable security definer set search_path = public as $$
  select cabang_id from profiles where id = auth.uid() and aktif
$$;

-- Boleh melihat data cabang c?
create function private.cabang_visible(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles p
    where p.id = auth.uid() and p.aktif
      and (p.cabang_id is null or p.cabang_id = c)
  )
$$;

-- Boleh mengubah data cabang c? (owner: semua; admin: cabangnya)
create function private.cabang_managed(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles p
    where p.id = auth.uid() and p.aktif
      and (p.role = 'owner' or (p.role = 'admin' and p.cabang_id = c))
  )
$$;

-- Boleh menulis customer di cabang c? (owner, admin, sales)
create function private.cabang_writable(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles p
    where p.id = auth.uid() and p.aktif
      and (p.role = 'owner' or (p.role in ('admin', 'sales') and p.cabang_id = c))
  )
$$;

grant execute on all functions in schema private to authenticated;

-- ---------------------------------------------------------------- enable RLS
alter table cabang          enable row level security;
alter table wilayah         enable row level security;
alter table cabang_wilayah  enable row level security;
alter table profiles        enable row level security;
alter table customers       enable row level security;
alter table potensi_wilayah enable row level security;
alter table penjualan       enable row level security;
alter table kunjungan       enable row level security;

-- ---------------------------------------------------------------- cabang
create policy cabang_select on cabang for select to authenticated
  using (private.cabang_visible(id));
create policy cabang_write on cabang for all to authenticated
  using (private.my_role() = 'owner') with check (private.my_role() = 'owner');

-- ---------------------------------------------------------------- wilayah
create policy wilayah_select on wilayah for select to authenticated using (true);
create policy wilayah_write on wilayah for all to authenticated
  using (private.my_role() = 'owner') with check (private.my_role() = 'owner');

create policy cabang_wilayah_select on cabang_wilayah for select to authenticated
  using (private.cabang_visible(cabang_id));
create policy cabang_wilayah_write on cabang_wilayah for all to authenticated
  using (private.my_role() = 'owner') with check (private.my_role() = 'owner');

-- ---------------------------------------------------------------- profiles
create policy profiles_select on profiles for select to authenticated
  using (id = auth.uid() or (cabang_id is null and private.my_role() in ('owner', 'manajemen'))
         or private.cabang_visible(cabang_id));

create policy profiles_owner_write on profiles for all to authenticated
  using (private.my_role() = 'owner') with check (private.my_role() = 'owner');

-- Admin cabang hanya mengelola admin/sales di cabangnya sendiri.
create policy profiles_admin_write on profiles for all to authenticated
  using (private.cabang_managed(cabang_id) and role in ('admin', 'sales'))
  with check (private.cabang_managed(cabang_id) and role in ('admin', 'sales'));

-- ---------------------------------------------------------------- customers
create policy customers_select on customers for select to authenticated
  using (private.cabang_visible(cabang_id));
create policy customers_insert on customers for insert to authenticated
  with check (private.cabang_writable(cabang_id));
create policy customers_update on customers for update to authenticated
  using (private.cabang_writable(cabang_id)) with check (private.cabang_writable(cabang_id));
create policy customers_delete on customers for delete to authenticated
  using (private.cabang_managed(cabang_id));

-- ---------------------------------------------------------------- potensi
create policy potensi_select on potensi_wilayah for select to authenticated using (true);
create policy potensi_write on potensi_wilayah for all to authenticated
  using (private.my_role() = 'owner') with check (private.my_role() = 'owner');

-- ---------------------------------------------------------------- penjualan
create policy penjualan_select on penjualan for select to authenticated
  using (exists (select 1 from customers c
                 where c.id = customer_id and private.cabang_visible(c.cabang_id)));
create policy penjualan_write on penjualan for all to authenticated
  using (exists (select 1 from customers c
                 where c.id = customer_id and private.cabang_managed(c.cabang_id)))
  with check (exists (select 1 from customers c
                      where c.id = customer_id and private.cabang_managed(c.cabang_id)));

-- ---------------------------------------------------------------- kunjungan
create policy kunjungan_select on kunjungan for select to authenticated
  using (exists (select 1 from customers c
                 where c.id = customer_id and private.cabang_visible(c.cabang_id)));
create policy kunjungan_insert on kunjungan for insert to authenticated
  with check (sales_id = auth.uid()
              and exists (select 1 from customers c
                          where c.id = customer_id and private.cabang_writable(c.cabang_id)));
create policy kunjungan_delete on kunjungan for delete to authenticated
  using (exists (select 1 from customers c
                 where c.id = customer_id and private.cabang_managed(c.cabang_id)));

-- Anon tidak boleh menyentuh apa pun.
revoke all on all tables in schema public from anon;
revoke all on all functions in schema public from anon;
