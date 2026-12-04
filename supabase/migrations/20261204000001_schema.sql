-- Utomo Mobile: skema inti (1 perusahaan = 1 project Supabase).
-- Cabang dikelola dari dalam app; data dibatasi per cabang lewat RLS (migrasi 2).

create extension if not exists postgis;

-- ---------------------------------------------------------------- enums
create type user_role as enum ('owner', 'manajemen', 'admin', 'sales');

create type customer_kategori as enum (
  'toko_bangunan', 'distributor', 'subdistributor',
  'aplikator', 'kontraktor', 'proyek'
);

create type customer_status as enum ('aktif', 'pasif', 'prospek', 'belum_tergarap');

create type wilayah_tingkat as enum ('kabupaten', 'kecamatan');

-- ---------------------------------------------------------------- cabang
create table cabang (
  id         uuid primary key default gen_random_uuid(),
  kode       text not null unique,
  nama       text not null,
  aktif      boolean not null default true,
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------- wilayah
-- geom boleh kosong dulu (batas wilayah dimuat terpisah dari GeoJSON).
create table wilayah (
  id         uuid primary key default gen_random_uuid(),
  tingkat    wilayah_tingkat not null,
  kode       text unique,
  nama       text not null,
  parent_id  uuid references wilayah (id),
  geom       geometry(MultiPolygon, 4326),
  created_at timestamptz not null default now(),
  constraint kecamatan_punya_parent check (tingkat = 'kabupaten' or parent_id is not null)
);
create index wilayah_geom_idx on wilayah using gist (geom);
create index wilayah_parent_idx on wilayah (parent_id);

-- Kecamatan mana saja yang menjadi cakupan sebuah cabang.
create table cabang_wilayah (
  cabang_id  uuid not null references cabang (id) on delete cascade,
  wilayah_id uuid not null references wilayah (id) on delete cascade,
  primary key (cabang_id, wilayah_id)
);
create index cabang_wilayah_wilayah_idx on cabang_wilayah (wilayah_id);

-- ---------------------------------------------------------------- profiles
-- cabang_id kosong = akses semua cabang (hanya untuk owner/manajemen).
create table profiles (
  id         uuid primary key references auth.users (id) on delete cascade,
  nama       text not null,
  role       user_role not null default 'sales',
  cabang_id  uuid references cabang (id),
  aktif      boolean not null default true,
  created_at timestamptz not null default now(),
  constraint cabang_wajib_untuk_admin_sales
    check (role in ('owner', 'manajemen') or cabang_id is not null)
);

-- ---------------------------------------------------------------- customers
create table customers (
  id               uuid primary key default gen_random_uuid(),
  cabang_id        uuid not null references cabang (id),
  nama             text not null,
  pemilik          text,
  whatsapp         text,
  alamat           text,
  kecamatan_id     uuid references wilayah (id),
  kategori         customer_kategori not null,
  produk           text[] not null default '{}',
  potensi_omzet    numeric(18, 2) not null default 0,
  status           customer_status not null default 'prospek',
  sales_id         uuid references profiles (id),
  lokasi           geography(Point, 4326),
  is_dummy         boolean not null default false,
  created_at       timestamptz not null default now(),
  -- diisi klien (app offline) agar sinkronisasi bisa pakai "perubahan terbaru menang"
  updated_at       timestamptz not null default now()
);
create index customers_lokasi_idx on customers using gist (lokasi);
create index customers_cabang_idx on customers (cabang_id);
create index customers_kecamatan_idx on customers (kecamatan_id);
create index customers_sales_idx on customers (sales_id);

-- ---------------------------------------------------------------- potensi
-- Jumlah target pasar per kecamatan dan kategori (diimpor dari data klien).
create table potensi_wilayah (
  wilayah_id uuid not null references wilayah (id) on delete cascade,
  kategori   customer_kategori not null,
  jumlah     integer not null check (jumlah >= 0),
  primary key (wilayah_id, kategori)
);

-- ---------------------------------------------------------------- penjualan
-- Omzet per customer per bulan (periode = tanggal 1 bulan tsb).
create table penjualan (
  id          uuid primary key default gen_random_uuid(),
  customer_id uuid not null references customers (id) on delete cascade,
  periode     date not null check (periode = date_trunc('month', periode)::date),
  omzet       numeric(18, 2) not null check (omzet >= 0),
  unique (customer_id, periode)
);
create index penjualan_periode_idx on penjualan (periode);

-- ---------------------------------------------------------------- kunjungan
create table kunjungan (
  id          uuid primary key default gen_random_uuid(),
  customer_id uuid not null references customers (id) on delete cascade,
  sales_id    uuid not null references profiles (id),
  waktu       timestamptz not null default now(),
  lokasi      geography(Point, 4326),
  jarak_m     numeric(10, 1),
  valid       boolean not null default false,
  catatan     text,
  hasil       text
);
create index kunjungan_customer_idx on kunjungan (customer_id, waktu desc);
create index kunjungan_sales_idx on kunjungan (sales_id, waktu desc);

-- ---------------------------------------------------------------- trigger
-- Tentukan kecamatan dari koordinat bila batas wilayah tersedia.
-- Bila tidak ada polygon yang cocok, kecamatan_id dibiarkan apa adanya
-- (mis. diisi manual atau dari import) dan tidak ditimpa NULL.
create function set_customer_kecamatan() returns trigger
language plpgsql as $$
declare
  hasil uuid;
begin
  if new.lokasi is not null
     and (tg_op = 'INSERT' or new.lokasi is distinct from old.lokasi) then
    select w.id into hasil
    from wilayah w
    where w.tingkat = 'kecamatan' and w.geom is not null
      and st_covers(w.geom, new.lokasi::geometry)
    limit 1;
    if hasil is not null then
      new.kecamatan_id := hasil;
    end if;
  end if;
  return new;
end $$;

create trigger customers_set_kecamatan
before insert or update on customers
for each row execute function set_customer_kecamatan();

-- Validasi kunjungan: valid bila check-in dalam radius 100 m dari customer.
create function set_kunjungan_validasi() returns trigger
language plpgsql as $$
declare
  c_lokasi geography;
begin
  select lokasi into c_lokasi from customers where id = new.customer_id;
  if new.lokasi is not null and c_lokasi is not null then
    new.jarak_m := round(st_distance(new.lokasi, c_lokasi)::numeric, 1);
    new.valid := new.jarak_m <= 100;
  else
    new.valid := false;
  end if;
  return new;
end $$;

create trigger kunjungan_set_validasi
before insert on kunjungan
for each row execute function set_kunjungan_validasi();
