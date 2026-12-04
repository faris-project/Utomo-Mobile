-- Uji pengiriman: RLS, hak fungsi, transisi, stok keluar saat terkirim.
-- Jalankan setelah migrasi + seed, sebagai superuser. Semua perubahan di-rollback.
begin;

insert into cabang (kode, nama) values ('TS1', 'Cabang Uji 1'), ('TS2', 'Cabang Uji 2');
insert into auth.users (id) values
  ('00000000-0000-0000-0000-000000000a01'), ('00000000-0000-0000-0000-000000000a02'),
  ('00000000-0000-0000-0000-000000000a03'), ('00000000-0000-0000-0000-000000000a04'),
  ('00000000-0000-0000-0000-000000000a05'), ('00000000-0000-0000-0000-000000000a06');
-- a01 supervisor, a02 sales (di bawah a01), a03 inventory, a04 kurir; TS2: a05 inventory, a06 kurir
insert into profiles (id, nama, role, cabang_id) values
  ('00000000-0000-0000-0000-000000000a01', 'Spv', 'supervisor', (select id from cabang where kode = 'TS1')),
  ('00000000-0000-0000-0000-000000000a03', 'Inv', 'inventory', (select id from cabang where kode = 'TS1')),
  ('00000000-0000-0000-0000-000000000a04', 'Kurir', 'miles', (select id from cabang where kode = 'TS1')),
  ('00000000-0000-0000-0000-000000000a05', 'Inv2', 'inventory', (select id from cabang where kode = 'TS2')),
  ('00000000-0000-0000-0000-000000000a06', 'Kurir2', 'miles', (select id from cabang where kode = 'TS2'));
insert into profiles (id, nama, role, cabang_id, atasan_id) values
  ('00000000-0000-0000-0000-000000000a02', 'Sales', 'sales', (select id from cabang where kode = 'TS1'),
   '00000000-0000-0000-0000-000000000a01');
insert into customers (id, cabang_id, nama, kategori, sales_id, alamat)
  select c.id, k.id, c.nama, 'toko_bangunan', '00000000-0000-0000-0000-000000000a02', 'Jl. Uji'
  from cabang k, (values ('00000000-0000-0000-0000-0000000000d1'::uuid, 'Toko Satu'),
                         ('00000000-0000-0000-0000-0000000000d2'::uuid, 'Toko Dua')) c (id, nama)
  where k.kode = 'TS1';
insert into stok_mutasi (cabang_id, produk_id, jenis, qty, created_by)
  select (select id from cabang where kode = 'TS1'), id, 'masuk', 100,
         '00000000-0000-0000-0000-000000000a03'
  from produk where kode = 'CTRUSS';

create function pg_temp.as_user(uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', uid, true);
  set local role authenticated;
end $$;

-- ---------- sales membuat dua pesanan, supervisor menyetujui
do $$ declare p1 uuid; p2 uuid; begin
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a02');
  insert into pesanan (customer_id) values ('00000000-0000-0000-0000-0000000000d1') returning id into p1;
  insert into pesanan (customer_id) values ('00000000-0000-0000-0000-0000000000d2') returning id into p2;
  insert into pesanan_item (pesanan_id, produk_id, qty, harga)
    select p1, id, 10, harga_default from produk where kode = 'CTRUSS';
  insert into pesanan_item (pesanan_id, produk_id, qty, harga)
    select p2, id, 5, harga_default from produk where kode = 'CTRUSS';
  update pesanan set status = 'diajukan' where id in (p1, p2);
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a01');
  update pesanan set status = 'disetujui' where id in (p1, p2);
  assert (select count(*) from pesanan where status = 'disetujui') = 2, 'supervisor harus bisa menyetujui';
  reset role;
  perform set_config('uji.p1', p1::text, false);
  perform set_config('uji.p2', p2::text, false);
end $$;

-- ---------- hak membuat: sales, inventory cabang lain, kurir lintas cabang
do $$ begin
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a02');
  begin
    perform buat_pengiriman('00000000-0000-0000-0000-000000000a04', array[current_setting('uji.p1')::uuid]);
    raise exception 'harus gagal: sales membuat pengiriman';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%Tidak boleh membuat%', 'pesan sales: ' || sqlerrm;
  end;
  reset role;

  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a05');   -- inventory TS2, kurir TS1
  begin
    perform buat_pengiriman('00000000-0000-0000-0000-000000000a04', array[current_setting('uji.p1')::uuid]);
    raise exception 'harus gagal: inventory cabang lain';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%bukan di cabang Anda%', 'pesan lintas cabang: ' || sqlerrm;
  end;
  reset role;

  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a03');   -- inventory TS1
  begin
    perform buat_pengiriman('00000000-0000-0000-0000-000000000a02', array[current_setting('uji.p1')::uuid]);
    raise exception 'harus gagal: sales dipilih jadi kurir';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%Kurir tidak ditemukan%', 'pesan bukan kurir: ' || sqlerrm;
  end;
  begin
    perform buat_pengiriman('00000000-0000-0000-0000-000000000a04', '{}'::uuid[]);
    raise exception 'harus gagal: daftar kosong';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%minimal satu%', 'pesan kosong: ' || sqlerrm;
  end;
  reset role;
end $$;

-- ---------- membuat pengiriman; tulis langsung ditolak; visibilitas
do $$ declare gid uuid; n int; begin
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a03');
  gid := buat_pengiriman('00000000-0000-0000-0000-000000000a04',
           array[current_setting('uji.p1')::uuid, current_setting('uji.p2')::uuid], 'uji');
  perform set_config('uji.gid', gid::text, false);
  assert (select status from pengiriman where id = gid) = 'disiapkan', 'status awal disiapkan';
  assert (select urutan from pengiriman_stop where pesanan_id = current_setting('uji.p2')::uuid) = 2,
         'urutan mengikuti daftar';

  begin
    insert into pengiriman (cabang_id, kurir_id)
      values ((select id from cabang where kode = 'TS1'), '00000000-0000-0000-0000-000000000a04');
    raise exception 'harus gagal: insert langsung';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%permission denied%', 'insert langsung: ' || sqlerrm;
  end;
  begin
    update pengiriman_stop set status = 'terkirim';
    raise exception 'harus gagal: update langsung';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%permission denied%', 'update langsung: ' || sqlerrm;
  end;

  begin
    perform buat_pengiriman('00000000-0000-0000-0000-000000000a04', array[current_setting('uji.p1')::uuid]);
    raise exception 'harus gagal: pesanan ganda';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%sudah masuk pengiriman lain%', 'pesanan ganda: ' || sqlerrm;
  end;
  reset role;

  -- kurir dan supervisor melihat; sales dan inventory cabang lain tidak
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a04');
  select count(*) into n from pengiriman; assert n = 1, 'kurir lihat pengirimannya: ' || n;
  select count(*) into n from pengiriman_stop; assert n = 2, 'kurir lihat 2 tujuan: ' || n;
  select count(*) into n from pesanan where id in (current_setting('uji.p1')::uuid, current_setting('uji.p2')::uuid);
  assert n = 2, 'kurir harus bisa membaca pesanan tujuannya (untuk nested select app): ' || n;
  select count(*) into n from customers where id in
    ('00000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000d2');
  assert n = 2, 'kurir harus bisa membaca customer tujuannya: ' || n;
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a01');
  select count(*) into n from pengiriman; assert n = 1, 'supervisor lihat pengiriman cabang: ' || n;
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a02');
  select count(*) into n from pengiriman; assert n = 0, 'sales tidak lihat pengiriman: ' || n;
  select count(*) into n from pengiriman_stop; assert n = 0, 'sales tidak lihat tujuan: ' || n;
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a05');
  select count(*) into n from pengiriman; assert n = 0, 'inventory cabang lain tidak lihat: ' || n;
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a06');
  select count(*) into n from pengiriman; assert n = 0, 'kurir lain tidak lihat: ' || n;
  reset role;
end $$;

-- ---------- kode pesanan unik dan berformat
do $$ begin
  assert (select count(distinct kode) from pesanan) = (select count(*) from pesanan), 'kode unik';
  assert (select bool_and(kode ~ '^PSN-[0-9]{4,}$') from pesanan), 'format kode';
end $$;

-- ---------- anon tidak boleh memanggil fungsi
do $$ begin
  set local role anon;
  begin
    perform buat_pengiriman('00000000-0000-0000-0000-000000000a04', array[current_setting('uji.p1')::uuid]);
    raise exception 'harus gagal: anon';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%permission denied%', 'anon: ' || sqlerrm;
  end;
  reset role;
end $$;

-- ---------- berangkat dan selesaikan stop
do $$ declare gid uuid := current_setting('uji.gid')::uuid; s1 uuid; s2 uuid; saldo numeric; begin
  select id into s1 from pengiriman_stop where urutan = 1;
  select id into s2 from pengiriman_stop where urutan = 2;

  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a04');
  begin
    perform selesaikan_stop(s1, true);
    raise exception 'harus gagal: belum berangkat';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%belum berangkat%', 'belum berangkat: ' || sqlerrm;
  end;
  reset role;

  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a06');   -- kurir lain
  begin
    perform berangkat_pengiriman(gid);
    raise exception 'harus gagal: kurir lain berangkat';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%tidak ditemukan%', 'kurir lain: ' || sqlerrm;
  end;
  reset role;

  -- ambil barang: kode pesanan lewat scan/ketik; berangkat menunggu semua diambil
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a04');
  begin
    perform berangkat_pengiriman(gid);
    raise exception 'harus gagal: berangkat sebelum diambil';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%belum diambil%', 'berangkat sebelum diambil: ' || sqlerrm;
  end;
  begin
    perform ambil_stop(gid, 'PSN-XXXX');
    raise exception 'harus gagal: kode asing';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%tidak ada di pengiriman ini%', 'kode asing: ' || sqlerrm;
  end;
  reset role;

  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a03');   -- gudang bukan kurirnya
  begin
    perform ambil_stop(gid, (select kode from pesanan where id = current_setting('uji.p1')::uuid));
    raise exception 'harus gagal: gudang mengambil';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%bukan tugas Anda%', 'gudang ambil: ' || sqlerrm;
  end;
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a06');   -- kurir lain
  begin
    perform ambil_stop(gid, (select kode from pesanan where id = current_setting('uji.p1')::uuid));
    raise exception 'harus gagal: kurir lain mengambil';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%bukan tugas Anda%', 'kurir lain ambil: ' || sqlerrm;
  end;
  reset role;

  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a04');
  -- huruf kecil dan spasi diterima
  perform ambil_stop(gid, ' ' || lower((select kode from pesanan where id = current_setting('uji.p1')::uuid)) || ' ');
  assert (select diambil_at from pengiriman_stop where pesanan_id = current_setting('uji.p1')::uuid) is not null,
         'tujuan 1 diambil';
  begin
    perform ambil_stop(gid, (select kode from pesanan where id = current_setting('uji.p1')::uuid));
    raise exception 'harus gagal: ambil dua kali';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%sudah diambil%', 'ambil dua kali: ' || sqlerrm;
  end;
  begin
    perform berangkat_pengiriman(gid);
    raise exception 'harus gagal: baru sebagian diambil';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%belum diambil%', 'sebagian diambil: ' || sqlerrm;
  end;
  perform ambil_stop(gid, (select kode from pesanan where id = current_setting('uji.p2')::uuid));
  perform berangkat_pengiriman(gid);
  assert (select status from pengiriman where id = gid) = 'berangkat', 'status berangkat';
  begin
    perform ambil_stop(gid, (select kode from pesanan where id = current_setting('uji.p2')::uuid));
    raise exception 'harus gagal: ambil setelah berangkat';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%sudah berangkat%', 'ambil setelah berangkat: ' || sqlerrm;
  end;
  begin
    perform berangkat_pengiriman(gid);
    raise exception 'harus gagal: berangkat dua kali';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%sudah berangkat%', 'dua kali: ' || sqlerrm;
  end;
  reset role;

  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a03');   -- gudang bukan kurirnya
  begin
    perform selesaikan_stop(s1, true);
    raise exception 'harus gagal: gudang menutup tujuan';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%bukan tugas Anda%', 'gudang: ' || sqlerrm;
  end;
  reset role;

  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a04');
  perform selesaikan_stop(s1, true);
  reset role;
  select sum(qty) into saldo from stok_mutasi
    where produk_id = (select id from produk where kode = 'CTRUSS')
      and cabang_id = (select id from cabang where kode = 'TS1');
  assert saldo = 90, 'terkirim harus mengeluarkan 10 dari 100: ' || saldo;
  assert (select count(*) from stok_mutasi where jenis = 'keluar' and pesanan_id = current_setting('uji.p1')::uuid) = 1,
         'mutasi keluar terkait pesanan';

  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a04');
  begin
    perform selesaikan_stop(s1, true);
    raise exception 'harus gagal: tujuan dua kali';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%sudah diselesaikan%', 'tujuan dua kali: ' || sqlerrm;
  end;
  begin
    perform selesaikan_stop(s2, false, '  ');
    raise exception 'harus gagal: gagal tanpa alasan';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%alasan%', 'tanpa alasan: ' || sqlerrm;
  end;
  assert (select status from pengiriman where id = gid) = 'berangkat', 'belum selesai selama ada tujuan menunggu';
  perform selesaikan_stop(s2, false, 'Toko tutup');
  reset role;

  assert (select status from pengiriman where id = gid) = 'selesai', 'selesai otomatis';
  assert (select selesai_at from pengiriman where id = gid) is not null, 'selesai_at terisi';
  assert (select status from pengiriman_stop where id = s2) = 'gagal', 'stop gagal';
  select sum(qty) into saldo from stok_mutasi
    where produk_id = (select id from produk where kode = 'CTRUSS')
      and cabang_id = (select id from cabang where kode = 'TS1');
  assert saldo = 90, 'gagal tidak mengubah stok: ' || saldo;
end $$;

-- ---------- pesanan gagal bisa dijadwalkan lagi, yang terkirim tidak
do $$ declare gid2 uuid; begin
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000a03');
  begin
    perform buat_pengiriman('00000000-0000-0000-0000-000000000a04', array[current_setting('uji.p1')::uuid]);
    raise exception 'harus gagal: pesanan terkirim dikirim lagi';
  exception when others then
    if sqlerrm like 'harus gagal%' then raise; end if;
    assert sqlerrm like '%sudah masuk pengiriman lain%', 'terkirim lagi: ' || sqlerrm;
  end;
  gid2 := buat_pengiriman('00000000-0000-0000-0000-000000000a04', array[current_setting('uji.p2')::uuid]);
  assert gid2 is not null, 'pesanan gagal bisa dijadwalkan ulang';
  reset role;
end $$;

rollback;
