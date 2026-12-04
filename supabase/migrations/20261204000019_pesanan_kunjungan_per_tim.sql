-- Pesanan dan kunjungan mengikuti aturan yang sama dengan customer (migrasi 018):
-- owner semua; BM satu cabang; supervisor miliknya + timnya; sales miliknya.
-- Pesanan juga tetap terlihat oleh inventory/miles satu cabang (untuk gudang dan pengiriman).

-- ---------------------------------------------------------------- pesanan
drop policy pesanan_select on pesanan;
drop policy pesanan_update on pesanan;
drop policy pesanan_delete on pesanan;
drop policy pesanan_item_write on pesanan_item;

create policy pesanan_select on pesanan for select to authenticated
  using (private.lihat_customer(cabang_id, sales_id));

create policy pesanan_update on pesanan for update to authenticated
  using (
    (sales_id = auth.uid() and status in ('draft', 'diajukan'))
    or (private.cabang_managed(cabang_id) and private.lihat_customer(cabang_id, sales_id))
  )
  with check (
    (sales_id = auth.uid() and status in ('draft', 'diajukan'))
    or (private.cabang_managed(cabang_id) and private.lihat_customer(cabang_id, sales_id))
  );

create policy pesanan_delete on pesanan for delete to authenticated
  using (
    (sales_id = auth.uid() and status = 'draft')
    or (private.cabang_managed(cabang_id) and private.lihat_customer(cabang_id, sales_id))
  );

create policy pesanan_item_write on pesanan_item for all to authenticated
  using (exists (select 1 from pesanan p where p.id = pesanan_id
                 and ((p.sales_id = auth.uid() and p.status in ('draft', 'diajukan'))
                      or (private.cabang_managed(p.cabang_id) and private.lihat_customer(p.cabang_id, p.sales_id)))))
  with check (exists (select 1 from pesanan p where p.id = pesanan_id
                      and ((p.sales_id = auth.uid() and p.status in ('draft', 'diajukan'))
                           or (private.cabang_managed(p.cabang_id) and private.lihat_customer(p.cabang_id, p.sales_id)))));

-- ---------------------------------------------------------------- kunjungan
drop policy kunjungan_select on kunjungan;
drop policy kunjungan_delete on kunjungan;

create policy kunjungan_select on kunjungan for select to authenticated
  using (sales_id = auth.uid() or private.lihat_tim(sales_id));

create policy kunjungan_delete on kunjungan for delete to authenticated
  using (private.lihat_tim(sales_id)
         and exists (select 1 from customers c where c.id = customer_id and private.cabang_managed(c.cabang_id)));
