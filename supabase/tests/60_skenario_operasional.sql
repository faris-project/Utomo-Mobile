-- Simulasi alur operasional pesanan: persetujuan 3 tingkat (BM -> RM -> Owner), penyiapan
-- inventory (scan rak + jumlah), stok, pengiriman, muatan kurir, gagal kirim, pembatalan,
-- hak akses, dan data tepi. Dijalankan sebagai superuser; semua perubahan di-rollback.
-- Laporan keluar lewat exception di akhir (baris XX = gagal).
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
-- a10 sales TS2 | a11 BM TS2 | a12 tanpa profil | a13 RM ('manajemen', tanpa cabang; ditugaskan ke TS1 saja)
-- a14 HR pusat | a15 HR pusat kedua | a16 HR cabang TS1 | a17 HR cabang TS2
insert into auth.users (id) select pg_temp.u(n)::uuid from generate_series(0, 17) n;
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
  (pg_temp.u(11)::uuid, 'BM2', 'branch_manager', pg_temp.cab('TS2')),
  (pg_temp.u(13)::uuid, 'RM', 'manajemen', null),
  (pg_temp.u(14)::uuid, 'HR', 'hr', null),
  (pg_temp.u(15)::uuid, 'HR2', 'hr', null),
  (pg_temp.u(16)::uuid, 'HR TS1', 'hr', pg_temp.cab('TS1')),
  (pg_temp.u(17)::uuid, 'HR TS2', 'hr', pg_temp.cab('TS2'));
insert into rm_cabang values (pg_temp.u(13)::uuid, pg_temp.cab('TS1'));
insert into profiles (id, nama, role, cabang_id, atasan_id) values
  (pg_temp.u(2)::uuid, 'Sales2', 'sales', pg_temp.cab('TS1'), pg_temp.u(1)::uuid),
  (pg_temp.u(10)::uuid, 'Sales10', 'sales', pg_temp.cab('TS2'), null);
insert into customers (id, cabang_id, nama, kategori, sales_id, alamat)
  select pg_temp.c(n), pg_temp.cab('TS1'), 'Toko ' || n, 'toko_bangunan', pg_temp.u(2)::uuid, 'Jl. ' || n
  from generate_series(1, 14) n;
insert into customers (id, cabang_id, nama, kategori, sales_id, alamat)
  values (pg_temp.c(20), pg_temp.cab('TS2'), 'Toko TS2', 'toko_bangunan', pg_temp.u(10)::uuid, 'Jl. TS2');

create temp table hasil (no serial, grup text, skenario text, harap text, aktual text, ok boolean);

-- Jalankan satu perintah sebagai user (RLS berlaku). Mengembalikan nilai kolom pertama
-- baris pertama, 'OK' / 'OK:n' untuk DML dan fungsi void, atau 'ERR: pesan'.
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

create function pg_temp.saldo(k text, cabang text default 'TS1') returns numeric(12, 2) language sql as $$
  select coalesce(sum(m.qty), 0)::numeric(12, 2) from stok_mutasi m join produk p on p.id = m.produk_id
  where p.kode = k and m.cabang_id = pg_temp.cab(cabang) $$;

create function pg_temp.set_saldo(k text, n numeric) returns void language sql as $$
  insert into stok_mutasi (cabang_id, produk_id, jenis, qty, created_by, catatan)
  select pg_temp.cab('TS1'), id, 'koreksi', n - pg_temp.saldo(k), pg_temp.u(3)::uuid, 'uji'
  from produk where kode = k and n - pg_temp.saldo(k) <> 0
$$;

create function pg_temp.kode(pid uuid) returns text language sql as
  $$ select kode from pesanan where id = pid $$;

-- Persetujuan penuh BM -> RM -> Owner. Mengembalikan hasil langkah terakhir.
create function pg_temp.setuju_penuh(pid uuid, bm int default 7) returns text language plpgsql as $$
begin
  perform pg_temp.nilai(pg_temp.u(bm), format('select setujui_pesanan(%L, true)', pid));
  insert into rm_cabang select pg_temp.u(13)::uuid, cabang_id from pesanan where id = pid on conflict do nothing;
  perform pg_temp.nilai(pg_temp.u(13), format('select setujui_pesanan(%L, true)', pid));
  return pg_temp.nilai(pg_temp.u(0), format('select setujui_pesanan(%L, true)', pid));
end $$;

-- Inventory memindai rak dan mengisi jumlah untuk semua barang, lalu konfirmasi siap angkut.
create function pg_temp.scan_semua(pid uuid, inv int default 3) returns void language plpgsql as $$
declare r record;
begin
  for r in select i.id, p.kode, i.qty from pesanan_item i join produk p on p.id = i.produk_id
           where i.pesanan_id = pid order by i.id loop
    perform pg_temp.nilai(pg_temp.u(inv), format('select siapkan_item(%L, %L, %s)', r.id, r.kode, r.qty));
  end loop;
end $$;

create function pg_temp.siapkan(pid uuid, inv int default 3) returns text language plpgsql as $$
begin
  perform pg_temp.scan_semua(pid, inv);
  return pg_temp.nilai(pg_temp.u(inv), format('select konfirmasi_siap(%L)', pid));
end $$;

-- Buat pesanan oleh sales. st: draft | diajukan | ditolak | disetujui | siap (default).
create function pg_temp.psn(cust int, items jsonb, st text default 'siap', sales int default 2)
returns uuid language plpgsql as $$
declare pid uuid; bm int := case when sales = 10 then 11 else 7 end; inv int := case when sales = 10 then 5 else 3 end;
begin
  pid := pg_temp.nilai(pg_temp.u(sales), format(
    'select simpan_pesanan(null, %L, current_date, null, %L::jsonb, %L)::text',
    pg_temp.c(cust), items::text, st <> 'draft'))::uuid;
  if st = 'ditolak' then
    perform pg_temp.nilai(pg_temp.u(bm), format('select setujui_pesanan(%L, false, ''uji'')', pid));
  elsif st in ('disetujui', 'siap') then
    perform pg_temp.setuju_penuh(pid, bm);
    if st = 'siap' then perform pg_temp.siapkan(pid, inv); end if;
  end if;
  return pid;
end $$;

create function pg_temp.kirim(kurir int, variadic pesanan uuid[]) returns uuid language plpgsql as $$
declare r text;
begin
  r := pg_temp.nilai(pg_temp.u(3), format(
    'select buat_pengiriman(%L, %L::uuid[])::text', pg_temp.u(kurir), pesanan::text));
  return case when r ~ '^[0-9a-f-]{36}$' then r::uuid end;
end $$;

create function pg_temp.muatan(pid uuid) returns text language sql as $$
  select coalesce(jsonb_agg(jsonb_build_object('produk_id', produk_id, 'qty', q)), '[]'::jsonb)::text
  from (select produk_id, sum(qty_siap) q from pesanan_item where pesanan_id = pid group by 1) x
$$;

create function pg_temp.ambil(gid uuid, kurir int, pid uuid) returns text language sql as $$
  select pg_temp.nilai(pg_temp.u(kurir),
    format('select ambil_stop(%L, %L, %L::jsonb)', gid, pg_temp.kode(pid), pg_temp.muatan(pid)))
$$;

create function pg_temp.ambil_semua(gid uuid, kurir int) returns void language plpgsql as $$
declare r record;
begin
  for r in select s.pesanan_id from pengiriman_stop s where s.pengiriman_id = gid order by s.urutan loop
    perform pg_temp.ambil(gid, kurir, r.pesanan_id);
  end loop;
end $$;

create function pg_temp.stop(gid uuid, urut int) returns uuid language sql as
  $$ select id from pengiriman_stop where pengiriman_id = gid and urutan = urut $$;

-- Berkas bukti palsu di storage.objects (ikut rollback) untuk tujuan st; mengembalikan jalurnya.
create function pg_temp.berkas(st uuid, ext text default 'jpg') returns text language plpgsql as $$
declare jalur text;
begin
  select g.id::text || '/' || st::text || '/terima-' || replace(gen_random_uuid()::text, '-', '') || '.' || ext
    into jalur from pengiriman_stop x join pengiriman g on g.id = x.pengiriman_id where x.id = st;
  if jalur is not null then insert into storage.objects (bucket_id, name) values ('bukti-kirim', jalur); end if;
  return jalur;
end $$;

-- Tutup tujuan Terkirim lewat jalur resmi (054): bukti sah, lalu terima_stop oleh kurir yang mengantar.
create function pg_temp.terkirim(st uuid, metode text default 'basah', waktu timestamptz default null)
returns text language plpgsql as $$
declare kurir text; jalur text;
begin
  select g.kurir_id::text into kurir from pengiriman_stop x join pengiriman g on g.id = x.pengiriman_id where x.id = st;
  jalur := pg_temp.berkas(st, case metode when 'layar' then 'png' else 'jpg' end);
  return pg_temp.nilai(kurir, format('select terima_stop(%L, %L, %L, %L, %L, %L, null, null)',
    st, metode, case when metode = 'layar' then 'Penerima Uji' end,
    case when metode = 'layar' then jalur end, case when metode = 'basah' then jalur end, waktu));
end $$;

-- Retur yang sedang pulang untuk pesanan p.
create function pg_temp.retur(p uuid) returns uuid language sql as
  $$ select id from retur_barang where pesanan_id = p and status = 'dalam_perjalanan' $$;

-- Pemeriksaan retur: semua barang kondisi baik, oleh user n (bawaan inventory).
create function pg_temp.terima_semua(p uuid, n int default 3) returns text language sql as $$
  select pg_temp.nilai(pg_temp.u(n), format('select terima_retur(%L, %L::jsonb)', r.id,
    (select jsonb_agg(jsonb_build_object('produk_id', i.produk_id, 'baik', i.qty, 'rusak', 0))
       from retur_item i where i.retur_id = r.id)))
    from retur_barang r where r.pesanan_id = p and r.status = 'dalam_perjalanan' $$;


-- Gagal kirim lengkap lewat jalur resmi: 3 percobaan, ajukan pulang, sales memutuskan.
create function pg_temp.percobaan(st uuid, alasan text default 'toko_tutup') returns text language sql as $$
  select pg_temp.nilai(g.kurir_id::text, format('select catat_percobaan(%L, %L, %L, -7.25, 112.75)::text',
           st, alasan, g.id::text || '/' || st::text || '/foto.jpg'))
    from pengiriman_stop x join pengiriman g on g.id = x.pengiriman_id where x.id = st $$;
create function pg_temp.gagal(st uuid, keputusan text default 'tunda') returns text language plpgsql as $$
declare kurir text; sales text; pid uuid; r text;
begin
  select g.kurir_id::text, o.sales_id::text into kurir, sales
    from pengiriman_stop x join pengiriman g on g.id = x.pengiriman_id join pesanan o on o.id = x.pesanan_id where x.id = st;
  perform pg_temp.percobaan(st); perform pg_temp.percobaan(st); perform pg_temp.percobaan(st);
  r := pg_temp.nilai(kurir, format('select ajukan_pulang(%L)::text', st));
  if r not like 'OK%' and r not like '%-%-%-%-%' then return r; end if;
  select id into pid from permintaan_pulang where stop_id = st and status = 'menunggu';
  return pg_temp.nilai(sales, format('select putuskan_pulang(%L, %L)', pid, keputusan));
end $$;

-- Saldo awal gudang TS1.
insert into stok_mutasi (cabang_id, produk_id, jenis, qty, created_by)
  select pg_temp.cab('TS1'), id, 'masuk', q, pg_temp.u(3)::uuid
  from (values ('CTRUSS', 1000), ('SPANDEX', 1000), ('RENG', 1000), ('BONDEX', 1000)) v (k, q)
  join produk on produk.kode = v.k;
insert into stok_mutasi (cabang_id, produk_id, jenis, qty, created_by)
  select pg_temp.cab('TS2'), id, 'masuk', 500, pg_temp.u(5)::uuid from produk where kode = 'CTRUSS';

-- ================================================================== G0 persetujuan 3 tingkat
do $$ declare p uuid; p2 uuid; p3 uuid; p4 uuid; pt2 uuid; begin
  p := pg_temp.psn(1, jsonb_build_array(pg_temp.item('CTRUSS', 2)), 'diajukan');
  perform pg_temp.cek('G0', 'supervisor tidak ikut menyetujui', 'ERR%Giliran persetujuan tingkat 1%',
    pg_temp.nilai(pg_temp.u(1), format('select setujui_pesanan(%L, true)', p)));
  perform pg_temp.cek('G0', 'RM mendahului BM', 'ERR%tingkat 1%',
    pg_temp.nilai(pg_temp.u(13), format('select setujui_pesanan(%L, true)', p)));
  perform pg_temp.cek('G0', 'Owner mendahului BM', 'ERR%tingkat 1%',
    pg_temp.nilai(pg_temp.u(0), format('select setujui_pesanan(%L, true)', p)));
  perform pg_temp.cek('G0', 'BM cabang lain', 'ERR%tingkat 1%',
    pg_temp.nilai(pg_temp.u(11), format('select setujui_pesanan(%L, true)', p)));
  perform pg_temp.cek('G0', 'sales menyetujui pesanannya sendiri', 'ERR%tingkat 1%',
    pg_temp.nilai(pg_temp.u(2), format('select setujui_pesanan(%L, true)', p)));
  perform pg_temp.cek('G0', 'hasil NULL', 'ERR%Pilih setuju%',
    pg_temp.nilai(pg_temp.u(7), format('select setujui_pesanan(%L, null)', p)));
  perform pg_temp.cek('G0', 'pesanan tidak ada', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(7), format('select setujui_pesanan(%L, true)', gen_random_uuid())));
  perform pg_temp.cek('G0', 'user tanpa profil', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(12), format('select setujui_pesanan(%L, true)', p)));
  perform pg_temp.cek('G0', 'BM menyetujui (tingkat 1)', 'OK%',
    pg_temp.nilai(pg_temp.u(7), format('select setujui_pesanan(%L, true)', p)));
  perform pg_temp.cek('G0', 'setelah BM: masih diajukan, tahap 1', 'diajukan/1',
    (select status::text || '/' || tahap_setuju from pesanan where id = p));
  perform pg_temp.cek('G0', 'BM menyetujui dua kali', 'ERR%tingkat 2%',
    pg_temp.nilai(pg_temp.u(7), format('select setujui_pesanan(%L, true)', p)));
  perform pg_temp.cek('G0', 'sales mengubah item setelah BM menyetujui', 'ERR%tidak bisa diubah%',
    pg_temp.nilai(pg_temp.u(2), format('update pesanan_item set qty = 9 where pesanan_id = %L', p)));
  perform pg_temp.cek('G0', 'sales menarik pesanan ke draft setelah BM menyetujui', 'ERR%tidak diizinkan%',
    pg_temp.nilai(pg_temp.u(2), format('update pesanan set status = ''draft'' where id = %L', p)));
  update profiles set aktif = false where id = pg_temp.u(13)::uuid;
  perform pg_temp.cek('G0', 'RM nonaktif (tidak dikenali sebagai pengguna aktif)', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(13), format('select setujui_pesanan(%L, true)', p)));
  update profiles set aktif = true where id = pg_temp.u(13)::uuid;
  perform pg_temp.cek('G0', 'Owner melompati RM', 'ERR%tingkat 2%',
    pg_temp.nilai(pg_temp.u(0), format('select setujui_pesanan(%L, true)', p)));
  perform pg_temp.cek('G0', 'omzet belum tercatat sebelum tingkat 3', '0',
    (select count(*)::text from penjualan where customer_id = pg_temp.c(1)));
  perform pg_temp.cek('G0', 'RM menyetujui (tingkat 2)', 'OK%',
    pg_temp.nilai(pg_temp.u(13), format('select setujui_pesanan(%L, true)', p)));
  perform pg_temp.cek('G0', 'Owner langsung ubah status lewat UPDATE', 'ERR%',
    pg_temp.nilai(pg_temp.u(0), format('update pesanan set status = ''disetujui'' where id = %L', p)));
  perform pg_temp.cek('G0', 'Owner mengubah tahap lewat UPDATE', 'ERR%Kolom alur%',
    pg_temp.nilai(pg_temp.u(0), format('update pesanan set tahap_setuju = 0 where id = %L', p)));
  perform pg_temp.cek('G0', 'BM mengisi siap_at lewat UPDATE', 'ERR%',
    pg_temp.nilai(pg_temp.u(7), format('update pesanan set siap_at = now() where id = %L', p)));
  perform pg_temp.cek('G0', 'Owner menyetujui (tingkat 3)', 'OK%',
    pg_temp.nilai(pg_temp.u(0), format('select setujui_pesanan(%L, true)', p)));
  perform pg_temp.cek('G0', 'status disetujui', 'disetujui',
    (select status::text from pesanan where id = p));
  perform pg_temp.cek('G0', 'omzet belum tercatat saat disetujui (baru saat terkirim)', '0',
    (select count(*)::text from penjualan where customer_id = pg_temp.c(1)));
  perform pg_temp.cek('G0', 'tiga catatan persetujuan berurutan BM,RM,Owner', 'BM,RM,Owner',
    (select string_agg(pr.nama, ',' order by g.tingkat) from pesanan_persetujuan g join profiles pr on pr.id = g.oleh where g.pesanan_id = p));
  perform pg_temp.cek('G0', 'setujui lagi setelah final', 'ERR%tidak sedang menunggu%',
    pg_temp.nilai(pg_temp.u(0), format('select setujui_pesanan(%L, true)', p)));
  perform pg_temp.cek('G0', 'sales melihat catatan persetujuan pesanannya', '3',
    pg_temp.nilai(pg_temp.u(2), format('select count(*)::text from pesanan_persetujuan where pesanan_id = %L', p)));
  perform pg_temp.cek('G0', 'sales tidak bisa menulis catatan persetujuan', 'ERR%',
    pg_temp.nilai(pg_temp.u(2), format('insert into pesanan_persetujuan (pesanan_id, tingkat, oleh, hasil) values (%L, 1, %L, ''setuju'')', p, pg_temp.u(2))));

  -- penolakan di tiap tingkat
  p2 := pg_temp.psn(2, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'diajukan');
  perform pg_temp.cek('G0', 'tolak tanpa alasan', 'ERR%alasan%',
    pg_temp.nilai(pg_temp.u(7), format('select setujui_pesanan(%L, false)', p2)));
  perform pg_temp.cek('G0', 'tolak alasan spasi', 'ERR%alasan%',
    pg_temp.nilai(pg_temp.u(7), format('select setujui_pesanan(%L, false, ''  '')', p2)));
  perform pg_temp.cek('G0', 'BM menolak dengan alasan', 'OK%',
    pg_temp.nilai(pg_temp.u(7), format('select setujui_pesanan(%L, false, ''Harga salah'')', p2)));
  perform pg_temp.cek('G0', 'status ditolak', 'ditolak', (select status::text from pesanan where id = p2));
  perform pg_temp.cek('G0', 'pesanan ditolak tidak bisa disetujui', 'ERR%tidak sedang menunggu%',
    pg_temp.nilai(pg_temp.u(7), format('select setujui_pesanan(%L, true)', p2)));
  perform pg_temp.cek('G0', 'ditolak tidak mencatat omzet', '0',
    (select count(*)::text from penjualan where customer_id = pg_temp.c(2)));

  p3 := pg_temp.psn(3, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'diajukan');
  perform pg_temp.nilai(pg_temp.u(7), format('select setujui_pesanan(%L, true)', p3));
  perform pg_temp.cek('G0', 'RM menolak', 'OK%',
    pg_temp.nilai(pg_temp.u(13), format('select setujui_pesanan(%L, false, ''Kredit macet'')', p3)));
  perform pg_temp.cek('G0', 'ditolak di tingkat 2', 'ditolak', (select status::text from pesanan where id = p3));

  p4 := pg_temp.psn(4, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'diajukan');
  perform pg_temp.nilai(pg_temp.u(7), format('select setujui_pesanan(%L, true)', p4));
  perform pg_temp.nilai(pg_temp.u(13), format('select setujui_pesanan(%L, true)', p4));
  perform pg_temp.cek('G0', 'Owner menolak', 'OK%',
    pg_temp.nilai(pg_temp.u(0), format('select setujui_pesanan(%L, false, ''Batas kredit'')', p4)));
  perform pg_temp.cek('G0', 'ditolak di tingkat 3', 'ditolak', (select status::text from pesanan where id = p4));
  perform pg_temp.cek('G0', 'pesanan draft belum bisa disetujui', 'ERR%tidak sedang menunggu%',
    pg_temp.nilai(pg_temp.u(7), format('select setujui_pesanan(%L, true)', pg_temp.psn(5, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'draft'))));
  perform pg_temp.cek('G0', 'RM melihat pesanan cabang tugasnya saja', 'true',
    pg_temp.nilai(pg_temp.u(13), format('select (count(*) = (select count(*) from pesanan where cabang_id = %L))::text from pesanan', pg_temp.cab('TS1'))));

  -- RM mengelola beberapa BM: hanya cabang yang ditugaskan Owner.
  pt2 := pg_temp.psn(20, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'diajukan', 10);
  perform pg_temp.cek('G0', 'BM TS2 menyetujui tingkat 1', 'OK%',
    pg_temp.nilai(pg_temp.u(11), format('select setujui_pesanan(%L, true)', pt2)));
  perform pg_temp.cek('G0', 'RM tidak melihat pesanan cabang yang bukan tugasnya', '0 baris',
    pg_temp.nilai(pg_temp.u(13), format('select id::text from pesanan where id = %L', pt2)));
  perform pg_temp.cek('G0', 'RM tidak menyetujui cabang yang bukan tugasnya', 'ERR%tingkat 2%',
    pg_temp.nilai(pg_temp.u(13), format('select setujui_pesanan(%L, true)', pt2)));
  perform pg_temp.cek('G0', 'BM tidak mengatur cabang RM', 'ERR%Hanya Owner%',
    pg_temp.nilai(pg_temp.u(7), format('select atur_cabang_rm(%L, array[%L]::uuid[])', pg_temp.u(13), pg_temp.cab('TS2'))));
  perform pg_temp.cek('G0', 'RM tidak mengatur cabangnya sendiri', 'ERR%Hanya Owner%',
    pg_temp.nilai(pg_temp.u(13), format('select atur_cabang_rm(%L, array[%L]::uuid[])', pg_temp.u(13), pg_temp.cab('TS2'))));
  perform pg_temp.cek('G0', 'cabang RM hanya untuk pengguna RM', 'ERR%bukan RM%',
    pg_temp.nilai(pg_temp.u(0), format('select atur_cabang_rm(%L, array[%L]::uuid[])', pg_temp.u(7), pg_temp.cab('TS2'))));
  perform pg_temp.cek('G0', 'Owner menambah TS2 ke tugas RM', 'OK%',
    pg_temp.nilai(pg_temp.u(0), format('select atur_cabang_rm(%L, array[%L, %L]::uuid[])', pg_temp.u(13), pg_temp.cab('TS1'), pg_temp.cab('TS2'))));
  perform pg_temp.cek('G0', 'RM kini menyetujui pesanan TS2', 'OK%',
    pg_temp.nilai(pg_temp.u(13), format('select setujui_pesanan(%L, true)', pt2)));
  perform pg_temp.cek('G0', 'tugas RM tercatat dua cabang', '2',
    (select count(*)::text from rm_cabang where rm_id = pg_temp.u(13)::uuid));
  perform pg_temp.cek('G0', 'RM tidak bisa mengubah tugasnya lewat tabel', 'ERR%permission denied%',
    pg_temp.nilai(pg_temp.u(13), format('delete from rm_cabang where rm_id = %L', pg_temp.u(13))));
  perform pg_temp.cek('G0', 'cabang tidak dikenal ditolak', 'ERR%tidak dikenal%',
    pg_temp.nilai(pg_temp.u(0), format('select atur_cabang_rm(%L, array[%L]::uuid[])', pg_temp.u(13), gen_random_uuid())));
  perform pg_temp.nilai(pg_temp.u(0), format('select atur_cabang_rm(%L, array[]::uuid[])', pg_temp.u(13)));
  perform pg_temp.cek('G0', 'RM tanpa tugas tidak melihat pesanan apa pun', '0',
    pg_temp.nilai(pg_temp.u(13), 'select count(*)::text from pesanan'));
  perform pg_temp.nilai(pg_temp.u(0), format('select atur_cabang_rm(%L, array[%L]::uuid[])', pg_temp.u(13), pg_temp.cab('TS1')));
end $$;

-- ================================================================== G1 pesanan yang boleh dikirim
do $$ declare pd uuid; pa uuid; pt uuid; ps uuid; pb uuid; p_ts2 uuid; hantu uuid := gen_random_uuid(); begin
  pd := pg_temp.psn(1, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'draft');
  pa := pg_temp.psn(2, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'diajukan');
  pt := pg_temp.psn(3, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'ditolak');
  pb := pg_temp.psn(6, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'disetujui');
  ps := pg_temp.psn(4, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'siap');
  p_ts2 := pg_temp.psn(20, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'siap', 10);
  perform pg_temp.cek('G1', 'draft tidak bisa dikirim', 'ERR%Hanya pesanan disetujui%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), pd)));
  perform pg_temp.cek('G1', 'diajukan tidak bisa dikirim', 'ERR%Hanya pesanan disetujui%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), pa)));
  perform pg_temp.cek('G1', 'ditolak tidak bisa dikirim', 'ERR%Hanya pesanan disetujui%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), pt)));
  perform pg_temp.cek('G1', 'disetujui tapi belum siap angkut', 'ERR%belum dikonfirmasi siap angkut%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), pb)));
  perform pg_temp.cek('G1', 'id pesanan tidak ada', 'ERR%Hanya pesanan disetujui%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), hantu)));
  perform pg_temp.cek('G1', 'pesanan sama dua kali dalam daftar', 'ERR%',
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
  perform pg_temp.cek('G1', 'user tanpa profil', 'ERR%Tidak boleh membuat%',
    pg_temp.nilai(pg_temp.u(12), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), ps)));
  perform pg_temp.cek('G1', 'RM tidak membuat pengiriman', 'ERR%Tidak boleh membuat%',
    pg_temp.nilai(pg_temp.u(13), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), ps)));
  update profiles set aktif = false where id = pg_temp.u(4)::uuid;
  perform pg_temp.cek('G1', 'kurir nonaktif', 'ERR%Kurir tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), ps)));
  update profiles set aktif = true where id = pg_temp.u(4)::uuid;
  update profiles set aktif = false where id = pg_temp.u(3)::uuid;
  perform pg_temp.cek('G1', 'gudang nonaktif', 'ERR%Tidak boleh membuat%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), ps)));
  update profiles set aktif = true where id = pg_temp.u(3)::uuid;
  perform pg_temp.cek('G1', 'sales dipilih jadi kurir', 'ERR%Kurir tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(2), ps)));
  perform pg_temp.cek('G1', 'owner lintas cabang (kurir TS2, pesanan TS2)', '%-%-%-%-%',
    pg_temp.nilai(pg_temp.u(0), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(6), p_ts2)));
  perform pg_temp.cek('G1', 'BM tidak boleh membuat pengiriman', 'ERR%Tidak boleh membuat%',
    pg_temp.nilai(pg_temp.u(7), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), ps)));
  perform pg_temp.cek('G1', 'supervisor tidak boleh membuat pengiriman', 'ERR%Tidak boleh membuat%',
    pg_temp.nilai(pg_temp.u(1), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), ps)));
  perform pg_temp.cek('G1', 'inventory membuat pengiriman', '%-%-%-%-%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(4), ps)));
  perform pg_temp.cek('G1', 'pesanan yang sama ke pengiriman kedua', 'ERR%sudah masuk pengiriman lain%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(8), ps)));
end $$;

-- ================================================================== G2 pesanan diubah atau dihapus
do $$ declare pb uuid; pk uuid; ps uuid; begin
  pb := pg_temp.psn(5, jsonb_build_array(pg_temp.item('RENG', 2)), 'disetujui');
  ps := (select pesanan_id from pengiriman_stop limit 1);
  perform pg_temp.cek('G2', 'supervisor menghapus pesanan dalam pengiriman (RLS)', 'OK:0',
    pg_temp.nilai(pg_temp.u(1), format('delete from pesanan where id = %L', ps)));
  perform pg_temp.cek('G2', 'BM menghapus pesanan disetujui (RLS)', 'OK:0',
    pg_temp.nilai(pg_temp.u(7), format('delete from pesanan where id = %L', pb)));
  perform pg_temp.cek('G2', 'owner mengubah disetujui -> ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(0), format('update pesanan set status = ''ditolak'' where id = %L', pb)));
  perform pg_temp.cek('G2', 'owner mengubah disetujui -> draft', 'ERR%',
    pg_temp.nilai(pg_temp.u(0), format('update pesanan set status = ''draft'' where id = %L', pb)));
  perform pg_temp.cek('G2', 'mengubah item pesanan disetujui', 'ERR%tidak bisa diubah%',
    pg_temp.nilai(pg_temp.u(7), format('update pesanan_item set qty = 99 where pesanan_id = %L', pb)));
  perform pg_temp.cek('G2', 'menghapus item pesanan disetujui', 'ERR%tidak bisa diubah%',
    pg_temp.nilai(pg_temp.u(7), format('delete from pesanan_item where pesanan_id = %L', pb)));
  perform pg_temp.cek('G2', 'sales mengubah pesanan disetujui miliknya', '%0 baris%',
    pg_temp.nilai(pg_temp.u(2), format('update pesanan set catatan = ''x'' where id = %L returning id::text', pb)));
  perform pg_temp.cek('G2', 'sales menghapus pesanan diajukan', 'OK:0',
    pg_temp.nilai(pg_temp.u(2), format('delete from pesanan where id = %L', pg_temp.psn(6, jsonb_build_array(pg_temp.item('RENG', 1)), 'diajukan'))));
  pk := pg_temp.psn(7, jsonb_build_array(pg_temp.item('RENG', 1)), 'draft');
  perform pg_temp.cek('G2', 'sales mengganti kode pesanan draf', 'ERR%',
    pg_temp.nilai(pg_temp.u(2), format('update pesanan set kode = ''PSN-9999'' where id = %L', pk)));
  perform pg_temp.cek('G2', 'sales mengisi siap_at pada draf', 'ERR%Kolom alur%',
    pg_temp.nilai(pg_temp.u(2), format('update pesanan set siap_at = now() where id = %L', pk)));
  perform pg_temp.cek('G2', 'sales mengisi qty_siap pada item draf', 'ERR%penyiapan%',
    pg_temp.nilai(pg_temp.u(2), format('update pesanan_item set qty_siap = qty where pesanan_id = %L', pk)));
  perform pg_temp.cek('G2', 'inventory mengubah status pesanan', '%0 baris%',
    pg_temp.nilai(pg_temp.u(3), format('update pesanan set status = ''ditolak'' where id = %L returning id::text', pk)));
end $$;

-- ================================================================== G3 penyiapan inventory (scan rak)
do $$ declare pd uuid; pa uuid; pb uuid; pm uuid; i1 uuid; i2 uuid; s0 numeric; ia uuid; begin
  perform pg_temp.set_saldo('CTRUSS', 10);
  perform pg_temp.set_saldo('SPANDEX', 100);
  pa := pg_temp.psn(8, jsonb_build_array(pg_temp.item('CTRUSS', 8)), 'disetujui');
  ia := (select id from pesanan_item where pesanan_id = pa);
  s0 := pg_temp.saldo('CTRUSS');
  perform pg_temp.cek('G3', 'scan barang yang salah (Spandex untuk item C-Truss)', 'ERR%bukan C-Truss%',
    pg_temp.nilai(pg_temp.u(3), format('select siapkan_item(%L, ''SPANDEX'', 8)', ia)));
  perform pg_temp.cek('G3', 'tanpa scan (kode kosong)', 'ERR%Scan QR%',
    pg_temp.nilai(pg_temp.u(3), format('select siapkan_item(%L, '''', 8)', ia)));
  perform pg_temp.cek('G3', 'kode NULL', 'ERR%Scan QR%',
    pg_temp.nilai(pg_temp.u(3), format('select siapkan_item(%L, null, 8)', ia)));
  perform pg_temp.cek('G3', 'jumlah kurang dari pesanan', 'ERR%harus sama%',
    pg_temp.nilai(pg_temp.u(3), format('select siapkan_item(%L, ''CTRUSS'', 7)', ia)));
  perform pg_temp.cek('G3', 'jumlah lebih dari pesanan', 'ERR%harus sama%',
    pg_temp.nilai(pg_temp.u(3), format('select siapkan_item(%L, ''CTRUSS'', 9)', ia)));
  perform pg_temp.cek('G3', 'jumlah nol', 'ERR%Isi jumlah%',
    pg_temp.nilai(pg_temp.u(3), format('select siapkan_item(%L, ''CTRUSS'', 0)', ia)));
  perform pg_temp.cek('G3', 'jumlah NULL', 'ERR%Isi jumlah%',
    pg_temp.nilai(pg_temp.u(3), format('select siapkan_item(%L, ''CTRUSS'', null)', ia)));
  perform pg_temp.cek('G3', 'kurir mencoba menyiapkan', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(4), format('select siapkan_item(%L, ''CTRUSS'', 8)', ia)));
  perform pg_temp.cek('G3', 'BM mencoba menyiapkan', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(7), format('select siapkan_item(%L, ''CTRUSS'', 8)', ia)));
  perform pg_temp.cek('G3', 'supervisor mencoba menyiapkan', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(1), format('select siapkan_item(%L, ''CTRUSS'', 8)', ia)));
  perform pg_temp.cek('G3', 'sales mencoba menyiapkan', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(2), format('select siapkan_item(%L, ''CTRUSS'', 8)', ia)));
  perform pg_temp.cek('G3', 'inventory cabang lain', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(5), format('select siapkan_item(%L, ''CTRUSS'', 8)', ia)));
  perform pg_temp.cek('G3', 'item tidak ada', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(3), format('select siapkan_item(%L, ''CTRUSS'', 8)', gen_random_uuid())));
  perform pg_temp.cek('G3', 'konfirmasi sebelum ada barang dicocokkan', 'ERR%belum dicocokkan%',
    pg_temp.nilai(pg_temp.u(3), format('select konfirmasi_siap(%L)', pa)));
  perform pg_temp.cek('G3', 'huruf kecil dan spasi pada kode rak diterima', 'OK%',
    pg_temp.nilai(pg_temp.u(3), format('select siapkan_item(%L, '' ctruss '', 8)', ia)));
  perform pg_temp.cek('G3', 'menyiapkan tidak mengubah stok sebelum konfirmasi', s0::text, pg_temp.saldo('CTRUSS')::text);
  pd := pg_temp.psn(9, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'diajukan');
  perform pg_temp.cek('G3', 'pesanan diajukan tidak bisa disiapkan', 'ERR%belum disetujui penuh%',
    pg_temp.nilai(pg_temp.u(3), format('select siapkan_item(%L, ''CTRUSS'', 1)',
      (select id from pesanan_item where pesanan_id = pd))));

  -- stok kurang di gudang saat konfirmasi (8 sudah dipakai di pa; sisa 2)
  perform pg_temp.cek('G3', 'konfirmasi pesanan pertama (8 dari 10)', 'OK%',
    pg_temp.nilai(pg_temp.u(3), format('select konfirmasi_siap(%L)', pa)));
  perform pg_temp.cek('G3', 'stok berkurang saat siap angkut', (s0 - 8)::text, pg_temp.saldo('CTRUSS')::text);
  perform pg_temp.cek('G3', 'konfirmasi dua kali', 'ERR%sudah dikonfirmasi%',
    pg_temp.nilai(pg_temp.u(3), format('select konfirmasi_siap(%L)', pa)));
  perform pg_temp.cek('G3', 'scan ulang setelah siap', 'ERR%sudah dikonfirmasi%',
    pg_temp.nilai(pg_temp.u(3), format('select siapkan_item(%L, ''CTRUSS'', 8)', ia)));
  perform pg_temp.cek('G3', 'mutasi keluar tepat 1 baris', '1',
    (select count(*)::text from stok_mutasi where pesanan_id = pa and jenis = 'keluar'));

  pb := pg_temp.psn(10, jsonb_build_array(pg_temp.item('CTRUSS', 5)), 'disetujui');
  perform pg_temp.scan_semua(pb);
  perform pg_temp.cek('G3', 'stok habis mendadak: konfirmasi ditolak (butuh 5, ada 2)', 'ERR%Stok C-Truss kurang%',
    pg_temp.nilai(pg_temp.u(3), format('select konfirmasi_siap(%L)', pb)));
  perform pg_temp.cek('G3', 'pesanan tetap belum siap setelah ditolak', 'true',
    (select (siap_at is null)::text from pesanan where id = pb));
  perform pg_temp.cek('G3', 'saldo tak berubah karena penolakan', (s0 - 8)::text, pg_temp.saldo('CTRUSS')::text);
  perform pg_temp.nilai(pg_temp.u(3), format('insert into stok_mutasi (cabang_id, produk_id, jenis, qty) select %L, id, ''masuk'', 10 from produk where kode = ''CTRUSS''', pg_temp.cab('TS1')));
  perform pg_temp.cek('G3', 'barang masuk lalu konfirmasi berhasil', 'OK%',
    pg_temp.nilai(pg_temp.u(3), format('select konfirmasi_siap(%L)', pb)));

  -- dua item berbeda dalam satu pesanan
  pm := pg_temp.psn(11, jsonb_build_array(pg_temp.item('SPANDEX', 3), pg_temp.item('RENG', 4)), 'disetujui');
  i1 := (select i.id from pesanan_item i join produk p on p.id = i.produk_id where i.pesanan_id = pm and p.kode = 'SPANDEX');
  i2 := (select i.id from pesanan_item i join produk p on p.id = i.produk_id where i.pesanan_id = pm and p.kode = 'RENG');
  perform pg_temp.nilai(pg_temp.u(3), format('select siapkan_item(%L, ''SPANDEX'', 3)', i1));
  perform pg_temp.cek('G3', 'baru satu dari dua barang: konfirmasi ditolak', 'ERR%belum dicocokkan%',
    pg_temp.nilai(pg_temp.u(3), format('select konfirmasi_siap(%L)', pm)));
  perform pg_temp.cek('G3', 'item kedua discan dengan QR item pertama', 'ERR%bukan Reng%',
    pg_temp.nilai(pg_temp.u(3), format('select siapkan_item(%L, ''SPANDEX'', 4)', i2)));
  perform pg_temp.nilai(pg_temp.u(3), format('select siapkan_item(%L, ''RENG'', 4)', i2));
  perform pg_temp.cek('G3', 'dua barang cocok: konfirmasi berhasil', 'OK%',
    pg_temp.nilai(pg_temp.u(3), format('select konfirmasi_siap(%L)', pm)));
  perform pg_temp.cek('G3', 'dua mutasi keluar', '2',
    (select count(*)::text from stok_mutasi where pesanan_id = pm and jenis = 'keluar'));

  -- batal siap angkut
  perform pg_temp.cek('G3', 'batal siap tanpa alasan', 'ERR%alasan%',
    pg_temp.nilai(pg_temp.u(3), format('select batalkan_siap(%L, '' '')', pm)));
  perform pg_temp.cek('G3', 'batal siap oleh kurir', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(4), format('select batalkan_siap(%L, ''x'')', pm)));
  perform pg_temp.cek('G3', 'batal siap pesanan yang belum siap', 'ERR%belum dikonfirmasi%',
    pg_temp.nilai(pg_temp.u(3), format('select batalkan_siap(%L, ''x'')', pg_temp.psn(12, jsonb_build_array(pg_temp.item('RENG', 1)), 'disetujui'))));
  perform pg_temp.cek('G3', 'batal siap: barang rusak', 'OK%',
    pg_temp.nilai(pg_temp.u(3), format('select batalkan_siap(%L, ''Barang rusak'')', pm)));
  perform pg_temp.cek('G3', 'stok kembali (net nol untuk pesanan ini)', '0.00',
    (select coalesce(sum(qty), 0)::numeric(12, 2)::text from stok_mutasi where pesanan_id = pm));
  perform pg_temp.cek('G3', 'penyiapan direset', 'true',
    (select (siap_at is null and not exists (select 1 from pesanan_item where pesanan_id = pm and qty_siap is not null))::text from pesanan where id = pm));
  perform pg_temp.cek('G3', 'disiapkan ulang berhasil', 'OK%', pg_temp.siapkan(pm));
end $$;

-- ================================================================== G4 kurir memuat (kode + checklist)
do $$ declare pa uuid; pq uuid; g uuid; gq uuid; kd text; ct uuid; sp uuid; bx uuid; begin
  perform pg_temp.set_saldo('CTRUSS', 1000);
  perform pg_temp.set_saldo('SPANDEX', 1000);
  select id into ct from produk where kode = 'CTRUSS';
  select id into sp from produk where kode = 'SPANDEX';
  select id into bx from produk where kode = 'BONDEX';
  pa := pg_temp.psn(1, jsonb_build_array(pg_temp.item('CTRUSS', 4), pg_temp.item('SPANDEX', 2)));
  pq := pg_temp.psn(2, jsonb_build_array(pg_temp.item('CTRUSS', 4)));
  g := pg_temp.kirim(4, pa);
  gq := pg_temp.kirim(8, pq);
  kd := pg_temp.kode(pa);
  perform pg_temp.cek('G4', 'kurir lain (cabang sama) memuat', 'ERR%bukan tugas Anda%',
    pg_temp.nilai(pg_temp.u(8), format('select ambil_stop(%L, %L, %L::jsonb)', g, kd, pg_temp.muatan(pa))));
  perform pg_temp.cek('G4', 'gudang memuat atas nama kurir', 'ERR%bukan tugas Anda%',
    pg_temp.nilai(pg_temp.u(3), format('select ambil_stop(%L, %L, %L::jsonb)', g, kd, pg_temp.muatan(pa))));
  perform pg_temp.cek('G4', 'tanpa checklist (muatan NULL)', 'ERR%Centang barang%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, %L)', g, kd)));
  perform pg_temp.cek('G4', 'checklist kosong', 'ERR%Centang barang%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, %L, ''[]''::jsonb)', g, kd)));
  perform pg_temp.cek('G4', 'checklist bukan array', 'ERR%Centang barang%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, %L, ''{}''::jsonb)', g, kd)));
  perform pg_temp.cek('G4', 'jumlah C-Truss kurang', 'ERR%Muatan C-Truss tidak cocok%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, %L, %L::jsonb)', g, kd,
      jsonb_build_array(jsonb_build_object('produk_id', ct, 'qty', 3), jsonb_build_object('produk_id', sp, 'qty', 2))::text)));
  perform pg_temp.cek('G4', 'jumlah C-Truss lebih', 'ERR%Muatan C-Truss tidak cocok%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, %L, %L::jsonb)', g, kd,
      jsonb_build_array(jsonb_build_object('produk_id', ct, 'qty', 5), jsonb_build_object('produk_id', sp, 'qty', 2))::text)));
  perform pg_temp.cek('G4', 'satu barang tidak dicentang (Spandex hilang)', 'ERR%Muatan Spandex tidak cocok%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, %L, %L::jsonb)', g, kd,
      jsonb_build_array(jsonb_build_object('produk_id', ct, 'qty', 4))::text)));
  perform pg_temp.cek('G4', 'barang asing ikut dimuat (Bondex)', 'ERR%Muatan Bondex tidak cocok%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, %L, %L::jsonb)', g, kd,
      jsonb_build_array(jsonb_build_object('produk_id', ct, 'qty', 4), jsonb_build_object('produk_id', sp, 'qty', 2), jsonb_build_object('produk_id', bx, 'qty', 1))::text)));
  perform pg_temp.cek('G4', 'produk_id bukan uuid', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, %L, %L::jsonb)', g, kd,
      jsonb_build_array(jsonb_build_object('produk_id', 'abc', 'qty', 4))::text)));
  perform pg_temp.cek('G4', 'kode kosong', 'ERR%tidak ada di pengiriman ini%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, '''', %L::jsonb)', g, pg_temp.muatan(pa))));
  perform pg_temp.cek('G4', 'kode NULL', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, null, %L::jsonb)', g, pg_temp.muatan(pa))));
  perform pg_temp.cek('G4', 'kode pesanan dari pengiriman lain', 'ERR%tidak ada di pengiriman ini%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, %L, %L::jsonb)', g, pg_temp.kode(pq), pg_temp.muatan(pq))));
  perform pg_temp.cek('G4', 'berangkat sebelum dimuat', 'ERR%belum dimuat%',
    pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g)));
  perform pg_temp.cek('G4', 'percobaan gagal tidak menandai diambil', 'true',
    (select (diambil_at is null)::text from pengiriman_stop where pengiriman_id = g));
  update profiles set aktif = false where id = pg_temp.u(4)::uuid;
  perform pg_temp.cek('G4', 'kurir nonaktif memuat', 'ERR%bukan tugas Anda%', pg_temp.ambil(g, 4, pa));
  update profiles set aktif = true where id = pg_temp.u(4)::uuid;
  update profiles set role = 'sales' where id = pg_temp.u(4)::uuid;
  perform pg_temp.cek('G4', 'perannya sudah bukan kurir', 'ERR%bukan tugas Anda%', pg_temp.ambil(g, 4, pa));
  update profiles set role = 'miles' where id = pg_temp.u(4)::uuid;
  perform pg_temp.cek('G4', 'muat dengan checklist cocok', 'OK%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, %L, %L::jsonb)', g, ' ' || lower(kd) || ' ', pg_temp.muatan(pa))));
  perform pg_temp.cek('G4', 'muat dua kali', 'ERR%sudah diambil%', pg_temp.ambil(g, 4, pa));
  perform pg_temp.cek('G4', 'jumlah satu produk dipecah dua baris (2+2) dijumlahkan', 'OK%',
    pg_temp.nilai(pg_temp.u(8), format('select ambil_stop(%L, %L, %L::jsonb)', gq, pg_temp.kode(pq),
      jsonb_build_array(jsonb_build_object('produk_id', ct, 'qty', 2), jsonb_build_object('produk_id', ct, 'qty', 2))::text)));
  perform pg_temp.cek('G4', 'berangkat setelah semua dimuat', 'OK%',
    pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g)));
  perform pg_temp.cek('G4', 'muat setelah berangkat', 'ERR%sudah berangkat%', pg_temp.ambil(g, 4, pa));
end $$;

-- ================================================================== G5 stok, terkirim, penerima tidak ada
do $$ declare p1 uuid; p2 uuid; g uuid; g2 uuid; g3 uuid; s1 uuid; s2 uuid; s0 numeric; pb uuid; gb uuid; sb numeric; begin
  perform pg_temp.set_saldo('CTRUSS', 100);
  perform pg_temp.set_saldo('RENG', 50);
  p1 := pg_temp.psn(1, jsonb_build_array(pg_temp.item('CTRUSS', 10)));
  p2 := pg_temp.psn(2, jsonb_build_array(pg_temp.item('CTRUSS', 5), pg_temp.item('RENG', 3)));
  perform pg_temp.cek('G5', 'saldo setelah dua pesanan siap angkut (100-10-5)', '85.00', pg_temp.saldo('CTRUSS')::text);
  g := pg_temp.kirim(4, p1, p2);
  perform pg_temp.ambil_semua(g, 4);
  perform pg_temp.cek('G5', 'berangkat tidak memotong stok lagi', 'OK%',
    pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g)));
  perform pg_temp.cek('G5', 'saldo tetap setelah berangkat', '85.00', pg_temp.saldo('CTRUSS')::text);
  s1 := pg_temp.stop(g, 1); s2 := pg_temp.stop(g, 2);
  perform pg_temp.cek('G5', 'gagal sekali ketuk tidak lagi bisa', 'ERR%percobaan kirim%',
    pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, false, %L)', s1, 'x')));
  perform pg_temp.cek('G5', 'hasil NULL', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, null, %L)', s1, 'x')));
  perform pg_temp.cek('G5', 'stop belum berubah setelah percobaan gagal', 'menunggu',
    (select status::text from pengiriman_stop where id = s1));
  perform pg_temp.cek('G5', 'toko tutup: tiga percobaan, pulang, sales menunda', 'OK%', pg_temp.gagal(s1));
  perform pg_temp.cek('G5', 'gagal belum mengembalikan stok (barang masih di truk)', '85.00', pg_temp.saldo('CTRUSS')::text);
  perform pg_temp.cek('G5', 'retur tercatat dalam perjalanan pulang', 'dalam_perjalanan',
    (select status from retur_barang where pesanan_id = p1));
  perform pg_temp.cek('G5', 'pesanan masih tercatat siap selama barang pulang', 'true',
    (select (siap_at is not null)::text from pesanan where id = p1));
  perform pg_temp.cek('G5', 'tak bisa dijadwalkan selama barang pulang', 'ERR%dalam perjalanan pulang%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(8), p1)));
  perform pg_temp.cek('G5', 'batal siap ditolak selama barang pulang', 'ERR%perjalanan pulang%',
    pg_temp.nilai(pg_temp.u(3), format('select batalkan_siap(%L, %L)', p1, 'x')));
  perform pg_temp.cek('G5', 'kurir tak boleh menerima retur', 'ERR%Retur tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(4), format('select terima_retur(%L, %L::jsonb)', pg_temp.retur(p1), '[]')));
  perform pg_temp.cek('G5', 'BM tak boleh menerima retur', 'ERR%Retur tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(7), format('select terima_retur(%L, %L::jsonb)', pg_temp.retur(p1), '[]')));
  perform pg_temp.cek('G5', 'retur diterima inventory (semua baik)', 'OK%', pg_temp.terima_semua(p1));
  perform pg_temp.cek('G5', 'retur diterima: stok bertambah (85 + 10)', '95.00', pg_temp.saldo('CTRUSS')::text);
  perform pg_temp.cek('G5', 'retur diterima dua kali', '0', (select count(*)::text from retur_barang where pesanan_id = p1 and status = 'dalam_perjalanan'));
  perform pg_temp.cek('G5', 'pesanan gagal harus disiapkan ulang', 'true',
    (select (siap_at is null and not exists (select 1 from pesanan_item where pesanan_id = p1 and qty_siap is not null))::text from pesanan where id = p1));
  perform pg_temp.cek('G5', 'tujuan gagal lalu ditutup terkirim', 'ERR%sudah diselesaikan%',
    pg_temp.terkirim(s1));
  perform pg_temp.cek('G5', 'tujuan kedua terkirim', 'OK%',
    pg_temp.terkirim(s2));
  perform pg_temp.cek('G5', 'terkirim tidak mengubah stok', '95.00', pg_temp.saldo('CTRUSS')::text);
  perform pg_temp.cek('G5', 'omzet tercatat saat terkirim', (select total::text from pesanan where id = p2),
    (select coalesce(sum(omzet), 0)::text from penjualan where customer_id = pg_temp.c(2)));
  perform pg_temp.cek('G5', 'pesanan terkirim punya terkirim_at, yang gagal tidak', 'true/true',
    (select (select terkirim_at is not null from pesanan where id = p2)::text || '/'
         || (select terkirim_at is null from pesanan where id = p1)::text));
  perform pg_temp.cek('G5', 'gagal tidak mencatat omzet', '0',
    (select count(*)::text from penjualan where customer_id = pg_temp.c(1)));
  perform pg_temp.cek('G5', 'retry jaringan: terkirim dua kali', 'ERR%',
    pg_temp.terkirim(s2));
  perform pg_temp.cek('G5', 'stok tidak berubah oleh retry', '95.00', pg_temp.saldo('CTRUSS')::text);
  perform pg_temp.cek('G5', 'p2: dua mutasi keluar, tanpa masuk', '2/0',
    (select count(*) filter (where jenis = 'keluar') || '/' || count(*) filter (where jenis = 'masuk') from stok_mutasi where pesanan_id = p2));
  perform pg_temp.cek('G5', 'pengiriman selesai walau satu gagal', 'selesai', (select status::text from pengiriman where id = g));
  perform pg_temp.cek('G5', 'menutup tujuan di pengiriman selesai', 'ERR%sudah selesai%',
    pg_temp.terkirim(s1));

  perform pg_temp.cek('G5', 'jadwal ulang tanpa disiapkan lagi', 'ERR%belum dikonfirmasi siap angkut%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(8), p1)));
  perform pg_temp.cek('G5', 'disiapkan ulang (stok keluar lagi)', 'OK%', pg_temp.siapkan(p1));
  perform pg_temp.cek('G5', 'saldo setelah siap ulang', '85.00', pg_temp.saldo('CTRUSS')::text);
  g2 := pg_temp.kirim(8, p1);
  perform pg_temp.cek('G5', 'jadwal ulang setelah siap ulang', '%-%-%-%-%', g2::text);
  perform pg_temp.cek('G5', 'pesanan terkirim tak bisa dijadwalkan lagi', 'ERR%sudah masuk pengiriman lain%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(8), p2)));
  perform pg_temp.ambil_semua(g2, 8);
  perform pg_temp.nilai(pg_temp.u(8), format('select berangkat_pengiriman(%L)', g2));
  perform pg_temp.gagal(pg_temp.stop(g2, 1));
  perform pg_temp.cek('G5', 'gagal kedua: stok belum kembali', '85.00', pg_temp.saldo('CTRUSS')::text);
  perform pg_temp.terima_semua(p1);
  perform pg_temp.cek('G5', 'gagal kedua: stok kembali setelah retur diterima', '95.00', pg_temp.saldo('CTRUSS')::text);
  perform pg_temp.siapkan(p1);
  g3 := pg_temp.kirim(4, p1);
  perform pg_temp.ambil_semua(g3, 4);
  perform pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g3));
  perform pg_temp.terkirim(pg_temp.stop(g3, 1));
  perform pg_temp.cek('G5', 'percobaan ketiga terkirim: stok akhir 85', '85.00', pg_temp.saldo('CTRUSS')::text);
  perform pg_temp.cek('G5', 'bersih untuk p1 = keluar 10', '-10.00',
    (select coalesce(sum(qty), 0)::numeric(12, 2)::text from stok_mutasi where pesanan_id = p1));

  -- angka "dipesan" mengikuti siklus pesanan (produk Bondex belum pernah dipakai)
  pb := pg_temp.psn(3, jsonb_build_array(pg_temp.item('BONDEX', 7)), 'disetujui');
  perform pg_temp.cek('G5', '"dipesan" naik saat disetujui penuh', '7.00',
    (select f.dipesan::numeric(12, 2)::text from stok_cabang(pg_temp.cab('TS1')) f join produk pr on pr.id = f.produk_id where pr.kode = 'BONDEX'));
  perform pg_temp.siapkan(pb);
  perform pg_temp.cek('G5', '"dipesan" turun saat barang keluar (siap angkut)', '0.00',
    (select f.dipesan::numeric(12, 2)::text from stok_cabang(pg_temp.cab('TS1')) f join produk pr on pr.id = f.produk_id where pr.kode = 'BONDEX'));
  gb := pg_temp.kirim(4, pb);
  perform pg_temp.ambil_semua(gb, 4);
  perform pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', gb));
  perform pg_temp.gagal(pg_temp.stop(gb, 1));
  perform pg_temp.cek('G5', '"dipesan" tetap 0 selama barang pulang', '0.00',
    (select f.dipesan::numeric(12, 2)::text from stok_cabang(pg_temp.cab('TS1')) f join produk pr on pr.id = f.produk_id where pr.kode = 'BONDEX'));
  perform pg_temp.terima_semua(pb);
  perform pg_temp.cek('G5', '"dipesan" naik lagi setelah retur diterima', '7.00',
    (select f.dipesan::numeric(12, 2)::text from stok_cabang(pg_temp.cab('TS1')) f join produk pr on pr.id = f.produk_id where pr.kode = 'BONDEX'));
end $$;

-- ================================================================== G6 kurir atau pengiriman bermasalah
do $$ declare p1 uuid; p2 uuid; p3 uuid; g uuid; g2 uuid; sbl numeric; begin
  perform pg_temp.set_saldo('CTRUSS', 200);
  p1 := pg_temp.psn(1, jsonb_build_array(pg_temp.item('CTRUSS', 4)));
  g := pg_temp.kirim(4, p1);
  perform pg_temp.ambil(g, 4, p1);
  update profiles set aktif = false where id = pg_temp.u(4)::uuid;
  perform pg_temp.cek('G6', 'kurir dinonaktifkan tidak bisa berangkat', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g)));
  update profiles set aktif = true where id = pg_temp.u(4)::uuid;
  perform pg_temp.cek('G6', 'BM tidak bisa ganti kurir', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(7), format('select ganti_kurir(%L, %L)', g, pg_temp.u(8))));
  perform pg_temp.cek('G6', 'supervisor tidak bisa membatalkan pengiriman', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(1), format('select batalkan_pengiriman(%L, ''x'')', g)));
  perform pg_temp.cek('G6', 'ganti kurir oleh gudang', 'OK%',
    pg_temp.nilai(pg_temp.u(3), format('select ganti_kurir(%L, %L)', g, pg_temp.u(8))));
  perform pg_temp.cek('G6', 'kurir lama tidak bisa berangkat', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g)));
  perform pg_temp.cek('G6', 'ganti kurir mereset muatan (kurir baru harus memuat sendiri)', 'ERR%belum dimuat%',
    pg_temp.nilai(pg_temp.u(8), format('select berangkat_pengiriman(%L)', g)));
  perform pg_temp.cek('G6', 'ganti kurir ke kurir cabang lain', 'ERR%',
    pg_temp.nilai(pg_temp.u(3), format('select ganti_kurir(%L, %L)', g, pg_temp.u(6))));
  perform pg_temp.cek('G6', 'ganti kurir ke bukan kurir', 'ERR%',
    pg_temp.nilai(pg_temp.u(3), format('select ganti_kurir(%L, %L)', g, pg_temp.u(2))));
  perform pg_temp.cek('G6', 'kurir mengganti kurirnya sendiri', 'ERR%',
    pg_temp.nilai(pg_temp.u(8), format('select ganti_kurir(%L, %L)', g, pg_temp.u(4))));
  perform pg_temp.ambil(g, 8, p1);
  perform pg_temp.cek('G6', 'kurir baru berangkat', 'OK%',
    pg_temp.nilai(pg_temp.u(8), format('select berangkat_pengiriman(%L)', g)));
  perform pg_temp.cek('G6', 'ganti kurir saat sudah berangkat', 'ERR%',
    pg_temp.nilai(pg_temp.u(3), format('select ganti_kurir(%L, %L)', g, pg_temp.u(4))));

  -- batalkan saat di jalan: tujuan 1 sudah terkirim, tujuan 2 belum
  p2 := pg_temp.psn(2, jsonb_build_array(pg_temp.item('CTRUSS', 6)));
  p3 := pg_temp.psn(3, jsonb_build_array(pg_temp.item('CTRUSS', 7)));
  sbl := pg_temp.saldo('CTRUSS');
  g2 := pg_temp.kirim(4, p2, p3);
  perform pg_temp.ambil_semua(g2, 4);
  perform pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g2));
  perform pg_temp.terkirim(pg_temp.stop(g2, 1));
  perform pg_temp.cek('G6', 'kurir mencoba membatalkan', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select batalkan_pengiriman(%L, %L)', g2, 'x')));
  perform pg_temp.cek('G6', 'batalkan tanpa alasan', 'ERR%alasan%',
    pg_temp.nilai(pg_temp.u(3), format('select batalkan_pengiriman(%L, %L)', g2, ' ')));
  perform pg_temp.cek('G6', 'gudang cabang lain membatalkan', 'ERR%',
    pg_temp.nilai(pg_temp.u(5), format('select batalkan_pengiriman(%L, %L)', g2, 'x')));
  perform pg_temp.cek('G6', 'gudang membatalkan pengiriman di jalan', 'OK%',
    pg_temp.nilai(pg_temp.u(3), format('select batalkan_pengiriman(%L, %L)', g2, 'Motor mogok')));
  perform pg_temp.cek('G6', 'yang sudah terkirim tetap terkirim', 'terkirim', (select status::text from pengiriman_stop where id = pg_temp.stop(g2, 1)));
  perform pg_temp.cek('G6', 'yang belum jadi gagal', 'gagal', (select status::text from pengiriman_stop where id = pg_temp.stop(g2, 2)));
  perform pg_temp.cek('G6', 'alasan tercatat', '%Motor mogok%', (select catatan from pengiriman_stop where id = pg_temp.stop(g2, 2)));
  perform pg_temp.cek('G6', 'pengiriman dibatalkan dianggap selesai', 'selesai', (select status::text from pengiriman where id = g2));
  perform pg_temp.cek('G6', 'stok kembali hanya untuk yang belum terkirim (+7)', (sbl + 7)::numeric(12, 2)::text, pg_temp.saldo('CTRUSS')::text);
  perform pg_temp.cek('G6', 'pesanan terkirim tetap siap, yang dibatalkan direset', 'false/true',
    (select (select siap_at is null from pesanan where id = p2)::text || '/' || (select siap_at is null from pesanan where id = p3)::text));
  perform pg_temp.cek('G6', 'kurir tak bisa menutup tujuan yang dibatalkan', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, true)', pg_temp.stop(g2, 2))));
  perform pg_temp.cek('G6', 'batalkan pengiriman yang sudah selesai', 'ERR%',
    pg_temp.nilai(pg_temp.u(3), format('select batalkan_pengiriman(%L, %L)', g2, 'lagi')));
  perform pg_temp.cek('G6', 'pesanan dibatalkan harus disiapkan ulang sebelum dijadwalkan', 'ERR%belum dikonfirmasi siap angkut%',
    pg_temp.nilai(pg_temp.u(3), format('select buat_pengiriman(%L, array[%L]::uuid[])::text', pg_temp.u(8), p3)));

  -- batalkan sebelum berangkat: barang belum di truk, pesanan tetap siap, stok tak berubah
  p1 := pg_temp.psn(8, jsonb_build_array(pg_temp.item('RENG', 2)));
  g := pg_temp.kirim(4, p1);
  sbl := pg_temp.saldo('RENG');
  perform pg_temp.cek('G6', 'batal siap saat sudah di pengiriman', 'ERR%sudah masuk pengiriman%',
    pg_temp.nilai(pg_temp.u(3), format('select batalkan_siap(%L, ''x'')', p1)));
  perform pg_temp.cek('G6', 'batalkan pengiriman yang belum berangkat', 'OK%',
    pg_temp.nilai(pg_temp.u(3), format('select batalkan_pengiriman(%L, %L)', g, 'Customer batal')));
  perform pg_temp.cek('G6', 'stok tak berubah (barang belum di truk)', sbl::text, pg_temp.saldo('RENG')::text);
  perform pg_temp.cek('G6', 'pesanan tetap siap angkut', 'false', (select (siap_at is null)::text from pesanan where id = p1));
  perform pg_temp.cek('G6', 'kurir tak bisa memuat pengiriman dibatalkan', 'ERR%',
    pg_temp.ambil(g, 4, p1));
  perform pg_temp.cek('G6', 'kurir tak bisa berangkat pada pengiriman dibatalkan', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g)));
  perform pg_temp.cek('G6', 'bisa dijadwalkan lagi tanpa disiapkan ulang', '%-%-%-%-%', pg_temp.kirim(8, p1)::text);
end $$;

-- ================================================================== G7 hak akses langsung ke tabel dan fungsi
do $$ declare p uuid; g uuid; begin
  p := pg_temp.psn(9, jsonb_build_array(pg_temp.item('RENG', 1)));
  g := pg_temp.kirim(4, p);
  perform pg_temp.cek('G7', 'kurir menulis stok langsung', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('insert into stok_mutasi (cabang_id, produk_id, jenis, qty) select %L, id, ''masuk'', 5 from produk where kode = ''RENG''', pg_temp.cab('TS1'))));
  perform pg_temp.cek('G7', 'inventory memalsukan stok keluar', 'ERR%',
    pg_temp.nilai(pg_temp.u(3), format('insert into stok_mutasi (cabang_id, produk_id, jenis, qty, pesanan_id) select %L, id, ''keluar'', -5, %L from produk where kode = ''RENG''', pg_temp.cab('TS1'), p)));
  perform pg_temp.cek('G7', 'mutasi tidak bisa diubah (RLS: 0 baris)', 'OK:0', pg_temp.nilai(pg_temp.u(3), 'update stok_mutasi set qty = 1'));
  perform pg_temp.cek('G7', 'mutasi tidak bisa dihapus (RLS: 0 baris)', 'OK:0', pg_temp.nilai(pg_temp.u(3), 'delete from stok_mutasi'));
  perform pg_temp.cek('G7', 'kurir mengubah tujuan langsung', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('update pengiriman_stop set status = ''terkirim'' where pengiriman_id = %L', g)));
  perform pg_temp.cek('G7', 'kurir menghapus pengiriman', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('delete from pengiriman where id = %L', g)));
  perform pg_temp.cek('G7', 'gudang mengubah pengiriman langsung', 'ERR%',
    pg_temp.nilai(pg_temp.u(3), format('update pengiriman set kurir_id = %L where id = %L', pg_temp.u(8), g)));
  perform pg_temp.cek('G7', 'kurir mengubah pesanan', '%0 baris%',
    pg_temp.nilai(pg_temp.u(4), format('update pesanan set catatan = ''x'' where id = %L returning id::text', p)));
  perform pg_temp.cek('G7', 'sales melihat pengiriman', '0', pg_temp.nilai(pg_temp.u(2), 'select count(*)::text from pengiriman'));
  perform pg_temp.cek('G7', 'kurir lain melihat pengiriman orang lain', '0',
    pg_temp.nilai(pg_temp.u(8), format('select count(*)::text from pengiriman where id = %L', g)));
  perform pg_temp.cek('G7', 'owner melihat semua pengiriman', 'true',
    pg_temp.nilai(pg_temp.u(0), 'select (count(*) = (select count(*) from pengiriman))::text from pengiriman'));
  perform pg_temp.cek('G7', 'gudang cabang lain hanya melihat cabangnya', 'true',
    pg_temp.nilai(pg_temp.u(5), format('select (count(*) = (select count(*) from pengiriman where cabang_id = %L))::text from pengiriman', pg_temp.cab('TS2'))));
  perform pg_temp.cek('G7', 'tanpa profil: ambil_stop', 'ERR%', pg_temp.nilai(pg_temp.u(12), format('select ambil_stop(%L, %L, %L::jsonb)', g, pg_temp.kode(p), pg_temp.muatan(p))));
  perform pg_temp.cek('G7', 'tanpa profil: selesaikan_stop', 'ERR%', pg_temp.nilai(pg_temp.u(12), format('select selesaikan_stop(%L, true)', pg_temp.stop(g, 1))));
  perform pg_temp.cek('G7', 'tanpa profil: siapkan_item', 'ERR%', pg_temp.nilai(pg_temp.u(12), format('select siapkan_item(%L, ''RENG'', 1)', (select id from pesanan_item where pesanan_id = p))));
  perform pg_temp.cek('G7', 'tanpa profil: konfirmasi_siap', 'ERR%', pg_temp.nilai(pg_temp.u(12), format('select konfirmasi_siap(%L)', p)));
  perform pg_temp.cek('G7', 'tanpa profil: batalkan_pengiriman', 'ERR%', pg_temp.nilai(pg_temp.u(12), format('select batalkan_pengiriman(%L, ''x'')', g)));
  perform pg_temp.cek('G7', 'id tujuan tidak ada', 'ERR%bukan tugas Anda%',
    pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, true)', gen_random_uuid())));
  perform pg_temp.cek('G7', 'id pengiriman tidak ada (muat)', 'ERR%bukan tugas Anda%',
    pg_temp.nilai(pg_temp.u(4), format('select ambil_stop(%L, ''PSN-0001'', ''[]''::jsonb)', gen_random_uuid())));
  perform pg_temp.cek('G7', 'id pengiriman tidak ada (berangkat)', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', gen_random_uuid())));
  perform pg_temp.cek('G7', 'fungsi alur tidak bisa dipanggil anon', 'false',
    has_function_privilege('anon', 'public.setujui_pesanan(uuid,boolean,text)', 'execute')::text);
  perform pg_temp.cek('G7', 'ambil_stop 2-arg lama sudah tidak ada', '0',
    (select count(*)::text from pg_proc where proname = 'ambil_stop' and pronargs = 2));
end $$;

-- ================================================================== G8 data tepi
do $$ declare p uuid; g uuid; pz uuid; sc numeric; sr numeric; ss numeric; begin
  perform pg_temp.set_saldo('CTRUSS', 100);
  perform pg_temp.set_saldo('RENG', 50);
  perform pg_temp.set_saldo('SPANDEX', 10);
  p := pg_temp.psn(10, jsonb_build_array(pg_temp.item('CTRUSS', 2.5), pg_temp.item('RENG', 1.25), pg_temp.item('SPANDEX', 0.5)));
  perform pg_temp.cek('G8', 'qty pecahan: CTRUSS', '97.50', pg_temp.saldo('CTRUSS')::text);
  perform pg_temp.cek('G8', 'qty pecahan: RENG', '48.75', pg_temp.saldo('RENG')::text);
  perform pg_temp.cek('G8', 'qty pecahan: SPANDEX', '9.50', pg_temp.saldo('SPANDEX')::text);
  g := pg_temp.kirim(4, p);
  perform pg_temp.cek('G8', 'muatan pecahan cocok', 'OK%', pg_temp.ambil(g, 4, p));
  perform pg_temp.cek('G8', 'pesanan 3 item = 3 mutasi keluar', '3',
    (select count(*)::text from stok_mutasi where pesanan_id = p and jenis = 'keluar'));

  -- produk dinonaktifkan setelah disetujui, sebelum disiapkan
  p := pg_temp.psn(11, jsonb_build_array(pg_temp.item('CTRUSS', 3)), 'disetujui');
  update produk set aktif = false where kode = 'CTRUSS';
  perform pg_temp.cek('G8', 'produk nonaktif setelah disetujui: tetap bisa disiapkan', 'OK%', pg_temp.siapkan(p));
  update produk set aktif = true where kode = 'CTRUSS';

  perform pg_temp.cek('G8', 'kode pesanan unik', 'true', (select (count(distinct kode) = count(*))::text from pesanan));
  perform pg_temp.cek('G8', 'format kode PSN-nnnn', 'true', (select bool_and(kode ~ '^PSN-[0-9]{4,}$')::text from pesanan));

  -- data cacat: pesanan disetujui tanpa item
  pz := pg_temp.psn(12, jsonb_build_array(pg_temp.item('RENG', 1)), 'disetujui');
  alter table pesanan_item disable trigger user;
  delete from pesanan_item where pesanan_id = pz;
  alter table pesanan_item enable trigger user;
  perform pg_temp.cek('G8', 'pesanan tanpa barang tidak bisa dikonfirmasi siap', 'ERR%tidak punya barang%',
    pg_temp.nilai(pg_temp.u(3), format('select konfirmasi_siap(%L)', pz)));

  -- dua pesanan memperebutkan stok terakhir: yang kedua gagal, yang pertama utuh
  perform pg_temp.set_saldo('BONDEX', 5);
  p := pg_temp.psn(13, jsonb_build_array(pg_temp.item('BONDEX', 5)), 'disetujui');
  pz := pg_temp.psn(14, jsonb_build_array(pg_temp.item('BONDEX', 5)), 'disetujui');
  perform pg_temp.scan_semua(p); perform pg_temp.scan_semua(pz);
  perform pg_temp.cek('G8', 'pesanan pertama mengambil stok terakhir', 'OK%', pg_temp.nilai(pg_temp.u(3), format('select konfirmasi_siap(%L)', p)));
  perform pg_temp.cek('G8', 'pesanan kedua ditolak (stok 0)', 'ERR%Stok Bondex kurang: butuh 5.00, tersedia 0%', pg_temp.nilai(pg_temp.u(3), format('select konfirmasi_siap(%L)', pz)));
  perform pg_temp.cek('G8', 'stok tidak pernah negatif', '0.00', pg_temp.saldo('BONDEX')::text);
end $$;


-- ================================================================== G9 omzet saat terkirim dan pembatalan
do $$ declare p uuid; pk uuid; pt uuid; pb uuid; pj uuid; g uuid; sbl numeric; begin
  p := pg_temp.psn(1, jsonb_build_array(pg_temp.item('CTRUSS', 2)), 'disetujui');
  sbl := (select coalesce(sum(omzet),0) from penjualan where customer_id = pg_temp.c(1));
  perform pg_temp.cek('G9', 'alasan kosong', 'ERR%Isi alasan%',
    pg_temp.nilai(pg_temp.u(2), format('select ajukan_pembatalan(%L, %L)', p, '  ')));
  perform pg_temp.cek('G9', 'sales lain tak boleh mengajukan', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(9), format('select ajukan_pembatalan(%L, %L)', p, 'x')));
  perform pg_temp.cek('G9', 'inventory tak boleh mengajukan', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(3), format('select ajukan_pembatalan(%L, %L)', p, 'x')));
  perform pg_temp.cek('G9', 'sales pemilik mengajukan', 'OK%',
    pg_temp.nilai(pg_temp.u(2), format('select ajukan_pembatalan(%L, %L)', p, 'Customer batal')));
  perform pg_temp.cek('G9', 'pengajuan ganda', 'ERR%sudah diajukan%',
    pg_temp.nilai(pg_temp.u(2), format('select ajukan_pembatalan(%L, %L)', p, 'lagi')));
  perform pg_temp.cek('G9', 'pengaju memutuskan sendiri', 'ERR%Pengaju%',
    pg_temp.nilai(pg_temp.u(2), format('select putuskan_pembatalan(%L, true)', p)));
  perform pg_temp.cek('G9', 'supervisor tak memutuskan', 'ERR%Bukan giliran%',
    pg_temp.nilai(pg_temp.u(1), format('select putuskan_pembatalan(%L, true)', p)));
  perform pg_temp.cek('G9', 'BM cabang lain', 'ERR%Bukan giliran%',
    pg_temp.nilai(pg_temp.u(11), format('select putuskan_pembatalan(%L, true)', p)));
  perform pg_temp.cek('G9', 'RM tak memutuskan pengajuan sales', 'ERR%Bukan giliran%',
    pg_temp.nilai(pg_temp.u(13), format('select putuskan_pembatalan(%L, true)', p)));
  perform pg_temp.cek('G9', 'tolak tanpa alasan', 'ERR%alasan penolakan%',
    pg_temp.nilai(pg_temp.u(7), format('select putuskan_pembatalan(%L, false)', p)));
  perform pg_temp.cek('G9', 'BM menolak', 'OK%',
    pg_temp.nilai(pg_temp.u(7), format('select putuskan_pembatalan(%L, false, %L)', p, 'Masih jadi')));
  perform pg_temp.cek('G9', 'ditolak: pesanan tetap disetujui', 'disetujui', (select status::text from pesanan where id = p));
  perform pg_temp.cek('G9', 'keputusan ganda', 'ERR%Tidak ada pengajuan%',
    pg_temp.nilai(pg_temp.u(7), format('select putuskan_pembatalan(%L, true)', p)));
  perform pg_temp.cek('G9', 'boleh diajukan lagi setelah ditolak', 'OK%',
    pg_temp.nilai(pg_temp.u(2), format('select ajukan_pembatalan(%L, %L)', p, 'Batal sungguhan')));
  perform pg_temp.cek('G9', 'BM menyetujui', 'OK%',
    pg_temp.nilai(pg_temp.u(7), format('select putuskan_pembatalan(%L, true)', p)));
  perform pg_temp.cek('G9', 'status dibatalkan', 'dibatalkan', (select status::text from pesanan where id = p));
  perform pg_temp.cek('G9', 'dibatalkan tidak mengubah omzet', sbl::text,
    (select coalesce(sum(omzet),0)::text from penjualan where customer_id = pg_temp.c(1)));
  perform pg_temp.cek('G9', 'pesanan dibatalkan diajukan batal lagi', 'ERR%sudah disetujui penuh%',
    pg_temp.nilai(pg_temp.u(2), format('select ajukan_pembatalan(%L, %L)', p, 'x')));
  perform pg_temp.cek('G9', 'ubah status langsung', 'ERR%',
    pg_temp.nilai(pg_temp.u(7), format('update pesanan set status = ''disetujui'' where id = %L', p)));
  perform pg_temp.cek('G9', 'BM menghapus pesanan dibatalkan (RLS)', 'OK:0',
    pg_temp.nilai(pg_temp.u(7), format('delete from pesanan where id = %L', p)));

  -- sudah siap angkut: stok kembali; supervisor timnya mengajukan
  pk := pg_temp.psn(2, jsonb_build_array(pg_temp.item('CTRUSS', 4)));
  sbl := pg_temp.saldo('CTRUSS');
  perform pg_temp.cek('G9', 'supervisor timnya mengajukan', 'OK%',
    pg_temp.nilai(pg_temp.u(1), format('select ajukan_pembatalan(%L, %L)', pk, 'Salah pesan')));
  perform pg_temp.cek('G9', 'BM menyetujui pesanan siap angkut', 'OK%',
    pg_temp.nilai(pg_temp.u(7), format('select putuskan_pembatalan(%L, true)', pk)));
  perform pg_temp.cek('G9', 'stok kembali (siap angkut dibatalkan)', (sbl + 4)::text, pg_temp.saldo('CTRUSS')::text);
  perform pg_temp.cek('G9', 'penyiapan pesanan dibatalkan direset', 'true',
    (select (siap_at is null)::text from pesanan where id = pk));

  -- sudah dijadwalkan (belum berangkat): tujuan dilepas, pengiriman selesai
  pt := pg_temp.psn(3, jsonb_build_array(pg_temp.item('RENG', 2)));
  g := pg_temp.kirim(4, pt);
  perform pg_temp.nilai(pg_temp.u(2), format('select ajukan_pembatalan(%L, %L)', pt, 'Batal'));
  perform pg_temp.cek('G9', 'BM menyetujui pesanan yang sudah dijadwalkan', 'OK%',
    pg_temp.nilai(pg_temp.u(7), format('select putuskan_pembatalan(%L, true)', pt)));
  perform pg_temp.cek('G9', 'tujuan jadi gagal dan pengiriman selesai', 'gagal/selesai',
    (select s.status::text || '/' || g2.status::text from pengiriman_stop s join pengiriman g2 on g2.id = s.pengiriman_id where s.pesanan_id = pt));
  perform pg_temp.cek('G9', 'kurir tak bisa memuat pesanan dibatalkan', 'ERR%', pg_temp.ambil(g, 4, pt));

  -- sudah berangkat: ditolak, lewat jalur gagal kirim
  pb := pg_temp.psn(4, jsonb_build_array(pg_temp.item('SPANDEX', 2)));
  g := pg_temp.kirim(4, pb);
  perform pg_temp.ambil_semua(g, 4);
  perform pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g));
  perform pg_temp.cek('G9', 'pesanan di jalan tak bisa diajukan batal', 'ERR%dalam perjalanan%',
    pg_temp.nilai(pg_temp.u(2), format('select ajukan_pembatalan(%L, %L)', pb, 'Batal')));

  -- sudah terkirim: ditolak
  perform pg_temp.terkirim(pg_temp.stop(g, 1));
  perform pg_temp.cek('G9', 'pesanan terkirim tak bisa diajukan batal', 'ERR%sudah terkirim%',
    pg_temp.nilai(pg_temp.u(2), format('select ajukan_pembatalan(%L, %L)', pb, 'Batal')));

  -- pengaju BM diputus RM atau Owner, bukan BM sendiri
  pj := pg_temp.psn(5, jsonb_build_array(pg_temp.item('RENG', 1)), 'disetujui');
  perform pg_temp.cek('G9', 'BM mengajukan', 'OK%',
    pg_temp.nilai(pg_temp.u(7), format('select ajukan_pembatalan(%L, %L)', pj, 'Salah input')));
  perform pg_temp.cek('G9', 'BM memutuskan pengajuannya sendiri', 'ERR%Pengaju%',
    pg_temp.nilai(pg_temp.u(7), format('select putuskan_pembatalan(%L, true)', pj)));
  perform pg_temp.cek('G9', 'BM lain tak memutuskan pengajuan BM', 'ERR%Bukan giliran%',
    pg_temp.nilai(pg_temp.u(11), format('select putuskan_pembatalan(%L, true)', pj)));
  perform pg_temp.cek('G9', 'RM memutuskan pengajuan BM', 'OK%',
    pg_temp.nilai(pg_temp.u(13), format('select putuskan_pembatalan(%L, true)', pj)));
  perform pg_temp.cek('G9', 'status dibatalkan oleh RM', 'dibatalkan', (select status::text from pesanan where id = pj));
  perform pg_temp.cek('G9', 'riwayat pembatalan tercatat', 'disetujui/1',
    (select status || '/' || count(*) over () from pesanan_pembatalan where pesanan_id = pj));
end $$;

-- ================================================================== G11 percobaan kirim dan pulang
do $$ declare p uuid; g uuid; st uuid; pid uuid; sales text; foto text; n int; begin
  perform pg_temp.set_saldo('CTRUSS', 100);
  p := pg_temp.psn(1, jsonb_build_array(pg_temp.item('CTRUSS', 4)));
  g := pg_temp.kirim(4, p);
  perform pg_temp.ambil_semua(g, 4);
  st := pg_temp.stop(g, 1);
  sales := (select sales_id::text from pesanan where id = p);
  foto := g::text || '/' || st::text || '/f.jpg';
  perform pg_temp.cek('G11', 'percobaan sebelum berangkat ditolak', 'ERR%belum berangkat%', pg_temp.percobaan(st));
  perform pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g));
  perform pg_temp.cek('G11', 'percobaan 1 tercatat', '1', pg_temp.percobaan(st));
  perform pg_temp.cek('G11', 'alasan di luar daftar ditolak', 'ERR%daftar%',
    pg_temp.nilai(pg_temp.u(4), format('select catat_percobaan(%L, %L, %L, 1, 1)::text', st, 'bebas', foto)));
  perform pg_temp.cek('G11', 'foto dari tujuan lain ditolak', 'ERR%Foto%',
    pg_temp.nilai(pg_temp.u(4), format('select catat_percobaan(%L, %L, %L, 1, 1)::text', st, 'toko_tutup', gen_random_uuid()::text || '/x/f.jpg')));
  perform pg_temp.cek('G11', 'tanpa GPS ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select catat_percobaan(%L, %L, %L, null, null)::text', st, 'toko_tutup', foto)));
  perform pg_temp.cek('G11', 'kurir lain tak bisa mencatat', 'ERR%bukan tugas%',
    pg_temp.nilai(pg_temp.u(8), format('select catat_percobaan(%L, %L, %L, 1, 1)::text', st, 'toko_tutup', foto)));
  perform pg_temp.cek('G11', 'belum boleh pulang di percobaan 1', 'ERR%Belum boleh pulang%', pg_temp.nilai(pg_temp.u(4), format('select ajukan_pulang(%L)::text', st)));
  perform pg_temp.cek('G11', 'kendala kendaraan tidak dihitung', '1',
    pg_temp.nilai(pg_temp.u(4), format('select catat_percobaan(%L, %L, %L, 1, 1)::text', st, 'kendala_internal', foto)));
  perform pg_temp.cek('G11', 'percobaan 2', '2', pg_temp.percobaan(st));
  perform pg_temp.cek('G11', 'percobaan 3', '3', pg_temp.percobaan(st));
  perform pg_temp.cek('G11', 'percobaan ke-4 ditolak', 'ERR%ajukan pulang%', pg_temp.percobaan(st));
  perform pg_temp.cek('G11', 'jarak ke customer tercatat atau kosong', 'ok',
    case when (select count(*) from percobaan_kirim where stop_id = st) = 4 then 'ok' else 'salah' end);
  perform pg_temp.cek('G11', 'ajukan pulang', '%-%-%-%-%', pg_temp.nilai(pg_temp.u(4), format('select ajukan_pulang(%L)::text', st)));
  pid := (select id from permintaan_pulang where stop_id = st and status = 'menunggu');
  perform pg_temp.cek('G11', 'batas waktu 3 jam bawaan', '3', (select round(extract(epoch from batas_at - created_at) / 3600)::text from permintaan_pulang where id = pid));
  perform pg_temp.cek('G11', 'ajukan dua kali ditolak', 'ERR%sudah dikirim%', pg_temp.nilai(pg_temp.u(4), format('select ajukan_pulang(%L)::text', st)));
  perform pg_temp.cek('G11', 'selesaikan_stop terkirim ditolak selama menunggu', 'ERR%menunggu keputusan%',
    pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, true)', st)));
  perform pg_temp.cek('G11', 'kurir tak bisa memutuskan', 'ERR%sales pemilik%', pg_temp.nilai(pg_temp.u(4), format('select putuskan_pulang(%L, %L)', pid, 'tunda')));
  perform pg_temp.cek('G11', 'sales lain tak bisa memutuskan', 'ERR%sales pemilik%',
    pg_temp.nilai(case when sales = pg_temp.u(2) then pg_temp.u(9) else pg_temp.u(2) end, format('select putuskan_pulang(%L, %L)', pid, 'tunda')));
  perform pg_temp.cek('G11', 'tolak tanpa alasan ditolak', 'ERR%alasan%', pg_temp.nilai(sales, format('select putuskan_pulang(%L, %L)', pid, 'tolak')));
  perform pg_temp.cek('G11', 'tolak pertama', 'OK%', pg_temp.nilai(sales, format('select putuskan_pulang(%L, %L, %L)', pid, 'tolak', 'Coba lagi sore')));
  perform pg_temp.cek('G11', 'tolak memberi percobaan tambahan', '4', pg_temp.percobaan(st));
  perform pg_temp.cek('G11', 'diputus ulang ditolak', 'ERR%sudah diputuskan%', pg_temp.nilai(sales, format('select putuskan_pulang(%L, %L)', pid, 'tunda')));
  perform pg_temp.cek('G11', 'ajukan pulang kedua', '%-%-%-%-%', pg_temp.nilai(pg_temp.u(4), format('select ajukan_pulang(%L)::text', st)));
  pid := (select id from permintaan_pulang where stop_id = st and status = 'menunggu');
  perform pg_temp.cek('G11', 'tolak kedua', 'OK%', pg_temp.nilai(sales, format('select putuskan_pulang(%L, %L, %L)', pid, 'tolak', 'Masih bisa')));
  perform pg_temp.percobaan(st);
  perform pg_temp.cek('G11', 'setelah tolak habis, ajukan pulang langsung ditunda', '%-%-%-%-%', pg_temp.nilai(pg_temp.u(4), format('select ajukan_pulang(%L)::text', st)));
  perform pg_temp.cek('G11', 'tujuan gagal', 'gagal', (select status::text from pengiriman_stop where id = st));
  perform pg_temp.cek('G11', 'permintaan terakhir ditunda otomatis tanpa pemutus', 'tunda/true',
    (select status || '/' || (diputus_oleh is null)::text from permintaan_pulang where stop_id = st and status <> 'ditolak'));
  perform pg_temp.cek('G11', 'retur terbentuk', 'dalam_perjalanan', (select status from retur_barang where pesanan_id = p));
  perform pg_temp.cek('G11', 'pesanan tetap disetujui (ditunda)', 'disetujui', (select status::text from pesanan where id = p));
  perform pg_temp.cek('G11', 'pengiriman selesai', 'selesai', (select status::text from pengiriman where id = g));
  perform pg_temp.terima_semua(p);

  -- batalkan: pesanan dibatalkan lewat keputusan sales
  perform pg_temp.siapkan(p);
  g := pg_temp.kirim(4, p);
  perform pg_temp.ambil_semua(g, 4);
  perform pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g));
  perform pg_temp.cek('G11', 'batalkan lewat sales', 'OK%', pg_temp.gagal(pg_temp.stop(g, 1), 'batalkan'));
  perform pg_temp.cek('G11', 'pesanan dibatalkan', 'dibatalkan', (select status::text from pesanan where id = p));
  perform pg_temp.cek('G11', 'riwayat pembatalan tercatat', 'disetujui',
    (select status from pesanan_pembatalan where pesanan_id = p order by created_at desc limit 1));
  perform pg_temp.cek('G11', 'retur pembatalan diterima, stok kembali', 'OK%', pg_temp.terima_semua(p));
  perform pg_temp.cek('G11', 'saldo kembali 100', '100.00', pg_temp.saldo('CTRUSS')::text);
  perform pg_temp.cek('G11', 'bukti foto: kurir tak bisa menghapus', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), 'delete from percobaan_kirim returning 1'));
end $$;

-- ================================================================== G12 batas jawab dan pembatalan otomatis
do $$ declare p1 uuid; p2 uuid; g uuid; s1 uuid; s2 uuid; n int; begin
  perform pg_temp.set_saldo('CTRUSS', 100);
  perform pg_temp.cek('G12', 'jam bawaan 3', '3', (select batas_pulang_jam::text from cabang where id = pg_temp.cab('TS1')));
  perform pg_temp.cek('G12', 'BM mengatur jadi 2', 'OK%', pg_temp.nilai(pg_temp.u(7), format('select atur_batas_pulang(%L, 2)', pg_temp.cab('TS1'))));
  perform pg_temp.cek('G12', 'nilai tersimpan', '2', (select batas_pulang_jam::text from cabang where id = pg_temp.cab('TS1')));
  perform pg_temp.cek('G12', '0 jam ditolak', 'ERR%1 dan 12%', pg_temp.nilai(pg_temp.u(7), format('select atur_batas_pulang(%L, 0)', pg_temp.cab('TS1'))));
  perform pg_temp.cek('G12', '13 jam ditolak', 'ERR%1 dan 12%', pg_temp.nilai(pg_temp.u(7), format('select atur_batas_pulang(%L, 13)', pg_temp.cab('TS1'))));
  perform pg_temp.cek('G12', 'inventory tak boleh mengatur', 'ERR%Hanya Owner%', pg_temp.nilai(pg_temp.u(3), format('select atur_batas_pulang(%L, 5)', pg_temp.cab('TS1'))));
  perform pg_temp.cek('G12', 'supervisor tak boleh mengatur', 'ERR%Hanya Owner%', pg_temp.nilai(pg_temp.u(1), format('select atur_batas_pulang(%L, 5)', pg_temp.cab('TS1'))));
  perform pg_temp.cek('G12', 'BM cabang lain tak boleh', 'ERR%Hanya Owner%', pg_temp.nilai(pg_temp.u(7), format('select atur_batas_pulang(%L, 5)', pg_temp.cab('TS2'))));
  perform pg_temp.cek('G12', 'pekerjaan terjadwal terdaftar', '1', (select count(*)::text from cron.job where jobname = 'pulang-kadaluarsa'));

  p1 := pg_temp.psn(1, jsonb_build_array(pg_temp.item('CTRUSS', 4)));
  p2 := pg_temp.psn(2, jsonb_build_array(pg_temp.item('CTRUSS', 3)));
  g := pg_temp.kirim(4, p1, p2);
  perform pg_temp.ambil_semua(g, 4);
  perform pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g));
  s1 := pg_temp.stop(g, 1); s2 := pg_temp.stop(g, 2);
  for n in 1..3 loop perform pg_temp.percobaan(s1); perform pg_temp.percobaan(s2); end loop;
  perform pg_temp.nilai(pg_temp.u(4), format('select ajukan_pulang(%L)::text', s1));
  perform pg_temp.nilai(pg_temp.u(4), format('select ajukan_pulang(%L)::text', s2));
  perform pg_temp.cek('G12', 'batas jawab mengikuti pengaturan cabang (2 jam)', '2',
    (select round(extract(epoch from batas_at - created_at) / 3600)::text from permintaan_pulang where stop_id = s1));
  perform pg_temp.cek('G12', 'belum lewat: tidak diproses', '0', private.proses_pulang_kadaluarsa()::text);

  update permintaan_pulang set batas_at = now() - interval '1 minute' where stop_id = s1;
  perform pg_temp.cek('G12', 'satu yang lewat diproses', '1', private.proses_pulang_kadaluarsa()::text);
  perform pg_temp.cek('G12', 'pesanan dibatalkan otomatis', 'dibatalkan', (select status::text from pesanan where id = p1));
  perform pg_temp.cek('G12', 'pengajuan batalkan tanpa pemutus', 'batalkan/true',
    (select status || '/' || (diputus_oleh is null)::text from permintaan_pulang where stop_id = s1));
  perform pg_temp.cek('G12', 'tujuan gagal dan retur terbentuk', 'gagal/dalam_perjalanan',
    (select status::text from pengiriman_stop where id = s1) || '/' || (select status from retur_barang where pesanan_id = p1));
  perform pg_temp.cek('G12', 'pengajuan lain yang belum lewat tetap menunggu', 'menunggu',
    (select status from permintaan_pulang where stop_id = s2));
  perform pg_temp.cek('G12', 'diproses ulang tidak mengulang', '0', private.proses_pulang_kadaluarsa()::text);
  perform pg_temp.cek('G12', 'pengguna biasa tak bisa memanggil pemroses', 'ERR%',
    pg_temp.nilai(pg_temp.u(2), 'select private.proses_pulang_kadaluarsa()::text'));
  perform pg_temp.terima_semua(p1);
  perform pg_temp.cek('G12', 'retur batal diterima, stok kembali ke 97', '97.00', pg_temp.saldo('CTRUSS')::text);
end $$;

-- ================================================================== G13 profil karyawan dan HR
do $$ declare rid uuid; begin
  perform pg_temp.cek('G13', 'HR tanpa cabang dibolehkan', '2', (select count(*)::text from profiles where role = 'hr' and cabang_id is null));
  -- HR tidak melihat data bisnis
  perform pg_temp.cek('G13', 'HR tak melihat customer', '0', pg_temp.nilai(pg_temp.u(14), 'select count(*)::text from customers'));
  perform pg_temp.cek('G13', 'HR tak melihat pesanan', '0', pg_temp.nilai(pg_temp.u(14), 'select count(*)::text from pesanan'));
  perform pg_temp.cek('G13', 'HR tak melihat stok', '0', pg_temp.nilai(pg_temp.u(14), 'select count(*)::text from stok_mutasi'));
  perform pg_temp.cek('G13', 'HR tak melihat penjualan', '0', pg_temp.nilai(pg_temp.u(14), 'select count(*)::text from penjualan'));
  perform pg_temp.cek('G13', 'HR melihat semua karyawan', (select count(*)::text from profiles),
    pg_temp.nilai(pg_temp.u(14), 'select count(*)::text from profiles'));
  perform pg_temp.cek('G13', 'HR tak bisa membuat pesanan', 'ERR%',
    pg_temp.nilai(pg_temp.u(14), format('select simpan_pesanan(null, %L, current_date, null, %L::jsonb, false)::text', pg_temp.c(1), jsonb_build_array(pg_temp.item('CTRUSS', 1))::text)));

  -- pengisian awal data HR
  perform pg_temp.cek('G13', 'BM tak boleh mengisi data HR', 'ERR%Hanya HR%',
    pg_temp.nilai(pg_temp.u(7), format('select isi_data_hr(%L, %L::jsonb)', pg_temp.u(2), '{"nomor_id":"EMP-001"}')));
  perform pg_temp.cek('G13', 'HR mengisi nomor ID dan nama lengkap', 'OK%',
    pg_temp.nilai(pg_temp.u(14), format('select isi_data_hr(%L, %L::jsonb)', pg_temp.u(2),
      '{"nomor_id":"EMP-001","nama_lengkap":"Siti Aminah","jenis_kelamin":"P","tanggal_lahir":"1995-04-12","nik_ktp":"3303123456789012","tanggal_masuk":"2024-01-02","status_kerja":"tetap","bank":"BCA","rekening_no":"1234567890","rekening_nama":"Siti Aminah"}')));
  perform pg_temp.cek('G13', 'nama lengkap menyamakan nama tampilan', 'Siti Aminah', (select nama from profiles where id = pg_temp.u(2)::uuid));
  perform pg_temp.cek('G13', 'NIK bukan 16 digit ditolak', 'ERR%16 digit%',
    pg_temp.nilai(pg_temp.u(14), format('select isi_data_hr(%L, %L::jsonb)', pg_temp.u(9), '{"nik_ktp":"123"}')));
  perform pg_temp.cek('G13', 'tanggal salah ditolak', 'ERR%YYYY-MM-DD%',
    pg_temp.nilai(pg_temp.u(14), format('select isi_data_hr(%L, %L::jsonb)', pg_temp.u(9), '{"tanggal_lahir":"12/04/1995"}')));
  perform pg_temp.cek('G13', 'status kerja asing ditolak', 'ERR%Status kerja%',
    pg_temp.nilai(pg_temp.u(14), format('select isi_data_hr(%L, %L::jsonb)', pg_temp.u(9), '{"status_kerja":"honorer"}')));
  perform pg_temp.cek('G13', 'nomor ID ganda ditolak', 'ERR%sudah dipakai%',
    pg_temp.nilai(pg_temp.u(14), format('select isi_data_hr(%L, %L::jsonb)', pg_temp.u(9), '{"nomor_id":"EMP-001"}')));
  perform pg_temp.cek('G13', 'yang sudah terisi tak bisa ditimpa', 'ERR%sudah terisi%',
    pg_temp.nilai(pg_temp.u(14), format('select isi_data_hr(%L, %L::jsonb)', pg_temp.u(2), '{"nomor_id":"EMP-999"}')));
  perform pg_temp.cek('G13', 'jabatan tak diisi lewat jalur awal', 'ERR%',
    pg_temp.nilai(pg_temp.u(14), format('select isi_data_hr(%L, %L::jsonb)', pg_temp.u(2), '{"jabatan":"owner"}')));
  perform pg_temp.cek('G13', 'kolom asing ditolak', 'ERR%tidak bisa diisi%',
    pg_temp.nilai(pg_temp.u(14), format('select isi_data_hr(%L, %L::jsonb)', pg_temp.u(9), '{"gaji":"1"}')));

  -- hak baca
  perform pg_temp.cek('G13', 'karyawan melihat data HR sendiri', '1', pg_temp.nilai(pg_temp.u(2), 'select count(*)::text from karyawan_hr'));
  perform pg_temp.cek('G13', 'karyawan lain tak melihat', '0', pg_temp.nilai(pg_temp.u(9), 'select count(*)::text from karyawan_hr'));
  perform pg_temp.cek('G13', 'BM tak melihat data HR bawahan', '0', pg_temp.nilai(pg_temp.u(7), 'select count(*)::text from karyawan_hr'));
  perform pg_temp.cek('G13', 'langsung ubah data HR ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(2), 'update karyawan_hr set nomor_id = ''X'' returning 1'));

  -- kunci nama, jabatan, cabang di profiles
  perform pg_temp.cek('G13', 'BM tak bisa mengubah jabatan langsung', 'ERR%lewat permintaan%',
    pg_temp.nilai(pg_temp.u(7), format('update profiles set role = %L where id = %L returning 1', 'supervisor', pg_temp.u(9))));
  perform pg_temp.cek('G13', 'BM tak bisa mengubah nama langsung', 'ERR%lewat permintaan%',
    pg_temp.nilai(pg_temp.u(7), format('update profiles set nama = %L where id = %L returning 1', 'Baru', pg_temp.u(9))));
  perform pg_temp.cek('G13', 'BM masih bisa menonaktifkan akun', '1',
    pg_temp.nilai(pg_temp.u(7), format('update profiles set aktif = false where id = %L returning 1', pg_temp.u(9))));
  update profiles set aktif = true where id = pg_temp.u(9)::uuid;

  -- data diri sendiri
  perform pg_temp.cek('G13', 'karyawan melengkapi data diri', 'OK%',
    pg_temp.nilai(pg_temp.u(2), format('select simpan_profil_saya(%L::jsonb)', '{"no_hp":"081234","alamat":"Jl. Mawar 3","darurat_nama":"Budi","darurat_hubungan":"Suami","darurat_no":"0899","pendidikan":"S1","ukuran_seragam":"M"}')));
  perform pg_temp.cek('G13', 'data diri tersimpan', 'Jl. Mawar 3', (select alamat from karyawan_profil where profile_id = pg_temp.u(2)::uuid));
  perform pg_temp.cek('G13', 'kolom HR lewat jalur data diri ditolak', 'ERR%tidak bisa diubah sendiri%',
    pg_temp.nilai(pg_temp.u(2), format('select simpan_profil_saya(%L::jsonb)', '{"nomor_id":"EMP-777"}')));
  perform pg_temp.cek('G13', 'foto di folder orang lain ditolak', 'ERR%folder sendiri%',
    pg_temp.nilai(pg_temp.u(2), format('select simpan_profil_saya(%L::jsonb)', format('{"foto_path":"%s/a.jpg"}', pg_temp.u(9)))));
  perform pg_temp.cek('G13', 'foto di folder sendiri diterima', 'OK%',
    pg_temp.nilai(pg_temp.u(2), format('select simpan_profil_saya(%L::jsonb)', format('{"foto_path":"%s/a.jpg"}', pg_temp.u(2)))));
  perform pg_temp.cek('G13', 'isian kosong menghapus', 'OK%', pg_temp.nilai(pg_temp.u(2), format('select simpan_profil_saya(%L::jsonb)', '{"pendidikan":""}')));
  perform pg_temp.cek('G13', 'pendidikan terhapus', 'kosong', coalesce((select pendidikan from karyawan_profil where profile_id = pg_temp.u(2)::uuid), 'kosong'));
  perform pg_temp.cek('G13', 'HR melihat data diri karyawan', '1', pg_temp.nilai(pg_temp.u(14), 'select count(*)::text from karyawan_profil'));
  perform pg_temp.cek('G13', 'rekan tak melihat data diri', '0', pg_temp.nilai(pg_temp.u(9), 'select count(*)::text from karyawan_profil'));
  perform pg_temp.cek('G13', 'BM tak melihat data diri bawahan', '0', pg_temp.nilai(pg_temp.u(7), 'select count(*)::text from karyawan_profil'));

  -- permintaan ubah: karyawan -> HR -> Owner
  perform pg_temp.cek('G13', 'karyawan lain tak boleh mengajukan untuk orang lain', 'ERR%yang bersangkutan%',
    pg_temp.nilai(pg_temp.u(9), format('select ajukan_ubah_hr(%L, %L, %L, %L)::text', pg_temp.u(2), 'nama_lengkap', 'X', 'iseng')));
  perform pg_temp.cek('G13', 'alasan wajib', 'ERR%alasan%',
    pg_temp.nilai(pg_temp.u(2), format('select ajukan_ubah_hr(%L, %L, %L, %L)::text', pg_temp.u(2), 'nama_lengkap', 'Siti Putri', '  ')));
  perform pg_temp.cek('G13', 'nilai sama ditolak', 'ERR%sama%',
    pg_temp.nilai(pg_temp.u(2), format('select ajukan_ubah_hr(%L, %L, %L, %L)::text', pg_temp.u(2), 'nama_lengkap', 'Siti Aminah', 'x')));
  perform pg_temp.cek('G13', 'ajukan ubah nama lengkap', '%-%-%-%-%',
    pg_temp.nilai(pg_temp.u(2), format('select ajukan_ubah_hr(%L, %L, %L, %L)::text', pg_temp.u(2), 'nama_lengkap', 'Siti Aminah Putri', 'Menikah')));
  rid := (select id from permintaan_ubah_hr where kolom = 'nama_lengkap');
  perform pg_temp.cek('G13', 'permintaan ganda untuk kolom sama ditolak', 'ERR%udah ada permintaan%',
    pg_temp.nilai(pg_temp.u(2), format('select ajukan_ubah_hr(%L, %L, %L, %L)::text', pg_temp.u(2), 'nama_lengkap', 'Siti Lain', 'x')));
  perform pg_temp.cek('G13', 'nilai belum berubah selama menunggu', 'Siti Aminah', (select nama from profiles where id = pg_temp.u(2)::uuid));
  perform pg_temp.cek('G13', 'pengaju tak memutuskan sendiri', 'ERR%Pengaju%', pg_temp.nilai(pg_temp.u(2), format('select putuskan_ubah_hr(%L, true)', rid)));
  perform pg_temp.cek('G13', 'Owner tak boleh melompati HR', 'ERR%Giliran HR%', pg_temp.nilai(pg_temp.u(0), format('select putuskan_ubah_hr(%L, true)', rid)));
  perform pg_temp.cek('G13', 'BM tak ikut memutuskan', 'ERR%Giliran HR%', pg_temp.nilai(pg_temp.u(7), format('select putuskan_ubah_hr(%L, true)', rid)));
  perform pg_temp.cek('G13', 'tolak tanpa alasan ditolak', 'ERR%alasan penolakan%', pg_temp.nilai(pg_temp.u(14), format('select putuskan_ubah_hr(%L, false)', rid)));
  perform pg_temp.cek('G13', 'HR menyetujui tahap 1', 'OK%', pg_temp.nilai(pg_temp.u(14), format('select putuskan_ubah_hr(%L, true)', rid)));
  perform pg_temp.cek('G13', 'status menunggu Owner', 'menunggu_owner', (select status from permintaan_ubah_hr where id = rid));
  perform pg_temp.cek('G13', 'data belum berubah sebelum Owner', 'Siti Aminah', (select nama from profiles where id = pg_temp.u(2)::uuid));
  perform pg_temp.cek('G13', 'HR tak memutuskan tahap Owner', 'ERR%Giliran Owner%', pg_temp.nilai(pg_temp.u(15), format('select putuskan_ubah_hr(%L, true)', rid)));
  perform pg_temp.cek('G13', 'Owner menyetujui tahap 2', 'OK%', pg_temp.nilai(pg_temp.u(0), format('select putuskan_ubah_hr(%L, true)', rid)));
  perform pg_temp.cek('G13', 'nama lengkap berubah', 'Siti Aminah Putri', (select nama_lengkap from karyawan_hr where profile_id = pg_temp.u(2)::uuid));
  perform pg_temp.cek('G13', 'nama tampilan ikut berubah', 'Siti Aminah Putri', (select nama from profiles where id = pg_temp.u(2)::uuid));
  perform pg_temp.cek('G13', 'diputus ulang ditolak', 'ERR%sudah diputuskan%', pg_temp.nilai(pg_temp.u(0), format('select putuskan_ubah_hr(%L, true)', rid)));

  -- penolakan
  perform pg_temp.nilai(pg_temp.u(2), format('select ajukan_ubah_hr(%L, %L, %L, %L)::text', pg_temp.u(2), 'bank', 'Mandiri', 'Pindah bank'));
  rid := (select id from permintaan_ubah_hr where kolom = 'bank');
  perform pg_temp.cek('G13', 'HR menolak dengan alasan', 'OK%', pg_temp.nilai(pg_temp.u(15), format('select putuskan_ubah_hr(%L, false, %L)', rid, 'Lampirkan buku tabungan')));
  perform pg_temp.cek('G13', 'ditolak, nilai tetap', 'BCA/ditolak',
    (select bank from karyawan_hr where profile_id = pg_temp.u(2)::uuid) || '/' || (select status from permintaan_ubah_hr where id = rid));
  perform pg_temp.cek('G13', 'setelah ditolak boleh mengajukan lagi', '%-%-%-%-%',
    pg_temp.nilai(pg_temp.u(2), format('select ajukan_ubah_hr(%L, %L, %L, %L)::text', pg_temp.u(2), 'bank', 'Mandiri', 'Lampiran menyusul')));
  rid := (select id from permintaan_ubah_hr where kolom = 'bank' and status = 'menunggu_hr');
  perform pg_temp.nilai(pg_temp.u(14), format('select putuskan_ubah_hr(%L, true)', rid));
  perform pg_temp.cek('G13', 'Owner menolak di tahap 2', 'OK%', pg_temp.nilai(pg_temp.u(0), format('select putuskan_ubah_hr(%L, false, %L)', rid, 'Belum perlu')));
  perform pg_temp.cek('G13', 'ditolak Owner, nilai tetap', 'BCA', (select bank from karyawan_hr where profile_id = pg_temp.u(2)::uuid));

  -- HR mengajukan jabatan dan cabang: langsung ke Owner
  perform pg_temp.cek('G13', 'jabatan asing ditolak', 'ERR%Jabatan%',
    pg_temp.nilai(pg_temp.u(14), format('select ajukan_ubah_hr(%L, %L, %L, %L)::text', pg_temp.u(9), 'jabatan', 'dewa', 'x')));
  perform pg_temp.cek('G13', 'HR mengajukan promosi', '%-%-%-%-%',
    pg_temp.nilai(pg_temp.u(14), format('select ajukan_ubah_hr(%L, %L, %L, %L)::text', pg_temp.u(9), 'jabatan', 'supervisor', 'Promosi')));
  rid := (select id from permintaan_ubah_hr where kolom = 'jabatan');
  perform pg_temp.cek('G13', 'diajukan HR, langsung menunggu Owner', 'menunggu_owner', (select status from permintaan_ubah_hr where id = rid));
  perform pg_temp.cek('G13', 'HR pengaju tak memutuskan', 'ERR%Pengaju%', pg_temp.nilai(pg_temp.u(14), format('select putuskan_ubah_hr(%L, true)', rid)));
  perform pg_temp.cek('G13', 'Owner menyetujui promosi', 'OK%', pg_temp.nilai(pg_temp.u(0), format('select putuskan_ubah_hr(%L, true)', rid)));
  perform pg_temp.cek('G13', 'jabatan berubah', 'supervisor', (select role::text from profiles where id = pg_temp.u(9)::uuid));
  perform pg_temp.nilai(pg_temp.u(14), format('select ajukan_ubah_hr(%L, %L, %L, %L)::text', pg_temp.u(9), 'cabang_id', pg_temp.cab('TS2')::text, 'Mutasi'));
  rid := (select id from permintaan_ubah_hr where kolom = 'cabang_id');
  perform pg_temp.nilai(pg_temp.u(0), format('select putuskan_ubah_hr(%L, true)', rid));
  perform pg_temp.cek('G13', 'cabang berubah', 'TS2', (select c.kode from profiles p join cabang c on c.id = p.cabang_id where p.id = pg_temp.u(9)::uuid));
  perform pg_temp.cek('G13', 'cabang tak dikenal ditolak', 'ERR%Cabang%',
    pg_temp.nilai(pg_temp.u(14), format('select ajukan_ubah_hr(%L, %L, %L, %L)::text', pg_temp.u(9), 'cabang_id', gen_random_uuid()::text, 'x')));
  perform pg_temp.cek('G13', 'Owner tak mengajukan untuk dirinya', 'ERR%Minta HR%',
    pg_temp.nilai(pg_temp.u(0), format('select ajukan_ubah_hr(%L, %L, %L, %L)::text', pg_temp.u(0), 'nomor_id', 'OWN-1', 'x')));

  -- akun karyawan
  perform pg_temp.cek('G13', 'BM tak memakai atur akun', 'ERR%Hanya HR%', pg_temp.nilai(pg_temp.u(7), format('select atur_akun_aktif(%L, false)', pg_temp.u(2))));
  perform pg_temp.cek('G13', 'HR tak mengubah akun Owner', 'ERR%Owner%', pg_temp.nilai(pg_temp.u(14), format('select atur_akun_aktif(%L, false)', pg_temp.u(0))));
  perform pg_temp.cek('G13', 'HR tak mengubah akun sendiri', 'ERR%sendiri%', pg_temp.nilai(pg_temp.u(14), format('select atur_akun_aktif(%L, false)', pg_temp.u(14))));
  perform pg_temp.cek('G13', 'HR menonaktifkan karyawan', 'OK%', pg_temp.nilai(pg_temp.u(14), format('select atur_akun_aktif(%L, false)', pg_temp.u(2))));
  perform pg_temp.cek('G13', 'akun nonaktif tak bisa mengajukan', 'ERR%',
    pg_temp.nilai(pg_temp.u(2), format('select ajukan_ubah_hr(%L, %L, %L, %L)::text', pg_temp.u(2), 'bank', 'BNI', 'x')));
  perform pg_temp.cek('G13', 'HR mengaktifkan kembali', 'OK%', pg_temp.nilai(pg_temp.u(14), format('select atur_akun_aktif(%L, true)', pg_temp.u(2))));
end $$;

-- ================================================================== G14 HR cabang dan HR pusat
do $$ declare rid uuid; a text := pg_temp.u(1); b text := pg_temp.u(10); t1 text := pg_temp.cab('TS1')::text; begin
  perform pg_temp.cek('G14', 'HR cabang tak melihat customer', '0', pg_temp.nilai(pg_temp.u(16), 'select count(*)::text from customers'));
  perform pg_temp.cek('G14', 'HR cabang tak melihat pesanan', '0', pg_temp.nilai(pg_temp.u(16), 'select count(*)::text from pesanan'));
  perform pg_temp.cek('G14', 'HR cabang tak melihat stok', '0', pg_temp.nilai(pg_temp.u(16), 'select count(*)::text from stok_mutasi'));
  perform pg_temp.cek('G14', 'HR cabang tak melihat penjualan', '0', pg_temp.nilai(pg_temp.u(16), 'select count(*)::text from penjualan'));
  perform pg_temp.cek('G14', 'HR cabang tak melihat pengiriman', '0', pg_temp.nilai(pg_temp.u(16), 'select count(*)::text from pengiriman'));
  perform pg_temp.cek('G14', 'HR cabang hanya melihat karyawan cabangnya', '0',
    pg_temp.nilai(pg_temp.u(16), format('select count(*)::text from profiles where cabang_id is distinct from %L', t1)));
  perform pg_temp.cek('G14', 'HR cabang melihat karyawan cabangnya', (select count(*)::text from profiles where cabang_id = t1::uuid),
    pg_temp.nilai(pg_temp.u(16), format('select count(*)::text from profiles where cabang_id = %L', t1)));

  perform pg_temp.cek('G14', 'HR cabang mengisi data karyawan cabangnya', 'OK%',
    pg_temp.nilai(pg_temp.u(16), format('select isi_data_hr(%L, %L::jsonb)', a, '{"nomor_id":"EMP-101","nama_lengkap":"Spv Satu"}')));
  perform pg_temp.cek('G14', 'HR cabang tak mengisi cabang lain', 'ERR%berwenang%',
    pg_temp.nilai(pg_temp.u(16), format('select isi_data_hr(%L, %L::jsonb)', b, '{"nomor_id":"EMP-102"}')));
  perform pg_temp.cek('G14', 'HR pusat mengisi cabang mana pun', 'OK%',
    pg_temp.nilai(pg_temp.u(14), format('select isi_data_hr(%L, %L::jsonb)', b, '{"nomor_id":"EMP-102"}')));
  perform pg_temp.cek('G14', 'HR cabang melihat data HR cabangnya', '1',
    pg_temp.nilai(pg_temp.u(16), format('select count(*)::text from karyawan_hr where profile_id = %L', a)));
  perform pg_temp.cek('G14', 'HR cabang tak melihat data HR cabang lain', '0',
    pg_temp.nilai(pg_temp.u(16), format('select count(*)::text from karyawan_hr where profile_id = %L', b)));
  perform pg_temp.cek('G14', 'HR cabang lain tak melihat data HR ini', '0',
    pg_temp.nilai(pg_temp.u(17), format('select count(*)::text from karyawan_hr where profile_id = %L', a)));
  perform pg_temp.cek('G14', 'HR cabang lain melihat miliknya', '1',
    pg_temp.nilai(pg_temp.u(17), format('select count(*)::text from karyawan_hr where profile_id = %L', b)));
  perform pg_temp.cek('G14', 'HR pusat melihat semua', '2',
    pg_temp.nilai(pg_temp.u(14), format('select count(*)::text from karyawan_hr where profile_id in (%L, %L)', a, b)));

  -- pengajuan oleh HR cabang
  perform pg_temp.cek('G14', 'HR cabang mengajukan data biasa, langsung ke Owner', '%-%-%-%-%',
    pg_temp.nilai(pg_temp.u(16), format('select ajukan_ubah_hr(%L, %L, %L, %L)::text', a, 'bank', 'BNI', 'Data baru')));
  perform pg_temp.cek('G14', 'status menunggu Owner', 'menunggu_owner',
    (select status from permintaan_ubah_hr where profile_id = a::uuid and kolom = 'bank'));
  perform pg_temp.cek('G14', 'HR cabang tak mengajukan untuk cabang lain', 'ERR%berwenang%',
    pg_temp.nilai(pg_temp.u(16), format('select ajukan_ubah_hr(%L, %L, %L, %L)::text', b, 'bank', 'BNI', 'x')));
  perform pg_temp.cek('G14', 'HR cabang tak mengajukan jabatan orang lain', 'ERR%HR pusat%',
    pg_temp.nilai(pg_temp.u(16), format('select ajukan_ubah_hr(%L, %L, %L, %L)::text', a, 'jabatan', 'sales', 'x')));
  perform pg_temp.cek('G14', 'HR cabang tak melihat permintaan cabang lain', '0',
    pg_temp.nilai(pg_temp.u(16), format('select count(*)::text from permintaan_ubah_hr where profile_id = %L', b)));

  -- tahap HR untuk permintaan karyawan
  perform pg_temp.nilai(a, format('select ajukan_ubah_hr(%L, %L, %L, %L)::text', a, 'status_kerja', 'tetap', 'Belum tercatat'));
  rid := (select id from permintaan_ubah_hr where profile_id = a::uuid and kolom = 'status_kerja');
  perform pg_temp.cek('G14', 'permintaan karyawan menunggu HR', 'menunggu_hr', (select status from permintaan_ubah_hr where id = rid));
  perform pg_temp.cek('G14', 'HR cabang lain tak memutuskan', 'ERR%luar cabang%', pg_temp.nilai(pg_temp.u(17), format('select putuskan_ubah_hr(%L, true)', rid)));
  perform pg_temp.cek('G14', 'HR cabang yang berwenang memutuskan', 'OK%', pg_temp.nilai(pg_temp.u(16), format('select putuskan_ubah_hr(%L, true)', rid)));
  perform pg_temp.cek('G14', 'lanjut ke Owner', 'menunggu_owner', (select status from permintaan_ubah_hr where id = rid));

  perform pg_temp.nilai(a, format('select ajukan_ubah_hr(%L, %L, %L, %L)::text', a, 'jabatan', 'sales', 'Turun jabatan'));
  rid := (select id from permintaan_ubah_hr where profile_id = a::uuid and kolom = 'jabatan');
  perform pg_temp.cek('G14', 'HR cabang tak memutuskan jabatan', 'ERR%HR pusat%', pg_temp.nilai(pg_temp.u(16), format('select putuskan_ubah_hr(%L, true)', rid)));
  perform pg_temp.cek('G14', 'HR cabang tak menolak jabatan juga', 'ERR%HR pusat%', pg_temp.nilai(pg_temp.u(16), format('select putuskan_ubah_hr(%L, false, %L)', rid, 'x')));
  perform pg_temp.cek('G14', 'HR pusat memutuskan jabatan', 'OK%', pg_temp.nilai(pg_temp.u(14), format('select putuskan_ubah_hr(%L, true)', rid)));

  -- HR cabang mengajukan jabatan dirinya: tetap lewat HR pusat
  perform pg_temp.nilai(pg_temp.u(16), format('select ajukan_ubah_hr(%L, %L, %L, %L)::text', pg_temp.u(16), 'jabatan', 'supervisor', 'Alih tugas'));
  rid := (select id from permintaan_ubah_hr where profile_id = pg_temp.u(16)::uuid and kolom = 'jabatan');
  perform pg_temp.cek('G14', 'jabatan HR cabang menunggu HR pusat', 'menunggu_hr', (select status from permintaan_ubah_hr where id = rid));
  perform pg_temp.cek('G14', 'HR cabang tak menyetujui dirinya', 'ERR%Pengaju%', pg_temp.nilai(pg_temp.u(16), format('select putuskan_ubah_hr(%L, true)', rid)));
  perform pg_temp.cek('G14', 'HR pusat menyetujui tahap HR', 'OK%', pg_temp.nilai(pg_temp.u(15), format('select putuskan_ubah_hr(%L, true)', rid)));

  -- akun
  perform pg_temp.cek('G14', 'HR cabang menonaktifkan karyawan cabangnya', 'OK%', pg_temp.nilai(pg_temp.u(16), format('select atur_akun_aktif(%L, false)', pg_temp.u(3))));
  perform pg_temp.cek('G14', 'HR cabang tak mengatur cabang lain', 'ERR%luar cabang%', pg_temp.nilai(pg_temp.u(16), format('select atur_akun_aktif(%L, false)', b)));
  perform pg_temp.cek('G14', 'HR cabang tak mengatur HR lain', 'ERR%luar cabang%', pg_temp.nilai(pg_temp.u(16), format('select atur_akun_aktif(%L, false)', pg_temp.u(17))));
  perform pg_temp.cek('G14', 'HR cabang tak mengatur HR pusat', 'ERR%luar cabang%', pg_temp.nilai(pg_temp.u(16), format('select atur_akun_aktif(%L, false)', pg_temp.u(15))));
  perform pg_temp.cek('G14', 'HR pusat mengatur HR cabang', 'OK%', pg_temp.nilai(pg_temp.u(14), format('select atur_akun_aktif(%L, false)', pg_temp.u(17))));
  perform pg_temp.cek('G14', 'HR cabang nonaktif tak melihat apa pun', '0', pg_temp.nilai(pg_temp.u(17), 'select count(*)::text from karyawan_hr'));
  update profiles set aktif = true where id in (pg_temp.u(3)::uuid, pg_temp.u(17)::uuid);
end $$;

-- ================================================================== G15 cuti, izin, rekap kehadiran
do $$ declare rid uuid; sp text := pg_temp.u(2); hi date := (now() at time zone 'Asia/Jakarta')::date; sen date; sk date; begin
  -- Senin depan, supaya jumlah hari kerja pasti
  sen := hi + ((8 - extract(dow from hi)::int) % 7 + case when extract(dow from hi)::int = 1 then 7 else 0 end);
  sk := hi - 3 - case when extract(dow from hi - 3) = 0 then 1 else 0 end;
  perform pg_temp.cek('G15', 'sales mengajukan cuti 3 hari kerja', '%-%-%-%-%',
    pg_temp.nilai(sp, format('select ajukan_cuti(%L, %L, %L, %L)::text', 'cuti', sen, sen + 2, 'Keperluan keluarga')));
  rid := (select id from pengajuan_cuti where profile_id = sp::uuid and jenis = 'cuti');
  perform pg_temp.cek('G15', 'hari kerja dihitung', '3', (select hari::text from pengajuan_cuti where id = rid));
  perform pg_temp.cek('G15', 'sisa cuti berkurang', '9', pg_temp.nilai(sp, 'select sisa_cuti()::text'));
  perform pg_temp.cek('G15', 'tabrakan ditolak', 'ERR%bertabrakan%',
    pg_temp.nilai(sp, format('select ajukan_cuti(%L, %L, %L, %L)::text', 'izin', sen + 1, sen + 1, 'x')));
  perform pg_temp.cek('G15', 'cuti masa lalu ditolak', 'ERR%sudah lewat%',
    pg_temp.nilai(sp, format('select ajukan_cuti(%L, %L, %L, %L)::text', 'cuti', hi - 3, hi - 3, 'x')));
  perform pg_temp.cek('G15', 'sakit mundur 3 hari boleh', '%-%-%-%-%',
    pg_temp.nilai(sp, format('select ajukan_cuti(%L, %L, %L, %L)::text', 'sakit', sk, sk, 'Demam')));
  perform pg_temp.cek('G15', 'sakit mundur 20 hari ditolak', 'ERR%7 hari%',
    pg_temp.nilai(sp, format('select ajukan_cuti(%L, %L, %L, %L)::text', 'sakit', hi - 20, hi - 20, 'x')));
  perform pg_temp.cek('G15', 'melebihi sisa cuti ditolak', 'ERR%Sisa cuti%',
    pg_temp.nilai(sp, format('select ajukan_cuti(%L, %L, %L, %L)::text', 'cuti', sen + 14, sen + 28, 'Panjang')));
  perform pg_temp.cek('G15', 'Owner tak mengajukan cuti', 'ERR%Owner%',
    pg_temp.nilai(pg_temp.u(0), format('select ajukan_cuti(%L, %L, %L, %L)::text', 'cuti', sen, sen, 'x')));

  perform pg_temp.cek('G15', 'pengaju tak memutuskan sendiri', 'ERR%bukan pemutus%', pg_temp.nilai(sp, format('select putuskan_cuti(%L, true)', rid)));
  perform pg_temp.cek('G15', 'HR tak memutuskan', 'ERR%bukan pemutus%', pg_temp.nilai(pg_temp.u(14), format('select putuskan_cuti(%L, true)', rid)));
  perform pg_temp.cek('G15', 'sales lain tak memutuskan', 'ERR%bukan pemutus%', pg_temp.nilai(pg_temp.u(9), format('select putuskan_cuti(%L, true)', rid)));
  perform pg_temp.cek('G15', 'BM cabang lain tak memutuskan', 'ERR%bukan pemutus%', pg_temp.nilai(pg_temp.u(11), format('select putuskan_cuti(%L, true)', rid)));
  perform pg_temp.cek('G15', 'tolak wajib beralasan', 'ERR%alasan%', pg_temp.nilai(pg_temp.u(1), format('select putuskan_cuti(%L, false)', rid)));
  perform pg_temp.cek('G15', 'atasan langsung menyetujui', 'OK%', pg_temp.nilai(pg_temp.u(1), format('select putuskan_cuti(%L, true)', rid)));
  perform pg_temp.cek('G15', 'tak bisa diputus dua kali', 'ERR%sudah diputuskan%', pg_temp.nilai(pg_temp.u(7), format('select putuskan_cuti(%L, false, %L)', rid, 'x')));
  perform pg_temp.cek('G15', 'sales tanpa atasan mengajukan izin', '%-%-%-%-%', pg_temp.nilai(pg_temp.u(10), format('select ajukan_cuti(%L, %L, %L, %L)::text', 'izin', sen + 7, sen + 7, 'Urusan bank')));
  perform pg_temp.cek('G15', 'supervisor tak memutuskan orang di luar timnya', 'ERR%bukan pemutus%',
    pg_temp.nilai(pg_temp.u(1), format('select putuskan_cuti(%L, true)', (select id from pengajuan_cuti where profile_id = pg_temp.u(10)::uuid))));
  perform pg_temp.cek('G15', 'BM memutuskan', 'OK%', pg_temp.nilai(pg_temp.u(11), format('select putuskan_cuti(%L, true)', (select id from pengajuan_cuti where profile_id = pg_temp.u(10)::uuid))));

  -- batal
  perform pg_temp.cek('G15', 'cuti disetujui belum mulai bisa dibatalkan', 'OK%', pg_temp.nilai(sp, format('select batalkan_cuti(%L)', rid)));
  perform pg_temp.cek('G15', 'sisa cuti kembali', '12', pg_temp.nilai(sp, 'select sisa_cuti()::text'));
  perform pg_temp.cek('G15', 'orang lain tak membatalkan', 'ERR%tidak ditemukan%', pg_temp.nilai(pg_temp.u(10), format('select batalkan_cuti(%L)', rid)));

  -- visibilitas
  perform pg_temp.cek('G15', 'HR cabang melihat pengajuan cabangnya', '2',
    pg_temp.nilai(pg_temp.u(16), format('select count(*)::text from pengajuan_cuti where profile_id = %L', sp)));
  perform pg_temp.cek('G15', 'HR cabang lain hanya melihat cabangnya', '1', pg_temp.nilai(pg_temp.u(17), 'select count(*)::text from pengajuan_cuti'));
  perform pg_temp.cek('G15', 'sales melihat miliknya saja', '1', pg_temp.nilai(pg_temp.u(10), 'select count(*)::text from pengajuan_cuti'));
  perform pg_temp.cek('G15', 'tak boleh melihat sisa cuti orang lain', 'ERR%Tidak boleh%', pg_temp.nilai(pg_temp.u(10), format('select sisa_cuti(%L)::text', sp)));

  -- rekap
  insert into absensi (user_id, cabang_id, tanggal, masuk_at)
    values (sp::uuid, pg_temp.cab('TS1'), date_trunc('month', hi)::date, now());
  perform pg_temp.cek('G15', 'sales tak boleh melihat rekap', 'ERR%Tidak boleh%', pg_temp.nilai(sp, format('select count(*)::text from rekap_kehadiran(%L)', hi)));
  perform pg_temp.cek('G15', 'HR pusat melihat semua non-owner aktif', (select count(*)::text from profiles where aktif and role <> 'owner'),
    pg_temp.nilai(pg_temp.u(14), format('select count(*)::text from rekap_kehadiran(%L)', hi)));
  perform pg_temp.cek('G15', 'HR cabang hanya cabangnya', (select count(*)::text from profiles where aktif and role <> 'owner' and cabang_id = pg_temp.cab('TS1')),
    pg_temp.nilai(pg_temp.u(16), format('select count(*)::text from rekap_kehadiran(%L)', hi)));
  perform pg_temp.cek('G15', 'BM melihat cabangnya', (select count(*)::text from profiles where aktif and role <> 'owner' and cabang_id = pg_temp.cab('TS1')),
    pg_temp.nilai(pg_temp.u(7), format('select count(*)::text from rekap_kehadiran(%L)', hi)));
  perform pg_temp.cek('G15', 'supervisor melihat timnya', '1', pg_temp.nilai(pg_temp.u(1), format('select count(*)::text from rekap_kehadiran(%L)', hi)));
  perform pg_temp.cek('G15', 'hadir tercatat', '1', pg_temp.nilai(pg_temp.u(14), format('select hadir::text from rekap_kehadiran(%L) where profile_id = %L', hi, sp)));
  perform pg_temp.cek('G15', 'izin disetujui tercatat untuk sales TS2', '1',
    pg_temp.nilai(pg_temp.u(14), format('select izin::text from rekap_kehadiran(%L) where profile_id = %L', sen + 7, pg_temp.u(10))));
end $$;

-- ================================================================== laporan
-- ================================================================== G10 retur: baik, rusak, karantina
do $$ declare p uuid; g uuid; r uuid; s0 numeric; kid uuid; begin
  perform pg_temp.set_saldo('CTRUSS', 100);
  p := pg_temp.psn(1, jsonb_build_array(pg_temp.item('CTRUSS', 6)));
  g := pg_temp.kirim(4, p);
  perform pg_temp.ambil_semua(g, 4);
  perform pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g));
  perform pg_temp.gagal(pg_temp.stop(g, 1));
  r := pg_temp.retur(p);
  kid := (select produk_id from retur_item where retur_id = r);
  s0 := pg_temp.saldo('CTRUSS');
  perform pg_temp.cek('G10', 'retur membawa 6 barang', '6.00', (select qty::text from retur_item where retur_id = r));
  perform pg_temp.cek('G10', 'daftar kosong ditolak', 'ERR%belum lengkap%',
    pg_temp.nilai(pg_temp.u(3), format('select terima_retur(%L, %L::jsonb)', r, '[]')));
  perform pg_temp.cek('G10', 'jumlah tidak sama ditolak', 'ERR%harus sama%',
    pg_temp.nilai(pg_temp.u(3), format('select terima_retur(%L, %L::jsonb)', r,
      jsonb_build_array(jsonb_build_object('produk_id', kid, 'baik', 4, 'rusak', 1)))));
  perform pg_temp.cek('G10', 'jumlah negatif ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(3), format('select terima_retur(%L, %L::jsonb)', r,
      jsonb_build_array(jsonb_build_object('produk_id', kid, 'baik', 8, 'rusak', -2)))));
  perform pg_temp.cek('G10', 'rusak tanpa catatan ditolak', 'ERR%catatan%',
    pg_temp.nilai(pg_temp.u(3), format('select terima_retur(%L, %L::jsonb)', r,
      jsonb_build_array(jsonb_build_object('produk_id', kid, 'baik', 4, 'rusak', 2)))));
  perform pg_temp.cek('G10', 'penolakan tidak mengubah stok atau status', s0::text || '/dalam_perjalanan',
    pg_temp.saldo('CTRUSS')::text || '/' || (select status from retur_barang where id = r));
  perform pg_temp.cek('G10', 'inventory cabang lain tak boleh', 'ERR%Retur tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(5), format('select terima_retur(%L, %L::jsonb)', r, '[]')));
  perform pg_temp.cek('G10', '4 baik, 2 rusak dengan catatan', 'OK%',
    pg_temp.nilai(pg_temp.u(3), format('select terima_retur(%L, %L::jsonb, %L)', r,
      jsonb_build_array(jsonb_build_object('produk_id', kid, 'baik', 4, 'rusak', 2)), 'Penyok kena hujan')));
  perform pg_temp.cek('G10', 'stok naik hanya 4', (s0 + 4)::text, pg_temp.saldo('CTRUSS')::text);
  perform pg_temp.cek('G10', 'karantina 2', '2.00', (select coalesce(sum(qty), 0)::text from stok_karantina where retur_id = r));
  perform pg_temp.cek('G10', 'diterima oleh inventory', 'diterima/true',
    (select status || '/' || (diterima_oleh = pg_temp.u(3)::uuid)::text from retur_barang where id = r));
  perform pg_temp.cek('G10', 'diterima dua kali ditolak', 'ERR%sudah diterima%',
    pg_temp.nilai(pg_temp.u(3), format('select terima_retur(%L, %L::jsonb)', r, '[]')));
  perform pg_temp.cek('G10', 'penyiapan direset untuk disiapkan ulang', 'true',
    (select (siap_at is null)::text from pesanan where id = p));
  perform pg_temp.cek('G10', 'ditulis langsung oleh klien ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(3), format('update retur_barang set status = %L where id = %L', 'dalam_perjalanan', r)));
end $$;

-- ================================================================== G16 libur nasional, jam masuk, terlambat
do $$ declare ts1 text := (select cabang_id::text from profiles where id = pg_temp.u(9)::uuid);
  ts2 text := (select id::text from cabang where kode like 'TS%' and id <> (select cabang_id from profiles where id = pg_temp.u(9)::uuid));
  bln date := date_trunc('month', now() at time zone 'Asia/Jakarta')::date; begin
  perform pg_temp.cek('G16', 'sales tak boleh tambah libur', 'ERR%hari libur%',
    pg_temp.nilai(pg_temp.u(2), format('select atur_hari_libur(%L, %L)::text', '2027-03-03', 'Uji')));
  perform pg_temp.cek('G16', 'BM tak boleh tambah libur', 'ERR%hari libur%',
    pg_temp.nilai(pg_temp.u(7), format('select atur_hari_libur(%L, %L)::text', '2027-03-03', 'Uji')));
  perform pg_temp.cek('G16', 'HR cabang tak boleh tambah libur', 'ERR%hari libur%',
    pg_temp.nilai(pg_temp.u(16), format('select atur_hari_libur(%L, %L)::text', '2027-03-03', 'Uji')));
  perform pg_temp.cek('G16', 'sebelum libur: Senin-Sabtu = 6 hari kerja', '6', private.hari_kerja('2027-03-01', '2027-03-06')::text);
  perform pg_temp.nilai(pg_temp.u(14), format('select atur_hari_libur(%L, %L)::text', '2027-03-03', 'Uji'));
  perform pg_temp.cek('G16', 'HR pusat menambah libur', '1', (select count(*)::text from hari_libur where tanggal = '2027-03-03'));
  perform pg_temp.cek('G16', 'tanggal libur ganda ditolak', 'ERR%sudah ada%',
    pg_temp.nilai(pg_temp.u(0), format('select atur_hari_libur(%L, %L)::text', '2027-03-03', 'Lagi')));
  perform pg_temp.cek('G16', 'libur tidak dihitung hari kerja', '5', private.hari_kerja('2027-03-01', '2027-03-06')::text);
  perform pg_temp.cek('G16', 'nama kosong ditolak', 'ERR%Isi nama%',
    pg_temp.nilai(pg_temp.u(0), format('select atur_hari_libur(%L, %L)::text', '2027-03-04', '  ')));
  perform pg_temp.cek('G16', 'semua orang boleh membaca libur', '1',
    pg_temp.nilai(pg_temp.u(2), format('select count(*)::text from hari_libur where tanggal = %L', '2027-03-03')));
  perform pg_temp.cek('G16', 'sales tak boleh menghapus libur', 'ERR%hari libur%',
    pg_temp.nilai(pg_temp.u(2), format('select hapus_hari_libur(%L)::text', '2027-03-03')));
  perform pg_temp.nilai(pg_temp.u(0), format('select hapus_hari_libur(%L)::text', '2027-03-03'));
  perform pg_temp.cek('G16', 'Owner menghapus libur', '6', private.hari_kerja('2027-03-01', '2027-03-06')::text);
  perform pg_temp.cek('G16', 'hapus libur yang tak ada ditolak', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(0), format('select hapus_hari_libur(%L)::text', '2027-03-03')));

  perform pg_temp.cek('G16', 'jam bawaan 08:00 toleransi 15', '08:00:00/15',
    (select jam_masuk::text || '/' || toleransi_menit from cabang where id = ts1::uuid));
  perform pg_temp.cek('G16', 'sales tak boleh atur jam', 'ERR%jam kerja%',
    pg_temp.nilai(pg_temp.u(2), format('select atur_jam_kerja(%L, %L, 5)::text', ts1, '08:00')));
  perform pg_temp.cek('G16', 'BM tak boleh atur jam', 'ERR%jam kerja%',
    pg_temp.nilai(pg_temp.u(7), format('select atur_jam_kerja(%L, %L, 5)::text', ts1, '08:00')));
  perform pg_temp.cek('G16', 'HR cabang tak boleh atur jam', 'ERR%jam kerja%',
    pg_temp.nilai(pg_temp.u(16), format('select atur_jam_kerja(%L, %L, 5)::text', ts1, '08:00')));
  perform pg_temp.cek('G16', 'toleransi di luar batas ditolak', 'ERR%toleransi%',
    pg_temp.nilai(pg_temp.u(0), format('select atur_jam_kerja(%L, %L, 500)::text', ts1, '08:00')));

  -- dua absen masuk: 08:10 (dalam toleransi) dan 08:30 (terlambat) WIB
  delete from absensi where user_id = pg_temp.u(9)::uuid;
  insert into absensi (user_id, cabang_id, tanggal, masuk_at) values
    (pg_temp.u(9)::uuid, ts1::uuid, bln, (bln + time '08:10') at time zone 'Asia/Jakarta'),
    (pg_temp.u(9)::uuid, ts1::uuid, bln + 1, ((bln + 1) + time '08:30') at time zone 'Asia/Jakarta');
  perform pg_temp.cek('G16', 'terlambat 1 dengan jam bawaan', '1',
    pg_temp.nilai(pg_temp.u(0), format('select terlambat::text from rekap_kehadiran(%L) where profile_id = %L', bln, pg_temp.u(9))));
  perform pg_temp.nilai(pg_temp.u(0), format('select atur_jam_kerja(%L, %L, 5)::text', ts1, '08:00'));
end $$;
do $$ declare ts1 text := (select cabang_id::text from profiles where id = pg_temp.u(9)::uuid);
  ts2 text := (select id::text from cabang where kode like 'TS%' and id <> (select cabang_id from profiles where id = pg_temp.u(9)::uuid));
  bln date := date_trunc('month', now() at time zone 'Asia/Jakarta')::date; begin
  perform pg_temp.cek('G16', 'Owner mengatur jam cabang', '08:00:00/5',
    (select jam_masuk::text || '/' || toleransi_menit from cabang where id = ts1::uuid));
  perform pg_temp.cek('G16', 'toleransi diperketat: keduanya terlambat', '2',
    pg_temp.nilai(pg_temp.u(0), format('select terlambat::text from rekap_kehadiran(%L) where profile_id = %L', bln, pg_temp.u(9))));
  perform pg_temp.nilai(pg_temp.u(14), format('select atur_jam_kerja(%L, %L, 30)::text', ts1, '08:00'));
end $$;
do $$ declare ts1 text := (select cabang_id::text from profiles where id = pg_temp.u(9)::uuid);
  ts2 text := (select id::text from cabang where kode like 'TS%' and id <> (select cabang_id from profiles where id = pg_temp.u(9)::uuid));
  bln date := date_trunc('month', now() at time zone 'Asia/Jakarta')::date; begin
  perform pg_temp.cek('G16', 'HR pusat mengatur jam cabang mana pun; 08:30 masih dalam toleransi', '0',
    pg_temp.nilai(pg_temp.u(0), format('select terlambat::text from rekap_kehadiran(%L) where profile_id = %L', bln, pg_temp.u(9))));
  perform pg_temp.cek('G16', 'cabang lain tak ikut berubah', '08:00:00/15',
    (select jam_masuk::text || '/' || toleransi_menit from cabang where id = ts2::uuid));
end $$;

-- ================================================================== G17 jenis cuti dan jatah per karyawan
-- Tanggal di tahun depan supaya jatah (per tahun mulai) tidak terpecah di pergantian tahun.
-- u(9) bisa saja sudah pindah cabang oleh grup sebelumnya, jadi HR dan BM dipilih menurut cabangnya sekarang.
do $$ declare s9 text := pg_temp.u(9);
  -- Senin pertama (dari Maret tahun depan) yang tiga pekan ke depannya bebas hari libur, supaya
  -- hari kerja cuti selalu terhitung penuh walau kalender libur nasional berubah.
  sen date := (select d::date from generate_series(
      (date_trunc('week', make_date(extract(year from (now() at time zone 'Asia/Jakarta'))::int + 1, 3, 1)) + interval '7 days')::timestamp,
      (date_trunc('week', make_date(extract(year from (now() at time zone 'Asia/Jakarta'))::int + 1, 3, 1)) + interval '371 days')::timestamp,
      interval '7 days') d
    where not exists (select 1 from hari_libur h where h.tanggal between d::date and d::date + 21)
    order by d limit 1);
  ts1 boolean := (select cabang_id = pg_temp.cab('TS1') from profiles where id = pg_temp.u(9)::uuid);
  hrc text; hrl text; bm text; begin
  hrc := case when ts1 then pg_temp.u(16) else pg_temp.u(17) end;
  hrl := case when ts1 then pg_temp.u(17) else pg_temp.u(16) end;
  bm := case when ts1 then pg_temp.u(7) else pg_temp.u(11) end;
  perform pg_temp.cek('G17', 'semua orang membaca jenis cuti', '6', pg_temp.nilai(s9, 'select count(*)::text from jenis_cuti'));
  perform pg_temp.cek('G17', 'saldo hanya jenis berjatah', '4', pg_temp.nilai(s9, 'select count(*)::text from saldo_cuti()'));
  perform pg_temp.cek('G17', 'sales tak mengatur jenis', 'ERR%jenis cuti%', pg_temp.nilai(s9, 'select atur_jenis_cuti(''lainnya'', ''Cuti lain'', 5, 0)::text'));
  perform pg_temp.cek('G17', 'HR cabang tak mengatur jenis', 'ERR%jenis cuti%', pg_temp.nilai(pg_temp.u(16), 'select atur_jenis_cuti(''lainnya'', ''Cuti lain'', 5, 0)::text'));
  perform pg_temp.cek('G17', 'kode salah ditolak', 'ERR%Kode%', pg_temp.nilai(pg_temp.u(14), 'select atur_jenis_cuti(''Ada Spasi'', ''X'', 5, 0)::text'));
  perform pg_temp.cek('G17', 'jatah di luar batas ditolak', 'ERR%Jatah%', pg_temp.nilai(pg_temp.u(14), 'select atur_jenis_cuti(''lainnya'', ''Cuti lain'', 999, 0)::text'));
  perform pg_temp.cek('G17', 'HR pusat menambah jenis', 'OK%', pg_temp.nilai(pg_temp.u(14), 'select atur_jenis_cuti(''lainnya'', ''Cuti lain'', 5, 0)::text'));
  perform pg_temp.cek('G17', 'jenis baru langsung muncul di saldo', '5', pg_temp.nilai(s9, 'select count(*)::text from saldo_cuti()'));

  perform pg_temp.cek('G17', 'cuti menikah 3 hari kerja', '%-%-%-%-%',
    pg_temp.nilai(s9, format('select ajukan_cuti(%L, %L, %L, %L)::text', 'menikah', sen, sen + 2, 'Menikah')));
  perform pg_temp.cek('G17', 'sisa menikah habis', '0', pg_temp.nilai(s9, format('select sisa_cuti(null, %s, ''menikah'')::text', extract(year from sen)::int)));
  perform pg_temp.cek('G17', 'sisa cuti tahunan tak ikut berkurang', '12', pg_temp.nilai(s9, 'select sisa_cuti()::text'));
  perform pg_temp.cek('G17', 'melebihi jatah menikah ditolak', 'ERR%Sisa cuti menikah%',
    pg_temp.nilai(s9, format('select ajukan_cuti(%L, %L, %L, %L)::text', 'menikah', sen + 7, sen + 7, 'Lagi')));
  perform pg_temp.cek('G17', 'jenis tak dikenal ditolak', 'ERR%tidak dikenal%',
    pg_temp.nilai(s9, format('select ajukan_cuti(%L, %L, %L, %L)::text', 'liburan', sen + 14, sen + 14, 'x')));

  perform pg_temp.cek('G17', 'sales tak mengubah jatah rekan', 'ERR%berwenang%', pg_temp.nilai(pg_temp.u(2), format('select atur_jatah_karyawan(%L, %L, 9)::text', s9, 'menikah')));
  perform pg_temp.cek('G17', 'HR cabang lain tak mengubah jatah', 'ERR%berwenang%', pg_temp.nilai(hrl, format('select atur_jatah_karyawan(%L, %L, 9)::text', s9, 'menikah')));
  perform pg_temp.cek('G17', 'HR cabang tak mengubah jatah sendiri', 'ERR%sendiri%', pg_temp.nilai(pg_temp.u(16), format('select atur_jatah_karyawan(%L, %L, 9)::text', pg_temp.u(16), 'menikah')));
  perform pg_temp.cek('G17', 'jenis tanpa jatah ditolak', 'ERR%tidak berjatah%', pg_temp.nilai(pg_temp.u(14), format('select atur_jatah_karyawan(%L, %L, 9)::text', s9, 'sakit')));
  perform pg_temp.cek('G17', 'jatah khusus di luar batas ditolak', 'ERR%Jatah%', pg_temp.nilai(pg_temp.u(14), format('select atur_jatah_karyawan(%L, %L, 999)::text', s9, 'menikah')));
  perform pg_temp.cek('G17', 'HR cabang mengatur jatah karyawan cabangnya', 'OK%', pg_temp.nilai(hrc, format('select atur_jatah_karyawan(%L, %L, 5)::text', s9, 'menikah')));
  perform pg_temp.cek('G17', 'jatah khusus berlaku (5 - 3)', '2', pg_temp.nilai(s9, format('select sisa_cuti(null, %s, ''menikah'')::text', extract(year from sen)::int)));
  perform pg_temp.cek('G17', 'bendera khusus menyala', 'true', pg_temp.nilai(s9, 'select khusus::text from saldo_cuti() where kode = ''menikah'''));
  perform pg_temp.cek('G17', 'orang lain tak melihat jatah khusus', '0', pg_temp.nilai(pg_temp.u(10), 'select count(*)::text from jatah_cuti_khusus'));
  perform pg_temp.cek('G17', 'HR cabang lain tak melihat jatah khusus', '0', pg_temp.nilai(hrl, 'select count(*)::text from jatah_cuti_khusus'));
  perform pg_temp.cek('G17', 'HR cabang melihat jatah khusus cabangnya', '1', pg_temp.nilai(hrc, 'select count(*)::text from jatah_cuti_khusus'));
  perform pg_temp.cek('G17', 'Owner menghapus pengecualian', 'OK%', pg_temp.nilai(pg_temp.u(0), format('select atur_jatah_karyawan(%L, %L, null)::text', s9, 'menikah')));
  perform pg_temp.cek('G17', 'kembali ke bawaan', '0', pg_temp.nilai(s9, format('select sisa_cuti(null, %s, ''menikah'')::text', extract(year from sen)::int)));

  perform pg_temp.nilai(bm, format('select putuskan_cuti(%L, true)::text', (select id from pengajuan_cuti where profile_id = s9::uuid and jenis = 'menikah' order by created_at limit 1)));
  perform pg_temp.cek('G17', 'cuti menikah disetujui masuk kolom cuti', 'true',
    pg_temp.nilai(pg_temp.u(14), format('select (cuti > 0)::text from rekap_kehadiran(%L) where profile_id = %L', sen, s9)));

  perform pg_temp.nilai(pg_temp.u(14), 'select atur_jenis_cuti(''lainnya'', ''Cuti lain'', 5, 0, false)::text');
  perform pg_temp.cek('G17', 'jenis nonaktif tak bisa diajukan', 'ERR%tidak dikenal%',
    pg_temp.nilai(s9, format('select ajukan_cuti(%L, %L, %L, %L)::text', 'lainnya', sen + 21, sen + 21, 'x')));
  perform pg_temp.cek('G17', 'jenis nonaktif hilang dari saldo', '4', pg_temp.nilai(s9, 'select count(*)::text from saldo_cuti()'));
end $$;

-- ================================================================== G18 alasan gagal kirim dan status kerja sebagai tabel referensi
do $$ begin
  perform pg_temp.cek('G18', 'kurir membaca alasan gagal', '5', pg_temp.nilai(pg_temp.u(4), 'select count(*)::text from alasan_gagal'));
  perform pg_temp.cek('G18', 'kendala internal tak dihitung', 'false', pg_temp.nilai(pg_temp.u(4), 'select dihitung::text from alasan_gagal where kode = ''kendala_internal'''));
  perform pg_temp.cek('G18', 'HR membaca status kerja', '5', pg_temp.nilai(pg_temp.u(14), 'select count(*)::text from daftar_status_kerja'));
  perform pg_temp.cek('G18', 'kurir tak mengatur alasan', 'ERR%Owner%', pg_temp.nilai(pg_temp.u(4), 'select atur_alasan_gagal(''jalan_banjir'', ''Jalan banjir'', false)::text'));
  perform pg_temp.cek('G18', 'BM tak mengatur alasan', 'ERR%Owner%', pg_temp.nilai(pg_temp.u(7), 'select atur_alasan_gagal(''jalan_banjir'', ''Jalan banjir'', false)::text'));
  perform pg_temp.cek('G18', 'HR tak mengatur alasan gagal kirim', 'ERR%Owner%', pg_temp.nilai(pg_temp.u(14), 'select atur_alasan_gagal(''jalan_banjir'', ''Jalan banjir'', false)::text'));
  perform pg_temp.cek('G18', 'kode alasan salah ditolak', 'ERR%Kode%', pg_temp.nilai(pg_temp.u(0), 'select atur_alasan_gagal(''Ada Spasi'', ''X'', true)::text'));
  perform pg_temp.cek('G18', 'Owner menambah alasan', 'OK%', pg_temp.nilai(pg_temp.u(0), 'select atur_alasan_gagal(''jalan_banjir'', ''Jalan banjir'', false)::text'));
  perform pg_temp.cek('G18', 'alasan baru terbaca kurir', '6', pg_temp.nilai(pg_temp.u(4), 'select count(*)::text from alasan_gagal where aktif'));
  perform pg_temp.cek('G18', 'riwayat tetap utuh: alasan lama masih ada', '5', (select count(*)::text from alasan_gagal where kode <> 'jalan_banjir'));
  perform pg_temp.cek('G18', 'percobaan_kirim terikat ke alasan_gagal', '1', (select count(*)::text from pg_constraint where conname = 'percobaan_kirim_alasan_fkey'));

  perform pg_temp.cek('G18', 'sales tak mengatur status kerja', 'ERR%status kerja%', pg_temp.nilai(pg_temp.u(2), 'select atur_status_kerja(''honorer'', ''Honorer'')::text'));
  perform pg_temp.cek('G18', 'HR cabang tak mengatur status kerja', 'ERR%status kerja%', pg_temp.nilai(pg_temp.u(16), 'select atur_status_kerja(''honorer'', ''Honorer'')::text'));
  perform pg_temp.cek('G18', 'status kerja belum ada ditolak', 'ERR%Status kerja%',
    pg_temp.nilai(pg_temp.u(14), format('select isi_data_hr(%L, %L::jsonb)', pg_temp.u(9), '{"status_kerja":"honorer"}')));
  perform pg_temp.cek('G18', 'HR pusat menambah status kerja', 'OK%', pg_temp.nilai(pg_temp.u(14), 'select atur_status_kerja(''honorer'', ''Honorer'')::text'));
  perform pg_temp.cek('G18', 'status kerja baru dipakai', 'OK%',
    pg_temp.nilai(pg_temp.u(14), format('select isi_data_hr(%L, %L::jsonb)', pg_temp.u(9), '{"status_kerja":"honorer"}')));
  perform pg_temp.cek('G18', 'status kerja tersimpan', 'honorer', (select status_kerja from karyawan_hr where profile_id = pg_temp.u(9)::uuid));
  perform pg_temp.nilai(pg_temp.u(0), 'select atur_status_kerja(''honorer'', ''Honorer'', false)::text');
  perform pg_temp.cek('G18', 'status kerja nonaktif tak bisa dipilih lagi', 'ERR%Status kerja%',
    pg_temp.nilai(pg_temp.u(14), format('select isi_data_hr(%L, %L::jsonb)', pg_temp.u(10), '{"status_kerja":"honorer"}')));
  perform pg_temp.cek('G18', 'data lama dengan status nonaktif tetap terbaca', 'honorer', (select status_kerja from karyawan_hr where profile_id = pg_temp.u(9)::uuid));
end $$;

-- ================================================================== G19 indeks, policy, dan hak eksekusi
do $$ begin
  perform pg_temp.cek('G19', 'tak ada policy dengan auth.uid() tanpa select', '0',
    (select count(*)::text from pg_policies where schemaname = 'public'
       and (coalesce(qual, '') || coalesce(with_check, '')) ~ 'auth\.uid\(\)'
       and (coalesce(qual, '') || coalesce(with_check, '')) !~ 'SELECT auth\.uid\(\)'));
  perform pg_temp.cek('G19', 'indeks profiles.cabang_id ada', '1', (select count(*)::text from pg_indexes where indexname = 'profiles_cabang_idx'));
  perform pg_temp.cek('G19', 'anon tak mengeksekusi fungsi trigger', 'false',
    (select (has_function_privilege('anon', 'public.hitung_total_pesanan()', 'execute') or has_function_privilege('anon', 'public.cek_harga_item()', 'execute'))::text));
  perform pg_temp.cek('G19', 'authenticated tak mengeksekusi fungsi trigger', 'false',
    (select has_function_privilege('authenticated', 'public.set_pesanan_identitas()', 'execute')::text));
end $$;

-- ================================================================== G20 login username tanpa membuka email
do $$ declare e text; begin
  update profiles set username = 'sembilan' where id = pg_temp.u(9)::uuid;
  update auth.users set email = 'sembilan@uji.test', encrypted_password = extensions.crypt('rahasia-uji', extensions.gen_salt('bf')),
    email_confirmed_at = now(), banned_until = null, deleted_at = null where id = pg_temp.u(9)::uuid;
  perform pg_temp.cek('G20', 'fungsi lama pembuka email sudah hilang', 'true', (to_regprocedure('public.email_dari_username(text)') is null)::text);
  perform pg_temp.cek('G20', 'anon boleh memanggil email_login', 'true', has_function_privilege('anon', 'public.email_login(text, text)', 'execute')::text);
  perform pg_temp.cek('G20', 'anon tak membaca tabel percobaan_login', 'false', has_table_privilege('anon', 'public.percobaan_login', 'select')::text);
  perform pg_temp.cek('G20', 'authenticated tak membaca tabel percobaan_login', 'false', has_table_privilege('authenticated', 'public.percobaan_login', 'select')::text);
  perform pg_temp.cek('G20', 'sandi benar mengembalikan email', 'sembilan@uji.test', public.email_login('Sembilan', 'rahasia-uji'));
  perform pg_temp.cek('G20', 'sandi salah tidak mengembalikan apa pun', '0 baris', coalesce(public.email_login('sembilan', 'salah'), '0 baris'));
  perform pg_temp.cek('G20', 'username tak ada tidak mengembalikan apa pun', '0 baris', coalesce(public.email_login('tidak-ada', 'rahasia-uji'), '0 baris'));
  perform pg_temp.cek('G20', 'email bukan username: tidak dilayani fungsi', '0 baris', coalesce(public.email_login('sembilan@uji.test', 'rahasia-uji'), '0 baris'));
  update profiles set aktif = false where id = pg_temp.u(9)::uuid;
  perform pg_temp.cek('G20', 'akun nonaktif tak mendapat email', '0 baris', coalesce(public.email_login('sembilan', 'rahasia-uji'), '0 baris'));
  update profiles set aktif = true where id = pg_temp.u(9)::uuid;
  perform pg_temp.cek('G20', 'akun aktif lagi bisa', 'sembilan@uji.test', public.email_login('sembilan', 'rahasia-uji'));
  for i in 1..8 loop perform public.email_login('sembilan', 'salah-' || i); end loop;
  perform pg_temp.cek('G20', 'dikunci setelah 8 gagal, sandi benar pun null', '0 baris', coalesce(public.email_login('sembilan', 'rahasia-uji'), '0 baris'));
  delete from percobaan_login;
  perform pg_temp.cek('G20', 'setelah jendela lewat bisa lagi', 'sembilan@uji.test', public.email_login('sembilan', 'rahasia-uji'));
  perform pg_temp.cek('G20', 'berhasil menghapus hitungan gagal', '0', (select count(*)::text from percobaan_login where kunci = 'sembilan'));
end $$;

-- ================================================================== G21 sandi awal wajib diganti dan jejak akun
do $$ declare akun uuid := '00000000-0000-0000-0000-00000000f001'; rid text; begin
  insert into auth.users (id, email, encrypted_password, email_confirmed_at)
    values (akun, 'karyawan.akun@uji.test', extensions.crypt('sandi-awal-admin', extensions.gen_salt('bf')), now());
  perform pg_temp.cek('G21', 'sales tak menambah profil', 'ERR%Tidak boleh%',
    pg_temp.nilai(pg_temp.u(2), format('select tambah_profil(%L, %L, null, %L, %L)', 'karyawan.akun@uji.test', 'Baru', 'sales', pg_temp.cab('TS1'))));
  perform pg_temp.cek('G21', 'Owner menautkan akun akun', 'OK%',
    pg_temp.nilai(pg_temp.u(0), format('select tambah_profil(%L, %L, null, %L, %L)', 'karyawan.akun@uji.test', 'Karyawan Baru', 'sales', pg_temp.cab('TS1'))));
  perform pg_temp.cek('G21', 'akun akun wajib ganti sandi', 'true', pg_temp.nilai(akun::text, 'select harus_ganti_sandi()::text'));
  perform pg_temp.cek('G21', 'akun lama tak diminta ganti sandi', 'false', pg_temp.nilai(pg_temp.u(2), 'select harus_ganti_sandi()::text'));
  perform pg_temp.cek('G21', 'belum diganti: penanda tak bisa dilepas', 'ERR%belum diganti%', pg_temp.nilai(akun::text, 'select sandi_sudah_diganti()::text'));
  perform pg_temp.cek('G21', 'orang lain tak bisa melepas penanda akun akun', 'OK%', pg_temp.nilai(pg_temp.u(2), 'select sandi_sudah_diganti()::text'));
  perform pg_temp.cek('G21', 'penanda akun akun masih ada', 'true', pg_temp.nilai(akun::text, 'select harus_ganti_sandi()::text'));
  perform pg_temp.cek('G21', 'tabel sandi_sementara tertutup untuk authenticated', 'false', has_table_privilege('authenticated', 'public.sandi_sementara', 'select')::text);
  perform pg_temp.cek('G21', 'tabel sandi_sementara tertutup untuk anon', 'false', has_table_privilege('anon', 'public.sandi_sementara', 'select')::text);
  update auth.users set encrypted_password = extensions.crypt('sandi-akun-pemilik', extensions.gen_salt('bf')) where id = akun;
  perform pg_temp.cek('G21', 'setelah sandi berganti penanda lepas', 'OK%', pg_temp.nilai(akun::text, 'select sandi_sudah_diganti()::text'));
  perform pg_temp.cek('G21', 'tak lagi wajib ganti', 'false', pg_temp.nilai(akun::text, 'select harus_ganti_sandi()::text'));

  perform pg_temp.cek('G21', 'jejak: akun ditambahkan oleh Owner', '1',
    (select count(*)::text from log_akun where profile_id = akun and aksi = 'tambah' and oleh = pg_temp.u(0)::uuid));
  perform pg_temp.cek('G21', 'jejak: sandi awal diganti', '1', (select count(*)::text from log_akun where profile_id = akun and aksi = 'sandi_diganti'));
  perform pg_temp.nilai(pg_temp.u(0), format('update profiles set aktif = false where id = %L', akun));
  perform pg_temp.cek('G21', 'jejak: penonaktifan tercatat dengan nilai lama dan akun', 'true/false',
    (select (lama->>'aktif') || '/' || (baru->>'aktif') from log_akun where profile_id = akun and aksi = 'ubah' order by id desc limit 1));
  perform pg_temp.cek('G21', 'jejak: pelaku tercatat', 'Owner', (select oleh_nama from log_akun where profile_id = akun and aksi = 'ubah' order by id desc limit 1));
  perform pg_temp.nilai(pg_temp.u(0), format('update profiles set aktif = true where id = %L', akun));
  perform pg_temp.nilai(pg_temp.u(0), format('update profiles set aktif = aktif where id = %L', akun));
  perform pg_temp.cek('G21', 'pengaktifan kembali tercatat, update tanpa perubahan tidak', '4',
    (select count(*)::text from log_akun where profile_id = akun));

  perform pg_temp.cek('G21', 'Owner membaca jejak', '4', pg_temp.nilai(pg_temp.u(0), format('select count(*)::text from log_akun where profile_id = %L', akun)));
  perform pg_temp.cek('G21', 'HR pusat membaca jejak', '4', pg_temp.nilai(pg_temp.u(14), format('select count(*)::text from log_akun where profile_id = %L', akun)));
  perform pg_temp.cek('G21', 'HR cabang lain tak membaca jejak', '0', pg_temp.nilai(pg_temp.u(17), format('select count(*)::text from log_akun where profile_id = %L', akun)));
  perform pg_temp.cek('G21', 'HR cabang sendiri membaca jejak', '4', pg_temp.nilai(pg_temp.u(16), format('select count(*)::text from log_akun where profile_id = %L', akun)));
  perform pg_temp.cek('G21', 'sales tak membaca jejak', '0', pg_temp.nilai(pg_temp.u(2), 'select count(*)::text from log_akun'));
  perform pg_temp.cek('G21', 'BM tak membaca jejak', '0', pg_temp.nilai(pg_temp.u(7), 'select count(*)::text from log_akun'));
  perform pg_temp.cek('G21', 'jejak tak bisa diubah lewat API', 'ERR%', pg_temp.nilai(pg_temp.u(0), 'delete from log_akun'));
end $$;

-- ================================================================== G22 kurir hanya melihat customer yang ia antar
do $$ declare p1 uuid; g uuid; s1 uuid; begin
  insert into auth.users (id) values (pg_temp.u(18)::uuid), (pg_temp.u(19)::uuid);
  insert into profiles (id, nama, role, cabang_id) values
    (pg_temp.u(18)::uuid, 'Kurir baru', 'miles', pg_temp.cab('TS1')),
    (pg_temp.u(19)::uuid, 'Kurir lain', 'miles', pg_temp.cab('TS1'));
  p1 := pg_temp.psn(1, jsonb_build_array(pg_temp.item('CTRUSS', 1)));
  perform pg_temp.cek('G22', 'sebelum ada pengiriman kurir tak melihat customer', '0',
    pg_temp.nilai(pg_temp.u(18), 'select count(*)::text from customers'));
  perform pg_temp.cek('G22', 'sebelum ada pengiriman kurir tak melihat pesanan', '0',
    pg_temp.nilai(pg_temp.u(18), 'select count(*)::text from pesanan'));
  g := pg_temp.kirim(18, p1);
  perform pg_temp.cek('G22', 'tujuan aktif: kurir melihat customernya saja', '1',
    pg_temp.nilai(pg_temp.u(18), 'select count(*)::text from customers'));
  perform pg_temp.cek('G22', 'tujuan aktif: nama customer terbaca', 'Toko 1',
    pg_temp.nilai(pg_temp.u(18), 'select nama from customers'));
  perform pg_temp.cek('G22', 'kurir lain di cabang sama tak melihat customer itu', '0',
    pg_temp.nilai(pg_temp.u(19), 'select count(*)::text from customers'));
  perform pg_temp.cek('G22', 'kurir melihat pesanannya', '1',
    pg_temp.nilai(pg_temp.u(18), 'select count(*)::text from pesanan'));
  perform pg_temp.cek('G22', 'inventory hanya melihat customer yang punya pesanan gudang (047)', 'true',
    (pg_temp.nilai(pg_temp.u(3), 'select count(*)::text from customers')::int < 14)::text);
  perform pg_temp.cek('G22', 'BM tetap melihat customer cabang', '14',
    pg_temp.nilai(pg_temp.u(7), 'select count(*)::text from customers'));
  perform pg_temp.ambil_semua(g, 18);
  perform pg_temp.nilai(pg_temp.u(18), format('select berangkat_pengiriman(%L)', g));
  select id into s1 from pengiriman_stop where pengiriman_id = g limit 1;
  perform pg_temp.cek('G22', 'selesaikan tujuan', 'OK%',
    pg_temp.terkirim(s1));
  perform pg_temp.cek('G22', 'baru selesai: masih terlihat', '1',
    pg_temp.nilai(pg_temp.u(18), 'select count(*)::text from customers'));
  update pengiriman_stop set selesai_at = now() - interval '4 days' where id = s1;
  update pengiriman set selesai_at = now() - interval '4 days' where id = g;
  perform pg_temp.cek('G22', 'lewat batas hari: customer tak terlihat', '0',
    pg_temp.nilai(pg_temp.u(18), 'select count(*)::text from customers'));
  perform pg_temp.cek('G22', 'lewat batas hari: pesanan tak terlihat', '0',
    pg_temp.nilai(pg_temp.u(18), 'select count(*)::text from pesanan'));
  perform pg_temp.cek('G22', 'riwayat pengiriman tetap terbaca', '1',
    pg_temp.nilai(pg_temp.u(18), 'select count(*)::text from pengiriman'));
  perform pg_temp.cek('G22', 'sales tak mengatur kebijakan', 'ERR%Hanya Owner%',
    pg_temp.nilai(pg_temp.u(2), 'select atur_kebijakan(''kurir_customer_hari'', 5)'));
  perform pg_temp.cek('G22', 'kebijakan tak dikenal ditolak', 'ERR%tidak dikenal%',
    pg_temp.nilai(pg_temp.u(0), 'select atur_kebijakan(''hantu'', 5)'));
  perform pg_temp.cek('G22', 'nilai di luar batas ditolak', 'ERR%antara%',
    pg_temp.nilai(pg_temp.u(0), 'select atur_kebijakan(''kurir_customer_hari'', 99)'));
  perform pg_temp.cek('G22', 'Owner menaikkan jendela ke 5 hari', 'OK%',
    pg_temp.nilai(pg_temp.u(0), 'select atur_kebijakan(''kurir_customer_hari'', 5)'));
  perform pg_temp.cek('G22', 'jendela 5 hari: customer terlihat lagi', '1',
    pg_temp.nilai(pg_temp.u(18), 'select count(*)::text from customers'));
  perform pg_temp.cek('G22', 'kebijakan tak bisa diubah langsung', 'ERR%',
    pg_temp.nilai(pg_temp.u(0), 'update kebijakan set nilai = 1 returning nilai::text'));
  perform pg_temp.cek('G22', 'semua yang login membaca kebijakan', (select count(*)::text from kebijakan),
    pg_temp.nilai(pg_temp.u(2), 'select count(*)::text from kebijakan'));
  perform pg_temp.cek('G22', 'pencatat perubahan kebijakan tersimpan', (pg_temp.u(0)),
    (select diubah_oleh::text from kebijakan where kode = 'kurir_customer_hari'));
end $$;

-- ================================================================== G23 surat peringatan
insert into auth.users (id) values (pg_temp.u(30)::uuid);
insert into profiles (id, nama, role, cabang_id) values (pg_temp.u(30)::uuid, 'Sales30', 'sales', pg_temp.cab('TS1'));
do $$ declare sp uuid; begin
  perform pg_temp.cek('G23', 'tiga jenis awal tersedia', '3', (select count(*)::text from jenis_peringatan where aktif));
  perform pg_temp.cek('G23', 'HR cabang TS1 menerbitkan untuk sales TS1', '________-____-____-____-____________',
    pg_temp.nilai(pg_temp.u(16), format('select terbitkan_peringatan(%L, %L, %L)', pg_temp.u(30), 'sp1', 'Terlambat berulang tanpa kabar')));
  sp := (select id from surat_peringatan where profile_id = pg_temp.u(30)::uuid);
  perform pg_temp.cek('G23', 'penerbit tercatat', pg_temp.u(16), (select diterbitkan_oleh::text from surat_peringatan where id = sp));
  perform pg_temp.cek('G23', 'HR cabang TS2 tak berwenang atas TS1', 'ERR%',
    pg_temp.nilai(pg_temp.u(17), format('select terbitkan_peringatan(%L, %L, %L)', pg_temp.u(30), 'sp1', 'Alasan yang cukup panjang')));
  perform pg_temp.cek('G23', 'BM tak bisa menerbitkan', 'ERR%',
    pg_temp.nilai(pg_temp.u(7), format('select terbitkan_peringatan(%L, %L, %L)', pg_temp.u(30), 'sp1', 'Alasan yang cukup panjang')));
  perform pg_temp.cek('G23', 'tak bisa untuk diri sendiri', 'ERR%',
    pg_temp.nilai(pg_temp.u(14), format('select terbitkan_peringatan(%L, %L, %L)', pg_temp.u(14), 'sp1', 'Alasan yang cukup panjang')));
  perform pg_temp.cek('G23', 'alasan terlalu pendek ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(0), format('select terbitkan_peringatan(%L, %L, %L)', pg_temp.u(30), 'sp1', 'telat')));
  perform pg_temp.cek('G23', 'jenis di luar daftar ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(0), format('select terbitkan_peringatan(%L, %L, %L)', pg_temp.u(30), 'sp9', 'Alasan yang cukup panjang')));
  perform pg_temp.cek('G23', 'tanggal masa depan ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(0), format('select terbitkan_peringatan(%L, %L, %L, current_date + 1)', pg_temp.u(30), 'sp1', 'Alasan yang cukup panjang')));
  perform pg_temp.cek('G23', 'karyawan membaca surat miliknya', '1',
    pg_temp.nilai(pg_temp.u(30), 'select count(*)::text from surat_peringatan'));
  perform pg_temp.cek('G23', 'karyawan lain tak melihat', '0',
    pg_temp.nilai(pg_temp.u(10), 'select count(*)::text from surat_peringatan'));
  perform pg_temp.cek('G23', 'HR TS2 tak melihat surat TS1', '0',
    pg_temp.nilai(pg_temp.u(17), 'select count(*)::text from surat_peringatan'));
  perform pg_temp.cek('G23', 'tak bisa tulis langsung', 'ERR%',
    pg_temp.nilai(pg_temp.u(14), format('insert into surat_peringatan (profile_id, jenis, alasan, diterbitkan_oleh) values (%L, %L, %L, %L)', pg_temp.u(30), 'sp1', 'Alasan yang cukup panjang', pg_temp.u(14))));
  perform pg_temp.cek('G23', 'karyawan tak bisa membatalkan', 'ERR%',
    pg_temp.nilai(pg_temp.u(30), format('select batalkan_peringatan(%L, %L)', sp, 'Salah catat')));
  perform pg_temp.cek('G23', 'Owner membatalkan', 'OK%',
    pg_temp.nilai(pg_temp.u(0), format('select batalkan_peringatan(%L, %L)', sp, 'Salah catat')));
  perform pg_temp.cek('G23', 'batal dua kali ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(0), format('select batalkan_peringatan(%L, %L)', sp, 'Salah catat')));
  perform pg_temp.cek('G23', 'HR pusat menambah jenis', 'OK%',
    pg_temp.nilai(pg_temp.u(14), 'select atur_jenis_peringatan(''teguran'', ''Teguran lisan'', 90)'));
  perform pg_temp.cek('G23', 'HR cabang tak mengatur jenis', 'ERR%',
    pg_temp.nilai(pg_temp.u(16), 'select atur_jenis_peringatan(''x1'', ''X'', 90)'));
  perform pg_temp.cek('G23', 'jenis nonaktif tak bisa dipakai', 'OKERR%',
    (select pg_temp.nilai(pg_temp.u(14), 'select atur_jenis_peringatan(''teguran'', ''Teguran lisan'', 90, false)')
       || pg_temp.nilai(pg_temp.u(0), format('select terbitkan_peringatan(%L, %L, %L)', pg_temp.u(30), 'teguran', 'Alasan yang cukup panjang'))));
end $$;

-- ================================================================== G24 total dan cabang pesanan terkunci (migrasi 045)
insert into customers (id, cabang_id, nama, kategori, sales_id, alamat)
  values (pg_temp.c(40), pg_temp.cab('TS1'), 'Toko G24', 'toko_bangunan', pg_temp.u(2)::uuid, 'Jl. G24');
do $$ declare p uuid; begin
  p := pg_temp.psn(40, jsonb_build_array(pg_temp.item('CTRUSS', 2)), 'draft');
  perform pg_temp.cek('G24', 'total draft = jumlah item', 'true',
    (select (total = (select sum(subtotal) from pesanan_item where pesanan_id = p) and total > 0)::text from pesanan where id = p));
  perform pg_temp.cek('G24', 'sales menulis total langsung: tak berefek', 'OK:1|true',
    pg_temp.nilai(pg_temp.u(2), format('update pesanan set total = 1 where id = %L', p)) || '|' ||
    (select (total > 1)::text from pesanan where id = p));
  perform pg_temp.cek('G24', 'sales memindah cabang_id: tak berefek', 'OK:1|' || pg_temp.cab('TS1'),
    pg_temp.nilai(pg_temp.u(2), format('update pesanan set cabang_id = %L where id = %L', pg_temp.cab('TS2'), p)) || '|' ||
    (select cabang_id::text from pesanan where id = p));
  perform pg_temp.cek('G24', 'simpan ulang dengan qty 3', '________-____-____-____-____________',
    pg_temp.nilai(pg_temp.u(2), format('select simpan_pesanan(%L, %L, current_date, null, %L::jsonb, false)::text',
      p, pg_temp.c(40), jsonb_build_array(pg_temp.item('CTRUSS', 3))::text)));
  perform pg_temp.cek('G24', 'total mengikuti item setelah simpan ulang', 'true|3.00',
    (select (total = (select sum(subtotal) from pesanan_item where pesanan_id = p) and total > 0)::text from pesanan where id = p)
    || '|' || (select sum(qty)::text from pesanan_item where pesanan_id = p));
  perform pg_temp.cek('G24', 'alur persetujuan sampai siap tetap jalan', 'true',
    (pg_temp.psn(40, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'siap') is not null)::text);
  perform pg_temp.cek('G24', 'pesanan siap: total tetap jumlah item', '0',
    (select count(*)::text from pesanan x where x.customer_id = pg_temp.c(40) and x.total <> (select coalesce(sum(subtotal), 0) from pesanan_item where pesanan_id = x.id)));
  perform pg_temp.cek('G24', 'cabang semua pesanan = cabang customer', '0',
    (select count(*)::text from pesanan x where x.customer_id = pg_temp.c(40) and x.cabang_id is distinct from (select cabang_id from customers where id = x.customer_id)));
end $$;

-- ================================================================== G25 hapus profil hanya Owner (migrasi 046)
insert into auth.users (id) values (pg_temp.u(31)::uuid), (pg_temp.u(32)::uuid), (pg_temp.u(33)::uuid);
insert into profiles (id, nama, role, cabang_id) values
  (pg_temp.u(31)::uuid, 'Sales31', 'sales', pg_temp.cab('TS1')),
  (pg_temp.u(32)::uuid, 'Sales32', 'sales', pg_temp.cab('TS1')),
  (pg_temp.u(33)::uuid, 'Miles33', 'miles', pg_temp.cab('TS1'));
do $$ begin
  perform pg_temp.cek('G25', 'BM tak bisa menghapus sales', 'OK:0',
    pg_temp.nilai(pg_temp.u(7), format('delete from profiles where id = %L', pg_temp.u(31))));
  perform pg_temp.cek('G25', 'BM tak bisa menghapus miles', 'OK:0',
    pg_temp.nilai(pg_temp.u(7), format('delete from profiles where id = %L', pg_temp.u(33))));
  perform pg_temp.cek('G25', 'supervisor tak bisa menghapus sales', 'OK:0',
    pg_temp.nilai(pg_temp.u(1), format('delete from profiles where id = %L', pg_temp.u(2))));
  perform pg_temp.cek('G25', 'profil masih ada', '3',
    (select count(*)::text from profiles where id in (pg_temp.u(31)::uuid, pg_temp.u(2)::uuid, pg_temp.u(33)::uuid)));
  perform pg_temp.cek('G25', 'BM tetap melihat profil cabangnya', '1',
    pg_temp.nilai(pg_temp.u(7), format('select count(*)::text from profiles where id = %L', pg_temp.u(31))));
  perform pg_temp.cek('G25', 'BM menonaktifkan sales', 'OK:1',
    pg_temp.nilai(pg_temp.u(7), format('update profiles set aktif = false where id = %L', pg_temp.u(31))));
  perform pg_temp.cek('G25', 'BM menonaktifkan miles', 'OK:1',
    pg_temp.nilai(pg_temp.u(7), format('update profiles set aktif = false where id = %L', pg_temp.u(33))));
  perform pg_temp.cek('G25', 'BM tak mengubah profil cabang lain', 'OK:0',
    pg_temp.nilai(pg_temp.u(7), format('update profiles set aktif = false where id = %L', pg_temp.u(10))));
  perform pg_temp.cek('G25', 'BM tak menaikkan peran ke owner', 'ERR%',
    pg_temp.nilai(pg_temp.u(7), format('update profiles set role = ''owner'' where id = %L', pg_temp.u(32))));
  perform pg_temp.cek('G25', 'supervisor menonaktifkan sales', 'OK:1',
    pg_temp.nilai(pg_temp.u(1), format('update profiles set aktif = false where id = %L', pg_temp.u(2))));
  perform pg_temp.cek('G25', 'supervisor tak mengubah miles', 'OK:0',
    pg_temp.nilai(pg_temp.u(1), format('update profiles set aktif = false where id = %L', pg_temp.u(33))));
  perform pg_temp.cek('G25', 'HR tak menghapus profil', 'OK:0',
    pg_temp.nilai(pg_temp.u(14), format('delete from profiles where id = %L', pg_temp.u(32))));
  perform pg_temp.cek('G25', 'Owner menghapus profil', 'OK:1',
    pg_temp.nilai(pg_temp.u(0), format('delete from profiles where id = %L', pg_temp.u(32))));
end $$;

-- ================================================================== G26 inventory hanya melihat pesanan gudang (migrasi 047)
insert into auth.users (id) values (pg_temp.u(34)::uuid);
insert into profiles (id, nama, role, cabang_id) values (pg_temp.u(34)::uuid, 'Sales34', 'sales', pg_temp.cab('TS1'));
insert into customers (id, cabang_id, nama, kategori, sales_id, alamat) values
  (pg_temp.c(50), pg_temp.cab('TS1'), 'Toko G26', 'toko_bangunan', pg_temp.u(34)::uuid, 'Jl. G26'),
  (pg_temp.c(51), pg_temp.cab('TS1'), 'Toko G26 sepi', 'toko_bangunan', pg_temp.u(34)::uuid, 'Jl. G26b'),
  (pg_temp.c(52), pg_temp.cab('TS2'), 'Toko G26 TS2', 'toko_bangunan', pg_temp.u(10)::uuid, 'Jl. G26c');
do $$ declare pd uuid; pa uuid; pt uuid; ps uuid; pp uuid; pk uuid; pb uuid; pn uuid; p2 uuid; g uuid; r uuid;
  nb_owner bigint; begin
  perform pg_temp.set_saldo('CTRUSS', 500);
  nb_owner := (select count(*) from customers);
  pd := pg_temp.psn(50, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'draft', 34);
  pa := pg_temp.psn(50, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'diajukan', 34);
  pt := pg_temp.psn(50, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'ditolak', 34);
  ps := pg_temp.psn(50, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'disetujui', 34);
  pp := pg_temp.psn(50, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'siap', 34);
  pk := pg_temp.psn(50, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'siap', 34);
  g := pg_temp.kirim(4, pk);
  perform pg_temp.ambil_semua(g, 4);
  perform pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g));
  perform pg_temp.terkirim(pg_temp.stop(g, 1));
  pb := pg_temp.psn(50, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'siap', 34);
  pn := pg_temp.psn(50, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'disetujui', 34);
  p2 := pg_temp.psn(52, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'disetujui', 10);
  perform pg_temp.nilai(pg_temp.u(34), format('select ajukan_pembatalan(%L, ''uji'')', pb));
  perform pg_temp.nilai(pg_temp.u(7), format('select putuskan_pembatalan(%L, true)', pb));
  perform pg_temp.nilai(pg_temp.u(34), format('select ajukan_pembatalan(%L, ''uji'')', pn));
  perform pg_temp.nilai(pg_temp.u(7), format('select putuskan_pembatalan(%L, true)', pn));
  perform pg_temp.cek('G26', 'prasyarat: batal sesudah siap punya mutasi stok', 'true|true',
    (select (status = 'dibatalkan')::text from pesanan where id = pb) || '|' ||
    (exists (select 1 from stok_mutasi where pesanan_id = pb))::text);
  perform pg_temp.cek('G26', 'prasyarat: batal sebelum siap tanpa mutasi stok', 'true|false',
    (select (status = 'dibatalkan')::text from pesanan where id = pn) || '|' ||
    (exists (select 1 from stok_mutasi where pesanan_id = pn))::text);
  perform pg_temp.cek('G26', 'terlihat: disetujui, siap, terkirim, batal bermutasi', '4',
    pg_temp.nilai(pg_temp.u(3), format('select count(*)::text from pesanan where id in (%L, %L, %L, %L)', ps, pp, pk, pb)));
  perform pg_temp.cek('G26', 'tak terlihat: draft, diajukan, ditolak, batal tanpa mutasi', '0',
    pg_temp.nilai(pg_temp.u(3), format('select count(*)::text from pesanan where id in (%L, %L, %L, %L)', pd, pa, pt, pn)));
  perform pg_temp.cek('G26', 'pesanan cabang lain tak terlihat', '0',
    pg_temp.nilai(pg_temp.u(3), format('select count(*)::text from pesanan where id = %L', p2)));
  perform pg_temp.cek('G26', 'inventory TS2 tak melihat pesanan TS1', '0',
    pg_temp.nilai(pg_temp.u(5), format('select count(*)::text from pesanan where id in (%L, %L)', ps, pp)));
  perform pg_temp.cek('G26', 'inventory TS2 melihat pesanan TS2', '1',
    pg_temp.nilai(pg_temp.u(5), format('select count(*)::text from pesanan where id = %L', p2)));
  perform pg_temp.cek('G26', 'customer dengan pesanan gudang terbaca', 'Toko G26',
    pg_temp.nilai(pg_temp.u(3), format('select nama from customers where id = %L', pg_temp.c(50))));
  perform pg_temp.cek('G26', 'customer tanpa pesanan gudang tak terbaca', '0',
    pg_temp.nilai(pg_temp.u(3), format('select count(*)::text from customers where id = %L', pg_temp.c(51))));
  perform pg_temp.cek('G26', 'customer cabang lain tak terbaca', '0',
    pg_temp.nilai(pg_temp.u(3), format('select count(*)::text from customers where id = %L', pg_temp.c(52))));
  perform pg_temp.cek('G26', 'pesanan terlihat selalu punya customer terlihat', '0',
    pg_temp.nilai(pg_temp.u(3), 'select count(*)::text from pesanan p left join customers c on c.id = p.customer_id where c.id is null'));
  perform pg_temp.cek('G26', 'item pesanan tak terlihat: 0 baris', '0',
    pg_temp.nilai(pg_temp.u(3), format('select count(*)::text from pesanan_item where pesanan_id in (%L, %L, %L, %L)', pd, pa, pt, pn)));
  perform pg_temp.cek('G26', 'persetujuan pesanan tak terlihat: 0 baris', '0',
    pg_temp.nilai(pg_temp.u(3), format('select count(*)::text from pesanan_persetujuan where pesanan_id in (%L, %L)', pt, pa)));
  perform pg_temp.cek('G26', 'item pesanan terlihat terbaca', '4',
    pg_temp.nilai(pg_temp.u(3), format('select count(*)::text from pesanan_item where pesanan_id in (%L, %L, %L, %L)', ps, pp, pk, pb)));
  -- alur gudang tetap jalan
  perform pg_temp.cek('G26', 'siapkan_item dan konfirmasi_siap', 'OK%', pg_temp.siapkan(ps));
  perform pg_temp.cek('G26', 'buat_pengiriman', 'true', (pg_temp.kirim(4, ps) is not null)::text);
  r := pg_temp.psn(50, jsonb_build_array(pg_temp.item('CTRUSS', 2)), 'siap', 34);
  g := pg_temp.kirim(4, r);
  perform pg_temp.ambil_semua(g, 4);
  perform pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g));
  perform pg_temp.gagal(pg_temp.stop(g, 1));
  perform pg_temp.cek('G26', 'terima_retur oleh inventory', 'OK%', pg_temp.terima_semua(r));
  perform pg_temp.cek('G26', 'pesanan retur tetap terlihat inventory', '1',
    pg_temp.nilai(pg_temp.u(3), format('select count(*)::text from pesanan where id = %L', r)));
  -- peran lain tak berubah
  perform pg_temp.cek('G26', 'Owner melihat semua customer', nb_owner::text || '%',
    pg_temp.nilai(pg_temp.u(0), 'select count(*)::text from customers'));
  perform pg_temp.cek('G26', 'BM melihat seluruh customer cabang', (select count(*)::text from customers where cabang_id = pg_temp.cab('TS1')),
    pg_temp.nilai(pg_temp.u(7), 'select count(*)::text from customers'));
  perform pg_temp.cek('G26', 'BM melihat seluruh pesanan cabang', (select count(*)::text from pesanan where cabang_id = pg_temp.cab('TS1')),
    pg_temp.nilai(pg_temp.u(7), 'select count(*)::text from pesanan'));
  perform pg_temp.cek('G26', 'sales melihat pesanan miliknya', (select count(*)::text from pesanan where sales_id = pg_temp.u(34)::uuid),
    pg_temp.nilai(pg_temp.u(34), 'select count(*)::text from pesanan'));
  perform pg_temp.cek('G26', 'kurir tanpa tujuan tak melihat pesanan', '0',
    pg_temp.nilai(pg_temp.u(19), 'select count(*)::text from pesanan'));
end $$;

-- ================================================================== G27 pesanan diajukan terkunci, batal oleh pemilik (migrasi 048)
insert into customers (id, cabang_id, nama, kategori, sales_id, alamat)
  values (pg_temp.c(53), pg_temp.cab('TS1'), 'Toko G27', 'toko_bangunan', pg_temp.u(34)::uuid, 'Jl. G27');
do $$ declare pd uuid; pa uuid; pa1 uuid; pt uuid; ps uuid; pa2 uuid; sal numeric; dip numeric; it uuid; begin
  pa := pg_temp.psn(53, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'diajukan', 34);
  it := (select id from pesanan_item where pesanan_id = pa limit 1);
  perform pg_temp.cek('G27', 'sales mengubah item pesanan diajukan', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('update pesanan_item set qty = 5 where id = %L', it)));
  perform pg_temp.cek('G27', 'sales menghapus item pesanan diajukan', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('delete from pesanan_item where id = %L', it)));
  perform pg_temp.cek('G27', 'sales mengubah catatan pesanan diajukan', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('update pesanan set catatan = ''x'' where id = %L', pa)));
  perform pg_temp.cek('G27', 'sales mengubah tanggal pesanan diajukan', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('update pesanan set tanggal = current_date + 1 where id = %L', pa)));
  perform pg_temp.cek('G27', 'sales mengganti customer pesanan diajukan', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('update pesanan set customer_id = %L where id = %L', pg_temp.c(1), pa)));
  perform pg_temp.cek('G27', 'simpan_pesanan pada pesanan diajukan', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('select simpan_pesanan(%L, %L, current_date, null, %L::jsonb, false)::text',
      pa, pg_temp.c(53), jsonb_build_array(pg_temp.item('CTRUSS', 3))::text)));
  perform pg_temp.cek('G27', 'sales menarik diajukan ke draft', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('update pesanan set status = ''draft'' where id = %L', pa)));
  perform pg_temp.cek('G27', 'BM mengubah item pesanan diajukan', 'ERR%',
    pg_temp.nilai(pg_temp.u(7), format('update pesanan_item set qty = 5 where id = %L', it)));
  perform pg_temp.cek('G27', 'item pesanan diajukan utuh', '1.00',
    (select qty::text from pesanan_item where id = it));
  pd := pg_temp.psn(53, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'draft', 34);
  perform pg_temp.cek('G27', 'draft tetap bisa diubah', '________-____-____-____-____________',
    pg_temp.nilai(pg_temp.u(34), format('select simpan_pesanan(%L, %L, current_date, ''ubah'', %L::jsonb, false)::text',
      pd, pg_temp.c(53), jsonb_build_array(pg_temp.item('CTRUSS', 2))::text)));
  perform pg_temp.cek('G27', 'draft diajukan lewat simpan_pesanan', '________-____-____-____-____________',
    pg_temp.nilai(pg_temp.u(34), format('select simpan_pesanan(%L, %L, current_date, ''ubah'', %L::jsonb, true)::text',
      pd, pg_temp.c(53), jsonb_build_array(pg_temp.item('CTRUSS', 2))::text)));
  perform pg_temp.cek('G27', 'status draft menjadi diajukan', 'diajukan', (select status::text from pesanan where id = pd));
  -- batalkan_pesanan
  perform pg_temp.cek('G27', 'alasan kosong ditolak', 'ERR%alasan%',
    pg_temp.nilai(pg_temp.u(34), format('select batalkan_pesanan(%L, ''  '')', pa)));
  perform pg_temp.cek('G27', 'sales lain tak membatalkan', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(10), format('select batalkan_pesanan(%L, ''x'')', pa)));
  perform pg_temp.cek('G27', 'supervisor tak membatalkan', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(1), format('select batalkan_pesanan(%L, ''x'')', pa)));
  perform pg_temp.cek('G27', 'BM tak membatalkan lewat fungsi ini', 'ERR%tidak ditemukan%',
    pg_temp.nilai(pg_temp.u(7), format('select batalkan_pesanan(%L, ''x'')', pa)));
  perform pg_temp.cek('G27', 'anon tak boleh memanggil', 'false', has_function_privilege('anon', 'public.batalkan_pesanan(uuid, text)', 'execute')::text);
  perform pg_temp.cek('G27', 'draft tak bisa dibatalkan', 'ERR%diajukan%',
    (select pg_temp.nilai(pg_temp.u(34), format('select batalkan_pesanan(%L, ''x'')',
       pg_temp.psn(53, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'draft', 34)))));
  ps := pg_temp.psn(53, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'disetujui', 34);
  perform pg_temp.cek('G27', 'disetujui tak bisa dibatalkan di sini', 'ERR%diajukan%',
    pg_temp.nilai(pg_temp.u(34), format('select batalkan_pesanan(%L, ''x'')', ps)));
  pt := pg_temp.psn(53, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'ditolak', 34);
  perform pg_temp.cek('G27', 'ditolak tak bisa dibatalkan', 'ERR%diajukan%',
    pg_temp.nilai(pg_temp.u(34), format('select batalkan_pesanan(%L, ''x'')', pt)));
  sal := (select coalesce(sum(omzet), 0) from penjualan where customer_id = pg_temp.c(53));
  dip := (select coalesce(sum(dipesan), 0) from stok_cabang(pg_temp.cab('TS1')) f join produk pr on pr.id = f.produk_id where pr.kode = 'CTRUSS');
  perform pg_temp.cek('G27', 'pemilik membatalkan pesanan tahap 0', 'OK%',
    pg_temp.nilai(pg_temp.u(34), format('select batalkan_pesanan(%L, ''Customer berubah pikiran'')', pa)));
  perform pg_temp.cek('G27', 'status dibatalkan', 'dibatalkan', (select status::text from pesanan where id = pa));
  perform pg_temp.cek('G27', 'satu baris pembatalan beralasan', '1|disetujui|Customer berubah pikiran',
    (select count(*)::text || '|' || min(status) || '|' || min(alasan) from pesanan_pembatalan where pesanan_id = pa));
  perform pg_temp.cek('G27', 'sesudah batal: setujui_pesanan ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(7), format('select setujui_pesanan(%L, true)', pa)));
  perform pg_temp.cek('G27', 'sesudah batal: tak bisa diubah (RLS: 0 baris)', 'OK:0',
    pg_temp.nilai(pg_temp.u(34), format('update pesanan set catatan = ''x'' where id = %L', pa)));
  perform pg_temp.cek('G27', 'sesudah batal: batal ulang ditolak', 'ERR%diajukan%',
    pg_temp.nilai(pg_temp.u(34), format('select batalkan_pesanan(%L, ''x'')', pa)));
  perform pg_temp.cek('G27', 'omzet dan dipesan tak berubah', 'true',
    ((select coalesce(sum(omzet), 0) from penjualan where customer_id = pg_temp.c(53)) = sal
     and (select coalesce(sum(dipesan), 0) from stok_cabang(pg_temp.cab('TS1')) f join produk pr on pr.id = f.produk_id where pr.kode = 'CTRUSS') = dip)::text);
  -- tahap 1 (BM sudah menyetujui)
  pa1 := pg_temp.psn(53, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'diajukan', 34);
  perform pg_temp.nilai(pg_temp.u(7), format('select setujui_pesanan(%L, true)', pa1));
  perform pg_temp.cek('G27', 'prasyarat: tahap 1 masih diajukan', '1|diajukan',
    (select tahap_setuju::text || '|' || status::text from pesanan where id = pa1));
  perform pg_temp.cek('G27', 'item tahap 1 tak bisa diubah', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('update pesanan_item set qty = 9 where pesanan_id = %L', pa1)));
  perform pg_temp.cek('G27', 'K-013: pemilik tak membatalkan pesanan tahap 1', 'ERR%menunggu BM%',
    pg_temp.nilai(pg_temp.u(34), format('select batalkan_pesanan(%L, ''Batal'')', pa1)));
  perform pg_temp.cek('G27', 'tahap 1 tetap diajukan', 'diajukan', (select status::text from pesanan where id = pa1));
  -- alur resmi tetap jalan
  pa2 := pg_temp.psn(53, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'siap', 34);
  perform pg_temp.cek('G27', 'persetujuan 3 tingkat sampai siap tetap jalan', 'siap_angkut',
    (select case when siap_at is not null then 'siap_angkut' else status::text end from pesanan where id = pa2));
  perform pg_temp.cek('G27', 'ajukan_pembatalan pesanan disetujui tetap jalan', 'OK%',
    pg_temp.nilai(pg_temp.u(34), format('select ajukan_pembatalan(%L, ''Batal resmi'')', pa2)));
  perform pg_temp.cek('G27', 'putuskan_pembatalan tetap jalan', 'OK%',
    pg_temp.nilai(pg_temp.u(7), format('select putuskan_pembatalan(%L, true)', pa2)));
  perform pg_temp.cek('G27', 'pesanan siap menjadi dibatalkan lewat jalur resmi', 'dibatalkan',
    (select status::text from pesanan where id = pa2));
end $$;

-- ================================================================== G28 provinsi cabang (migrasi 049)
do $$ begin
  perform pg_temp.cek('G28', 'kolom provinsi ada', '1',
    (select count(*)::text from information_schema.columns where table_name = 'cabang' and column_name = 'provinsi' and table_schema = 'public'));
  perform pg_temp.cek('G28', 'cabang uji tanpa customer berprovinsi tetap null', '0',
    (select count(provinsi)::text from cabang where kode in ('TS1', 'TS2')));
  perform pg_temp.cek('G28', 'provinsi kosong ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(0), format('update cabang set provinsi = ''  '' where id = %L', pg_temp.cab('TS1'))));
  perform pg_temp.cek('G28', 'Owner mengubah provinsi', 'OK:1',
    pg_temp.nilai(pg_temp.u(0), format('update cabang set provinsi = ''Jawa Timur'' where id = %L', pg_temp.cab('TS1'))));
  perform pg_temp.cek('G28', 'provinsi tersimpan', 'Jawa Timur', (select provinsi from cabang where id = pg_temp.cab('TS1')));
  perform pg_temp.cek('G28', 'BM tak mengubah provinsi', 'OK:0',
    pg_temp.nilai(pg_temp.u(7), format('update cabang set provinsi = ''Bali'' where id = %L', pg_temp.cab('TS1'))));
  perform pg_temp.cek('G28', 'HR tak mengubah provinsi', 'OK:0',
    pg_temp.nilai(pg_temp.u(14), format('update cabang set provinsi = ''Bali'' where id = %L', pg_temp.cab('TS1'))));
  perform pg_temp.cek('G28', 'RM tak mengubah provinsi', 'OK:0',
    pg_temp.nilai(pg_temp.u(13), format('update cabang set provinsi = ''Bali'' where id = %L', pg_temp.cab('TS1'))));
  perform pg_temp.cek('G28', 'provinsi tak berubah oleh yang tak berhak', 'Jawa Timur', (select provinsi from cabang where id = pg_temp.cab('TS1')));
  perform pg_temp.cek('G28', 'sales membaca cabangnya beserta provinsi', 'Jawa Timur',
    pg_temp.nilai(pg_temp.u(34), format('select provinsi from cabang where id = %L', pg_temp.cab('TS1'))));
  perform pg_temp.cek('G28', 'tiap cabang berprovinsi = nilai unik customernya (atau null bila campur)', '0',
    (select count(*)::text from cabang c
      where c.kode not in ('TS1', 'TS2')
        and c.provinsi is distinct from (select min(trim(x.provinsi)) from customers x
              where x.cabang_id = c.id and x.provinsi is not null and length(trim(x.provinsi)) > 0
              having count(distinct lower(trim(x.provinsi))) = 1)));
end $$;

-- ================================================================== G29 pemutus cuti Inventory dan Kurir (A-017, tanpa migrasi)
do $$ declare hi date := (now() at time zone 'Asia/Jakarta')::date; sen date; ri uuid; rk uuid; ri2 uuid; begin
  sen := hi + ((8 - extract(dow from hi)::int) % 7 + case when extract(dow from hi)::int = 1 then 7 else 0 end);
  perform pg_temp.nilai(pg_temp.u(3), format('select ajukan_cuti(%L, %L, %L, %L)', 'cuti', sen, sen, 'Keperluan'));
  perform pg_temp.nilai(pg_temp.u(4), format('select ajukan_cuti(%L, %L, %L, %L)', 'cuti', sen + 7, sen + 7, 'Keperluan'));
  perform pg_temp.nilai(pg_temp.u(5), format('select ajukan_cuti(%L, %L, %L, %L)', 'cuti', sen + 14, sen + 14, 'Keperluan'));
  ri := (select id from pengajuan_cuti where profile_id = pg_temp.u(3)::uuid);
  rk := (select id from pengajuan_cuti where profile_id = pg_temp.u(4)::uuid);
  ri2 := (select id from pengajuan_cuti where profile_id = pg_temp.u(5)::uuid);
  perform pg_temp.cek('G29', 'prasyarat: tiga pengajuan tercatat', 'true', (ri is not null and rk is not null and ri2 is not null)::text);
  perform pg_temp.cek('G29', 'Inventory tak memutus cutinya sendiri', 'ERR%',
    pg_temp.nilai(pg_temp.u(3), format('select putuskan_cuti(%L, true)', ri)));
  perform pg_temp.cek('G29', 'Kurir tak memutus cutinya sendiri', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('select putuskan_cuti(%L, true)', rk)));
  perform pg_temp.cek('G29', 'supervisor bukan atasan Inventory tak memutus', 'ERR%',
    pg_temp.nilai(pg_temp.u(1), format('select putuskan_cuti(%L, true)', ri)));
  perform pg_temp.cek('G29', 'BM cabang lain tak memutus cuti Inventory TS1', 'ERR%',
    pg_temp.nilai(pg_temp.u(11), format('select putuskan_cuti(%L, true)', ri)));
  perform pg_temp.cek('G29', 'BM TS1 tak memutus cuti Inventory TS2', 'ERR%',
    pg_temp.nilai(pg_temp.u(7), format('select putuskan_cuti(%L, true)', ri2)));
  perform pg_temp.cek('G29', 'BM memutus cuti Inventory cabangnya', 'OK%',
    pg_temp.nilai(pg_temp.u(7), format('select putuskan_cuti(%L, true)', ri)));
  perform pg_temp.cek('G29', 'BM memutus cuti Kurir cabangnya', 'OK%',
    pg_temp.nilai(pg_temp.u(7), format('select putuskan_cuti(%L, true)', rk)));
  perform pg_temp.cek('G29', 'keduanya disetujui', '2',
    (select count(*)::text from pengajuan_cuti where id in (ri, rk) and status = 'disetujui'));
end $$;

-- ================================================================== G30 tes tambahan scenario-tester
insert into customers (id, cabang_id, nama, kategori, sales_id, alamat)
  values (pg_temp.c(90), pg_temp.cab('TS2'), 'Toko B90', 'toko_bangunan', pg_temp.u(10)::uuid, 'Jl. B90'),
         (pg_temp.c(91), pg_temp.cab('TS1'), 'Toko G30', 'toko_bangunan', pg_temp.u(34)::uuid, 'Jl. G30');
do $$ declare pd uuid; pa uuid; pb uuid; pe uuid; pn uuid; pt uuid; v text; begin
  pd := pg_temp.psn(91, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'draft', 34);
  pa := pg_temp.psn(91, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'diajukan', 34);
  -- A. pindah customer lintas cabang pada draft
  perform pg_temp.cek('G30', 'A sales memindah customer draft ke cabang lain', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('update pesanan set customer_id = %L where id = %L', pg_temp.c(90), pd)));
  perform pg_temp.cek('G30', 'A2 cabang pesanan draft tetap TS1', 'true',
    (select (cabang_id = pg_temp.cab('TS1'))::text from pesanan where id = pd));
  -- B. insert pesanan ke customer cabang lain
  perform pg_temp.cek('G30', 'B sales insert pesanan ke customer cabang lain', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('insert into pesanan (customer_id, sales_id, status) values (%L, %L, ''draft'')', pg_temp.c(90), pg_temp.u(34))));
  -- C. draft kosong diajukan lewat update langsung
  pe := pg_temp.nilai(pg_temp.u(34), format('insert into pesanan (customer_id, sales_id, status) values (%L, %L, ''draft'') returning id::text', pg_temp.c(91), pg_temp.u(34)))::uuid;
  perform pg_temp.cek('G30', 'C draft tanpa item diajukan langsung', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('update pesanan set status = ''diajukan'' where id = %L', pe)));
  -- D. insert item ke pesanan diajukan
  perform pg_temp.cek('G30', 'D insert item ke pesanan diajukan', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('insert into pesanan_item (pesanan_id, produk_id, qty, harga) select %L, id, 1, 1 from produk limit 1', pa)));
  -- E. qty negatif / nol di draft
  perform pg_temp.cek('G30', 'E item qty negatif di draft', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('insert into pesanan_item (pesanan_id, produk_id, qty, harga) select %L, id, -3, 100 from produk limit 1', pd)));
  perform pg_temp.cek('G30', 'E2 item qty nol di draft', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('insert into pesanan_item (pesanan_id, produk_id, qty, harga) select %L, id, 0, 100 from produk limit 1', pd)));
  -- F. inventory membaca customer / data turunan dari pesanan yang belum disetujui
  perform pg_temp.cek('G30', 'F inventory tak baca customer hanya berpesanan diajukan', '0',
    pg_temp.nilai(pg_temp.u(3), format('select count(*)::text from customers where id = %L', pg_temp.c(91))));
  perform pg_temp.cek('G30', 'F2 inventory customers_peta tanpa customer itu', '0',
    pg_temp.nilai(pg_temp.u(3), format('select count(*)::text from customers_peta where id = %L', pg_temp.c(91))));
  perform pg_temp.cek('G30', 'F3 inventory customer_perlu_kunjungan tanpa customer itu', '0',
    pg_temp.nilai(pg_temp.u(3), format('select count(*)::text from customer_perlu_kunjungan() where customer_id = %L', pg_temp.c(91))));
  perform pg_temp.cek('G30', 'F4 inventory baca persetujuan pesanan diajukan', '0',
    pg_temp.nilai(pg_temp.u(3), format('select count(*)::text from pesanan_persetujuan where pesanan_id = %L', pa)));
  perform pg_temp.cek('G30', 'F5 inventory baca penjualan customer tak terlihat', '0',
    pg_temp.nilai(pg_temp.u(3), format('select count(*)::text from penjualan where customer_id = %L', pg_temp.c(91))));
  perform pg_temp.cek('G30', 'F6 inventory baca kunjungan', '0',
    pg_temp.nilai(pg_temp.u(3), 'select count(*)::text from kunjungan'));
  perform pg_temp.cek('G30', 'F7 inventory baca pesanan_pembatalan pesanan tak terlihat', '0',
    pg_temp.nilai(pg_temp.u(3), format('select count(*)::text from pesanan_pembatalan where pesanan_id = %L', pa)));
  perform pg_temp.cek('G30', 'F8 inventory ubah customer', '%0%',
    pg_temp.nilai(pg_temp.u(3), format('update customers set nama = ''x'' where cabang_id = %L returning id::text', pg_temp.cab('TS1'))));
  perform pg_temp.cek('G30', 'F9 inventory insert customer', 'ERR%',
    pg_temp.nilai(pg_temp.u(3), format('insert into customers (cabang_id, nama, kategori) values (%L, ''z'', ''toko_bangunan'')', pg_temp.cab('TS1'))));
  perform pg_temp.cek('G30', 'F10 inventory cabang lain tak lihat customer TS1', '0',
    pg_temp.nilai(pg_temp.u(5), format('select count(*)::text from customers where cabang_id = %L', pg_temp.cab('TS1'))));
  -- G. batalkan_pesanan salah pakai
  perform pg_temp.cek('G30', 'G inventory membatalkan pesanan diajukan', 'ERR%',
    pg_temp.nilai(pg_temp.u(3), format('select batalkan_pesanan(%L, ''x'')', pa)));
  perform pg_temp.cek('G30', 'G2 BM cabang lain membatalkan', 'ERR%',
    pg_temp.nilai(pg_temp.u(11), format('select batalkan_pesanan(%L, ''x'')', pa)));
  perform pg_temp.cek('G30', 'G3 uid asing membatalkan', 'ERR%',
    pg_temp.nilai('00000000-0000-0000-0000-00000000dead', format('select batalkan_pesanan(%L, ''x'')', pa)));
  perform pg_temp.cek('G30', 'G4 ajukan_pembatalan pada pesanan diajukan', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('select ajukan_pembatalan(%L, ''x'')', pa)));
  perform pg_temp.cek('G30', 'G5 alasan null', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('select batalkan_pesanan(%L, null)', pa)));
  -- H. K-013: setelah BM setuju (tahap 1) pemilik tidak boleh membatalkan
  pt := pg_temp.psn(91, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'diajukan', 34);
  perform pg_temp.nilai(pg_temp.u(7), format('select setujui_pesanan(%L, true)', pt));
  perform pg_temp.cek('G30', 'H tahap_setuju 1 (K-013: tidak tersedia)', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('select batalkan_pesanan(%L, ''x'')', pt)));
  -- I. sales nonaktif
  pn := pg_temp.psn(91, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'diajukan', 34);
  update profiles set aktif = false where id = pg_temp.u(34)::uuid;
  perform pg_temp.cek('G30', 'I sales nonaktif membatalkan', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('select batalkan_pesanan(%L, ''x'')', pn)));
  update profiles set aktif = true where id = pg_temp.u(34)::uuid;
  -- J. batal dua kali, lalu tindakan lanjutan
  perform pg_temp.cek('G30', 'J batal pertama', 'OK%',
    pg_temp.nilai(pg_temp.u(34), format('select batalkan_pesanan(%L, ''salah'')', pn)));
  perform pg_temp.cek('G30', 'J2 batal kedua', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('select batalkan_pesanan(%L, ''lagi'')', pn)));
  perform pg_temp.cek('G30', 'J3 satu baris pembatalan', '1',
    (select count(*)::text from pesanan_pembatalan where pesanan_id = pn));
  perform pg_temp.cek('G30', 'J4 BM setujui pesanan dibatalkan', 'ERR%',
    pg_temp.nilai(pg_temp.u(7), format('select setujui_pesanan(%L, true)', pn)));
  perform pg_temp.cek('G30', 'J5 pesanan dibatalkan tak dapat dihidupkan', 'ERR%',
    pg_temp.nilai(pg_temp.u(0), format('update pesanan set status = ''diajukan'' where id = %L', pn)));
  perform pg_temp.cek('G30', 'J6 hapus baris pembatalan oleh sales', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('delete from pesanan_pembatalan where pesanan_id = %L', pn)));
  perform pg_temp.cek('G30', 'J7 sales menulis pesanan_pembatalan langsung', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('insert into pesanan_pembatalan (pesanan_id, diajukan_oleh, alasan, status) values (%L, %L, ''x'', ''disetujui'')', pa, pg_temp.u(34))));
end $$;


-- ================================================================== G31 validasi draft (migrasi 050)
do $$ declare pe uuid; pd uuid; begin
  perform pg_temp.cek('G31', 'insert pesanan langsung berstatus diajukan', 'ERR%draft%',
    pg_temp.nilai(pg_temp.u(34), format('insert into pesanan (customer_id, sales_id, status) values (%L, %L, ''diajukan'')', pg_temp.c(91), pg_temp.u(34))));
  perform pg_temp.cek('G31', 'simpan_pesanan tanpa item ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('select simpan_pesanan(null, %L, current_date, null, ''[]''::jsonb, true)::text', pg_temp.c(91))));
  pd := pg_temp.psn(91, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'draft', 34);
  perform pg_temp.cek('G31', 'draft berisi item tetap bisa diajukan', 'OK%',
    pg_temp.nilai(pg_temp.u(34), format('update pesanan set status = ''diajukan'' where id = %L', pd)));
end $$;

-- ================================================================== G32 kebijakan per cabang (migrasi 052)
do $$ declare a uuid := pg_temp.cab('TS1'); b uuid := pg_temp.cab('TS2'); u int; r text; begin
  perform pg_temp.cek('G32', 'BM cabang sendiri mengatur batas materai', 'OK%',
    pg_temp.nilai(pg_temp.u(7), format('select atur_kebijakan_cabang(%L, ''batas_materai_rupiah'', 5000000)', a)));
  perform pg_temp.cek('G32', 'satu baris log untuk perubahan itu', '1|5000000',
    (select count(*) || '|' || max(nilai_baru) from kebijakan_log where cabang_id = a and kode = 'batas_materai_rupiah'));
  perform pg_temp.cek('G32', 'BM cabang lain ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(11), format('select atur_kebijakan_cabang(%L, ''batas_materai_rupiah'', 6000000)', a)));
  foreach u in array array[1, 3, 4, 9, 13, 14, 16] loop
    perform pg_temp.cek('G32', 'peran u' || u || ' ditolak', 'ERR%',
      pg_temp.nilai(pg_temp.u(u), format('select atur_kebijakan_cabang(%L, ''batas_materai_rupiah'', 6000000)', a)));
  end loop;
  perform pg_temp.cek('G32', 'Owner mengatur cabang lain', 'OK%',
    pg_temp.nilai(pg_temp.u(0), format('select atur_kebijakan_cabang(%L, ''ttd_layar_aktif'', 0)', b)));
  r := pg_temp.nilai(pg_temp.u(0), 'select atur_kebijakan(''batas_materai_rupiah'', 30000000)');
  perform pg_temp.cek('G32', 'Owner mengatur bawaan, tercatat di log global', 'OK|1',
    r || '|' ||
    (select count(*) from kebijakan_log where cabang_id is null and kode = 'batas_materai_rupiah' and nilai_lama = 20000000 and nilai_baru = 30000000));
  perform pg_temp.cek('G32', 'nilai di atas maksimum ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(0), format('select atur_kebijakan_cabang(%L, ''batas_materai_rupiah'', 2000000001)', a)));
  perform pg_temp.cek('G32', 'nilai di bawah minimum ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(0), format('select atur_kebijakan_cabang(%L, ''ttd_layar_aktif'', -1)', a)));
  perform pg_temp.cek('G32', 'kode bukan per_cabang ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(0), format('select atur_kebijakan_cabang(%L, ''kurir_customer_hari'', 2)', a)));
  perform pg_temp.cek('G32', 'kode tak dikenal ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(0), format('select atur_kebijakan_cabang(%L, ''tidak_ada'', 1)', a)));
  r := pg_temp.nilai(pg_temp.u(7), format('select atur_kebijakan_cabang(%L, ''batas_materai_rupiah'', 30000000)', a));
  perform pg_temp.cek('G32', 'nilai sama dengan bawaan: baris pengecualian hilang', 'OK|0',
    r || '|' ||
    (select count(*)::text from kebijakan_cabang where cabang_id = a and kode = 'batas_materai_rupiah'));
  r := pg_temp.nilai(pg_temp.u(7), format('select atur_kebijakan_cabang(%L, ''batas_materai_rupiah'', 7000000)', a));
  perform pg_temp.cek('G32', 'pengecualian dibuat', 'OK|7000000',
    r || '|' ||
    (select nilai::text from kebijakan_cabang where cabang_id = a and kode = 'batas_materai_rupiah'));
  r := pg_temp.nilai(pg_temp.u(7), format('select atur_kebijakan_cabang(%L, ''batas_materai_rupiah'', null)', a));
  perform pg_temp.cek('G32', 'null menghapus baris, log nilai_baru kosong', 'OK|0|1',
    r || '|' ||
    (select count(*)::text from kebijakan_cabang where cabang_id = a and kode = 'batas_materai_rupiah') || '|' ||
    (select count(*)::text from kebijakan_log where cabang_id = a and kode = 'batas_materai_rupiah' and nilai_baru is null));
  perform pg_temp.cek('G32', 'insert langsung kebijakan_cabang ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(7), format('insert into kebijakan_cabang (cabang_id, kode, nilai) values (%L, ''ttd_layar_aktif'', 0)', a)));
  perform pg_temp.cek('G32', 'update langsung kebijakan_cabang ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(0), 'update kebijakan_cabang set nilai = 1'));
  perform pg_temp.cek('G32', 'delete langsung kebijakan_cabang ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(0), 'delete from kebijakan_cabang'));
  perform pg_temp.cek('G32', 'insert langsung kebijakan_log ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(0), format('insert into kebijakan_log (kode, oleh) values (''ttd_layar_aktif'', %L)', pg_temp.u(0))));
  perform pg_temp.cek('G32', 'update atau delete kebijakan_log ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(0), 'delete from kebijakan_log'));
  perform pg_temp.cek('G32', 'BM membaca log cabang lain: 0 baris', '0',
    pg_temp.nilai(pg_temp.u(11), format('select count(*)::text from kebijakan_log where cabang_id = %L', a)));
  perform pg_temp.cek('G32', 'BM membaca log cabangnya sendiri', 'true',
    pg_temp.nilai(pg_temp.u(7), format('select (count(*) > 0)::text from kebijakan_log where cabang_id = %L', a)));
  perform pg_temp.cek('G32', 'kurir tidak membaca log', '0',
    pg_temp.nilai(pg_temp.u(4), 'select count(*)::text from kebijakan_log'));
  perform pg_temp.cek('G32', 'semua yang login membaca kebijakan_cabang', 'true',
    pg_temp.nilai(pg_temp.u(4), 'select (count(*) > 0)::text from kebijakan_cabang'));
end $$;

-- ================================================================== G33 aturan terima dan kunci (migrasi 053)
insert into customers (id, cabang_id, nama, kategori, sales_id, alamat)
  values (pg_temp.c(95), pg_temp.cab('TS1'), 'Toko G33', 'toko_bangunan', pg_temp.u(34)::uuid, 'Jl. G33');
do $$ declare a uuid := pg_temp.cab('TS1'); p uuid; pd uuid; pn uuid; u int; r text; begin
  -- rumus murni: bawaan global dipulihkan dulu (G32 mengubahnya)
  delete from kebijakan_cabang;
  update kebijakan set nilai = 20000000 where kode = 'batas_materai_rupiah';
  perform pg_temp.cek('G33', 'di bawah batas, layar aktif: bebas', 'bebas', private.aturan_terima_hitung(a, 19999999));
  perform pg_temp.cek('G33', 'tepat di batas: bebas', 'bebas', private.aturan_terima_hitung(a, 20000000));
  perform pg_temp.cek('G33', 'di atas batas: basah_materai', 'basah_materai', private.aturan_terima_hitung(a, 20000001));
  perform pg_temp.cek('G33', 'total 0: bebas', 'bebas', private.aturan_terima_hitung(a, 0));
  insert into kebijakan_cabang (cabang_id, kode, nilai) values (a, 'ttd_layar_aktif', 0);
  perform pg_temp.cek('G33', 'layar mati, di bawah batas: basah', 'basah', private.aturan_terima_hitung(a, 1000));
  perform pg_temp.cek('G33', 'layar mati, di atas batas: basah_materai', 'basah_materai', private.aturan_terima_hitung(a, 20000001));
  perform pg_temp.cek('G33', 'cabang lain tidak ikut pengecualian', 'bebas', private.aturan_terima_hitung(pg_temp.cab('TS2'), 1000));
  delete from kebijakan_cabang;

  -- kunci saat siap angkut
  perform pg_temp.set_saldo('CTRUSS', 100);
  p := pg_temp.psn(95, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'disetujui', 34);
  perform pg_temp.cek('G33', 'sebelum siap: kolom kosong, aturan_ttd pratinjau', 'null|true',
    coalesce((select aturan_terima from pesanan where id = p), 'null') || '|' ||
    (select (metode = array['layar', 'basah'] and not materai)::text from aturan_ttd(p)));
  perform pg_temp.siapkan(p);
  perform pg_temp.cek('G33', 'konfirmasi_siap mengisi kolom', 'bebas', (select aturan_terima from pesanan where id = p));
  perform pg_temp.cek('G33', 'BM menurunkan batas ke 0', 'OK',
    pg_temp.nilai(pg_temp.u(7), format('select atur_kebijakan_cabang(%L, ''batas_materai_rupiah'', 0)', a)));
  perform pg_temp.cek('G33', 'kolom tidak berubah setelah batas turun', 'bebas', (select aturan_terima from pesanan where id = p));
  perform pg_temp.cek('G33', 'aturan_ttd mengikuti kolom terkunci', 'true',
    (select (metode = array['layar', 'basah'] and not materai)::text from aturan_ttd(p)));

  pn := pg_temp.psn(95, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'siap', 34);
  perform pg_temp.cek('G33', 'pesanan siap sesudah batas 0: basah_materai', 'basah_materai',
    (select aturan_terima from pesanan where id = pn));
  perform pg_temp.cek('G33', 'aturan_ttd basah_materai: {basah}, materai', 'true',
    (select (metode = array['basah'] and materai)::text from aturan_ttd(pn)));

  -- hak lihat aturan_ttd
  perform pg_temp.kirim(4, pn);
  foreach u in array array[0, 7, 3, 4, 34] loop
    perform pg_temp.cek('G33', 'aturan_ttd terbaca oleh u' || u, '1',
      pg_temp.nilai(pg_temp.u(u), format('select count(*)::text from aturan_ttd(%L)', pn)));
  end loop;
  foreach u in array array[9, 8, 5, 10] loop
    perform pg_temp.cek('G33', 'aturan_ttd tak terbaca oleh u' || u, '0 baris',
      pg_temp.nilai(pg_temp.u(u), format('select metode::text from aturan_ttd(%L)', pn)));
  end loop;

  -- kunci tidak bisa ditulis klien
  pd := pg_temp.psn(95, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'draft', 34);
  perform pg_temp.cek('G33', 'sales menulis aturan_terima pada draft', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('update pesanan set aturan_terima = ''bebas'' where id = %L', pd)));
  -- sales dan inventory: tak ada baris yang boleh diubah (0 baris); BM dan Owner: ditolak trigger
  foreach u in array array[34, 3] loop
    perform pg_temp.cek('G33', 'u' || u || ' menulis aturan_terima pada pesanan siap: 0 baris', 'OK:0',
      pg_temp.nilai(pg_temp.u(u), format('update pesanan set aturan_terima = ''bebas'' where id = %L', p)));
  end loop;
  foreach u in array array[7, 0] loop
    perform pg_temp.cek('G33', 'u' || u || ' menulis aturan_terima pada pesanan siap', 'ERR%',
      pg_temp.nilai(pg_temp.u(u), format('update pesanan set aturan_terima = ''bebas'' where id = %L', p)));
  end loop;
  perform pg_temp.cek('G33', 'insert pesanan dengan aturan_terima ditolak', 'ERR%Aturan terima%',
    pg_temp.nilai(pg_temp.u(34), format('insert into pesanan (customer_id, sales_id, status, aturan_terima) values (%L, %L, ''draft'', ''basah'')', pg_temp.c(95), pg_temp.u(34))));
  perform pg_temp.cek('G33', 'nilai di luar daftar ditolak', 'ERR%',
    pg_temp.nilai(pg_temp.u(34), format('insert into pesanan (customer_id, sales_id, status, aturan_terima) values (%L, %L, ''draft'', ''lain'')', pg_temp.c(95), pg_temp.u(34))));

  -- batal siap lalu siap lagi: kunci pertama dipertahankan walau batas sudah 0
  r := pg_temp.nilai(pg_temp.u(3), format('select batalkan_siap(%L, ''uji ulang'')', p));
  perform pg_temp.cek('G33', 'batalkan_siap mengosongkan siap_at', 'OK|true',
    r || '|' ||
    (select (siap_at is null)::text from pesanan where id = p));
  perform pg_temp.siapkan(p);
  perform pg_temp.cek('G33', 'siap lagi: kunci tetap bebas', 'bebas', (select aturan_terima from pesanan where id = p));

  -- isi awal (pernyataan yang sama dengan migrasi 053)
  perform set_config('app.alur_sistem', '1', true);
  update pesanan set aturan_terima = null where id = p;
  update pesanan set aturan_terima = private.aturan_terima_hitung(cabang_id, total)
   where status = 'disetujui' and siap_at is not null and terkirim_at is null and aturan_terima is null;
  perform set_config('app.alur_sistem', '', true);
  perform pg_temp.cek('G33', 'isi awal: pesanan siap belum terkirim terisi (batas 0, total > 0)', 'basah_materai',
    (select aturan_terima from pesanan where id = p));
  perform pg_temp.cek('G33', 'isi awal: pesanan belum siap tetap kosong', 'null',
    coalesce((select aturan_terima from pesanan where id = pd), 'null'));
end $$;

-- ================================================================== G34 bukti terima dan penutupan (migrasi 054)
insert into customers (id, cabang_id, nama, kategori, sales_id, alamat) values
  (pg_temp.c(96), pg_temp.cab('TS1'), 'Toko G34', 'toko_bangunan', pg_temp.u(34)::uuid, 'Jl. G34'),
  (pg_temp.c(97), pg_temp.cab('TS1'), 'Toko G34b', 'toko_bangunan', pg_temp.u(34)::uuid, 'Jl. G34b');
create temp table g34_stop (urut int primary key, id uuid not null);
do $$ declare
  a uuid := pg_temp.cab('TS1'); p1 uuid; p2 uuid; p3 uuid; p4 uuid; p5 uuid; p6 uuid; p7 uuid;
  g1 uuid; g2 uuid; g3 uuid; s1 uuid; s2 uuid; s3 uuid; s4 uuid; s5 uuid; r text; jalur text;
begin
  -- kebijakan bawaan dipulihkan (G32 dan G33 mengubahnya)
  delete from kebijakan_cabang;
  update kebijakan set nilai = 20000000 where kode = 'batas_materai_rupiah';
  update kebijakan set nilai = 1 where kode = 'ttd_layar_aktif';
  perform pg_temp.set_saldo('CTRUSS', 200);

  p1 := pg_temp.psn(96, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'siap', 34);
  insert into kebijakan_cabang (cabang_id, kode, nilai) values (a, 'batas_materai_rupiah', 0);
  p2 := pg_temp.psn(96, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'siap', 34);
  delete from kebijakan_cabang;
  p3 := pg_temp.psn(96, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'siap', 34);
  p4 := pg_temp.psn(96, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'siap', 34);
  p5 := pg_temp.psn(96, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'siap', 34);
  p6 := pg_temp.psn(96, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'siap', 34);
  p7 := pg_temp.psn(97, jsonb_build_array(pg_temp.item('CTRUSS', 1)), 'siap', 34);
  perform pg_temp.cek('G34', 'aturan terkunci: bebas / basah_materai', 'bebas/basah_materai/bebas',
    (select (select aturan_terima from pesanan where id = p1) || '/' || (select aturan_terima from pesanan where id = p2)
            || '/' || (select aturan_terima from pesanan where id = p3)));

  g1 := pg_temp.kirim(4, p1, p2, p3, p4, p5);
  perform pg_temp.ambil_semua(g1, 4);
  perform pg_temp.nilai(pg_temp.u(4), format('select berangkat_pengiriman(%L)', g1));
  update pengiriman set berangkat_at = now() - interval '2 hours' where id = g1;
  g2 := pg_temp.kirim(4, p6);          -- belum berangkat
  g3 := pg_temp.kirim(8, p7);          -- satu tujuan, kurir lain
  perform pg_temp.ambil_semua(g3, 8);
  perform pg_temp.nilai(pg_temp.u(8), format('select berangkat_pengiriman(%L)', g3));
  s1 := pg_temp.stop(g1, 1); s2 := pg_temp.stop(g1, 2); s3 := pg_temp.stop(g1, 3);
  s4 := pg_temp.stop(g1, 4); s5 := pg_temp.stop(g1, 5);
  insert into g34_stop values (1, s1), (2, s2), (3, s3), (4, s4), (5, s5);

  -- 1. selesaikan_stop(true) langsung tanpa bukti, termasuk jalur trigger
  perform pg_temp.cek('G34', 'selesaikan_stop(true) tanpa bukti ditolak', 'ERR%butuh bukti terima%',
    pg_temp.nilai(pg_temp.u(4), format('select selesaikan_stop(%L, true)', s1)));
  begin
    update pengiriman_stop set status = 'terkirim' where id = s1;
    r := 'OK';
  exception when others then r := 'ERR: ' || sqlerrm; end;
  perform pg_temp.cek('G34', 'update status Terkirim langsung (superuser) tanpa bukti ditolak', 'ERR%butuh bukti terima%', r);
  begin
    perform set_config('app.alur_sistem', '1', true);
    update pesanan set aturan_terima = null where id = p4;
    perform set_config('app.alur_sistem', '', true);
    update pengiriman_stop set status = 'terkirim' where id = s4;
    r := 'OK';
  exception when others then r := 'ERR: ' || sqlerrm; end;
  perform set_config('app.alur_sistem', '', true);
  perform pg_temp.cek('G34', 'aturan_terima kosong: Terkirim ditolak (tanpa celah)', 'ERR%belum terkunci%', r);
  perform pg_temp.cek('G34', 'aturan_terima tetap terisi setelah percobaan gagal', 'bebas',
    (select aturan_terima from pesanan where id = p4));
  perform pg_temp.cek('G34', 'stop tetap menunggu', 'menunggu', (select status::text from pengiriman_stop where id = s1));

  -- 2. basah_materai: layar ditolak, basah dengan foto yang ada diterima
  perform pg_temp.cek('G34', 'basah_materai dengan layar ditolak', 'ERR%basah di atas materai%',
    pg_temp.terkirim(s2, 'layar'));
  perform pg_temp.cek('G34', 'basah_materai dengan foto: OK', 'OK',
    pg_temp.terkirim(s2, 'basah'));
  perform pg_temp.cek('G34', 'stop terkirim, terkirim_at terisi, omzet tercatat', 'terkirim|true|true',
    (select s.status::text from pengiriman_stop s where s.id = s2) || '|' ||
    (select (terkirim_at is not null)::text from pesanan where id = p2) || '|' ||
    (select (omzet = (select total from pesanan where id = p2))::text from penjualan where customer_id = pg_temp.c(96)));
  perform pg_temp.cek('G34', 'bukti basah tersimpan: foto ada, tanda tangan kosong', 'basah|true|true',
    (select metode || '|' || (foto_path is not null)::text || '|' || (ttd_path is null)::text from bukti_terima where stop_id = s2));

  -- 3. bebas dengan layar
  jalur := pg_temp.berkas(s1, 'png');
  perform pg_temp.cek('G34', 'layar tanpa nama ditolak', 'ERR%nama penerima%',
    pg_temp.nilai(pg_temp.u(4), format('select terima_stop(%L, ''layar'', null, %L, null, null, null, null)', s1, jalur)));
  perform pg_temp.cek('G34', 'layar nama spasi ditolak', 'ERR%nama penerima%',
    pg_temp.nilai(pg_temp.u(4), format('select terima_stop(%L, ''layar'', ''  '', %L, null, null, null, null)', s1, jalur)));
  perform pg_temp.cek('G34', 'layar tanpa berkas di storage ditolak', 'ERR%belum terunggah%',
    pg_temp.nilai(pg_temp.u(4), format('select terima_stop(%L, ''layar'', ''Budi'', %L, null, null, null, null)', s1,
      (select g.id::text from pengiriman g where g.id = g1) || '/' || s1::text || '/terima-hantu.png')));
  perform pg_temp.cek('G34', 'jalur ke tujuan lain ditolak', 'ERR%diunggah ke tujuan ini%',
    pg_temp.nilai(pg_temp.u(4), format('select terima_stop(%L, ''layar'', ''Budi'', %L, null, null, null, null)', s1, pg_temp.berkas(s3, 'png'))));
  perform pg_temp.cek('G34', 'layar tanpa jalur ditolak', 'ERR%diunggah ke tujuan ini%',
    pg_temp.nilai(pg_temp.u(4), format('select terima_stop(%L, ''layar'', ''Budi'', null, null, null, null, null)', s1)));
  perform pg_temp.cek('G34', 'layar disertai foto ditolak', 'ERR%tidak disertai foto%',
    pg_temp.nilai(pg_temp.u(4), format('select terima_stop(%L, ''layar'', ''Budi'', %L, %L, null, null, null)', s1, jalur, jalur)));
  perform pg_temp.cek('G34', 'metode tidak dikenal ditolak', 'ERR%Pilih metode%',
    pg_temp.nilai(pg_temp.u(4), format('select terima_stop(%L, ''lisan'', ''Budi'', %L, null, null, null, null)', s1, jalur)));
  perform pg_temp.cek('G34', 'basah dengan gambar layar ditolak', 'ERR%foto lembar%',
    pg_temp.nilai(pg_temp.u(4), format('select terima_stop(%L, ''basah'', null, %L, %L, null, null, null)', s1, jalur, jalur)));
  perform pg_temp.cek('G34', 'basah tanpa foto ditolak', 'ERR%diunggah ke tujuan ini%',
    pg_temp.nilai(pg_temp.u(4), format('select terima_stop(%L, ''basah'', null, null, null, null, null, null)', s1)));

  -- 4. pemanggil yang salah dan keadaan yang salah
  perform pg_temp.cek('G34', 'kurir lain menutup tujuan ini', 'ERR%bukan tugas Anda%',
    pg_temp.nilai(pg_temp.u(8), format('select terima_stop(%L, ''basah'', null, null, %L, null, null, null)', s1, pg_temp.berkas(s1))));
  perform pg_temp.cek('G34', 'inventory menutup tujuan', 'ERR%bukan tugas Anda%',
    pg_temp.nilai(pg_temp.u(3), format('select terima_stop(%L, ''basah'', null, null, %L, null, null, null)', s1, pg_temp.berkas(s1))));
  perform pg_temp.cek('G34', 'Owner menutup tujuan', 'ERR%bukan tugas Anda%',
    pg_temp.nilai(pg_temp.u(0), format('select terima_stop(%L, ''basah'', null, null, %L, null, null, null)', s1, pg_temp.berkas(s1))));
  perform pg_temp.cek('G34', 'sales menutup tujuan', 'ERR%bukan tugas Anda%',
    pg_temp.nilai(pg_temp.u(34), format('select terima_stop(%L, ''basah'', null, null, %L, null, null, null)', s1, pg_temp.berkas(s1))));
  update profiles set aktif = false where id = pg_temp.u(4)::uuid;
  perform pg_temp.cek('G34', 'kurir nonaktif', 'ERR%bukan tugas Anda%', pg_temp.terkirim(s1));
  update profiles set aktif = true where id = pg_temp.u(4)::uuid;
  perform pg_temp.cek('G34', 'pengiriman belum berangkat', 'ERR%belum berangkat%', pg_temp.terkirim(pg_temp.stop(g2, 1)));
  perform pg_temp.cek('G34', 'id tujuan tidak ada', 'ERR%bukan tugas Anda%',
    pg_temp.nilai(pg_temp.u(4), format('select terima_stop(%L, ''basah'', null, null, ''x'', null, null, null)', gen_random_uuid())));
  perform pg_temp.percobaan(s4); perform pg_temp.percobaan(s4); perform pg_temp.percobaan(s4);
  r := pg_temp.nilai(pg_temp.u(4), format('select ajukan_pulang(%L)::text', s4));
  perform pg_temp.cek('G34', 'pengajuan pulang menunggu: terima_stop ditolak', 'ERR%menunggu keputusan%', pg_temp.terkirim(s4));
  perform pg_temp.cek('G34', 'pengajuan pulang menunggu: stop tetap menunggu', 'menunggu|0',
    (select status::text from pengiriman_stop where id = s4) || '|' || (select count(*)::text from bukti_terima where stop_id = s4));

  -- 3 (lanjutan). layar yang sah
  r := pg_temp.terkirim(s1, 'layar');
  perform pg_temp.cek('G34', 'bebas dengan layar, PNG dan nama: OK', 'OK', r);
  perform pg_temp.cek('G34', 'bukti layar: nama, ttd, tanpa foto', 'layar|Penerima Uji|true|true',
    (select metode || '|' || nama_penerima || '|' || (ttd_path is not null)::text || '|' || (foto_path is null)::text
       from bukti_terima where stop_id = s1));
  perform pg_temp.cek('G34', 'bukti dibuat oleh kurir pengantar', 'true',
    (select (dibuat_oleh = pg_temp.u(4)::uuid)::text from bukti_terima where stop_id = s1));

  -- 5. tidak bisa diulang, diubah, atau dihapus
  perform pg_temp.cek('G34', 'terima_stop kedua untuk stop yang sama', 'ERR%sudah diselesaikan%', pg_temp.terkirim(s1));
  perform pg_temp.cek('G34', 'jumlah bukti per stop tetap satu', '1',
    (select count(*)::text from bukti_terima where stop_id = s1));
  begin update bukti_terima set nama_penerima = 'Lain' where stop_id = s1; r := 'OK'; exception when others then r := 'ERR: ' || sqlerrm; end;
  perform pg_temp.cek('G34', 'update bukti (peran penuh) ditolak trigger', 'ERR%tidak bisa diubah atau dihapus%', r);
  begin delete from bukti_terima where stop_id = s1; r := 'OK'; exception when others then r := 'ERR: ' || sqlerrm; end;
  perform pg_temp.cek('G34', 'delete bukti (peran penuh) ditolak trigger', 'ERR%tidak bisa diubah atau dihapus%', r);
  perform pg_temp.cek('G34', 'kurir mengubah bukti lewat API', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('update bukti_terima set nama_penerima = ''x'' where stop_id = %L', s1)));
  perform pg_temp.cek('G34', 'kurir menghapus bukti lewat API', 'ERR%',
    pg_temp.nilai(pg_temp.u(4), format('delete from bukti_terima where stop_id = %L', s1)));
  perform pg_temp.cek('G34', 'Owner menyisipkan bukti lewat API', 'ERR%',
    pg_temp.nilai(pg_temp.u(0), format('insert into bukti_terima (stop_id, pesanan_id, metode, foto_path, waktu) values (%L, %L, ''basah'', ''x'', now())', s4, p4)));
  perform pg_temp.cek('G34', 'bukti tidak mengubah jumlah baris setelah semua percobaan', '2',
    (select count(*)::text from bukti_terima where pesanan_id in (p1, p2)));

  -- 6. waktu dipotong ke [berangkat_at, now()]
  r := pg_temp.terkirim(s3, 'basah', now() + interval '1 day');
  perform pg_temp.cek('G34', 'waktu HP di masa depan disimpan sebagai now()', 'OK|true',
    r || '|' || (select (waktu = now())::text from bukti_terima where stop_id = s3));
  r := pg_temp.terkirim(s5, 'basah', now() - interval '5 hours');
  perform pg_temp.cek('G34', 'waktu sebelum berangkat disimpan sebagai berangkat_at', 'OK|true',
    r || '|' || (select (b.waktu = g.berangkat_at)::text from bukti_terima b join pengiriman g on g.id = g1 where b.stop_id = s5));

  -- 7. stop terakhir menutup pengiriman (perilaku lama)
  perform pg_temp.cek('G34', 'pengiriman masih berangkat selama ada tujuan menunggu', 'berangkat',
    (select status::text from pengiriman where id = g1));
  r := pg_temp.terkirim(pg_temp.stop(g3, 1));
  perform pg_temp.cek('G34', 'tujuan terakhir terkirim: pengiriman selesai', 'OK|selesai',
    r || '|' || (select status::text from pengiriman where id = g3));
end $$;

-- ================================================================== G35 baca bukti terima (migrasi 054)
do $$ declare
  s1 uuid := (select id from g34_stop where urut = 1); s2 uuid := (select id from g34_stop where urut = 2);
  s4 uuid := (select id from g34_stop where urut = 4);
  ttd text; foto text; u int;
begin
  select ttd_path into ttd from bukti_terima where stop_id = s1;
  select foto_path into foto from bukti_terima where stop_id = s2;
  -- baris: p1 (layar) dan p2 (basah) milik customer sales u34 di TS1, diantar kurir u4
  foreach u in array array[0, 7, 3, 4, 34] loop
    perform pg_temp.cek('G35', 'u' || u || ' membaca kedua bukti', '2',
      pg_temp.nilai(pg_temp.u(u), format('select count(*)::text from bukti_terima where stop_id in (%L, %L)', s1, s2)));
    perform pg_temp.cek('G35', 'u' || u || ' membaca berkas tanda tangan dan foto', '2',
      pg_temp.nilai(pg_temp.u(u), format('select count(*)::text from storage.objects where bucket_id = ''bukti-kirim'' and name in (%L, %L)', ttd, foto)));
  end loop;
  -- u13 (RM) menyetujui lewat fungsi tetapi tidak punya hak baca pesanan (lihat_customer), jadi juga tidak membaca bukti
  foreach u in array array[2, 9, 8, 10, 5, 6, 11, 13] loop
    perform pg_temp.cek('G35', 'u' || u || ' tidak membaca bukti', '0',
      pg_temp.nilai(pg_temp.u(u), format('select count(*)::text from bukti_terima where stop_id in (%L, %L)', s1, s2)));
    perform pg_temp.cek('G35', 'u' || u || ' tidak membaca berkas bukti', '0',
      pg_temp.nilai(pg_temp.u(u), format('select count(*)::text from storage.objects where bucket_id = ''bukti-kirim'' and name in (%L, %L)', ttd, foto)));
  end loop;
  -- tanpa policy update/delete: OK:0 atau ERR (tergantung grant), yang penting berkasnya utuh
  perform pg_temp.nilai(pg_temp.u(4), format('update storage.objects set name = name || ''x'' where name = %L', ttd));
  perform pg_temp.nilai(pg_temp.u(4), format('delete from storage.objects where name = %L', foto));
  perform pg_temp.cek('G35', 'berkas masih ada setelah percobaan ubah dan hapus', '2',
    (select count(*)::text from storage.objects where bucket_id = 'bukti-kirim' and name in (ttd, foto)));
  perform pg_temp.cek('G35', 'bucket bukti-kirim tanpa policy update atau delete', '0',
    (select count(*)::text from pg_policies where schemaname = 'storage' and tablename = 'objects'
        and cmd in ('UPDATE', 'DELETE', 'ALL') and coalesce(qual, '') || coalesce(with_check, '') like '%bukti-kirim%'));
  -- foto percobaan kirim (030) tetap terbaca persis seperti sebelum 054: tiga catatan di tujuan s4
  foreach u in array array[0, 7, 3, 4, 34] loop
    perform pg_temp.cek('G35', 'percobaan_kirim terbaca u' || u, '3',
      pg_temp.nilai(pg_temp.u(u), format('select count(*)::text from percobaan_kirim where stop_id = %L', s4)));
  end loop;
  foreach u in array array[2, 8, 5, 10] loop
    perform pg_temp.cek('G35', 'percobaan_kirim tak terbaca u' || u, '0',
      pg_temp.nilai(pg_temp.u(u), format('select count(*)::text from percobaan_kirim where stop_id = %L', s4)));
  end loop;
end $$;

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
