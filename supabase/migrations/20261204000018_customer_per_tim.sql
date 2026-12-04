-- Customer hanya terlihat oleh yang berwenang:
--   owner: semua; BM: seluruh customer cabangnya; supervisor: miliknya + milik sales di bawahnya;
--   sales: miliknya; inventory/miles: customer cabangnya (butuh alamat untuk pengiriman).
-- Customer tanpa sales (sales_id kosong) hanya terlihat owner dan BM.
create function private.lihat_customer(c uuid, pemegang uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles me
    where me.id = auth.uid() and me.aktif
      and case me.role
        when 'owner' then true
        when 'branch_manager' then me.cabang_id = c
        when 'inventory' then me.cabang_id = c
        when 'miles' then me.cabang_id = c
        when 'supervisor' then me.cabang_id = c and pemegang is not null
          and (pemegang = me.id or exists (select 1 from profiles s where s.id = pemegang and s.atasan_id = me.id))
        when 'sales' then me.cabang_id = c and pemegang = me.id
        else false
      end
  )
$$;
grant execute on function private.lihat_customer(uuid, uuid) to authenticated;

drop policy customers_select on customers;
drop policy customers_insert on customers;
drop policy customers_update on customers;
create policy customers_select on customers for select to authenticated
  using (private.lihat_customer(cabang_id, sales_id));
create policy customers_insert on customers for insert to authenticated
  with check (private.cabang_writable(cabang_id) and private.lihat_customer(cabang_id, sales_id));
create policy customers_update on customers for update to authenticated
  using (private.cabang_writable(cabang_id) and private.lihat_customer(cabang_id, sales_id))
  with check (private.cabang_writable(cabang_id) and private.lihat_customer(cabang_id, sales_id));
