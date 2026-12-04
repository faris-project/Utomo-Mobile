-- Login pakai username. Supabase Auth tetap memakai email; app menerjemahkan
-- username -> email lewat fungsi ini sebelum signInWithPassword.
-- Catatan: fungsi bisa dipanggil sebelum login, jadi siapa pun yang tahu sebuah
-- username bisa mengetahui email akunnya. Cukup untuk uji coba; untuk produksi
-- pertimbangkan email sintetis per username.

alter table profiles add column username text;

alter table profiles add constraint username_format
  check (username is null or username ~ '^[a-z0-9._-]{3,30}$');

create unique index profiles_username_key on profiles (lower(username));

create function public.email_dari_username(p_username text) returns text
language sql stable security definer set search_path = public, auth as $$
  select u.email::text
  from profiles p
  join auth.users u on u.id = p.id
  where lower(p.username) = lower(trim(p_username)) and p.aktif
$$;

revoke execute on function public.email_dari_username(text) from public;
grant execute on function public.email_dari_username(text) to anon, authenticated;
