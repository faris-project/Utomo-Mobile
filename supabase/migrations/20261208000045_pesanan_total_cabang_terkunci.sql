-- B-012: total dan cabang_id pesanan tidak boleh ditulis klien. Total selalu jumlah subtotal item,
-- cabang selalu cabang customer. Trigger hitung_total_pesanan dan set_pesanan_identitas tetap
-- menghasilkan nilai yang sama, jadi alur resmi tidak berubah.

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
    return new;
  end if;

  if old.status in ('draft', 'diajukan') and new.status in ('draft', 'diajukan') then
    if old.tahap_setuju > 0 and not sistem then
      raise exception 'Pesanan sudah mulai disetujui, tidak bisa ditarik';
    end if;
    return new;
  end if;
  if old.status = 'diajukan' and new.status in ('disetujui', 'ditolak') and sistem then
    return new;
  end if;
  if old.status = 'disetujui' and new.status = 'dibatalkan' and sistem then
    return new;
  end if;
  raise exception 'Perubahan status % -> % tidak diizinkan untuk peran %',
    old.status, new.status, peran;
end $$;
