-- Ambil barang di gudang: kurir mencocokkan tiap pesanan di pengiriman lewat kode
-- (hasil scan QR atau diketik). Pengiriman baru boleh berangkat bila semua tujuan sudah diambil.
-- Kode pendek tercetak di bawah QR: PSN-0001, PSN-0002, dst.

create sequence pesanan_kode_seq;
alter table pesanan add column kode text not null unique
  default ('PSN-' || lpad(nextval('pesanan_kode_seq')::text, 4, '0'));

-- Default kolom dihitung dengan hak pemanggil, jadi user biasa perlu hak memakai sequence.
grant usage on sequence pesanan_kode_seq to authenticated;

alter table pengiriman_stop add column diambil_at timestamptz;

create function ambil_stop(p_pengiriman uuid, p_kode text) returns void
language plpgsql security definer set search_path = public as $$
declare
  p  pengiriman%rowtype;
  st pengiriman_stop%rowtype;
  k  text := upper(trim(p_kode));
begin
  select * into p from pengiriman where id = p_pengiriman;
  if not found or p.kurir_id <> auth.uid() then
    raise exception 'Pengiriman ini bukan tugas Anda';
  end if;
  if p.status <> 'disiapkan' then raise exception 'Pengiriman sudah berangkat'; end if;

  select s.* into st
    from pengiriman_stop s join pesanan o on o.id = s.pesanan_id
   where s.pengiriman_id = p.id and s.status = 'menunggu' and o.kode = k;
  if not found then raise exception 'Kode % tidak ada di pengiriman ini', k; end if;
  if st.diambil_at is not null then raise exception 'Pesanan % sudah diambil', k; end if;

  update pengiriman_stop set diambil_at = now() where id = st.id;
end $$;

-- Berangkat: semua tujuan harus sudah diambil.
create or replace function berangkat_pengiriman(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  p pengiriman%rowtype;
begin
  select * into p from pengiriman where id = p_id;
  if not found or not (p.kurir_id = auth.uid() or private.stok_tulis(p.cabang_id)) then
    raise exception 'Pengiriman tidak ditemukan';
  end if;
  if p.status <> 'disiapkan' then raise exception 'Pengiriman sudah berangkat'; end if;
  if exists (select 1 from pengiriman_stop where pengiriman_id = p_id and diambil_at is null) then
    raise exception 'Masih ada pesanan yang belum diambil';
  end if;
  update pengiriman set status = 'berangkat', berangkat_at = now() where id = p_id;
end $$;

revoke execute on function ambil_stop(uuid, text) from public, anon;
grant execute on function ambil_stop(uuid, text) to authenticated;
