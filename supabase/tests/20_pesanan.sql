-- Uji alur pesanan: RLS, transisi status, total otomatis, dan catatan ke penjualan.
-- Jalankan setelah migrasi + seed, sebagai superuser. Semua perubahan di-rollback.
\set ON_ERROR_STOP 1
begin;

insert into cabang (kode, nama) values ('TS1', 'Cabang Uji 1'), ('TS2', 'Cabang Uji 2');
insert into auth.users (id) values
  ('00000000-0000-0000-0000-000000000011'), ('00000000-0000-0000-0000-000000000012'),
  ('00000000-0000-0000-0000-000000000013'), ('00000000-0000-0000-0000-000000000014'),
  ('00000000-0000-0000-0000-000000000015'), ('00000000-0000-0000-0000-000000000016'),
  ('00000000-0000-0000-0000-000000000017'), ('00000000-0000-0000-0000-000000000018');
insert into profiles (id, nama, role, cabang_id) values
  ('00000000-0000-0000-0000-000000000011', 'Sales A',  'sales', (select id from cabang where kode = 'TS1')),
  ('00000000-0000-0000-0000-000000000012', 'Sales B',  'sales', (select id from cabang where kode = 'TS1')),
  ('00000000-0000-0000-0000-000000000013', 'Supervisor 1', 'supervisor', (select id from cabang where kode = 'TS1')),
  ('00000000-0000-0000-0000-000000000014', 'Supervisor 2', 'supervisor', (select id from cabang where kode = 'TS2')),
  ('00000000-0000-0000-0000-000000000015', 'BM TS2', 'branch_manager', (select id from cabang where kode = 'TS2')),
  ('00000000-0000-0000-0000-000000000016', 'BM TS1', 'branch_manager', (select id from cabang where kode = 'TS1')),
  ('00000000-0000-0000-0000-000000000017', 'RM', 'manajemen', null),
  ('00000000-0000-0000-0000-000000000018', 'Owner', 'owner', null);
insert into customers (id, cabang_id, nama, kategori, sales_id)
  select '00000000-0000-0000-0000-0000000000c1', id, 'Toko Uji', 'toko_bangunan',
         '00000000-0000-0000-0000-000000000011'
  from cabang where kode = 'TS1';

create function pg_temp.as_user(uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', uid, true);
  set local role authenticated;
end $$;

-- ---------- sales A membuat pesanan dan item; total dihitung otomatis
do $$ declare pid uuid; t numeric; s pesanan_status; begin
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000011');
  insert into pesanan (customer_id, catatan, status, total)
    values ('00000000-0000-0000-0000-0000000000c1', 'uji', 'disetujui', 999)
    returning id into pid;
  select status, total into s, t from pesanan where id = pid;
  assert s = 'draft' and t = 0, 'pesanan baru harus draft dengan total 0: ' || s || ' ' || t;
  assert (select sales_id from pesanan where id = pid) = '00000000-0000-0000-0000-000000000011',
         'sales_id harus pemanggil';

  insert into pesanan_item (pesanan_id, produk_id, qty, harga)
    select pid, id, 10, harga_default from produk where kode = 'CTRUSS';
  insert into pesanan_item (pesanan_id, produk_id, qty, harga)
    select pid, id, 2, harga_default from produk where kode = 'SPANDEX';
  select total into t from pesanan where id = pid;
  assert t = 10 * 85000 + 2 * 120000, 'total harus 1.090.000: ' || t;

  delete from pesanan_item where pesanan_id = pid
    and produk_id = (select id from produk where kode = 'SPANDEX');
  select total into t from pesanan where id = pid;
  assert t = 850000, 'total turun setelah item dihapus: ' || t;

  update pesanan set status = 'diajukan' where id = pid;
  reset role;
  perform set_config('uji.pid', pid::text, false);
end $$;

-- ---------- visibilitas
do $$ declare n int; begin
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000012');   -- sales B
  select count(*) into n from pesanan; assert n = 0, 'sales B tidak lihat pesanan sales A: ' || n;
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000013');   -- supervisor cabang sama
  select count(*) into n from pesanan; assert n = 1, 'admin cabang lihat pesanan cabangnya: ' || n;
  select count(*) into n from pesanan_item; assert n = 1, 'admin lihat item: ' || n;
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000014');   -- supervisor cabang lain
  select count(*) into n from pesanan; assert n = 0, 'supervisor cabang lain tidak lihat: ' || n;
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000015');   -- BM cabang lain
  select count(*) into n from pesanan; assert n = 0, 'BM cabang lain tidak lihat: ' || n;
  reset role;
end $$;

-- ---------- yang harus ditolak
do $$ declare ok boolean; pid uuid := current_setting('uji.pid')::uuid; begin
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000011');
  ok := false;
  begin update pesanan set status = 'disetujui' where id = pid;
  exception when others then ok := true; end;
  assert ok, 'sales tidak boleh menyetujui pesanannya sendiri';
  reset role;
  assert (select status from pesanan where id = pid) = 'diajukan', 'status tetap diajukan';

  perform pg_temp.as_user('00000000-0000-0000-0000-000000000015');
  ok := false;
  begin update pesanan set status = 'disetujui' where id = pid;
  exception when others then ok := true; end;
  reset role;
  assert (select status from pesanan where id = pid) = 'diajukan', 'BM cabang lain tidak boleh menyetujui';

  perform pg_temp.as_user('00000000-0000-0000-0000-000000000014');
  begin update pesanan set status = 'disetujui' where id = pid;
  exception when others then null; end;
  reset role;
  assert (select status from pesanan where id = pid) = 'diajukan', 'supervisor cabang lain tidak boleh menyetujui';
end $$;

-- ---------- persetujuan 3 tingkat (BM -> RM -> Owner), lalu terkunci
do $$ declare ok boolean; pid uuid := current_setting('uji.pid')::uuid; om numeric; begin
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000013');   -- supervisor tidak ikut menyetujui
  ok := false;
  begin perform setujui_pesanan(pid, true); exception when others then ok := true; end;
  reset role;
  assert ok, 'supervisor tidak boleh menyetujui';
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000016');
  perform setujui_pesanan(pid, true);
  reset role;
  assert (select status from pesanan where id = pid) = 'diajukan', 'setelah BM masih menunggu RM dan Owner';
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000017');
  perform setujui_pesanan(pid, true);
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000018');
  perform setujui_pesanan(pid, true);
  reset role;
  assert (select status from pesanan where id = pid) = 'disetujui', 'disetujui setelah tiga tingkat';

  -- Omzet baru dicatat saat tujuan pengiriman ditutup Terkirim (migrasi 028), bukan saat disetujui.
  select omzet into om from penjualan
    where customer_id = '00000000-0000-0000-0000-0000000000c1'
      and periode = date_trunc('month', current_date)::date;
  assert om is null, 'omzet tidak boleh tercatat saat disetujui: ' || coalesce(om::text, 'null');

  perform pg_temp.as_user('00000000-0000-0000-0000-000000000011');
  ok := false;
  begin insert into pesanan_item (pesanan_id, produk_id, qty, harga)
        select pid, id, 1, 1 from produk limit 1;
  exception when others then ok := true; end;
  assert ok, 'item pesanan disetujui tidak boleh ditambah';
  begin update pesanan set catatan = 'ubah' where id = pid;
  exception when others then null; end;
  reset role;
  assert (select catatan from pesanan where id = pid) = 'uji',
         'pesanan disetujui tidak boleh diubah sales';
end $$;

-- ---------- hapus: hanya draft milik sendiri
do $$ declare pid uuid; n int; begin
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000011');
  insert into pesanan (customer_id) values ('00000000-0000-0000-0000-0000000000c1')
    returning id into pid;
  delete from pesanan where id = pid;
  get diagnostics n = row_count;
  assert n = 1, 'draft sendiri boleh dihapus';
  delete from pesanan where id = current_setting('uji.pid')::uuid;
  get diagnostics n = row_count;
  assert n = 0, 'pesanan disetujui tidak boleh dihapus sales';
  reset role;
end $$;

select 'UJI PESANAN LULUS' as hasil;
rollback;

-- ---------- harga: batas bawah, harga cabang, dan kampanye
do $$ declare ok boolean; pid uuid; fl numeric; begin
  select harga_minimum into fl from produk where kode = 'CTRUSS';
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000011');
  insert into pesanan (customer_id) values ('00000000-0000-0000-0000-0000000000c1')
    returning id into pid;
  ok := false;
  begin insert into pesanan_item (pesanan_id, produk_id, qty, harga)
        select pid, id, 1, fl - 1000 from produk where kode = 'CTRUSS';
  exception when others then ok := true; end;
  assert ok, 'harga di bawah batas bawah harus ditolak';
  ok := false;
  begin insert into pesanan_item (pesanan_id, produk_id, qty, harga)
        select pid, id, 1, harga_default + 1000 from produk where kode = 'CTRUSS';
  exception when others then ok := true; end;
  assert ok, 'sales tidak boleh mengubah harga dari harga berlaku';
  reset role;

  -- BM mengaktifkan kampanye: harga kampanye boleh di bawah batas bawah
  insert into kampanye (cabang_id, produk_id, nama, harga, mulai, selesai)
    select (select id from cabang where kode = 'TS1'), id, 'Uji', fl - 5000, current_date, current_date
    from produk where kode = 'CTRUSS';
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000011');
  insert into pesanan_item (pesanan_id, produk_id, qty, harga)
    select pid, id, 1, fl - 5000 from produk where kode = 'CTRUSS';
  reset role;
  assert exists (select 1 from pesanan_item where pesanan_id = pid and harga = fl - 5000),
         'harga kampanye harus diterima selama aktif';
  assert (select harga_berlaku(id, (select id from cabang where kode = 'TS1'), current_date)
          from produk where kode = 'CTRUSS') = fl - 5000, 'harga berlaku mengikuti kampanye';
end $$;
