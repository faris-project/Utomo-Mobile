-- Hak akses hierarki.
--   owner          : semua cabang, semua pengaturan
--   branch_manager : satu cabang; atur katalog produk, kelola supervisor dan sales cabangnya
--   supervisor     : satu cabang; setujui pesanan, kelola data customer, kelola sales cabangnya
--   sales          : satu cabang; input customer, kunjungan, pesanan sendiri
-- 'manajemen' tidak dipakai lagi: profilnya dinonaktifkan (nilai enum dibiarkan agar data lama tetap valid).

update profiles set aktif = false where role = 'manajemen';

-- "Mengelola data cabang c": owner, BM, dan supervisor cabang itu (dulu: admin).
create or replace function private.cabang_managed(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles p
    where p.id = auth.uid() and p.aktif
      and (p.role = 'owner' or (p.role in ('branch_manager', 'supervisor') and p.cabang_id = c))
  )
$$;

create or replace function private.cabang_writable(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles p
    where p.id = auth.uid() and p.aktif
      and (p.role = 'owner'
           or (p.role in ('branch_manager', 'supervisor', 'sales') and p.cabang_id = c))
  )
$$;

-- Pengaturan (katalog produk): owner dan branch manager.
create or replace function private.bisa_atur() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(private.my_role() in ('owner', 'branch_manager'), false)
$$;
grant execute on function private.bisa_atur() to authenticated;

drop policy produk_write on produk;
create policy produk_write on produk for all to authenticated
  using (private.bisa_atur()) with check (private.bisa_atur());

-- Kelola user: BM mengelola supervisor dan sales di cabangnya; supervisor hanya sales.
drop policy profiles_admin_write on profiles;
create policy profiles_bm_write on profiles for all to authenticated
  using (private.my_role() = 'branch_manager' and cabang_id = private.my_cabang()
         and role in ('supervisor', 'sales'))
  with check (private.my_role() = 'branch_manager' and cabang_id = private.my_cabang()
              and role in ('supervisor', 'sales'));
create policy profiles_supervisor_write on profiles for all to authenticated
  using (private.my_role() = 'supervisor' and cabang_id = private.my_cabang() and role = 'sales')
  with check (private.my_role() = 'supervisor' and cabang_id = private.my_cabang() and role = 'sales');
