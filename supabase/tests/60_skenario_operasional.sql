-- Simulasi skenario operasional pengiriman: kegagalan, stok habis, penerima tidak ada,
-- kurir bermasalah, hak akses, dan data tepi. Dijalankan sebagai superuser; semua
-- perubahan di-rollback. Tiap skenario dicatat ke tabel hasil, laporan keluar di akhir
-- lewat exception (kalau ada yang gagal, atau bila uji.laporan = 'penuh').
--   select set_config('uji.laporan', 'penuh', true);   -- tampilkan semua baris
begin;

insert into cabang (kode, nama) values ('TS1', 'Cabang Uji 1'), ('TS2', 'Cabang Uji 2');

create function pg_temp.u(n int) returns text language sql as
  $$ select '00000000-0000-0000-0000-' || lpad('a' || n, 12, '0') $$;
create function pg_temp.c(n int) returns uuid language sql as
  $$ select ('00000000-0000-0000-0000-' || lpad('c' || n, 12, '0'))::uuid $$;
create function pg_temp.cab(k text) returns uuid language sql as
  $$ select id from cabang where kode = k $$;

-- a0 owner | a1 supervisor TS1 | a2 sales TS1 (di bawah a1) | a3 inventory TS1 | a4 kurir TS1
-- a5 inventory TS2 | a6 kurir TS2 | a7 BM TS1 | a8 kurir TS1 (kedua) | a9 sales TS1 (tanpa atasan)
-- a10 sales TS2 | a11 BM TS2 | a12 tanpa profil
insert into auth.users (id)
  select pg_temp.u(n)::uuid from generate_series(0, 12) n;
insert into profiles (id, nama, role, cabang_id) values
  (pg_temp.u(0)::uuid, 'Owner', 'owner', null),
  (pg_temp.u(1)::uuid, 'Spv', 'supervisor', pg_temp.cab('TS1')),
  (pg_temp.u(3)::uuid, 'Inv', 'inventory', pg_temp.cab('TS1')),
  (pg_temp.u(4)::uuid, 'Kurir1', 'miles', pg_temp.cab('TS1')),
  (pg_temp.u(5)::uuid, 'Inv2', 'inventory', pg_temp.cab('TS2')),
  (pg_temp.u(6)::uuid, 'Kurir2', 'miles', pg_temp.cab('TS2')),
  (pg_temp.u(7)::uuid, 'BM', 'branch_manager', pg_temp.cab('TS1')),
  (pg_temp.u(8)::uuid, 'Kurir1b', 'miles', pg_temp.cab('TS1')),
  (pg_temp.u(9)::uuid, 'Sales9', 'sales', pg_temp.cab('TS1')),
  (pg_temp.u(11)::uuid, 'BM2', 'branch_manager', pg_temp.cab('TS2'));
insert into profiles (id, nama, role, cabang_id, atasan_id) values
  (pg_temp.u(2)::uuid, 'Sales2', 'sales', pg_temp.cab('TS1'), pg_temp.u(1)::uuid),
  (pg_temp.u(10)::uuid, 'Sales10', 'sales', pg_temp.cab('TS2'), null);
insert into customers (id, cabang_id, nama, kategori, sales_id, alamat)
  select pg_temp.c(n), pg_temp.cab('TS1'), 'Toko ' || n, 'toko_bangunan', pg_temp.u(2)::uuid, 'Jl. ' || n
  from generate_series(1, 12) n;
insert into customers (id, cabang_id, nama, kategori, sales_id, alamat)
  values (pg_temp.c(20), pg_temp.cab('TS2'), 'Toko TS2', 'toko_bangunan', pg_temp.u(10)::uuid, 'Jl. TS2');

create temp table hasil (no serial, grup text, skenario text, harap text, aktual text, ok boolean);
create temp table kv (k text primary key, v text);

create function pg_temp.s(k text, v text) returns void language sql as
  $$ insert into kv values (k, v) on conflict (k) do update set v = excluded.v $$;
create function pg_temp.g(k text) returns text language sql as $$ select v from kv where kv.k = g.k $$;

-- Jalankan satu perintah sebagai user (RLS berlaku). Mengembalikan nilai kolom pertama
-- baris pertama, 'OK:n' untuk DML, atau 'ERR: pesan'.
create function pg_temp.nilai(uid text, q text) returns text language plpgsql as $$
declare v text; n bigint;
begin
  perform set_config('request.jwt.claim.sub', uid, true);
  set local role authenticated;
  begin
    if q ~* '^\s*select' or q ~* 'returning' then
      execute q into v;
      v := case when v is null then '0 baris' when v = '' then 'OK' else v end;
    else
      execute q;
      get diagnostics n = row_count;
      v := 'OK:' || n;
    end if;
  exception when others then
    v := 'ERR: ' || sqlerrm;
  end;
  reset role;
  return v;
end $$;

create function pg_temp.cek(grup text, nama text, harap text, aktual text) returns void
language sql as $$
  insert into hasil (grup, skenario, harap, aktual, ok)
  values (grup, nama, harap, aktual, coalesce(aktual like harap, false))
$$;

create function pg_temp.item(kode text, qty numeric) returns jsonb language sql as $$
  select jsonb_build_object('produk_id', id, 'qty', qty, 'harga', harga_default)
  from produk where produk.kode = item.kode
$$;

-- Buat pesanan oleh sales dengan status akhir tertentu.
create function pg_temp.psn(cust int, items jsonb, st text default 'disetujui', sales int default 2)
returns uuid language plpgsql as $$
declare pid uuid; approver int := case sales when 2 then 1 when 9 then 7 when 10 then 11 else 7 end;
begin
  pid := pg_temp.nilai(pg_temp.u(sales), format(
    'select simpan_pesanan(null, %L, current_date, null, %L::jsonb, %L)::text',
    pg_temp.c(cust), items::text, st <> 'draft'))::uuid;
  if st in ('disetujui', 'ditolak') then
    perform pg_temp.nilai(pg_temp.u(approver), format(
      'update pesanan set status = %L where id = %L returning id::text', st, pid));
  end if;
  return pid;
end $$;

create function pg_temp.kode(pid uuid) returns text language sql as
  $$ select kode from pesanan where id = pid $$;

create function pg_temp.saldo(k text, cabang text default 'TS1') returns numeric language sql as $$
  select coalesce(sum(m.qty), 0) from stok_mutasi m join produk p on p.id = m.produk_id
  where p.kode = k and m.cabang_id = pg_temp.cab(cabang) $$;

-- Paksa saldo awal (koreksi sebagai gudang).
create function pg_temp.set_saldo(k text, n numeric) returns void language sql as $$
  insert into stok_mutasi (cabang_id, produk_id, jenis, qty, created_by, catatan)
  select pg_temp.cab('TS1'), id, 'koreksi', n - pg_temp.saldo(k), pg_temp.u(3)::uuid, 'uji'
  from produk where kode = k and n - pg_temp.saldo(k) <> 0
$$;

-- Buat pengiriman oleh gudang (a3) untuk kurir tertentu; kembalikan id.
create function pg_temp.kirim(kurir int, variadic pesanan uuid[]) returns uuid language plpgsql as $$
declare r text;
begin
  r := pg_temp.nilai(pg_temp.u(3), format(
    'select buat_pengiriman(%L, %L::uuid[])::text', pg_temp.u(kurir), pesanan::text));
  return case when r ~ '^[0-9a-f-]{36}$' then r::uuid end;
end $$;

create function pg_temp.ambil_semua(gid uuid, kurir int) returns void language plpgsql as $$
declare r record;
begin
  for r in select o.kode from pengiriman_stop s join pesanan o on o.id = s.pesanan_id
           where s.pengiriman_id = gid order by s.urutan loop
    perform pg_temp.nilai(pg_temp.u(kurir), format('select ambil_stop(%L, %L)', gid, r.kode));
  end loop;
end $$;

create function pg_temp.stop(gid uuid, urut int) returns uuid language sql as
  $$ select id from pengiriman_stop where pengiriman_id = gid and urutan = urut $$;

-- Saldo awal gudang TS1.
insert into stok_mutasi (cabang_id, produk_id, jenis, qty, created_by)
  select pg_temp.cab('TS1'), id, 'masuk', q, pg_temp.u(3)::uuid
  from (values ('CTRUSS', 100), ('SPANDEX', 10), ('RENG', 50)) v (k, q)
  join produk on produk.kode = v.k;

-- ================================================================== G1 pesanan yang boleh dikirim
do $$ declare pd uuid; pa uuid; pt uuid; ps uuid; p_ts2 uuid; hantu uuid := gen_random_uuid(); begin
  pd := pg_temp.psn(1, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'draft');
  pa := pg_temp.psn(2, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'diajukan');
  pt := pg_temp.psn(3, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'ditolak');
  ps := pg_temp.psn(4, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'disetujui');
  p_ts2 := pg_temp.nilai(pg_temp.u(10), format(
    'select simpan_pesanan(null, %L, current_date, null, %L::jsonb, true)::text',
    pg_temp.c(20), jsonb_build_array(pg_temp.item('CTRUSS', 1))::text))::uuid;
  perform pg_temp.nilai(pg_temp.u(11), format('update pesanan set status = ''disetujui'' where id = %L returning id::text', p_ts2));
  perform pg_temp.s('ps', ps::text);
  perform pg_temp.s('p_ts2', p_ts2::text);
  perform pg_temp.cek('G1', 'pesanan draft tidak bisa dikirim', 'ERR%Hanya pesanan disetujui%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), pd)));
  perform pg_temp.cek('G1', 'pesanan diajukan tidak bisa dikirim', 'ERR%Hanya pesanan disetujui%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), pa)));
  perform pg_temp.cek('G1', 'pesanan ditolak tidak bisa dikirim', 'ERR%Hanya pesanan disetujui%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), pt)));
  perform pg_temp.cek('G1', 'id pesanan tidak ada', 'ERR%Hanya pesanan disetujui%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), hantu)));
  perform pg_temp.cek('G1', 'pesanan yang sama dua kali dalam satu daftar', 'ERR%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L,%L]::uuid[])::text', pg_temp.u(4), ps, ps)));
  perform pg_temp.cek('G1', 'daftar berisi NULL', 'ERR%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L, null]::uuid[])::text', pg_temp.u(4), ps)));
  perform pg_temp.cek('G1', 'daftar pesanan NULL', 'ERR%minimal satu%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, null::uuid[])::text', pg_temp.u(4))));
  perform pg_temp.cek('G1', 'kurir NULL', 'ERR%Kurir tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(null, array[%L]::uuid[])::text', ps)));
  perform pg_temp.cek('G1', 'pesanan cabang lain dengan kurir cabang ini', 'ERR%Hanya pesanan disetujui%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), p_ts2)));
  perform pg_temp.cek('G1', 'kurir cabang lain oleh gudang cabang ini', 'ERR%bukan di cabang Anda%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(6), ps)));
  perform pg_temp.cek('G1', 'user tanpa profil membuat pengiriman', 'ERR%Tidak boleh membuat%',
    pg_temp.nilai(pg_temp.u(12), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), ps)));
  update profiles set aktif = false where id = pg_temp.u(4)::uuid;
  perform pg_temp.cek('G1', 'kurir nonaktif tidak bisa ditugaskan', 'ERR%Kurir tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), ps)));
  update profiles set aktif = true where id = pg_temp.u(4)::uuid;
  update profiles set aktif = false where id = pg_temp.u(3)::uuid;
  perform pg_temp.cek('G1', 'gudang nonaktif tidak bisa membuat pengiriman', 'ERR%Tidak boleh membuat%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), ps)));
  update profiles set aktif = true where id = pg_temp.u(3)::uuid;
  perform pg_temp.cek('G1', 'sales dipilih jadi kurir', 'ERR%Kurir tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(2), ps)));
  perform pg_temp.cek('G1', 'owner membuat lintas cabang (kurir TS2, pesanan TS2)', '%-%-%-%-%',
    pg_temp.nilai(pg_temp.u(0), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(6), p_ts2)));
  perform pg_temp.cek('G1', 'BM membuat pengiriman', '%-%-%-%-%',
    pg_temp.nilai(pg_temp.u(7), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), ps)));
end $$;

-- ================================================================== G2 pesanan disetujui diubah atau dihapus
do $$ declare ps uuid := pg_temp.g('ps')::uuid; pb uuid; pk uuid; begin
  -- ps sudah masuk pengiriman (BM di atas). pb disetujui tapi belum dikirim.
  pb := pg_temp.psn(5, jsonb_build_array(pg_temp.item('RENG', 2)), 'disetujui');
  perform pg_temp.s('pb', pb::text);
  perform pg_temp.cek('G2', 'supervisor menghapus pesanan yang sedang dalam pengiriman (RLS: 0 baris)', 'OK:0',
    pg_temp.nilai(pg_temp.u(1), format('delete from pesanan where id = %L', ps)));
  perform pg_temp.cek('G2', 'supervisor menghapus pesanan disetujui (belum dikirim) (RLS: 0 baris)', 'OK:0',
    pg_temp.nilai(pg_temp.u(1), format('delete from pesanan where id = %L', pb)));
  perform pg_temp.cek('G2', 'supervisor mengubah status disetujui -> ditolak', 'ERR%tidak diizinkan%',
    pg_temp.nilai(pg_temp.u(1), format('update pesanan set status = ''ditolak'' where id = %L', ps)));
  perform pg_temp.cek('G2', 'supervisor mengubah status disetujui -> draft', 'ERR%',
    pg_temp.nilai(pg_temp.u(1), format('update pesanan set status = ''draft'' where id = %L', ps)));
  perform pg_temp.cek('G2', 'mengubah item pesanan disetujui', 'ERR%tidak bisa diubah%',
    pg_temp.nilai(pg_temp.u(1), format('update pesanan_item set qty = 99 where pesanan_id = %L', ps)));
  perform pg_temp.cek('G2', 'menghapus item pesanan disetujui', 'ERR%tidak bisa diubah%',
    pg_temp.nilai(pg_temp.u(1), format('delete from pesanan_item where pesanan_id = %L', ps)));
  perform pg_temp.cek('G2', 'sales mengubah pesanan disetujui miliknya', '%0 baris%',
    pg_temp.nilai(pg_temp.u(2), format('update pesanan set catatan = ''x'' where id = %L returning id::text', ps)));
  perform pg_temp.cek('G2', 'sales menghapus pesanan yang sudah diajukan', 'OK:0',
    pg_temp.nilai(pg_temp.u(2), format('delete from pesanan where id = %L', pg_temp.psn(6, jsonb_build_array(pg_temp.item('RENG', 1)), 'diajukan'))));
  pk := pg_temp.psn(7, jsonb_build_array(pg_temp.item('RENG', 1)), 'draft');
  perform pg_temp.cek('G2', 'sales mengganti kode pesanan drafnya', 'ERR%',
    pg_temp.nilai(pg_temp.u(2), format('update pesanan set kode = ''PSN-9999'' where id = %L', pk)));
  perform pg_temp.cek('G2', 'inventory mengubah status pesanan', '%0 baris%',
    pg_temp.nilai(pg_temp.u(3), format('update pesanan set status = ''ditolak'' where id = %L returning id::text', pk)));
end $$;

-- ================================================================== G3 ambil barang
do $$ declare ps uuid := pg_temp.g('ps')::uuid; gid uuid; kd text; begin
  -- pengiriman BM tadi memuat ps; ambil id-nya
  select s.pengiriman_id into gid from pengiriman_stop s where s.pesanan_id = ps;
  perform pg_temp.s('g_ambil', gid::text);
  kd := pg_temp.kode(ps);
  perform pg_temp.cek('G3', 'kurir lain (cabang sama) mengambil', 'ERR%bukan tugas Anda%',
    pg_temp.nilai(pg_temp.u(8), format('select ambil_stop(%L, %L)', gid, kd)));
  perform pg_temp.cek('G3', 'kode kosong', 'ERR%tidak ada di pengiriman ini%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, %L)', gid, '')));
  perform pg_temp.cek('G3', 'kode NULL', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, null)', gid)));
  perform pg_temp.cek('G3', 'kode dari pesanan yang tidak ada di pengiriman ini', 'ERR%tidak ada di pengiriman ini%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, %L)', gid, pg_temp.kode(pg_temp.g('pb')::uuid))));
  perform pg_temp.cek('G3', 'berangkat sebelum ada yang diambil', 'ERR%belum diambil%',
    pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', gid)));
  update profiles set aktif = false where id = pg_temp.u(4)::uuid;
  perform pg_temp.cek('G3', 'kurir nonaktif mengambil barang', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, %L)', gid, kd)));
  update profiles set aktif = true where id = pg_temp.u(4)::uuid;
  update profiles set role = 'sales' where id = pg_temp.u(4)::uuid;
  perform pg_temp.cek('G3', 'user yang perannya sudah bukan kurir mengambil barang', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, %L)', gid, kd)));
  update profiles set role = 'miles' where id = pg_temp.u(4)::uuid;
  perform pg_temp.cek('G3', 'ambil huruf kecil dan berspasi', 'OK%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, %L)', gid, ' ' || lower(kd) || ' ')));
  perform pg_temp.cek('G3', 'ambil dua kali', 'ERR%sudah diambil%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, %L)', gid, kd)));
end $$;

-- ================================================================== G4 stok dan berangkat
do $$ declare pa uuid; pb uuid; ga uuid; gb uuid; begin
  perform pg_temp.set_saldo('CTRUSS', 100);

  -- 4.1 stok cukup
  pa := pg_temp.psn(1, jsonb_build_array(pg_temp.item('CTRUSS', 60)));
  ga := pg_temp.kirim(8, pa);
  perform pg_temp.ambil_semua(ga, 8);
  perform pg_temp.cek('G4', 'berangkat dengan stok cukup (60 dari 100)', 'OK%',
    pg_temp.nilai(pg_temp.u(8), format('select berangkat_pengiriman(%L)', ga)));

  -- 4.3 pengiriman kedua berangkat saat yang pertama masih di jalan: 60 + 60 > 100
  pb := pg_temp.psn(2, jsonb_build_array(pg_temp.item('CTRUSS', 60)));
  gb := pg_temp.kirim(4, pb);
  perform pg_temp.ambil_semua(gb, 4);
  perform pg_temp.cek('G4', 'berangkat bila stok dikurangi muatan yang masih di jalan tidak cukup', 'ERR%Stok%',
    pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', gb)));
  perform pg_temp.s('ga', ga::text);
  perform pg_temp.s('gb', gb::text);
end $$;

do $$ declare ga uuid := pg_temp.g('ga')::uuid; gb uuid := pg_temp.g('gb')::uuid; pc uuid; gc uuid; s1 uuid; begin
  -- yang pertama terkirim: saldo 100 -> 40, lalu yang kedua bisa berangkat? 40 < 60 -> tetap tidak
  s1 := pg_temp.stop(ga, 1);
  perform pg_temp.cek('G4', 'terkirim mengeluarkan stok 60', 'OK%',
    pg_temp.nilai(pg_temp.u(8), format('select selesaikan_stop(%L, true)', s1)));
  perform pg_temp.cek('G4', 'saldo setelah terkirim = 40', '40.00',
    pg_temp.saldo('CTRUSS')::text);
  perform pg_temp.cek('G4', 'stok kurang saat gudang sudah terisi 40 (butuh 60)', 'ERR%Stok%',
    pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', gb)));
  -- barang masuk 30 -> 70 cukup
  perform pg_temp.nilai(pg_temp.u(3), format(
    'insert into stok_mutasi (cabang_id, produk_id, jenis, qty) select %L, id, ''masuk'', 30 from produk where kode = ''CTRUSS''', pg_temp.cab('TS1')));
  perform pg_temp.cek('G4', 'setelah barang masuk, berangkat berhasil', 'OK%',
    pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', gb)));

  -- 4.2 stok mendadak habis sebelum berangkat (opname menyatakan hilang)
  perform pg_temp.set_saldo('SPANDEX', 10);
  pc := pg_temp.psn(3, jsonb_build_array(pg_temp.item('SPANDEX', 5)));
  gc := pg_temp.kirim(8, pc);
  perform pg_temp.ambil_semua(gc, 8);
  perform pg_temp.set_saldo('SPANDEX', 0);
  perform pg_temp.cek('G4', 'stok habis mendadak sebelum berangkat', 'ERR%Stok%',
    pg_temp.nilai(pg_temp.u(8), format('select berangkat_pengiriman(%L)', gc)));
  perform pg_temp.set_saldo('SPANDEX', 10);
  perform pg_temp.cek('G4', 'setelah stok dipulihkan, berangkat berhasil', 'OK%',
    pg_temp.nilai(pg_temp.u(8), format('select berangkat_pengiriman(%L)', gc)));

  -- 4.4 stok habis di tengah jalan: kurir tetap boleh menutup tujuan, saldo jadi negatif
  perform pg_temp.set_saldo('SPANDEX', 0);
  perform pg_temp.cek('G4', 'stok habis saat di jalan: tujuan tetap bisa ditutup terkirim', 'OK%',
    pg_temp.nilai(pg_temp.u(8), format('select selesaikan_stop(%L, true)', pg_temp.stop(gc, 1))));
  perform pg_temp.cek('G4', 'saldo bisa negatif (selisih terlihat di Hitung stok)', '-5.00',
    pg_temp.saldo('SPANDEX')::text);
  perform pg_temp.cek('G4', 'pengiriman selesai otomatis', 'selesai',
    (select status::text from pengiriman where id = gc));
end $$;

-- 4.5 angka "dipesan" di stok_cabang
do $$ declare p uuid; g uuid; sblm numeric; sesudah numeric; sld numeric; begin
  perform pg_temp.set_saldo('RENG', 50);
  select dipesan into sblm from stok_cabang(pg_temp.cab('TS1')) f join produk pr on pr.id = f.produk_id where pr.kode = 'RENG';
  p := pg_temp.psn(4, jsonb_build_array(pg_temp.item('RENG', 7)));
  select dipesan into sesudah from stok_cabang(pg_temp.cab('TS1')) f join produk pr on pr.id = f.produk_id where pr.kode = 'RENG';
  perform pg_temp.cek('G4', '"dipesan" naik saat pesanan disetujui', (sblm + 7)::numeric(12,2)::text, sesudah::numeric(12,2)::text);
  g := pg_temp.kirim(4, p);
  perform pg_temp.ambil_semua(g, 4);
  perform pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g));
  perform pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, true)', pg_temp.stop(g, 1)));
  select dipesan into sesudah from stok_cabang(pg_temp.cab('TS1')) f join produk pr on pr.id = f.produk_id where pr.kode = 'RENG';
  perform pg_temp.cek('G4', '"dipesan" kembali saat terkirim', sblm::numeric(12,2)::text, sesudah::numeric(12,2)::text);
  perform pg_temp.cek('G4', 'saldo RENG turun 7', '43.00', pg_temp.saldo('RENG')::text);
end $$;

-- ================================================================== G5 penerima tidak ada, gagal, kirim ulang
do $$ declare p1 uuid; p2 uuid; g uuid; g2 uuid; g3 uuid; s1 uuid; s2 uuid; saldo0 numeric; begin
  perform pg_temp.set_saldo('CTRUSS', 100);
  p1 := pg_temp.psn(1, jsonb_build_array(pg_temp.item('CTRUSS', 10)));
  p2 := pg_temp.psn(2, jsonb_build_array(pg_temp.item('CTRUSS', 5), pg_temp.item('RENG', 3)));
  g := pg_temp.kirim(4, p1, p2);
  perform pg_temp.ambil_semua(g, 4);
  perform pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g));
  s1 := pg_temp.stop(g, 1); s2 := pg_temp.stop(g, 2);
  saldo0 := pg_temp.saldo('CTRUSS');
  perform pg_temp.cek('G5', 'gagal tanpa alasan', 'ERR%alasan%',
    pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, false)', s1)));
  perform pg_temp.cek('G5', 'gagal dengan alasan spasi saja', 'ERR%alasan%',
    pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, false, %L)', s1, '   ')));
  perform pg_temp.cek('G5', 'hasil NULL (bukan true/false)', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, null, %L)', s1, 'x')));
  perform pg_temp.cek('G5', 'stop belum berubah setelah percobaan gagal', 'menunggu',
    (select status::text from pengiriman_stop where id = s1));
  perform pg_temp.cek('G5', 'penerima tidak ada: gagal dengan alasan', 'OK%',
    pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, false, %L)', s1, 'Toko tutup')));
  perform pg_temp.cek('G5', 'gagal tidak mengubah stok', saldo0::text, pg_temp.saldo('CTRUSS')::text);
  perform pg_temp.cek('G5', 'tujuan gagal lalu ditutup terkirim', 'ERR%sudah diselesaikan%',
    pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, true)', s1)));
  perform pg_temp.cek('G5', 'tujuan kedua terkirim, 2 item keluar', 'OK%',
    pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, true)', s2)));
  perform pg_temp.cek('G5', 'retry jaringan: terkirim dua kali', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, true)', s2)));
  perform pg_temp.cek('G5', 'stok keluar tepat sekali untuk tujuan 2 (CTRUSS 5)', (saldo0 - 5)::text,
    pg_temp.saldo('CTRUSS')::text);
  perform pg_temp.cek('G5', 'mutasi keluar tepat 2 baris untuk pesanan 2', '2',
    (select count(*)::text from stok_mutasi where pesanan_id = p2 and jenis = 'keluar'));
  perform pg_temp.cek('G5', 'pengiriman selesai walau satu gagal', 'selesai',
    (select status::text from pengiriman where id = g));
  perform pg_temp.cek('G5', 'menutup tujuan di pengiriman yang sudah selesai', 'ERR%sudah selesai%',
    pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, true)', s1)));

  -- jadwal ulang pesanan yang gagal; kali ini gagal lagi, lalu terkirim di percobaan ketiga
  g2 := pg_temp.kirim(8, p1);
  perform pg_temp.cek('G5', 'pesanan gagal dijadwalkan ulang', '%-%-%-%-%', g2::text);
  perform pg_temp.cek('G5', 'pesanan terkirim tidak bisa dijadwalkan lagi', 'ERR%sudah masuk pengiriman lain%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(8), p2)));
  perform pg_temp.ambil_semua(g2, 8);
  perform pg_temp.nilai(pg_temp.u(8), format('select berangkat_pengiriman(%L)', g2));
  perform pg_temp.nilai(pg_temp.u(8), format('select selesaikan_stop(%L, false, %L)', pg_temp.stop(g2, 1), 'Pemilik di luar kota'));
  perform pg_temp.cek('G5', 'gagal dua kali berturut-turut: stok tetap', (saldo0 - 5)::text, pg_temp.saldo('CTRUSS')::text);
  g3 := pg_temp.kirim(4, p1);
  perform pg_temp.ambil_semua(g3, 4);
  perform pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g3));
  perform pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, true)', pg_temp.stop(g3, 1)));
  perform pg_temp.cek('G5', 'percobaan ketiga terkirim: stok keluar sekali (10)', (saldo0 - 15)::text, pg_temp.saldo('CTRUSS')::text);
  perform pg_temp.cek('G5', 'total mutasi keluar untuk pesanan 1 = 1 baris', '1',
    (select count(*)::text from stok_mutasi where pesanan_id = p1 and jenis = 'keluar'));
end $$;

-- ================================================================== G6 kurir atau pengiriman bermasalah
do $$ declare p1 uuid; p2 uuid; p3 uuid; g uuid; g2 uuid; r text; begin
  perform pg_temp.set_saldo('CTRUSS', 200);
  -- ganti kurir sebelum berangkat (kurir sakit)
  p1 := pg_temp.psn(1, jsonb_build_array(pg_temp.item('CTRUSS', 4)));
  g := pg_temp.kirim(4, p1);
  perform pg_temp.ambil_semua(g, 4);
  update profiles set aktif = false where id = pg_temp.u(4)::uuid;
  perform pg_temp.cek('G6', 'kurir dinonaktifkan tidak bisa berangkat', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g)));
  update profiles set aktif = true where id = pg_temp.u(4)::uuid;
  perform pg_temp.cek('G6', 'ganti kurir oleh gudang (disiapkan)', 'OK%',
    pg_temp.nilai(pg_temp.u(3), format('select ganti_kurir(%L, %L)', g, pg_temp.u(8))));
  perform pg_temp.cek('G6', 'kurir lama tidak bisa lagi berangkat', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g)));
  perform pg_temp.cek('G6', 'ganti kurir mereset tanda diambil (kurir baru harus ambil sendiri)', 'ERR%belum diambil%',
    pg_temp.nilai(pg_temp.u(8), format('select berangkat_pengiriman(%L)', g)));
  perform pg_temp.cek('G6', 'ganti kurir ke kurir cabang lain', 'ERR%',
    pg_temp.nilai(pg_temp.u(3), format('select ganti_kurir(%L, %L)', g, pg_temp.u(6))));
  perform pg_temp.cek('G6', 'ganti kurir ke user yang bukan kurir', 'ERR%',
    pg_temp.nilai(pg_temp.u(3), format('select ganti_kurir(%L, %L)', g, pg_temp.u(2))));
  perform pg_temp.cek('G6', 'kurir mengganti kurirnya sendiri', 'ERR%',
    pg_temp.nilai(pg_temp.u(8), format('select ganti_kurir(%L, %L)', g, pg_temp.u(4))));
  perform pg_temp.ambil_semua(g, 8);
  perform pg_temp.cek('G6', 'kurir baru berangkat', 'OK%',
    pg_temp.nilai(pg_temp.u(8), format('select berangkat_pengiriman(%L)', g)));
  perform pg_temp.cek('G6', 'ganti kurir saat sudah berangkat', 'ERR%',
    pg_temp.nilai(pg_temp.u(3), format('select ganti_kurir(%L, %L)', g, pg_temp.u(4))));

  -- batalkan pengiriman yang sedang jalan (kurir hilang / motor mogok): 1 sudah terkirim, 1 belum
  p2 := pg_temp.psn(2, jsonb_build_array(pg_temp.item('CTRUSS', 6)));
  p3 := pg_temp.psn(3, jsonb_build_array(pg_temp.item('CTRUSS', 7)));
  g2 := pg_temp.kirim(4, p2, p3);
  perform pg_temp.ambil_semua(g2, 4);
  perform pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g2));
  perform pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, true)', pg_temp.stop(g2, 1)));
  perform pg_temp.cek('G6', 'kurir mencoba membatalkan pengiriman', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select batalkan_pengiriman(%L, %L)', g2, 'x')));
  perform pg_temp.cek('G6', 'batalkan tanpa alasan', 'ERR%alasan%',
    pg_temp.nilai(pg_temp.u(3), format('select batalkan_pengiriman(%L, %L)', g2, ' ')));
  perform pg_temp.cek('G6', 'gudang lain cabang membatalkan', 'ERR%',
    pg_temp.nilai(pg_temp.u(5), format('select batalkan_pengiriman(%L, %L)', g2, 'x')));
  perform pg_temp.cek('G6', 'gudang membatalkan pengiriman yang sedang jalan', 'OK%',
    pg_temp.nilai(pg_temp.u(3), format('select batalkan_pengiriman(%L, %L)', g2, 'Motor mogok')));
  perform pg_temp.cek('G6', 'tujuan yang sudah terkirim tetap terkirim', 'terkirim',
    (select status::text from pengiriman_stop where id = pg_temp.stop(g2, 1)));
  perform pg_temp.cek('G6', 'tujuan yang belum jadi gagal dengan alasan pembatalan', 'gagal',
    (select status::text from pengiriman_stop where id = pg_temp.stop(g2, 2)));
  perform pg_temp.cek('G6', 'alasan pembatalan tercatat', '%Motor mogok%',
    (select catatan from pengiriman_stop where id = pg_temp.stop(g2, 2)));
  perform pg_temp.cek('G6', 'pengiriman dibatalkan dianggap selesai', 'selesai',
    (select status::text from pengiriman where id = g2));
  perform pg_temp.cek('G6', 'kurir tidak bisa lagi menutup tujuan yang dibatalkan', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, true)', pg_temp.stop(g2, 2))));
  perform pg_temp.cek('G6', 'stok hanya keluar untuk tujuan yang terkirim (p2), tidak untuk p3', '1/0',
    (select count(*) from stok_mutasi where pesanan_id = p2 and jenis = 'keluar')::text || '/'
      || (select count(*) from stok_mutasi where pesanan_id = p3 and jenis = 'keluar')::text);
  perform pg_temp.cek('G6', 'batalkan pengiriman yang sudah selesai', 'ERR%',
    pg_temp.nilai(pg_temp.u(3), format('select batalkan_pengiriman(%L, %L)', g2, 'lagi')));
  perform pg_temp.cek('G6', 'pesanan yang dibatalkan bisa dijadwalkan lagi', '%-%-%-%-%', pg_temp.kirim(8, p3)::text);

  -- batalkan sebelum berangkat
  p1 := pg_temp.psn(8, jsonb_build_array(pg_temp.item('RENG', 2)));
  g := pg_temp.kirim(4, p1);
  perform pg_temp.cek('G6', 'batalkan pengiriman yang belum berangkat', 'OK%',
    pg_temp.nilai(pg_temp.u(7), format('select batalkan_pengiriman(%L, %L)', g, 'Customer batal')));
  perform pg_temp.cek('G6', 'kurir tidak bisa mengambil barang pengiriman yang dibatalkan', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, %L)', g, pg_temp.kode(p1))));
  perform pg_temp.cek('G6', 'kurir tidak bisa berangkat pada pengiriman yang dibatalkan', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g)));
end $$;

-- ================================================================== G7 hak akses langsung ke tabel dan fungsi
do $$ declare p uuid; g uuid; begin
  p := pg_temp.psn(9, jsonb_build_array(pg_temp.item('RENG', 1)));
  g := pg_temp.kirim(4, p);
  perform pg_temp.cek('G7', 'kurir menulis stok langsung', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('insert into stok_mutasi (cabang_id, produk_id, jenis, qty) select %L, id, ''masuk'', 5 from produk where kode = ''RENG''', pg_temp.cab('TS1'))));
  perform pg_temp.cek('G7', 'inventory memalsukan stok keluar langsung', 'ERR%',
    pg_temp.nilai(pg_temp.u(3), format('insert into stok_mutasi (cabang_id, produk_id, jenis, qty, pesanan_id) select %L, id, ''keluar'', -5, %L from produk where kode = ''RENG''', pg_temp.cab('TS1'), p)));
  perform pg_temp.cek('G7', 'mutasi stok tidak bisa diubah (RLS: 0 baris)', 'OK:0',
    pg_temp.nilai(pg_temp.u(3), 'update stok_mutasi set qty = 1'));
  perform pg_temp.cek('G7', 'mutasi stok tidak bisa dihapus (RLS: 0 baris)', 'OK:0',
    pg_temp.nilai(pg_temp.u(3), 'delete from stok_mutasi'));
  perform pg_temp.cek('G7', 'kurir mengubah tujuan langsung', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('update pengiriman_stop set status = ''terkirim'' where pengiriman_id = %L', g)));
  perform pg_temp.cek('G7', 'kurir menghapus pengiriman', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('delete from pengiriman where id = %L', g)));
  perform pg_temp.cek('G7', 'gudang mengubah pengiriman langsung', 'ERR%',
    pg_temp.nilai(pg_temp.u(3), format('update pengiriman set kurir_id = %L where id = %L', pg_temp.u(8), g)));
  perform pg_temp.cek('G7', 'kurir mengubah pesanan', '%0 baris%',
    pg_temp.nilai(pg_temp.u(4), format('update pesanan set catatan = ''x'' where id = %L returning id::text', p)));
  perform pg_temp.cek('G7', 'sales melihat pengiriman', '0',
    pg_temp.nilai(pg_temp.u(2), 'select count(*)::text from pengiriman'));
  perform pg_temp.cek('G7', 'kurir lain melihat pengiriman orang lain', '0',
    pg_temp.nilai(pg_temp.u(8), format('select count(*)::text from pengiriman where id = %L', g)));
  perform pg_temp.cek('G7', 'owner melihat semua pengiriman', 'true',
    pg_temp.nilai(pg_temp.u(0), format('select (count(*) = (select count(*) from pengiriman))::text from pengiriman')));
  perform pg_temp.cek('G7', 'gudang cabang lain hanya melihat pengiriman cabangnya sendiri', 'true',
    pg_temp.nilai(pg_temp.u(5), format('select (count(*) = (select count(*) from pengiriman where cabang_id = %L))::text from pengiriman', pg_temp.cab('TS2'))));
  perform pg_temp.cek('G7', 'user tanpa profil memanggil ambil_stop', 'ERR%',
    pg_temp.nilai(pg_temp.u(12), format('select ambil_stop(%L, %L)', g, pg_temp.kode(p))));
  perform pg_temp.cek('G7', 'user tanpa profil memanggil selesaikan_stop', 'ERR%',
    pg_temp.nilai(pg_temp.u(12), format('select selesaikan_stop(%L, true)', pg_temp.stop(g, 1))));
  perform pg_temp.cek('G7', 'id tujuan tidak ada', 'ERR%bukan tugas Anda%',
    pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, true)', gen_random_uuid())));
  perform pg_temp.cek('G7', 'id pengiriman tidak ada (ambil)', 'ERR%bukan tugas Anda%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, %L)', gen_random_uuid(), 'PSN-0001')));
  perform pg_temp.cek('G7', 'id pengiriman tidak ada (berangkat)', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', gen_random_uuid())));
end $$;

-- ================================================================== G8 data tepi
do $$ declare p uuid; g uuid; kb text; begin
  perform pg_temp.set_saldo('CTRUSS', 100);
  perform pg_temp.set_saldo('RENG', 50);
  -- qty pecahan dan tiga item
  p := pg_temp.psn(10, jsonb_build_array(pg_temp.item('CTRUSS', 2.5), pg_temp.item('RENG', 1.25), pg_temp.item('SPANDEX', 0.5)));
  perform pg_temp.set_saldo('SPANDEX', 10);
  g := pg_temp.kirim(4, p);
  perform pg_temp.ambil_semua(g, 4);
  perform pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g));
  perform pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, true)', pg_temp.stop(g, 1)));
  perform pg_temp.cek('G8', 'qty pecahan: CTRUSS keluar 2.5', '97.50', pg_temp.saldo('CTRUSS')::text);
  perform pg_temp.cek('G8', 'qty pecahan: RENG keluar 1.25', '48.75', pg_temp.saldo('RENG')::text);
  perform pg_temp.cek('G8', 'pesanan 3 item menghasilkan 3 mutasi keluar', '3',
    (select count(*)::text from stok_mutasi where pesanan_id = p and jenis = 'keluar'));

  -- produk dinonaktifkan setelah disetujui, sebelum terkirim
  p := pg_temp.psn(11, jsonb_build_array(pg_temp.item('CTRUSS', 3)));
  g := pg_temp.kirim(4, p);
  perform pg_temp.ambil_semua(g, 4);
  perform pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g));
  update produk set aktif = false where kode = 'CTRUSS';
  perform pg_temp.cek('G8', 'produk dinonaktifkan setelah pesanan disetujui: tetap bisa terkirim', 'OK%',
    pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, true)', pg_temp.stop(g, 1))));
  update produk set aktif = true where kode = 'CTRUSS';

  -- kode pesanan unik dan berformat
  perform pg_temp.cek('G8', 'kode pesanan unik', 'true',
    (select (count(distinct kode) = count(*))::text from pesanan));
  perform pg_temp.cek('G8', 'format kode PSN-nnnn', 'true',
    (select bool_and(kode ~ '^PSN-[0-9]{4,}$')::text from pesanan));
  -- pesanan yang disetujui tanpa item (data langsung): bisa dikirim, tidak ada mutasi
  p := pg_temp.psn(12, jsonb_build_array(pg_temp.item('RENG', 1)));
  alter table pesanan_item disable trigger user;   -- simulasi data cacat
  delete from pesanan_item where pesanan_id = p;
  alter table pesanan_item enable trigger user;
  g := pg_temp.kirim(4, p);
  perform pg_temp.ambil_semua(g, 4);
  perform pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g));
  perform pg_temp.cek('G8', 'pesanan tanpa item: terkirim OK', 'OK%',
    pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, true)', pg_temp.stop(g, 1))));
  perform pg_temp.cek('G8', 'pesanan tanpa item: tidak ada mutasi', '0',
    (select count(*)::text from stok_mutasi where pesanan_id = p));
end $$;

-- ================================================================== laporan
do $$ declare r record; baris text := ''; gagal int; total int; begin
  select count(*) filter (where not ok), count(*) into gagal, total from hasil;
  for r in select * from hasil order by no loop
    if (not r.ok or current_setting('uji.laporan', true) = 'penuh') and r.no > 0 /*DARI*/ then
      baris := baris || E'\n' || case when r.ok then 'ok ' else 'XX ' end || r.no || ' ' || r.grup || '|' || left(r.skenario, 70)
        || case when r.ok then '' else ' => ' || left(coalesce(r.aktual, 'NULL'), 60) end;
    end if;
  end loop;
  raise exception E'LAPORAN: % skenario, % gagal%', total, gagal, baris;
end $$;

rollback;
