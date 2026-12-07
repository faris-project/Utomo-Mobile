-- Hardening dan efisiensi tanpa mengubah perilaku:
-- 1) indeks untuk kolom FK yang dipakai di join dan RLS (kolom audit seperti created_by sengaja tidak
--    diberi indeks: jarang difilter dan hanya menambah biaya tulis);
-- 2) policy yang memanggil auth.uid() langsung dibungkus (select auth.uid()) supaya dihitung sekali per
--    query, bukan per baris (rekomendasi Supabase); isi aturan akses tidak berubah;
-- 3) fungsi trigger SECURITY DEFINER tidak perlu bisa dieksekusi anon atau public (trigger tidak
--    memeriksa hak EXECUTE saat menyala).

create index if not exists profiles_cabang_idx on profiles (cabang_id);
create index if not exists rm_cabang_cabang_idx on rm_cabang (cabang_id);
create index if not exists harga_cabang_cabang_idx on harga_cabang (cabang_id);
create index if not exists pesanan_item_produk_idx on pesanan_item (produk_id);
create index if not exists stok_mutasi_produk_idx on stok_mutasi (produk_id);
create index if not exists stok_mutasi_pesanan_idx on stok_mutasi (pesanan_id);
create index if not exists retur_barang_pesanan_idx on retur_barang (pesanan_id);
create index if not exists stok_karantina_retur_idx on stok_karantina (retur_id);
create index if not exists permintaan_pulang_cabang_idx on permintaan_pulang (cabang_id);

do $$
declare p record;
begin
  for p in
    select * from pg_policies
     where schemaname = 'public'
       and (coalesce(qual, '') || coalesce(with_check, '')) ~ 'auth\.uid\(\)'
       and (coalesce(qual, '') || coalesce(with_check, '')) !~ 'SELECT auth\.uid\(\)'
  loop
    execute format('alter policy %I on %I.%I %s %s', p.policyname, p.schemaname, p.tablename,
      case when p.qual is not null then 'using (' || replace(p.qual, 'auth.uid()', '(select auth.uid())') || ')' else '' end,
      case when p.with_check is not null then 'with check (' || replace(p.with_check, 'auth.uid()', '(select auth.uid())') || ')' else '' end);
  end loop;
end $$;

revoke execute on function public.cek_harga_cabang(), public.cek_harga_item(), public.cek_item_pesanan(),
  public.cek_transisi_pesanan(), public.hitung_total_pesanan(), public.set_pesanan_identitas() from public, anon, authenticated;
