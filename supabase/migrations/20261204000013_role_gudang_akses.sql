-- Inventory dan Miles terikat satu cabang, hanya membaca data customer dan pesanan
-- (cabang_writable tidak memuat mereka). BM mengelola akun mereka.
drop policy profiles_bm_write on profiles;
create policy profiles_bm_write on profiles for all to authenticated
  using (private.my_role() = 'branch_manager' and cabang_id = private.my_cabang()
         and role in ('supervisor', 'inventory', 'miles', 'sales'))
  with check (private.my_role() = 'branch_manager' and cabang_id = private.my_cabang()
              and role in ('supervisor', 'inventory', 'miles', 'sales'));
