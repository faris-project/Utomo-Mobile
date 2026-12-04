-- View untuk app: customer lengkap + nama kecamatan + lat/lng (geography tidak
-- praktis dibaca klien). security_invoker => RLS tetap berlaku.
create view customers_lengkap with (security_invoker = true) as
select c.id, c.cabang_id, c.nama, c.pemilik, c.whatsapp, c.alamat,
       w.nama as kecamatan, c.kategori, c.status, c.produk, c.potensi_omzet,
       c.sales_id,
       st_y(c.lokasi::geometry) as lat,
       st_x(c.lokasi::geometry) as lng
from customers c
left join wilayah w on w.id = c.kecamatan_id;
