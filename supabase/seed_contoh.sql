-- DATA CONTOH untuk fitur gudang, absensi, dan data customer lama. Semuanya tiruan.
-- Aman dijalankan ulang. Dijalankan SETELAH seed.sql dan migrasi 001-017.
-- Penanda: catatan '[CONTOH]' (stok, kunjungan); customer tetap is_dummy.
-- Hapus: delete from kunjungan where catatan = '[CONTOH]'; delete from stok_mutasi where catatan = '[CONTOH]';
--        delete from absensi where masuk_tanda is not null and user_id in (select id from profiles where username in ('sales.pbg','spv.pbg','bm.pbg'));
begin;

-- 1. Sales trial berada di bawah supervisor trial; sales trial memegang 60 customer.
update profiles set atasan_id = (select id from profiles where username = 'spv.pbg')
where username = 'sales.pbg';

update customers set sales_id = (select id from profiles where username = 'sales.pbg')
where id in (
  select id from customers where is_dummy and sales_id is null order by id limit 60
);

-- 2. Data customer sistem lama pada customer dummy yang belum punya kode.
with urut as (
  select id, row_number() over (order by id) n from customers where is_dummy and kode_customer is null
)
update customers c set
  kode_customer = 'CTH-' || lpad(u.n::text, 4, '0'),
  desa = 'Desa Contoh ' || (1 + u.n % 12),
  kota_kab = 'Purbalingga',
  provinsi = 'Jawa Tengah',
  kode_sls = '330301' || lpad((1 + u.n % 9)::text, 4, '0'),
  sls = 'RT ' || lpad((1 + u.n % 8)::text, 2, '0') || ' RW ' || lpad((1 + u.n % 5)::text, 2, '0'),
  -- separuh punya titik GPS lapangan yang bergeser sedikit dari titik terdaftar
  lokasi_gps = case when u.n % 2 = 0 and c.lokasi is not null then
    st_setsrid(st_makepoint(st_x(c.lokasi::geometry) + 0.0003, st_y(c.lokasi::geometry) - 0.0002), 4326)::geography
  end
from urut u where c.id = u.id;

-- 3. Stok awal per produk untuk cabang Purbalingga (sekali saja).
insert into stok_mutasi (cabang_id, produk_id, jenis, qty, catatan, created_by)
select cb.id, p.id, 'masuk', 100 + (row_number() over (order by p.kode)) * 50, '[CONTOH]',
       (select id from profiles where username = 'bm.pbg')
from produk p cross join (select id from cabang where kode = 'PBG') cb
where not exists (select 1 from stok_mutasi where catatan = '[CONTOH]');

-- 4. Absensi 7 hari terakhir untuk sales, supervisor, dan BM trial; beberapa bertanda.
insert into absensi (user_id, cabang_id, tanggal, masuk_at, masuk_lokasi, masuk_akurasi, masuk_tanda,
                     keluar_at, keluar_lokasi, keluar_akurasi, keluar_tanda)
select p.id, p.cabang_id, d::date,
       d + time '08:00' + make_interval(mins => (abs(hashtext(p.username || d::text)) % 25)),
       st_setsrid(st_makepoint(109.364, -7.388), 4326)::geography, 12,
       case when abs(hashtext(p.username || d::text)) % 9 = 0 then array['jam_tidak_cocok'] else '{}' end,
       d + time '16:00' + make_interval(mins => (abs(hashtext(d::text || p.username)) % 40)),
       st_setsrid(st_makepoint(109.364, -7.388), 4326)::geography, 15, '{}'
from profiles p
cross join generate_series(current_date - 7, current_date - 1, interval '1 day') d
where p.username in ('sales.pbg', 'spv.pbg', 'bm.pbg')
on conflict (user_id, tanggal) do nothing;

-- 5. Riwayat kunjungan sales trial (30), sebagian jauh dari customer, satu bertanda.
insert into kunjungan (customer_id, sales_id, waktu, lokasi, akurasi, waktu_perangkat, tanda, catatan)
select c.id, c.sales_id,
       now() - make_interval(days => (1 + n % 12)::int, hours => (n % 7)::int),
       st_setsrid(st_makepoint(
         st_x(coalesce(c.lokasi_gps, c.lokasi)::geometry) + case when n % 4 = 0 then 0.003 else 0.0004 end,
         st_y(coalesce(c.lokasi_gps, c.lokasi)::geometry)), 4326)::geography,
       10 + n % 20,
       now() - make_interval(days => (1 + n % 12)::int, hours => (n % 7)::int),
       case when n = 7 then array['lompatan_lokasi'] else '{}' end,
       '[CONTOH]'
from (
  select c.*, row_number() over (order by c.id) n
  from customers c
  where c.sales_id = (select id from profiles where username = 'sales.pbg') and coalesce(c.lokasi_gps, c.lokasi) is not null
  limit 30
) c
where not exists (select 1 from kunjungan where catatan = '[CONTOH]');

commit;
