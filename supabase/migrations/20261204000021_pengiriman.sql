-- Pengiriman tahap 1: satu kurir (peran miles) membawa beberapa pesanan disetujui,
-- tiap pesanan satu tujuan berurutan.
--   pengiriman : disiapkan -> berangkat -> selesai
--   stop       : menunggu -> terkirim | gagal (wajib alasan)
-- Stok "keluar" dicatat saat stop terkirim, terkait pesanannya; stop gagal tidak
-- mengubah stok dan pesanannya bisa dijadwalkan lagi.
-- Tulis hanya lewat fungsi di bawah; klien tidak bisa insert/update langsung.

create type pengiriman_status as enum ('disiapkan', 'berangkat', 'selesai');
create type stop_status as enum ('menunggu', 'terkirim', 'gagal');

create table pengiriman (
  id          uuid primary key default gen_random_uuid(),
  cabang_id   uuid not null references cabang (id),
  kurir_id    uuid not null references profiles (id),
  status      pengiriman_status not null default 'disiapkan',
  catatan     text,
  dibuat_oleh uuid not null default auth.uid() references profiles (id),
  created_at  timestamptz not null default now(),
  berangkat_at timestamptz,
  selesai_at  timestamptz
);
create index pengiriman_kurir_idx on pengiriman (kurir_id, status);
create index pengiriman_cabang_idx on pengiriman (cabang_id, created_at desc);

create table pengiriman_stop (
  id            uuid primary key default gen_random_uuid(),
  pengiriman_id uuid not null references pengiriman (id) on delete cascade,
  pesanan_id    uuid not null references pesanan (id),
  urutan        int not null,
  status        stop_status not null default 'menunggu',
  catatan       text,
  selesai_at    timestamptz,
  constraint gagal_wajib_alasan check (status <> 'gagal' or coalesce(catatan, '') <> '')
);
create index pengiriman_stop_pengiriman_idx on pengiriman_stop (pengiriman_id, urutan);
-- Satu pesanan hanya di satu pengiriman yang masih jalan atau sudah terkirim.
create unique index pengiriman_stop_pesanan_aktif on pengiriman_stop (pesanan_id) where status <> 'gagal';

alter table pengiriman enable row level security;
alter table pengiriman_stop enable row level security;

-- Kurir melihat miliknya; owner, BM, supervisor, inventory melihat cabangnya.
create policy pengiriman_select on pengiriman for select to authenticated
  using (kurir_id = auth.uid() or private.stok_tulis(cabang_id));
create policy pengiriman_stop_select on pengiriman_stop for select to authenticated
  using (exists (select 1 from pengiriman p where p.id = pengiriman_id));

revoke all on pengiriman, pengiriman_stop from anon;
revoke insert, update, delete on pengiriman, pengiriman_stop from authenticated;

-- ---------------------------------------------------------------- buat
create function buat_pengiriman(p_kurir uuid, p_pesanan uuid[], p_catatan text default null)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  me  profiles%rowtype;
  cab uuid;
  pid uuid;
  jml int;
begin
  select * into me from profiles where id = auth.uid() and aktif;
  if not found or me.role not in ('owner', 'branch_manager', 'supervisor', 'inventory') then
    raise exception 'Tidak boleh membuat pengiriman';
  end if;

  select cabang_id into cab from profiles where id = p_kurir and role = 'miles' and aktif;
  if cab is null then raise exception 'Kurir tidak ditemukan atau tidak aktif'; end if;
  if me.role <> 'owner' and me.cabang_id is distinct from cab then
    raise exception 'Kurir ini bukan di cabang Anda';
  end if;

  if coalesce(array_length(p_pesanan, 1), 0) = 0 then
    raise exception 'Pilih minimal satu pesanan';
  end if;
  select count(*) into jml from pesanan
    where id = any (p_pesanan) and status = 'disetujui' and cabang_id = cab;
  if jml <> array_length(p_pesanan, 1) then
    raise exception 'Hanya pesanan disetujui di cabang kurir yang bisa dikirim';
  end if;
  if exists (select 1 from pengiriman_stop where pesanan_id = any (p_pesanan) and status <> 'gagal') then
    raise exception 'Ada pesanan yang sudah masuk pengiriman lain';
  end if;

  insert into pengiriman (cabang_id, kurir_id, catatan)
  values (cab, p_kurir, nullif(trim(p_catatan), '')) returning id into pid;
  insert into pengiriman_stop (pengiriman_id, pesanan_id, urutan)
  select pid, x.id, x.n from unnest(p_pesanan) with ordinality as x (id, n);
  return pid;
end $$;

-- ---------------------------------------------------------------- berangkat
create function berangkat_pengiriman(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  p pengiriman%rowtype;
begin
  select * into p from pengiriman where id = p_id;
  if not found or not (p.kurir_id = auth.uid() or private.stok_tulis(p.cabang_id)) then
    raise exception 'Pengiriman tidak ditemukan';
  end if;
  if p.status <> 'disiapkan' then raise exception 'Pengiriman sudah berangkat'; end if;
  update pengiriman set status = 'berangkat', berangkat_at = now() where id = p_id;
end $$;

-- ---------------------------------------------------------------- stop
-- Hanya kurir pemilik pengiriman. Terkirim = stok keluar sesuai isi pesanan.
create function selesaikan_stop(p_stop uuid, p_terkirim boolean, p_catatan text default null)
returns void
language plpgsql security definer set search_path = public as $$
declare
  s pengiriman_stop%rowtype;
  p pengiriman%rowtype;
  o pesanan%rowtype;
begin
  select * into s from pengiriman_stop where id = p_stop;
  select * into p from pengiriman where id = s.pengiriman_id;
  if not found or p.kurir_id <> auth.uid() then
    raise exception 'Tujuan ini bukan tugas Anda';
  end if;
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
    select * into o from pesanan where id = s.pesanan_id;
    insert into stok_mutasi (cabang_id, produk_id, jenis, qty, pesanan_id, catatan)
    select o.cabang_id, i.produk_id, 'keluar', -i.qty, o.id, 'Pengiriman'
      from pesanan_item i where i.pesanan_id = o.id;
  end if;

  if not exists (select 1 from pengiriman_stop where pengiriman_id = p.id and status = 'menunggu') then
    update pengiriman set status = 'selesai', selesai_at = now() where id = p.id;
  end if;
end $$;

revoke execute on function buat_pengiriman(uuid, uuid[], text), berangkat_pengiriman(uuid),
  selesaikan_stop(uuid, boolean, text) from public, anon;
grant execute on function buat_pengiriman(uuid, uuid[], text), berangkat_pengiriman(uuid),
  selesaikan_stop(uuid, boolean, text) to authenticated;
