-- Omzet diakui saat Terkirim (bukan saat disetujui) dan pembatalan pesanan yang sudah disetujui.
-- Keputusan di docs/SOP_GAGAL_KIRIM.md.
--   * pesanan.terkirim_at diisi saat tujuan ditutup Terkirim, bersama pencatatan ke penjualan
--   * trigger pesanan_ke_penjualan (catat saat disetujui) dihapus; data lama disesuaikan
--   * pembatalan: diajukan sales/supervisor/BM dengan alasan, diputus orang lain di jenjang atasnya
--     (BM untuk pengaju sales/supervisor, RM atau Owner untuk pengaju BM); hanya sebelum berangkat

alter table pesanan add column terkirim_at timestamptz;

create or replace function cek_transisi_pesanan() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  peran  user_role := private.my_role();
  sistem boolean := coalesce(current_setting('app.alur_sistem', true), '') = '1';
begin
  new.updated_at := now();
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

-- Data lama: tujuan yang sudah Terkirim mendapat terkirim_at; omzet pesanan disetujui yang belum
-- terkirim ditarik dari penjualan (dulu dicatat saat disetujui).
select set_config('app.alur_sistem', '1', true);
update pesanan p set terkirim_at = s.selesai_at
  from pengiriman_stop s
 where s.pesanan_id = p.id and s.status = 'terkirim' and p.status = 'disetujui' and p.terkirim_at is null;
select set_config('app.alur_sistem', '', true);

update penjualan pj set omzet = greatest(0, pj.omzet - x.total)
  from (select customer_id, date_trunc('month', tanggal)::date as periode, sum(total) as total
          from pesanan where status = 'disetujui' and terkirim_at is null
         group by 1, 2) x
 where pj.customer_id = x.customer_id and pj.periode = x.periode;

drop trigger pesanan_ke_penjualan on pesanan;
drop function catat_penjualan_dari_pesanan();

create function private.catat_omzet_terkirim(p_pesanan uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o pesanan%rowtype;
begin
  select * into o from pesanan where id = p_pesanan for update;
  if not found or o.status <> 'disetujui' or o.terkirim_at is not null then return; end if;
  perform set_config('app.alur_sistem', '1', true);
  update pesanan set terkirim_at = now() where id = o.id;
  perform set_config('app.alur_sistem', '', true);
  insert into penjualan (customer_id, periode, omzet)
  values (o.customer_id, date_trunc('month', now() at time zone 'Asia/Jakarta')::date, o.total)
  on conflict (customer_id, periode)
  do update set omzet = penjualan.omzet + excluded.omzet;
end $$;

create or replace function selesaikan_stop(p_stop uuid, p_terkirim boolean, p_catatan text default null)
returns void
language plpgsql security definer set search_path = public as $$
declare
  s pengiriman_stop%rowtype;
  p pengiriman%rowtype;
begin
  if p_terkirim is null then raise exception 'Hasil pengiriman harus terkirim atau gagal'; end if;
  select * into s from pengiriman_stop where id = p_stop;
  select * into p from pengiriman where id = s.pengiriman_id;
  if not found or p.kurir_id <> auth.uid() or not private.kurir_aktif() then
    raise exception 'Tujuan ini bukan tugas Anda';
  end if;
  if p.status = 'selesai' then raise exception 'Pengiriman sudah selesai'; end if;
  if p.status <> 'berangkat' then raise exception 'Pengiriman belum berangkat'; end if;
  if s.status <> 'menunggu' then raise exception 'Tujuan ini sudah diselesaikan'; end if;
  if not p_terkirim and coalesce(trim(p_catatan), '') = '' then
    raise exception 'Isi alasan bila gagal dikirim';
  end if;

  update pengiriman_stop
     set status = case when p_terkirim then 'terkirim'::stop_status else 'gagal'::stop_status end,
         catatan = nullif(trim(p_catatan), ''), selesai_at = now()
   where id = p_stop;

  if p_terkirim then
    perform private.catat_omzet_terkirim(s.pesanan_id);
  else
    perform private.kembalikan_stok(s.pesanan_id, 'Gagal kirim, barang kembali');
  end if;

  if not exists (select 1 from pengiriman_stop where pengiriman_id = p.id and status = 'menunggu') then
    update pengiriman set status = 'selesai', selesai_at = now() where id = p.id;
  end if;
end $$;

-- ---------------------------------------------------------------- pembatalan
create table pesanan_pembatalan (
  id          uuid primary key default gen_random_uuid(),
  pesanan_id  uuid not null references pesanan (id) on delete cascade,
  diajukan_oleh uuid not null references profiles (id),
  alasan      text not null check (length(trim(alasan)) > 0),
  status      text not null default 'menunggu' check (status in ('menunggu', 'disetujui', 'ditolak')),
  diputus_oleh uuid references profiles (id),
  catatan     text,
  created_at  timestamptz not null default now(),
  diputus_at  timestamptz
);
create unique index pesanan_pembatalan_menunggu on pesanan_pembatalan (pesanan_id) where status = 'menunggu';
alter table pesanan_pembatalan enable row level security;
create policy pembatalan_select on pesanan_pembatalan for select to authenticated
  using (exists (select 1 from pesanan p where p.id = pesanan_id));
revoke all on pesanan_pembatalan from anon;
revoke insert, update, delete on pesanan_pembatalan from authenticated;
grant select on pesanan_pembatalan to authenticated;

-- Pesanan yang sedang di jalan tidak bisa dibatalkan di sini; itu jalur gagal kirim dan retur.
create function private.pesanan_di_jalan(p_pesanan uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from pengiriman_stop s join pengiriman g on g.id = s.pengiriman_id
     where s.pesanan_id = p_pesanan and s.status = 'menunggu' and g.status = 'berangkat')
$$;

create function ajukan_pembatalan(p_pesanan uuid, p_alasan text) returns void
language plpgsql security definer set search_path = public as $$
declare
  me profiles%rowtype;
  o  pesanan%rowtype;
begin
  select * into me from profiles where id = auth.uid() and aktif;
  select * into o from pesanan where id = p_pesanan;
  if not found or me.id is null then raise exception 'Pesanan tidak ditemukan'; end if;
  if not ((me.role = 'sales' and o.sales_id = me.id)
       or (me.role = 'supervisor' and private.lihat_tim(o.sales_id))
       or (me.role = 'branch_manager' and me.cabang_id = o.cabang_id)) then
    raise exception 'Pesanan tidak ditemukan';
  end if;
  if o.status <> 'disetujui' then raise exception 'Hanya pesanan yang sudah disetujui penuh yang diajukan batal'; end if;
  if o.terkirim_at is not null then raise exception 'Pesanan sudah terkirim, tangani lewat retur'; end if;
  if private.pesanan_di_jalan(o.id) then
    raise exception 'Pesanan sedang dalam perjalanan; tangani lewat gagal kirim dan retur';
  end if;
  if coalesce(trim(p_alasan), '') = '' then raise exception 'Isi alasan pembatalan'; end if;
  if exists (select 1 from pesanan_pembatalan where pesanan_id = o.id and status = 'menunggu') then
    raise exception 'Pembatalan pesanan ini sudah diajukan';
  end if;
  insert into pesanan_pembatalan (pesanan_id, diajukan_oleh, alasan)
  values (o.id, me.id, trim(p_alasan));
end $$;

create function putuskan_pembatalan(p_pesanan uuid, p_setuju boolean, p_catatan text default null)
returns void
language plpgsql security definer set search_path = public as $$
declare
  me  profiles%rowtype;
  o   pesanan%rowtype;
  r   pesanan_pembatalan%rowtype;
  pengaju user_role;
  ok  boolean;
  s   record;
begin
  if p_setuju is null then raise exception 'Pilih setuju atau tolak'; end if;
  select * into me from profiles where id = auth.uid() and aktif;
  select * into o from pesanan where id = p_pesanan for update;
  select * into r from pesanan_pembatalan where pesanan_id = p_pesanan and status = 'menunggu';
  if me.id is null or o.id is null or r.id is null then
    raise exception 'Tidak ada pengajuan pembatalan untuk pesanan ini';
  end if;
  if r.diajukan_oleh = me.id then raise exception 'Pengaju tidak boleh memutuskan pembatalannya sendiri'; end if;
  select role into pengaju from profiles where id = r.diajukan_oleh;
  ok := me.role = 'owner'
     or (pengaju in ('sales', 'supervisor') and me.role = 'branch_manager' and me.cabang_id = o.cabang_id)
     or (pengaju = 'branch_manager' and me.role = 'manajemen' and private.cabang_visible(o.cabang_id));
  if not ok then raise exception 'Bukan giliran Anda memutuskan pembatalan ini'; end if;
  if not p_setuju and coalesce(trim(p_catatan), '') = '' then raise exception 'Isi alasan penolakan'; end if;

  if p_setuju then
    if o.status <> 'disetujui' or o.terkirim_at is not null then
      raise exception 'Pesanan sudah berubah, pembatalan tidak bisa dilanjutkan';
    end if;
    if private.pesanan_di_jalan(o.id) then
      raise exception 'Pesanan sudah berangkat; tangani lewat gagal kirim dan retur';
    end if;
    perform private.kembalikan_stok(o.id, 'Pesanan dibatalkan, barang kembali');
    for s in select st.id, st.pengiriman_id from pengiriman_stop st
              where st.pesanan_id = o.id and st.status = 'menunggu' loop
      update pengiriman_stop set status = 'gagal', catatan = 'Dibatalkan: pesanan dibatalkan', selesai_at = now()
       where id = s.id;
      if not exists (select 1 from pengiriman_stop where pengiriman_id = s.pengiriman_id and status = 'menunggu') then
        update pengiriman set status = 'selesai', selesai_at = now() where id = s.pengiriman_id;
      end if;
    end loop;
    perform set_config('app.alur_sistem', '1', true);
    update pesanan set status = 'dibatalkan' where id = o.id;
    perform set_config('app.alur_sistem', '', true);
  end if;
  update pesanan_pembatalan
     set status = case when p_setuju then 'disetujui' else 'ditolak' end,
         diputus_oleh = me.id, diputus_at = now(), catatan = nullif(trim(p_catatan), '')
   where id = r.id;
end $$;

revoke execute on function ajukan_pembatalan(uuid, text), putuskan_pembatalan(uuid, boolean, text),
  private.catat_omzet_terkirim(uuid), private.pesanan_di_jalan(uuid) from public, anon;
grant execute on function ajukan_pembatalan(uuid, text), putuskan_pembatalan(uuid, boolean, text)
  to authenticated;

-- Pesanan dibatalkan tetap sebagai catatan; hanya yang belum disetujui yang boleh dihapus.
drop policy pesanan_delete on pesanan;
create policy pesanan_delete on pesanan for delete to authenticated
  using (
    (sales_id = auth.uid() and status = 'draft')
    or (private.cabang_managed(cabang_id) and status not in ('disetujui', 'dibatalkan'))
  );
