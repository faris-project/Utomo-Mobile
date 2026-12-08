-- Aturan tanda tangan penerima per pesanan (rancangan 052, bagian 053). Dihitung dari total
-- pesanan dan kebijakan cabang (052), lalu dikunci sekali saat siap angkut; perubahan batas
-- sesudahnya tidak mengubah pesanan yang sudah terkunci. Bukti terima menyusul di migrasi 054.

alter table pesanan add column aturan_terima text
  check (aturan_terima in ('bebas', 'basah', 'basah_materai'));

create function private.aturan_terima_hitung(p_cabang uuid, p_total numeric) returns text
language sql stable security definer set search_path = public as $$
  select case
    when p_total > private.nilai_kebijakan('batas_materai_rupiah', p_cabang) then 'basah_materai'
    when private.nilai_kebijakan('ttd_layar_aktif', p_cabang) = 1 then 'bebas'
    else 'basah' end
$$;
revoke all on function private.aturan_terima_hitung(uuid, numeric) from public, anon;
grant execute on function private.aturan_terima_hitung(uuid, numeric) to authenticated;

create function aturan_ttd(p_pesanan uuid) returns table (metode text[], materai boolean)
language sql stable security definer set search_path = public as $$
  select case a when 'bebas' then array['layar', 'basah'] else array['basah'] end, a = 'basah_materai'
  from (select coalesce(p.aturan_terima, private.aturan_terima_hitung(p.cabang_id, p.total)) as a
          from pesanan p
         where p.id = p_pesanan and private.lihat_pesanan(p.id)) x
$$;
revoke all on function aturan_ttd(uuid) from public, anon;
grant execute on function aturan_ttd(uuid) to authenticated;

-- konfirmasi_siap: isi 026, ditambah pengisian aturan_terima (hanya bila belum terkunci).
create or replace function konfirmasi_siap(p_pesanan uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  o      pesanan%rowtype;
  kurang record;
begin
  select * into o from pesanan where id = p_pesanan for update;
  if not found or not private.gudang_tulis(o.cabang_id) then
    raise exception 'Pesanan tidak ditemukan';
  end if;
  if o.status <> 'disetujui' then raise exception 'Pesanan belum disetujui penuh'; end if;
  if o.siap_at is not null then raise exception 'Pesanan sudah dikonfirmasi siap angkut'; end if;
  if not exists (select 1 from pesanan_item where pesanan_id = o.id) then
    raise exception 'Pesanan tidak punya barang';
  end if;
  if exists (select 1 from pesanan_item where pesanan_id = o.id and qty_siap is distinct from qty) then
    raise exception 'Masih ada barang yang belum dicocokkan';
  end if;

  perform pg_advisory_xact_lock(hashtext(o.cabang_id::text));
  select pr.nama, sum(i.qty) as butuh,
         coalesce((select sum(m.qty) from stok_mutasi m
                    where m.cabang_id = o.cabang_id and m.produk_id = i.produk_id), 0) as ada
    into kurang
    from pesanan_item i join produk pr on pr.id = i.produk_id
   where i.pesanan_id = o.id
   group by pr.nama, i.produk_id
  having sum(i.qty) > coalesce((select sum(m.qty) from stok_mutasi m
                                 where m.cabang_id = o.cabang_id and m.produk_id = i.produk_id), 0)
   order by pr.nama
   limit 1;
  if found then
    raise exception 'Stok % kurang: butuh %, tersedia %', kurang.nama, kurang.butuh, greatest(kurang.ada, 0);
  end if;

  insert into stok_mutasi (cabang_id, produk_id, jenis, qty, pesanan_id, catatan)
  select o.cabang_id, i.produk_id, 'keluar', -i.qty, o.id, 'Siap angkut'
    from pesanan_item i where i.pesanan_id = o.id;

  perform set_config('app.alur_sistem', '1', true);
  update pesanan set siap_at = now(), siap_oleh = auth.uid(),
         aturan_terima = coalesce(o.aturan_terima, private.aturan_terima_hitung(o.cabang_id, o.total))
   where id = o.id;
  perform set_config('app.alur_sistem', '', true);
end $$;

-- cek_transisi_pesanan: isi 048, aturan_terima ikut kolom alur.
create or replace function cek_transisi_pesanan() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  peran  user_role := private.my_role();
  sistem boolean := coalesce(current_setting('app.alur_sistem', true), '') = '1';
begin
  new.updated_at := now();
  new.total := coalesce((select sum(subtotal) from pesanan_item where pesanan_id = new.id), 0);
  new.cabang_id := (select cabang_id from customers where id = new.customer_id);
  if not sistem and (
       new.tahap_setuju is distinct from old.tahap_setuju
    or new.siap_at is distinct from old.siap_at
    or new.siap_oleh is distinct from old.siap_oleh
    or new.kode is distinct from old.kode
    or new.terkirim_at is distinct from old.terkirim_at
    or new.aturan_terima is distinct from old.aturan_terima) then
    raise exception 'Kolom alur pesanan hanya berubah lewat fungsi persetujuan atau penyiapan';
  end if;

  if new.status is not distinct from old.status then
    if old.status in ('disetujui', 'ditolak', 'dibatalkan') and not sistem then
      raise exception 'Pesanan % tidak bisa diubah lagi', old.status;
    end if;
    if old.status = 'diajukan' and not sistem then
      raise exception 'Pesanan sudah diajukan; batalkan bila perlu diubah';
    end if;
    return new;
  end if;

  if old.status = 'draft' and new.status = 'diajukan' then
    return new;
  end if;
  if old.status = 'diajukan' and new.status in ('disetujui', 'ditolak', 'dibatalkan') and sistem then
    return new;
  end if;
  if old.status = 'disetujui' and new.status = 'dibatalkan' and sistem then
    return new;
  end if;
  raise exception 'Perubahan status % -> % tidak diizinkan untuk peran %',
    old.status, new.status, peran;
end $$;


-- cek_pesanan_ajukan: isi 050; insert non-sistem tidak boleh mengisi aturan_terima.
create or replace function cek_pesanan_ajukan() returns trigger
language plpgsql set search_path = public as $$
declare
  sistem boolean := coalesce(current_setting('app.alur_sistem', true), '') = '1';
begin
  if sistem then return new; end if;
  if tg_op = 'INSERT' and new.status <> 'draft' then
    raise exception 'Pesanan baru harus berstatus draft';
  end if;
  if tg_op = 'INSERT' and new.aturan_terima is not null then
    raise exception 'Aturan terima hanya diisi saat siap angkut';
  end if;
  if new.status = 'diajukan' and (tg_op = 'INSERT' or old.status = 'draft')
     and not exists (select 1 from pesanan_item where pesanan_id = new.id) then
    raise exception 'Pesanan harus punya minimal satu produk';
  end if;
  return new;
end $$;

-- Isi awal: pesanan yang sudah siap angkut tapi belum terkirim ikut terkunci dengan kebijakan
-- saat ini. Pesanan terkirim lama dibiarkan kosong (riwayat).
select set_config('app.alur_sistem', '1', true);
update pesanan set aturan_terima = private.aturan_terima_hitung(cabang_id, total)
 where status = 'disetujui' and siap_at is not null and terkirim_at is null and aturan_terima is null;
select set_config('app.alur_sistem', '', true);
