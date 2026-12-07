-- Kurir hanya melihat customer dan pesanan dari tujuan yang sedang ia antar, ditambah yang
-- sudah selesai ia antar dalam N hari terakhir. N adalah kebijakan di tabel `kebijakan`,
-- bukan angka di fungsi. Sebelumnya kurir membaca semua customer dan pesanan cabangnya.
-- Inventory tidak diubah di sini: daftar pesanan gudang membawa nama customer lewat relasi,
-- jadi menutupnya perlu rancangan tersendiri.

create table kebijakan (
  kode        text primary key check (kode ~ '^[a-z_]{2,40}$'),
  nilai       integer not null,
  minimum     integer not null default 0,
  maksimum    integer not null default 365,
  keterangan  text not null check (length(trim(keterangan)) > 0),
  diubah_oleh uuid references profiles(id),
  diubah_at   timestamptz,
  check (minimum <= maksimum and nilai between minimum and maksimum)
);
insert into kebijakan (kode, nilai, minimum, maksimum, keterangan) values
  ('kurir_customer_hari', 3, 0, 30,
   'Berapa hari kurir masih melihat customer dan pesanan yang sudah selesai ia antar');

alter table kebijakan enable row level security;
create policy kebijakan_select on kebijakan for select to authenticated using (true);
revoke all on kebijakan from anon;
revoke insert, update, delete on kebijakan from authenticated;
grant select on kebijakan to authenticated;

create function atur_kebijakan(p_kode text, p_nilai integer)
returns void language plpgsql security definer set search_path = public as $$
declare k kebijakan;
begin
  if not private.owner_aktif() then raise exception 'Hanya Owner yang mengatur kebijakan'; end if;
  select * into k from kebijakan where kode = p_kode;
  if not found then raise exception 'Kebijakan % tidak dikenal', p_kode; end if;
  if p_nilai is null or p_nilai < k.minimum or p_nilai > k.maksimum then
    raise exception 'Nilai harus antara % dan %', k.minimum, k.maksimum;
  end if;
  update kebijakan set nilai = p_nilai, diubah_oleh = auth.uid(), diubah_at = now() where kode = p_kode;
end $$;
revoke all on function atur_kebijakan(text, integer) from public, anon;
grant execute on function atur_kebijakan(text, integer) to authenticated;

create function private.kurir_lihat_pesanan(p_pesanan uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from pengiriman_stop s join pengiriman g on g.id = s.pengiriman_id
    where s.pesanan_id = p_pesanan and g.kurir_id = auth.uid()
      and (s.status = 'menunggu'
           or coalesce(s.selesai_at, g.selesai_at, now())
              >= now() - make_interval(days => (select nilai from kebijakan where kode = 'kurir_customer_hari')))
  )
$$;

create function private.kurir_lihat_customer(p_customer uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from pesanan p where p.customer_id = p_customer and private.kurir_lihat_pesanan(p.id)
  )
$$;

create function private.adalah_kurir() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and aktif and role = 'miles')
$$;

create function private.lihat_customer(c uuid, pemegang uuid, cid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select case when private.adalah_kurir()
    then private.lihat_customer(c, pemegang) and private.kurir_lihat_customer(cid)
    else private.lihat_customer(c, pemegang) end
$$;

create function private.lihat_pesanan_baris(c uuid, pemegang uuid, pid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select case when private.adalah_kurir()
    then private.lihat_customer(c, pemegang) and private.kurir_lihat_pesanan(pid)
    else private.lihat_customer(c, pemegang) end
$$;

grant execute on function private.kurir_lihat_pesanan(uuid), private.kurir_lihat_customer(uuid),
  private.adalah_kurir(), private.lihat_customer(uuid, uuid, uuid),
  private.lihat_pesanan_baris(uuid, uuid, uuid) to authenticated;

drop policy customers_select on customers;
create policy customers_select on customers for select to authenticated
  using (private.lihat_customer(cabang_id, sales_id, id));
drop policy pesanan_select on pesanan;
create policy pesanan_select on pesanan for select to authenticated
  using (private.lihat_pesanan_baris(cabang_id, sales_id, id));

-- Dipakai policy percobaan_kirim dan permintaan_pulang: ikut aturan baris pesanan.
create or replace function private.lihat_pesanan(p_pesanan uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from pesanan p where p.id = p_pesanan and private.lihat_pesanan_baris(p.cabang_id, p.sales_id, p.id)
  )
$$;
