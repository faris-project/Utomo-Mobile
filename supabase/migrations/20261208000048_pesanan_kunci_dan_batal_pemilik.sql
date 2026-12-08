-- A-018 (K-013): pesanan yang sudah diajukan terkunci. Item hanya berubah saat draft, pesanan
-- diajukan tidak bisa diubah atau ditarik ke draft oleh klien. Pemilik membatalkan lewat
-- batalkan_pesanan, hanya saat status diajukan dan tahap_setuju = 0 (menunggu BM); setelah itu lewat ajukan_pembatalan.

create or replace function cek_item_pesanan() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  pid    uuid := coalesce(new.pesanan_id, old.pesanan_id);
  st     pesanan_status;
  sistem boolean := coalesce(current_setting('app.alur_sistem', true), '') = '1';
begin
  select status into st from pesanan where id = pid;
  if not sistem then
    if st is not null and st <> 'draft' then
      raise exception 'Item pesanan % tidak bisa diubah', st;
    end if;
    if tg_op <> 'DELETE' and (new.qty_siap is not null or new.siap_at is not null) then
      raise exception 'Kolom penyiapan hanya berubah lewat fungsi penyiapan';
    end if;
  end if;
  return coalesce(new, old);
end $$;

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
    or new.terkirim_at is distinct from old.terkirim_at) then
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

create function batalkan_pesanan(p_pesanan uuid, p_alasan text) returns void
language plpgsql security definer set search_path = public as $$
declare
  me profiles%rowtype;
  o  pesanan%rowtype;
begin
  select * into me from profiles where id = auth.uid() and aktif;
  select * into o from pesanan where id = p_pesanan for update;
  if not found or me.id is null or o.sales_id is distinct from me.id then
    raise exception 'Pesanan tidak ditemukan';
  end if;
  if o.status <> 'diajukan' or o.tahap_setuju <> 0 then
    raise exception 'Hanya pesanan diajukan yang menunggu BM yang bisa dibatalkan di sini';
  end if;
  if coalesce(trim(p_alasan), '') = '' then raise exception 'Isi alasan pembatalan'; end if;
  insert into pesanan_pembatalan (pesanan_id, diajukan_oleh, alasan, status, diputus_oleh, diputus_at)
  values (o.id, me.id, trim(p_alasan), 'disetujui', me.id, now());
  perform set_config('app.alur_sistem', '1', true);
  update pesanan set status = 'dibatalkan' where id = o.id;
  perform set_config('app.alur_sistem', '', true);
end $$;

revoke execute on function batalkan_pesanan(uuid, text) from public, anon;
grant execute on function batalkan_pesanan(uuid, text) to authenticated;
