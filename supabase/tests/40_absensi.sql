-- Absensi, tim, dan pemeriksaan GPS palsu. Jalankan setelah 20_pesanan.sql (pengguna 11-15, cabang TS1/TS2).
do $$ declare ok boolean; n int; tn text[]; c uuid := (select id from cabang where kode = 'TS1'); begin
  insert into auth.users (id) values ('00000000-0000-0000-0000-000000000022');
  insert into profiles (id, nama, role, cabang_id)
    values ('00000000-0000-0000-0000-000000000022', 'BM 1', 'branch_manager', c);
  -- sales A (11) berada di bawah supervisor 1 (13); sales B (12) tidak
  update profiles set atasan_id = '00000000-0000-0000-0000-000000000013'
    where id = '00000000-0000-0000-0000-000000000011';

  -- sales A clock in
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000011');
  perform clock_in(-7.388, 109.364, 10, now(), false);
  ok := false;
  begin perform clock_in(-7.388, 109.364, 10, now(), false); exception when others then ok := true; end;
  assert ok, 'clock in dua kali sehari harus ditolak';
  reset role;

  -- mock location ditolak
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000012');
  ok := false;
  begin perform clock_in(-7.388, 109.364, 10, now(), true); exception when others then ok := true; end;
  assert ok, 'mock location harus ditolak';
  -- jam HP meleset 10 menit: tersimpan dengan tanda
  perform clock_in(-7.388, 109.364, 10, now() - interval '10 minutes', false);
  select masuk_tanda into tn from absensi where user_id = '00000000-0000-0000-0000-000000000012';
  assert 'jam_tidak_cocok' = any (tn), 'jam tidak cocok harus ditandai: ' || tn::text;
  -- tidak bisa menulis langsung ke tabel
  ok := false;
  begin insert into absensi (user_id, cabang_id) values ('00000000-0000-0000-0000-000000000012', c);
  exception when insufficient_privilege then ok := true; end;
  assert ok, 'absensi tidak boleh ditulis langsung';
  reset role;

  -- visibilitas: sales hanya miliknya; supervisor timnya; BM satu cabang; supervisor lain tidak melihat
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000011');
  select count(*) into n from absensi; assert n = 1, 'sales hanya melihat miliknya: ' || n;
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000013');
  select count(*) into n from absensi; assert n = 1, 'supervisor hanya melihat timnya (A): ' || n;
  select count(*) into n from tim_saya(); assert n = 1, 'tim supervisor 1 orang: ' || n;
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000014');
  select count(*) into n from absensi; assert n = 0, 'supervisor cabang lain tidak melihat: ' || n;
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000022');
  select count(*) into n from absensi; assert n = 2, 'BM melihat semua di cabangnya: ' || n;
  reset role;

  -- lompatan lokasi: 30 km dalam hitungan detik ditandai
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000011');
  perform clock_out(-7.1, 109.364, 10, now(), false);
  select keluar_tanda into tn from absensi where user_id = '00000000-0000-0000-0000-000000000011';
  assert 'lompatan_lokasi' = any (tn), 'lompatan lokasi harus ditandai: ' || tn::text;
  reset role;

  -- K-005 A-012: inventory dan kurir boleh clock in; BM cabang melihatnya; owner tetap tidak
  insert into auth.users (id) values ('00000000-0000-0000-0000-000000000023'), ('00000000-0000-0000-0000-000000000024');
  insert into profiles (id, nama, role, cabang_id) values
    ('00000000-0000-0000-0000-000000000023', 'Gudang 1', 'inventory', c),
    ('00000000-0000-0000-0000-000000000024', 'Kurir 1', 'miles', c);
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000023');
  perform clock_in(-7.388, 109.364, 10, now(), false);
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000024');
  perform clock_in(-7.388, 109.364, 10, now(), false);
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-000000000022');
  select count(*) into n from absensi; assert n = 4, 'BM melihat inventory dan kurir cabangnya: ' || n;
  reset role;
end $$;
