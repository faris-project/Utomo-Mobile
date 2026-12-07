-- Libur nasional 2027 menurut SKB 3 Menteri (ditandatangani 15 September 2026), 18 hari.
-- Sumber: pemberitaan detik.com atas SKB; belum dicocokkan dengan PDF resmi Kemenko PMK, jadi HR
-- sebaiknya memeriksanya. Cuti bersama (8 hari, fakultatif untuk swasta) sengaja tidak dimasukkan:
-- HR memutuskan per perusahaan lewat Kebijakan > Hari libur nasional. Aman dijalankan ulang.
insert into hari_libur (tanggal, nama, dibuat_oleh)
select v.tanggal::date, v.nama, o.id
from (values
  ('2027-01-01', 'Tahun Baru 2027 Masehi'),
  ('2027-01-05', 'Isra Mikraj Nabi Muhammad SAW'),
  ('2027-02-06', 'Tahun Baru Imlek 2578'),
  ('2027-03-08', 'Hari Suci Nyepi Tahun Baru Saka 1949'),
  ('2027-03-10', 'Idul Fitri 1448 H'),
  ('2027-03-11', 'Idul Fitri 1448 H'),
  ('2027-03-26', 'Wafat Yesus Kristus'),
  ('2027-03-28', 'Kebangkitan Yesus Kristus'),
  ('2027-05-01', 'Hari Buruh Internasional'),
  ('2027-05-06', 'Kenaikan Yesus Kristus'),
  ('2027-05-17', 'Idul Adha 1448 H'),
  ('2027-05-20', 'Hari Raya Waisak 2571'),
  ('2027-06-01', 'Hari Lahir Pancasila'),
  ('2027-06-06', 'Tahun Baru Islam 1449 H'),
  ('2027-08-15', 'Maulid Nabi Muhammad SAW'),
  ('2027-08-17', 'Hari Kemerdekaan Republik Indonesia'),
  ('2027-12-25', 'Kelahiran Yesus Kristus'),
  ('2027-12-26', 'Isra Mikraj Nabi Muhammad SAW')
) as v(tanggal, nama)
cross join lateral (select id from profiles where role = 'owner' and aktif order by created_at limit 1) o
on conflict (tanggal) do nothing;
