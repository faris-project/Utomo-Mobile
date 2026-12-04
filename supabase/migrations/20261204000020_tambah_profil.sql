-- Tautkan akun Authentication yang sudah dibuat ke profil, dari dalam app.
-- Pembuatan akun (email + password) tetap di Supabase Authentication; app tidak
-- memegang service role. Aturan hierarki sama dengan kebijakan profiles_*_write.
create or replace function tambah_profil(
  p_email text, p_nama text, p_username text, p_role user_role, p_cabang uuid
) returns void
language plpgsql security definer set search_path = public, auth as $$
declare
  me  user_role := private.my_role();
  uid uuid;
begin
  if me is null or not (
       me = 'owner'
    or (me = 'branch_manager' and p_cabang = private.my_cabang() and p_role in ('supervisor', 'inventory', 'miles', 'sales'))
    or (me = 'supervisor'     and p_cabang = private.my_cabang() and p_role = 'sales')
  ) then
    raise exception 'Tidak boleh menambah peran ini di cabang ini';
  end if;

  select id into uid from auth.users where lower(email) = lower(trim(p_email));
  if uid is null then
    raise exception 'Akun % belum dibuat di Authentication', p_email;
  end if;

  insert into profiles (id, nama, username, role, cabang_id)
  values (uid, trim(p_nama), nullif(trim(p_username), ''), p_role, p_cabang);
end
$$;

revoke all on function tambah_profil(text, text, text, user_role, uuid) from public;
grant execute on function tambah_profil(text, text, text, user_role, uuid) to authenticated;
