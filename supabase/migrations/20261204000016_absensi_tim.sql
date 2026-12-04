-- Absensi harian (clock in/out), tim, dan pemeriksaan GPS palsu di server.
-- Lapisan: (1) klien menolak mock location Android dan mengirim flag; (2) server menandai
-- jam HP tidak cocok, akurasi buruk, dan lompatan lokasi tak wajar. Klien yang dimodifikasi
-- bisa berbohong soal flag mock, jadi (2) tidak bergantung pada kejujuran klien.

alter table profiles add column atasan_id uuid references profiles (id);
create index profiles_atasan_idx on profiles (atasan_id);

-- Siapa yang boleh melihat riwayat orang lain: BM seluruh cabangnya, supervisor timnya.
create function private.lihat_tim(target uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1
    from profiles me, profiles t
    where me.id = auth.uid() and me.aktif and t.id = target
      and (me.role = 'owner'
           or (me.role = 'branch_manager' and t.cabang_id = me.cabang_id and t.role <> 'owner')
           or (me.role = 'supervisor' and t.atasan_id = me.id))
  )
$$;
grant execute on function private.lihat_tim(uuid) to authenticated;

-- Daftar anggota tim untuk layar riwayat.
create function tim_saya() returns table (id uuid, nama text, role user_role)
language sql stable security definer set search_path = public as $$
  select t.id, t.nama, t.role
  from profiles me join profiles t on t.id <> me.id and t.aktif
  where me.id = auth.uid() and me.aktif
    and ((me.role = 'branch_manager' and t.cabang_id = me.cabang_id and t.role in ('supervisor', 'sales'))
         or (me.role = 'supervisor' and t.atasan_id = me.id))
  order by t.nama
$$;
revoke execute on function tim_saya() from public, anon;
grant execute on function tim_saya() to authenticated;

-- ---------------------------------------------------------------- kunjungan: bukti lokasi
alter table kunjungan
  add column akurasi         numeric(8, 1),
  add column waktu_perangkat timestamptz,
  add column mock            boolean not null default false,
  add column tanda           text[] not null default '{}';

-- ---------------------------------------------------------------- pemeriksaan lokasi
-- Mengembalikan daftar tanda; menolak bila klien melaporkan mock location.
create function periksa_lokasi(
  p_user uuid, p_lokasi geography, p_akurasi numeric, p_waktu_perangkat timestamptz, p_mock boolean
) returns text[]
language plpgsql stable security definer set search_path = public as $$
declare
  tanda text[] := '{}';
  lalu record;
  jarak numeric;
  detik numeric;
begin
  if auth.uid() is not null and p_user <> auth.uid() then
    raise exception 'Hanya boleh memeriksa lokasi sendiri';
  end if;
  if coalesce(p_mock, false) then
    raise exception 'Lokasi palsu (mock location) terdeteksi. Matikan aplikasi lokasi palsu lalu coba lagi.';
  end if;
  if p_lokasi is null then
    raise exception 'Lokasi wajib diisi';
  end if;
  if p_akurasi is null or p_akurasi > 100 then
    tanda := array_append(tanda, 'akurasi_buruk');
  end if;
  if p_waktu_perangkat is null or abs(extract(epoch from now() - p_waktu_perangkat)) > 120 then
    tanda := array_append(tanda, 'jam_tidak_cocok');
  end if;

  -- Kejadian lokasi terakhir (absensi atau kunjungan) dalam 12 jam terakhir.
  select l.lokasi, l.waktu into lalu from (
    select masuk_lokasi as lokasi, masuk_at as waktu from absensi where user_id = p_user and masuk_at > now() - interval '12 hours'
    union all
    select keluar_lokasi, keluar_at from absensi where user_id = p_user and keluar_at > now() - interval '12 hours'
    union all
    select lokasi, waktu from kunjungan where sales_id = p_user and waktu > now() - interval '12 hours'
  ) l where l.lokasi is not null and l.waktu is not null
  order by l.waktu desc limit 1;
  if found then
    jarak := st_distance(lalu.lokasi, p_lokasi);
    detik := greatest(extract(epoch from now() - lalu.waktu), 60);
    if jarak > 1000 and (jarak / detik) * 3.6 > 150 then
      tanda := array_append(tanda, 'lompatan_lokasi');
    end if;
  end if;
  return tanda;
end $$;
revoke execute on function periksa_lokasi(uuid, geography, numeric, timestamptz, boolean) from public, anon;
grant execute on function periksa_lokasi(uuid, geography, numeric, timestamptz, boolean) to authenticated;

-- ---------------------------------------------------------------- absensi
create table absensi (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null references profiles (id),
  cabang_id       uuid not null references cabang (id),
  tanggal         date not null default (now() at time zone 'Asia/Jakarta')::date,
  masuk_at        timestamptz not null default now(),
  masuk_lokasi    geography(Point, 4326),
  masuk_akurasi   numeric(8, 1),
  masuk_tanda     text[] not null default '{}',
  keluar_at       timestamptz,
  keluar_lokasi   geography(Point, 4326),
  keluar_akurasi  numeric(8, 1),
  keluar_tanda    text[] not null default '{}',
  unique (user_id, tanggal)
);
create index absensi_cabang_idx on absensi (cabang_id, tanggal desc);

alter table absensi enable row level security;
create policy absensi_select on absensi for select to authenticated
  using (user_id = auth.uid() or private.lihat_tim(user_id));
-- Tanpa kebijakan tulis: pencatatan hanya lewat clock_in/clock_out.
grant select on absensi to authenticated;
revoke all on absensi from anon;

create function clock_in(
  p_lat double precision, p_lng double precision, p_akurasi numeric,
  p_waktu_perangkat timestamptz, p_mock boolean
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  me profiles%rowtype;
  lok geography := st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography;
  hasil uuid;
begin
  select * into me from profiles where id = auth.uid() and aktif;
  if not found or me.role not in ('sales', 'supervisor', 'branch_manager') then
    raise exception 'Peran Anda tidak memakai absensi';
  end if;
  if me.cabang_id is null then raise exception 'Akun belum punya cabang'; end if;
  insert into absensi (user_id, cabang_id, masuk_lokasi, masuk_akurasi, masuk_tanda)
  values (me.id, me.cabang_id, lok, p_akurasi,
          periksa_lokasi(me.id, lok, p_akurasi, p_waktu_perangkat, p_mock))
  returning id into hasil;
  return hasil;
exception when unique_violation then
  raise exception 'Anda sudah clock in hari ini';
end $$;

create function clock_out(
  p_lat double precision, p_lng double precision, p_akurasi numeric,
  p_waktu_perangkat timestamptz, p_mock boolean
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  lok geography := st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography;
  hasil uuid;
begin
  update absensi
  set keluar_at = now(), keluar_lokasi = lok, keluar_akurasi = p_akurasi,
      keluar_tanda = periksa_lokasi(auth.uid(), lok, p_akurasi, p_waktu_perangkat, p_mock)
  where user_id = auth.uid() and keluar_at is null
    and tanggal = (now() at time zone 'Asia/Jakarta')::date
  returning id into hasil;
  if hasil is null then
    raise exception 'Belum clock in hari ini, atau sudah clock out';
  end if;
  return hasil;
end $$;

revoke execute on function clock_in(double precision, double precision, numeric, timestamptz, boolean),
  clock_out(double precision, double precision, numeric, timestamptz, boolean) from public, anon;
grant execute on function clock_in(double precision, double precision, numeric, timestamptz, boolean),
  clock_out(double precision, double precision, numeric, timestamptz, boolean) to authenticated;

-- ---------------------------------------------------------------- kunjungan: validasi + tanda
create or replace function set_kunjungan_validasi() returns trigger
language plpgsql set search_path = public as $$
declare
  c_lokasi geography;
begin
  -- Data seed/impor (tanpa pengguna login) tidak diperiksa; check-in dari aplikasi selalu.
  if auth.uid() is not null then
    new.tanda := periksa_lokasi(new.sales_id, new.lokasi, new.akurasi, new.waktu_perangkat, new.mock);
  end if;
  select coalesce(lokasi_gps, lokasi) into c_lokasi from customers where id = new.customer_id;
  if new.lokasi is not null and c_lokasi is not null then
    new.jarak_m := round(st_distance(new.lokasi, c_lokasi)::numeric, 1);
    new.valid := new.jarak_m <= 100
                 and not ('lompatan_lokasi' = any (new.tanda) or 'jam_tidak_cocok' = any (new.tanda));
  else
    new.valid := false;
  end if;
  return new;
end $$;
