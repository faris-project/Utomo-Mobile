-- Keamanan akun: (A) sandi awal wajib diganti pemilik akun, (C) jejak perubahan akun.
-- sandi_sementara menyimpan hash sandi awal (hanya bisa dibaca fungsi database, tidak oleh role mana pun
-- lewat API). Akun baru dari tambah_profil masuk ke tabel ini; akun yang sudah ada tidak diminta apa-apa.
-- sandi_sudah_diganti() hanya menghapus penanda bila hash sandi di auth.users memang sudah berbeda.
-- shortcut: penegakan "wajib ganti saat login pertama" ada di app; server hanya membuktikan bahwa
-- sandi sudah berganti. Menolak data sebelum diganti butuh perubahan di semua fungsi pembantu RLS.
-- log_akun: siapa mengubah apa pada akun (tambah, peran, cabang, username, nama, aktif, sandi awal diganti).
-- Dibaca Owner dan HR sesuai cakupan; ditulis hanya oleh trigger.

create table sandi_sementara (
  profile_id uuid primary key references profiles (id) on delete cascade,
  hash_awal  text not null
);
alter table sandi_sementara enable row level security;
revoke all on sandi_sementara from public, anon, authenticated;

create table log_akun (
  id         bigserial primary key,
  profile_id uuid not null,
  nama       text not null,
  oleh       uuid,
  oleh_nama  text,
  aksi       text not null check (aksi in ('tambah', 'ubah', 'sandi_diganti')),
  lama       jsonb,
  baru       jsonb,
  waktu      timestamptz not null default now()
);
create index log_akun_profil_idx on log_akun (profile_id, waktu desc);
create index log_akun_waktu_idx on log_akun (waktu desc);
alter table log_akun enable row level security;
revoke all on log_akun from public, anon;
revoke insert, update, delete on log_akun from authenticated;
grant select on log_akun to authenticated;
create policy log_akun_select on log_akun for select to authenticated
  using (private.owner_aktif() or private.hr_lihat_profil(profile_id));

create function private.catat_log_akun() returns trigger
language plpgsql security definer set search_path = public as $$
declare pelaku text := (select nama from profiles where id = auth.uid());
begin
  if tg_op = 'INSERT' then
    insert into log_akun (profile_id, nama, oleh, oleh_nama, aksi, baru)
    values (new.id, new.nama, auth.uid(), pelaku, 'tambah',
            jsonb_build_object('nama', new.nama, 'role', new.role, 'cabang_id', new.cabang_id,
                               'username', new.username, 'aktif', new.aktif));
  elsif (old.nama, old.role, old.cabang_id, old.username, old.aktif)
        is distinct from (new.nama, new.role, new.cabang_id, new.username, new.aktif) then
    insert into log_akun (profile_id, nama, oleh, oleh_nama, aksi, lama, baru)
    values (new.id, new.nama, auth.uid(), pelaku, 'ubah',
            jsonb_build_object('nama', old.nama, 'role', old.role, 'cabang_id', old.cabang_id,
                               'username', old.username, 'aktif', old.aktif),
            jsonb_build_object('nama', new.nama, 'role', new.role, 'cabang_id', new.cabang_id,
                               'username', new.username, 'aktif', new.aktif));
  end if;
  return new;
end $$;
revoke execute on function private.catat_log_akun() from public, anon, authenticated;
create trigger profiles_log_akun after insert or update on profiles
  for each row execute function private.catat_log_akun();

create function public.harus_ganti_sandi() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from sandi_sementara where profile_id = auth.uid())
$$;

create function public.sandi_sudah_diganti() returns void
language plpgsql security definer set search_path = public, auth as $$
declare h text; s text; nm text;
begin
  select hash_awal into h from sandi_sementara where profile_id = auth.uid();
  if h is null then return; end if;
  select encrypted_password into s from auth.users where id = auth.uid();
  if s is not distinct from h then raise exception 'Sandi belum diganti'; end if;
  delete from sandi_sementara where profile_id = auth.uid();
  select nama into nm from profiles where id = auth.uid();
  insert into log_akun (profile_id, nama, oleh, oleh_nama, aksi) values (auth.uid(), coalesce(nm, '-'), auth.uid(), nm, 'sandi_diganti');
end $$;

revoke all on function public.harus_ganti_sandi(), public.sandi_sudah_diganti() from public, anon;
grant execute on function public.harus_ganti_sandi(), public.sandi_sudah_diganti() to authenticated;

-- tambah_profil: disalin dari definisi produksi; hanya penyimpanan hash sandi awal yang ditambah.
CREATE OR REPLACE FUNCTION public.tambah_profil(p_email text, p_nama text, p_username text, p_role user_role, p_cabang uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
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

  -- Sandi awal dibuat admin: simpan hash-nya supaya bisa dibuktikan bahwa pemilik akun sudah menggantinya.
  insert into sandi_sementara (profile_id, hash_awal)
    select id, encrypted_password from auth.users where id = uid and encrypted_password is not null
  on conflict (profile_id) do update set hash_awal = excluded.hash_awal;
end
$function$;
