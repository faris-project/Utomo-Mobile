-- Harga per cabang, batas bawah, dan kampanye.
--   produk.harga_default : harga dasar (dipakai bila cabang belum punya harga sendiri)
--   produk.harga_minimum : batas bawah, satu angka untuk semua cabang, hanya owner yang mengubah
--   harga_cabang         : harga cabang, diatur BM, tidak boleh di bawah batas bawah
--   kampanye             : dibuat BM; selama aktif, harga kampanye boleh di bawah batas bawah
-- Harga pada pesanan: sales wajib memakai harga berlaku; peran lain minimal sebesar batas.

alter table produk add column harga_minimum numeric(18, 2) not null default 0 check (harga_minimum >= 0);
-- Nilai awal tiruan (90% harga dasar) agar aturan langsung terasa; owner menggantinya dengan angka sebenarnya.
update produk set harga_minimum = round(harga_default * 0.9, -3);

create table harga_cabang (
  produk_id  uuid not null references produk (id) on delete cascade,
  cabang_id  uuid not null references cabang (id) on delete cascade,
  harga      numeric(18, 2) not null check (harga >= 0),
  updated_at timestamptz not null default now(),
  primary key (produk_id, cabang_id)
);

create table kampanye (
  id         uuid primary key default gen_random_uuid(),
  cabang_id  uuid not null references cabang (id) on delete cascade,
  produk_id  uuid not null references produk (id) on delete cascade,
  nama       text not null,
  harga      numeric(18, 2) not null check (harga >= 0),
  mulai      date not null,
  selesai    date not null,
  aktif      boolean not null default true,
  created_by uuid default auth.uid() references profiles (id),
  created_at timestamptz not null default now(),
  check (selesai >= mulai)
);
create index kampanye_cari_idx on kampanye (cabang_id, produk_id) where aktif;

-- ---------------------------------------------------------------- fungsi harga
create function harga_kampanye(p_produk uuid, p_cabang uuid, p_tanggal date) returns numeric
language sql stable security definer set search_path = public as $$
  select min(harga) from kampanye
  where produk_id = p_produk and cabang_id = p_cabang and aktif
    and p_tanggal between mulai and selesai
$$;

create function harga_berlaku(p_produk uuid, p_cabang uuid, p_tanggal date) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(
    least(harga_kampanye(p_produk, p_cabang, p_tanggal),
          greatest(coalesce(hc.harga, p.harga_default), p.harga_minimum)),
    greatest(coalesce(hc.harga, p.harga_default), p.harga_minimum))
  from produk p
  left join harga_cabang hc on hc.produk_id = p.id and hc.cabang_id = p_cabang
  where p.id = p_produk
$$;

-- Batas terendah yang diizinkan: batas bawah, atau harga kampanye bila lebih rendah.
create function harga_batas(p_produk uuid, p_cabang uuid, p_tanggal date) returns numeric
language sql stable security definer set search_path = public as $$
  select least(p.harga_minimum, coalesce(harga_kampanye(p_produk, p_cabang, p_tanggal), p.harga_minimum))
  from produk p where p.id = p_produk
$$;

-- Katalog untuk satu cabang (p_cabang kosong = harga dasar), dipakai form pesanan dan layar pengaturan.
create function katalog_cabang(p_cabang uuid) returns table (
  id uuid, kode text, nama text, satuan text, harga_default numeric, harga_minimum numeric,
  aktif boolean, harga_cabang numeric, harga_berlaku numeric, kampanye boolean
)
language sql stable security invoker set search_path = public as $$
  select p.id, p.kode, p.nama, p.satuan, p.harga_default, p.harga_minimum, p.aktif,
         hc.harga,
         case when p_cabang is null then greatest(p.harga_default, p.harga_minimum)
              else harga_berlaku(p.id, p_cabang, current_date) end,
         p_cabang is not null and harga_kampanye(p.id, p_cabang, current_date) is not null
  from produk p
  left join harga_cabang hc on hc.produk_id = p.id and hc.cabang_id = p_cabang
  order by p.nama
$$;

-- ---------------------------------------------------------------- trigger
-- Katalog global (SKU, harga dasar, batas bawah) hanya boleh diubah owner. BM mengatur harga_cabang dan kampanye.
drop policy produk_write on produk;
create policy produk_write on produk for all to authenticated
  using (private.my_role() = 'owner') with check (private.my_role() = 'owner');

create function cek_harga_cabang() returns trigger
language plpgsql security definer set search_path = public as $$
declare fl numeric;
begin
  select harga_minimum into fl from produk where id = new.produk_id;
  if new.harga < fl then
    raise exception 'Harga cabang % di bawah batas bawah %', new.harga, fl;
  end if;
  new.updated_at := now();
  return new;
end $$;
create trigger harga_cabang_cek before insert or update on harga_cabang
for each row execute function cek_harga_cabang();

-- Harga item pesanan: tidak boleh di bawah batas; sales wajib memakai harga berlaku.
create function cek_harga_item() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  c uuid; tgl date; batas numeric; berlaku numeric;
begin
  select p.cabang_id, p.tanggal into c, tgl from pesanan p where p.id = new.pesanan_id;
  batas := harga_batas(new.produk_id, c, tgl);
  berlaku := harga_berlaku(new.produk_id, c, tgl);
  if new.harga < batas then
    raise exception 'Harga % di bawah batas bawah %', new.harga, batas;
  end if;
  if private.my_role() = 'sales' and new.harga <> berlaku then
    raise exception 'Harga mengikuti harga cabang (%)', berlaku;
  end if;
  return new;
end $$;
create trigger pesanan_item_harga before insert or update of harga, produk_id on pesanan_item
for each row execute function cek_harga_item();

-- ---------------------------------------------------------------- RLS
alter table harga_cabang enable row level security;
alter table kampanye     enable row level security;

create policy harga_cabang_select on harga_cabang for select to authenticated
  using (private.cabang_visible(cabang_id));
create policy kampanye_select on kampanye for select to authenticated
  using (private.cabang_visible(cabang_id));

create function private.bm_cabang(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles p where p.id = auth.uid() and p.aktif
                 and (p.role = 'owner' or (p.role = 'branch_manager' and p.cabang_id = c)))
$$;
grant execute on function private.bm_cabang(uuid) to authenticated;

create policy harga_cabang_write on harga_cabang for all to authenticated
  using (private.bm_cabang(cabang_id)) with check (private.bm_cabang(cabang_id));
create policy kampanye_write on kampanye for all to authenticated
  using (private.bm_cabang(cabang_id)) with check (private.bm_cabang(cabang_id));

grant select, insert, update, delete on harga_cabang, kampanye to authenticated;
revoke all on harga_cabang, kampanye from anon;
revoke execute on function harga_kampanye(uuid, uuid, date), harga_berlaku(uuid, uuid, date),
  harga_batas(uuid, uuid, date), katalog_cabang(uuid) from public, anon;
grant execute on function harga_kampanye(uuid, uuid, date), harga_berlaku(uuid, uuid, date),
  harga_batas(uuid, uuid, date), katalog_cabang(uuid) to authenticated;
