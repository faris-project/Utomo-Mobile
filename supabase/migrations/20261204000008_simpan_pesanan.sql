-- Simpan pesanan + itemnya dalam satu panggilan dan satu transaksi.
-- security invoker: RLS dan trigger pesanan tetap berlaku untuk pemanggil.
-- p_id kosong = pesanan baru; terisi = ganti seluruh item pesanan itu.

create function simpan_pesanan(
  p_id       uuid,
  p_customer uuid,
  p_tanggal  date,
  p_catatan  text,
  p_items    jsonb,
  p_ajukan   boolean default false
) returns uuid
language plpgsql security invoker set search_path = public as $$
declare
  pid uuid := p_id;
begin
  if p_items is null or jsonb_array_length(p_items) = 0 then
    raise exception 'Pesanan harus punya minimal satu produk';
  end if;

  if pid is null then
    insert into pesanan (customer_id, tanggal, catatan)
    values (p_customer, p_tanggal, p_catatan)
    returning id into pid;
  else
    update pesanan
    set customer_id = p_customer, tanggal = p_tanggal, catatan = p_catatan
    where id = pid;
    if not found then
      raise exception 'Pesanan tidak ditemukan atau sudah tidak bisa diubah';
    end if;
    delete from pesanan_item where pesanan_id = pid;
  end if;

  insert into pesanan_item (pesanan_id, produk_id, qty, harga)
  select pid, (i ->> 'produk_id')::uuid, (i ->> 'qty')::numeric, (i ->> 'harga')::numeric
  from jsonb_array_elements(p_items) i;

  if p_ajukan then
    update pesanan set status = 'diajukan' where id = pid;
  end if;
  return pid;
end $$;

revoke execute on function simpan_pesanan(uuid, uuid, date, text, jsonb, boolean) from public, anon;
grant execute on function simpan_pesanan(uuid, uuid, date, text, jsonb, boolean) to authenticated;
