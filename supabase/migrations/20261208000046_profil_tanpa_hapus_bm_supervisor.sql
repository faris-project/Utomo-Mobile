-- B-014: BM dan supervisor tidak boleh menghapus profil lewat API (penghapusan berantai ke data
-- HR dan tidak tercatat di log_akun). Policy `for all` dipecah jadi insert dan update dengan
-- ekspresi yang sama; hapus profil tinggal milik Owner (profiles_owner_write). Nonaktifkan akun
-- lewat kolom aktif, bukan hapus.
drop policy profiles_bm_write on profiles;
drop policy profiles_supervisor_write on profiles;

create policy profiles_bm_insert on profiles for insert to authenticated
  with check (private.my_role() = 'branch_manager' and cabang_id = private.my_cabang()
              and role in ('supervisor', 'inventory', 'miles', 'sales'));
create policy profiles_bm_update on profiles for update to authenticated
  using (private.my_role() = 'branch_manager' and cabang_id = private.my_cabang()
         and role in ('supervisor', 'inventory', 'miles', 'sales'))
  with check (private.my_role() = 'branch_manager' and cabang_id = private.my_cabang()
              and role in ('supervisor', 'inventory', 'miles', 'sales'));

create policy profiles_supervisor_insert on profiles for insert to authenticated
  with check (private.my_role() = 'supervisor' and cabang_id = private.my_cabang() and role = 'sales');
create policy profiles_supervisor_update on profiles for update to authenticated
  using (private.my_role() = 'supervisor' and cabang_id = private.my_cabang() and role = 'sales')
  with check (private.my_role() = 'supervisor' and cabang_id = private.my_cabang() and role = 'sales');
