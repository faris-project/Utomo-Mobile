-- Stok: hanya peran gudang cabangnya yang mencatat; ledger tidak bisa diubah atau dihapus.
-- Memakai pengguna dan customer dari 20_pesanan.sql (cabang TS1/TS2), jalankan setelahnya.
do $$ declare ok boolean; pid uuid; c uuid := (select id from cabang where kode = 'TS1'); sal numeric; begin
  insert into auth.users (id) values ('00000000-0000-0000-0000-000000000021');
  insert into profiles (id, nama, role, cabang_id)
    values ('00000000-0000-0000-0000-000000000021', 'Inventory 1', 'inventory', c);
  select id into pid from produk where kode = 'CTRUSS';

  perform pg_temp.as_user('00000000-0000-0000-0000-000000000021');
  insert into stok_mutasi (cabang_id, produk_id, jenis, qty) values (c, pid, 'masuk', 50);
  insert into stok_mutasi (cabang_id, produk_id, jenis, qty, catatan) values (c, pid, 'koreksi', -3, 'opname');
  select saldo into sal from stok_cabang(c) where produk_id = pid;
  assert sal = 47, 'saldo = 50 - 3: ' || sal;

  ok := false;
  begin insert into stok_mutasi (cabang_id, produk_id, jenis, qty) values (c, pid, 'keluar', -1);
  exception when others then ok := true; end;
  assert ok, 'keluar tidak boleh diinput langsung';
  ok := false;
  begin insert into stok_mutasi (cabang_id, produk_id, jenis, qty) values (c, pid, 'masuk', -5);
  exception when others then ok := true; end;
  assert ok, 'masuk harus positif';
  ok := false;
  begin insert into stok_mutasi (cabang_id, produk_id, jenis, qty)
        values ((select id from cabang where kode = 'TS2'), pid, 'masuk', 5);
  exception when others then ok := true; end;
  assert ok, 'inventory tidak boleh mencatat di cabang lain';
  update stok_mutasi set qty = 999 where cabang_id = c;
  delete from stok_mutasi where cabang_id = c;
  reset role;
  assert (select count(*) from stok_mutasi where cabang_id = c) = 2, 'ledger tidak boleh diubah atau dihapus';

  -- sales tidak boleh mencatat stok
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000011');
  ok := false;
  begin insert into stok_mutasi (cabang_id, produk_id, jenis, qty) values (c, pid, 'masuk', 1);
  exception when others then ok := true; end;
  reset role;
  assert ok, 'sales tidak boleh mencatat stok';
end $$;
