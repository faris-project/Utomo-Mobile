-- Uji RLS dan fungsi analisa. Jalankan setelah migrasi + seed, sebagai superuser.
-- Setiap pengecekan memakai assert; satu yang gagal menghentikan seluruh uji.
\set ON_ERROR_STOP 1
begin;

-- ---------- setup
insert into cabang (kode, nama) values ('BMS', 'Cabang Banyumas');
insert into auth.users (id) values
  ('00000000-0000-0000-0000-000000000001'), ('00000000-0000-0000-0000-000000000002'),
  ('00000000-0000-0000-0000-000000000003'), ('00000000-0000-0000-0000-000000000004'),
  ('00000000-0000-0000-0000-000000000005'), ('00000000-0000-0000-0000-000000000006');
insert into profiles (id, nama, role, cabang_id) values
  ('00000000-0000-0000-0000-000000000001', 'Owner',     'owner',     null),
  ('00000000-0000-0000-0000-000000000002', 'BM PBG',    'branch_manager', (select id from cabang where kode = 'PBG')),
  ('00000000-0000-0000-0000-000000000003', 'Sales PBG', 'sales',     (select id from cabang where kode = 'PBG')),
  ('00000000-0000-0000-0000-000000000004', 'Sales BMS', 'sales',     (select id from cabang where kode = 'BMS')),
  ('00000000-0000-0000-0000-000000000005', 'Supervisor PBG', 'supervisor',     (select id from cabang where kode = 'PBG'));
insert into customers (cabang_id, nama, kategori)
  select id, 'Toko BMS', 'toko_bangunan' from cabang where kode = 'BMS';

create function pg_temp.as_user(uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', uid, true);
  set local role authenticated;
end $$;

-- security definer: id cabang harus ter-resolve apa adanya walau user uji
-- tidak boleh melihat cabang itu (kalau tidak, hasilnya NULL dan uji "ditolak"
-- bisa lulus karena alasan yang salah).
create function pg_temp.cabang_id(k text) returns uuid language sql security definer as
  $$ select id from cabang where kode = k $$;

-- ---------- RLS: visibilitas
do $$ declare n int; begin
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000001');   -- owner
  select count(*) into n from customers; assert n = 401, 'owner harus lihat semua: ' || n;
  select count(*) into n from cabang;    assert n = 2, 'owner lihat 2 cabang';
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000002');   -- BM PBG
  select count(*) into n from customers; assert n = 400, 'BM hanya cabangnya: ' || n;
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000003');   -- sales PBG
  select count(*) into n from customers; assert n = 400, 'sales PBG hanya cabangnya: ' || n;
  select count(*) into n from cabang;    assert n = 1, 'sales PBG hanya lihat 1 cabang';
  select count(*) into n from profiles;  assert n = 3, 'sales PBG lihat profil cabangnya: ' || n;
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000004');   -- sales BMS
  select count(*) into n from customers; assert n = 1, 'sales BMS hanya 1: ' || n;
  reset role;
end $$;

-- ---------- RLS: penulisan yang harus DITOLAK
do $$ declare ok boolean; begin
  -- sales PBG menulis customer ke cabang BMS
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000003');
  ok := false;
  begin insert into customers (cabang_id, nama, kategori)
        values (pg_temp.cabang_id('BMS'), 'hack', 'toko_bangunan');
  exception when insufficient_privilege then ok := true; end;
  assert ok, 'sales PBG TIDAK boleh menulis ke cabang BMS';
  -- sales membuat cabang
  ok := false;
  begin insert into cabang (kode, nama) values ('X', 'x');
  exception when insufficient_privilege then ok := true; end;
  assert ok, 'sales tidak boleh membuat cabang';
  -- sales menaikkan rolenya sendiri
  update profiles set role = 'owner' where id = '00000000-0000-0000-0000-000000000003';
  reset role;
  assert (select role from profiles where id = '00000000-0000-0000-0000-000000000003') = 'sales',
         'role sales tidak boleh berubah lewat update sendiri';
  -- BM PBG tidak boleh menulis ke cabang lain
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000002');
  ok := false;
  begin insert into customers (cabang_id, nama, kategori)
        values (pg_temp.cabang_id('BMS'), 'x', 'toko_bangunan');
  exception when insufficient_privilege then ok := true; end;
  assert ok, 'BM tidak boleh menulis ke cabang lain';
  -- BM tidak boleh menambah SKU atau mengubah batas bawah; boleh mengatur harga cabangnya
  ok := false;
  begin insert into produk (kode, nama, satuan, harga_default) values ('UJIBM', 'x', 'pcs', 1);
  exception when insufficient_privilege then ok := true; end;
  assert ok, 'BM tidak boleh menambah SKU';
  update produk set harga_minimum = 1 where kode = 'CTRUSS';
  reset role;
  assert (select harga_minimum from produk where kode = 'CTRUSS') > 1, 'BM tidak boleh mengubah batas bawah';
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000002');
  insert into harga_cabang (produk_id, cabang_id, harga)
    select id, pg_temp.cabang_id('PBG'), harga_minimum + 1000 from produk where kode = 'CTRUSS';
  ok := false;
  begin insert into harga_cabang (produk_id, cabang_id, harga)
        select id, pg_temp.cabang_id('PBG'), 1 from produk where kode = 'RENG';
  exception when others then ok := true; end;
  assert ok, 'harga cabang di bawah batas bawah harus ditolak';
  ok := false;
  begin insert into harga_cabang (produk_id, cabang_id, harga)
        select id, pg_temp.cabang_id('BMS'), harga_default from produk where kode = 'RENG';
  exception when insufficient_privilege then ok := true; end;
  assert ok, 'BM tidak boleh mengatur harga cabang lain';
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000005');
  ok := false;
  begin insert into harga_cabang (produk_id, cabang_id, harga)
        select id, pg_temp.cabang_id('PBG'), harga_default from produk where kode = 'SCREW';
  exception when insufficient_privilege then ok := true; end;
  assert ok, 'supervisor tidak boleh mengatur harga';
  reset role;
  -- supervisor PBG membuat owner
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000005');
  ok := false;
  begin insert into profiles (id, nama, role, cabang_id)
        values ('00000000-0000-0000-0000-000000000006', 'x', 'owner', null);
  exception when insufficient_privilege then ok := true; end;
  assert ok, 'supervisor tidak boleh membuat owner';
  reset role;
  -- anon
  set local role anon;
  ok := false;
  begin perform 1 from customers;
  exception when insufficient_privilege then ok := true; end;
  assert ok, 'anon tidak boleh membaca';
  reset role;
end $$;

-- ---------- RLS: penulisan yang harus DIIZINKAN
do $$ declare n int; begin
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000003');
  insert into customers (cabang_id, nama, kategori, lokasi)
    values (pg_temp.cabang_id('PBG'), 'Toko Baru', 'toko_bangunan',
            st_setsrid(st_makepoint(109.364, -7.388), 4326)::geography);
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000005');
  insert into profiles (id, nama, role, cabang_id)
    values ('00000000-0000-0000-0000-000000000006', 'Sales Baru', 'sales', pg_temp.cabang_id('PBG'));
  reset role;
end $$;

-- ---------- kunjungan + validasi radius 100 m
do $$ declare v boolean; ok boolean; cid uuid; begin
  select id into cid from customers where nama = 'Toko Baru';
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000003');
  insert into kunjungan (customer_id, sales_id, lokasi)
    values (cid, auth.uid(), st_setsrid(st_makepoint(109.3641, -7.3881), 4326)::geography);
  insert into kunjungan (customer_id, sales_id, lokasi)
    values (cid, auth.uid(), st_setsrid(st_makepoint(109.42, -7.45), 4326)::geography);
  -- memalsukan sales_id orang lain
  ok := false;
  begin insert into kunjungan (customer_id, sales_id) values (cid, '00000000-0000-0000-0000-000000000004');
  exception when insufficient_privilege then ok := true; end;
  assert ok, 'sales tidak boleh check-in atas nama orang lain';
  reset role;
  assert (select count(*) from kunjungan where valid) = 1, 'dekat = valid';
  assert (select count(*) from kunjungan where not valid) = 1, 'jauh = tidak valid';
end $$;

-- ---------- trigger kecamatan (polygon -> kecamatan_id)
do $$ declare kid uuid; got uuid; begin
  select id into kid from wilayah where nama = 'Purbalingga' and tingkat = 'kecamatan';
  update wilayah set geom = st_multi(st_makeenvelope(109.30, -7.45, 109.40, -7.35, 4326))
    where id = kid;
  insert into customers (cabang_id, nama, kategori, lokasi)
    values (pg_temp.cabang_id('PBG'), 'Dalam polygon', 'aplikator',
            st_setsrid(st_makepoint(109.35, -7.40), 4326)::geography)
    returning kecamatan_id into got;
  assert got = kid, 'trigger harus mengisi kecamatan dari polygon';
  insert into customers (cabang_id, nama, kategori, lokasi, kecamatan_id)
    values (pg_temp.cabang_id('PBG'), 'Luar polygon', 'aplikator',
            st_setsrid(st_makepoint(109.60, -7.10), 4326)::geography, kid)
    returning kecamatan_id into got;
  assert got = kid, 'kecamatan_id manual tidak boleh ditimpa NULL';
end $$;

-- ---------- kontrak dengan app Flutter: view customers_lengkap + insert EWKT
do $$ declare r record; n int; begin
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000003');
  -- persis yang dikirim SupabaseRepository.addCustomer (lokasi sebagai teks EWKT)
  insert into customers (cabang_id, nama, kategori, status, produk, potensi_omzet, sales_id, lokasi)
    values (pg_temp.cabang_id('PBG'), 'Via EWKT', 'toko_bangunan', 'aktif',
            array['C-Truss','Reng'], 7500000, auth.uid(),
            'SRID=4326;POINT(109.3641 -7.3881)');
  select * into r from customers_lengkap where nama = 'Via EWKT';
  assert r.lng between 109.3640 and 109.3642 and r.lat between -7.3882 and -7.3880,
         'EWKT: urutan lng,lat benar: ' || r.lng || ',' || r.lat;
  assert r.produk = array['C-Truss','Reng'], 'produk array terbaca';
  select count(*) into n from customers_lengkap;
  assert n >= 400, 'sales PBG melihat customer cabangnya lewat view: ' || n;
  -- check-in via EWKT, hasil dibaca balik (jarak_m, valid) seperti SupabaseRepository.checkIn
  insert into kunjungan (customer_id, sales_id, lokasi)
    values ((select id from customers where nama = 'Via EWKT'), auth.uid(),
            'SRID=4326;POINT(109.3641 -7.3881)')
    returning jarak_m, valid into r;
  assert r.valid and r.jarak_m < 1, 'check-in tepat di lokasi valid';
  reset role;
  -- view menghormati RLS: sales BMS tidak melihat customer PBG
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000004');
  select count(*) into n from customers_lengkap;
  assert n = 1, 'view customers_lengkap tidak bocor lintas cabang: ' || n;
  reset role;
end $$;

-- ---------- fungsi analisa (sebagai owner)
do $$ declare r record; n int; s numeric; begin
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000001');

  select count(*) into n from analisa_wilayah(pg_temp.cabang_id('PBG'));
  assert n = 18, 'analisa_wilayah: 18 kecamatan Purbalingga, dapat ' || n;

  select sum(jumlah_customer) into n from analisa_wilayah(pg_temp.cabang_id('PBG'));
  assert n = (select count(*) from customers where cabang_id = pg_temp.cabang_id('PBG') and kecamatan_id is not null),
         'jumlah customer per kecamatan harus cocok dengan tabel';

  select sum(kontribusi_persen) into s from analisa_wilayah(pg_temp.cabang_id('PBG'));
  assert s between 99.5 and 100.5, 'kontribusi omzet harus ~100%: ' || s;

  for r in select * from analisa_wilayah(pg_temp.cabang_id('PBG')) loop
    assert r.potensi > 0, 'seed punya potensi di semua kecamatan';
    assert r.status_penetrasi in ('tergarap','berkembang','belum_tergarap'), 'status valid';
    assert r.skor_prioritas between 0 and 100, 'skor 0-100: ' || r.skor_prioritas;
  end loop;

  -- filter periode memperkecil omzet
  assert (select sum(omzet) from analisa_wilayah(pg_temp.cabang_id('PBG'), current_date - 31, current_date))
       < (select sum(omzet) from analisa_wilayah(pg_temp.cabang_id('PBG'))),
       'filter periode bekerja';

  select count(*) into n from monitoring_sales(pg_temp.cabang_id('PBG'));
  assert n = 2, 'monitoring_sales: 2 sales di PBG (termasuk Sales Baru), dapat ' || n;
  assert (select kunjungan_total from monitoring_sales(pg_temp.cabang_id('PBG')) where sales = 'Sales PBG') is not null;

  select count(*) into n from customer_perlu_kunjungan(pg_temp.cabang_id('PBG'));
  assert n > 0, 'ada customer yang belum dikunjungi';

  reset role;
  -- sales BMS tidak boleh melihat apa pun dari PBG lewat fungsi analisa
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000004');
  select coalesce(sum(jumlah_customer), 0) into n from analisa_wilayah(pg_temp.cabang_id('PBG'));
  assert n = 0, 'analisa tidak bocor lintas cabang: ' || n;
  reset role;
end $$;

select 'SEMUA UJI LULUS' as hasil;
rollback;
