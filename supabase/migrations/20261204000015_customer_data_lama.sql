-- Menyesuaikan customer dengan struktur sistem lama:
--   KODE CUSTOMER -> kode_customer      DESA -> desa           KOTA/KAB -> kota_kab
--   PROVINSI -> provinsi                KODE SLS / SLS -> kode_sls / sls
--   LATITUDE/LONGITUDE -> lokasi (titik terdaftar)
--   GPS-LATITUDE/GPS-LONGITUDE -> lokasi_gps (titik hasil GPS di lapangan)
-- Kecamatan tidak ada di data lama: diturunkan dari koordinat oleh trigger yang sudah ada.

alter table customers
  add column kode_customer text,
  add column desa          text,
  add column kota_kab      text,
  add column provinsi      text,
  add column kode_sls      text,
  add column sls           text,
  add column lokasi_gps    geography(Point, 4326);

create unique index customers_kode_key on customers (cabang_id, lower(kode_customer))
  where kode_customer is not null;

create or replace view customers_lengkap with (security_invoker = true) as
select c.id, c.cabang_id, c.nama, c.pemilik, c.whatsapp, c.alamat,
       w.nama as kecamatan, c.kategori, c.status, c.produk, c.potensi_omzet,
       c.sales_id,
       st_y(c.lokasi::geometry) as lat,
       st_x(c.lokasi::geometry) as lng,
       c.kode_customer, c.desa, c.kota_kab, c.provinsi, c.kode_sls, c.sls,
       st_y(c.lokasi_gps::geometry) as lat_gps,
       st_x(c.lokasi_gps::geometry) as lng_gps
from customers c
left join wilayah w on w.id = c.kecamatan_id;
