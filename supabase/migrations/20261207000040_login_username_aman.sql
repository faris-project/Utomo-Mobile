-- Login pakai username tanpa membuka email akun. email_dari_username (dari migrasi 006) bisa dipanggil
-- tanpa login dan mengembalikan email asli untuk username mana pun; kunci anon ada di setiap build app.
-- Penggantinya, email_login, hanya mengembalikan email bila sandi yang dikirim benar, jadi penyerang
-- tidak mendapat apa pun tanpa sandi. Karena fungsi ini memeriksa sandi di luar Supabase Auth, ia
-- membatasi sendiri: 8 percobaan salah per username dalam 15 menit, sesudahnya selalu null sampai
-- jendela waktu lewat (orang tetap bisa masuk lewat email). Respons sama untuk username yang tidak
-- ada, nonaktif, atau sandi salah, termasuk waktunya (hash tiruan dihitung bila akun tidak ada).
-- Login memakai email tidak lewat fungsi ini (langsung ke Supabase Auth).
-- shortcut: batas per username, bukan per alamat IP; tambah bila perlu pembatasan per perangkat.

create table percobaan_login (
  kunci text not null,
  waktu timestamptz not null default now()
);
create index percobaan_login_kunci_idx on percobaan_login (kunci, waktu);
alter table percobaan_login enable row level security;
revoke all on percobaan_login from public, anon, authenticated;

create function public.email_login(p_identitas text, p_password text) returns text
language plpgsql security definer set search_path = public, auth, extensions as $$
declare
  k text := lower(trim(coalesce(p_identitas, '')));
  u auth.users%rowtype;
  cocok boolean;
begin
  if k = '' or coalesce(p_password, '') = '' or length(k) > 100 or length(p_password) > 200 then return null; end if;
  delete from percobaan_login where waktu < now() - interval '1 hour';
  if (select count(*) from percobaan_login where kunci = k and waktu > now() - interval '15 minutes') >= 8 then
    return null;
  end if;
  select a.* into u from auth.users a join profiles p on p.id = a.id
   where p.aktif and lower(p.username) = k limit 1;
  if u.id is null then
    -- hitung hash tiruan supaya waktu respons sama dengan akun yang ada
    perform crypt(p_password, '$2a$10$7EqJtq98hPqEX7fNZaFWoOa3yIFNpqPcfC0fD4O5r5hGr5W1Xz3pe');
    cocok := false;
  else
    cocok := u.encrypted_password is not null and u.encrypted_password = crypt(p_password, u.encrypted_password)
             and u.deleted_at is null and (u.banned_until is null or u.banned_until < now())
             and u.email_confirmed_at is not null;
  end if;
  if cocok then
    delete from percobaan_login where kunci = k;
    return u.email::text;
  end if;
  insert into percobaan_login (kunci) values (k);
  return null;
end $$;

revoke all on function public.email_login(text, text) from public;
grant execute on function public.email_login(text, text) to anon, authenticated;

drop function public.email_dari_username(text);
