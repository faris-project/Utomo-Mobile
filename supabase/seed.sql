-- DATA TIRUAN untuk uji coba Purbalingga. Semua customer bertanda is_dummy = true.
-- Titik pusat kecamatan hanya PERKIRAAN KASAR (bukan batas resmi); customer dan
-- omzet dibuat acak. Hapus dengan: delete from customers where is_dummy;

select setseed(0.42);

insert into cabang (kode, nama) values ('PBG', 'Cabang Purbalingga');

insert into wilayah (tingkat, kode, nama)
values ('kabupaten', '3303', 'Purbalingga');

insert into wilayah (tingkat, nama, parent_id)
select 'kecamatan', k, (select id from wilayah where kode = '3303')
from unnest(array[
  'Bobotsari','Bojongsari','Bukateja','Kaligondang','Kalimanah','Karanganyar',
  'Karangjambu','Karangmoncol','Karangreja','Kejobong','Kemangkon','Kertanegara',
  'Kutasari','Mrebet','Padamara','Pengadegan','Purbalingga','Rembang'
]) as k;

insert into cabang_wilayah (cabang_id, wilayah_id)
select (select id from cabang where kode = 'PBG'), id
from wilayah where tingkat = 'kecamatan';

-- Potensi target per kecamatan (dummy): toko bangunan, kontraktor, aplikator.
insert into potensi_wilayah (wilayah_id, kategori, jumlah)
select w.id, k.kategori, (5 + floor(random() * 30))::int
from wilayah w
cross join (values ('toko_bangunan'::customer_kategori),
                   ('kontraktor'), ('aplikator')) as k(kategori)
where w.tingkat = 'kecamatan';

-- Pusat perkiraan kecamatan (lat, lng) untuk sebar titik dummy.
create temp table pusat (nama text, lat float8, lng float8, bobot int);
insert into pusat values
  ('Purbalingga',-7.388,109.364,10), ('Kalimanah',-7.400,109.310,8),
  ('Padamara',-7.430,109.400,6),     ('Kutasari',-7.350,109.300,6),
  ('Bojongsari',-7.370,109.330,5),   ('Mrebet',-7.280,109.330,4),
  ('Bobotsari',-7.270,109.410,4),    ('Karanganyar',-7.340,109.430,3),
  ('Kaligondang',-7.420,109.250,3),  ('Kemangkon',-7.480,109.380,3),
  ('Bukateja',-7.470,109.440,2),     ('Kejobong',-7.400,109.480,2),
  ('Pengadegan',-7.380,109.520,1),   ('Rembang',-7.230,109.380,1),
  ('Karangmoncol',-7.300,109.480,1), ('Karangreja',-7.250,109.280,0),
  ('Karangjambu',-7.220,109.440,0),  ('Kertanegara',-7.320,109.260,1);

with gen as (
  select g, p.nama as kec, p.lat, p.lng
  from generate_series(1, 400) g
  cross join lateral (
    select * from (
      select pu.*, sum(pu.bobot) over (order by pu.nama) as kum,
             sum(pu.bobot) over () as total
      from pusat pu
    ) s
    where s.bobot > 0
      and s.kum - s.bobot <= (hashtext(g::text) & 2147483647) % s.total
      and (hashtext(g::text) & 2147483647) % s.total < s.kum
    limit 1
  ) p
)
insert into customers (cabang_id, nama, pemilik, whatsapp, alamat, kecamatan_id,
                       kategori, produk, potensi_omzet, status, lokasi, is_dummy)
select (select id from cabang where kode = 'PBG'),
       '[DUMMY] ' || initcap(kat::text) || ' ' || g,
       'Pemilik ' || g,
       '08' || lpad((1000000000 + g * 7919)::text, 10, '0'),
       'Kec. ' || kec || ', Purbalingga',
       (select id from wilayah where nama = kec and tingkat = 'kecamatan'),
       kat,
       '{}'::text[],  -- diisi di update di bawah
       (5 + (g % 20)) * 1000000,
       (array['aktif','aktif','aktif','pasif','prospek'])[1 + (g % 5)]::customer_status,
       st_setsrid(st_makepoint(lng + (random() - 0.5) * 0.04,
                               lat + (random() - 0.5) * 0.04), 4326)::geography,
       true
from (
  select g, kec, lat, lng,
         (array['toko_bangunan','toko_bangunan','kontraktor','aplikator',
                'subdistributor','proyek'])[1 + (g % 6)]::customer_kategori as kat
  from gen
) x;

-- Perbaiki kolom produk (array) agar berisi 1-3 produk.
update customers set produk = (
  select array_agg(p) from (
    select (array['C-Truss','Spandex','Bondex','Reng','Screw'])[1 + ((abs(hashtext(id::text)) + i) % 5)] as p
    from generate_series(0, abs(hashtext(id::text)) % 3) i
  ) q
) where is_dummy;

-- Omzet 6 bulan terakhir untuk customer aktif.
insert into penjualan (customer_id, periode, omzet)
select c.id, (date_trunc('month', current_date) - make_interval(months => m))::date,
       round((c.potensi_omzet * (0.3 + random() * 0.9))::numeric, -3)
from customers c cross join generate_series(0, 5) m
where c.is_dummy and c.status = 'aktif';
