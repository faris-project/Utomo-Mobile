-- Kebijakan per cabang (rancangan 052). `kebijakan` tetap bawaan global; pengecualian cabang
-- disimpan jarang di `kebijakan_cabang` (CLAUDE.md aturan 2 dan 3). Perubahan dicatat di
-- `kebijakan_log`. Belum menyentuh pesanan; dipakai migrasi 053.

alter table kebijakan add column per_cabang boolean not null default false;

insert into kebijakan (kode, nilai, minimum, maksimum, keterangan, per_cabang) values
  ('ttd_layar_aktif', 1, 0, 1,
   'Tanda tangan penerima boleh digambar di layar HP kurir (1 = boleh, 0 = hanya tanda tangan basah)', true),
  ('batas_materai_rupiah', 20000000, 0, 2000000000,
   'Nilai pesanan di atas angka ini wajib tanda tangan basah di atas materai', true);

create table kebijakan_cabang (
  cabang_id   uuid not null references cabang(id),
  kode        text not null references kebijakan(kode),
  nilai       integer not null,
  diubah_oleh uuid references profiles(id),
  diubah_at   timestamptz not null default now(),
  primary key (cabang_id, kode)
);

create table kebijakan_log (
  id         bigserial primary key,
  kode       text not null references kebijakan(kode),
  cabang_id  uuid references cabang(id),   -- kosong = bawaan global
  nilai_lama integer,
  nilai_baru integer,                      -- kosong = pengecualian dikembalikan ke bawaan
  oleh       uuid not null references profiles(id),
  waktu      timestamptz not null default now()
);
create index kebijakan_log_cabang_waktu on kebijakan_log (cabang_id, waktu desc);

alter table kebijakan_cabang enable row level security;
alter table kebijakan_log enable row level security;
create policy kebijakan_cabang_select on kebijakan_cabang for select to authenticated using (true);
create policy kebijakan_log_select on kebijakan_log for select to authenticated
  using (private.owner_aktif() or (cabang_id is not null and private.bm_cabang(cabang_id)));
revoke all on kebijakan_cabang, kebijakan_log from anon;
revoke insert, update, delete on kebijakan_cabang, kebijakan_log from authenticated;
grant select on kebijakan_cabang, kebijakan_log to authenticated;

create function private.nilai_kebijakan(p_kode text, p_cabang uuid) returns integer
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select c.nilai from kebijakan_cabang c where c.cabang_id = p_cabang and c.kode = p_kode),
    (select k.nilai from kebijakan k where k.kode = p_kode))
$$;
revoke all on function private.nilai_kebijakan(text, uuid) from public, anon;
grant execute on function private.nilai_kebijakan(text, uuid) to authenticated;

create or replace function atur_kebijakan(p_kode text, p_nilai integer)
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
  insert into kebijakan_log (kode, cabang_id, nilai_lama, nilai_baru, oleh)
  values (p_kode, null, k.nilai, p_nilai, auth.uid());
end $$;

create function atur_kebijakan_cabang(p_cabang uuid, p_kode text, p_nilai integer)
returns void language plpgsql security definer set search_path = public as $$
declare
  k    kebijakan;
  lama integer;
begin
  if not private.bm_cabang(p_cabang) then
    raise exception 'Hanya Owner atau BM cabang ini yang mengatur kebijakan cabang';
  end if;
  if not exists (select 1 from cabang where id = p_cabang) then raise exception 'Cabang tidak ditemukan'; end if;
  select * into k from kebijakan where kode = p_kode;
  if not found then raise exception 'Kebijakan % tidak dikenal', p_kode; end if;
  if not k.per_cabang then raise exception 'Kebijakan % tidak bisa dikecualikan per cabang', p_kode; end if;
  if p_nilai is not null and (p_nilai < k.minimum or p_nilai > k.maksimum) then
    raise exception 'Nilai harus antara % dan %', k.minimum, k.maksimum;
  end if;

  lama := private.nilai_kebijakan(p_kode, p_cabang);
  if p_nilai is null or p_nilai = k.nilai then
    delete from kebijakan_cabang where cabang_id = p_cabang and kode = p_kode;
  else
    insert into kebijakan_cabang (cabang_id, kode, nilai, diubah_oleh)
    values (p_cabang, p_kode, p_nilai, auth.uid())
    on conflict (cabang_id, kode) do update
      set nilai = excluded.nilai, diubah_oleh = excluded.diubah_oleh, diubah_at = now();
  end if;
  if lama is distinct from private.nilai_kebijakan(p_kode, p_cabang) then
    insert into kebijakan_log (kode, cabang_id, nilai_lama, nilai_baru, oleh)
    values (p_kode, p_cabang, lama, p_nilai, auth.uid());
  end if;
end $$;
revoke all on function atur_kebijakan_cabang(uuid, text, integer) from public, anon;
grant execute on function atur_kebijakan_cabang(uuid, text, integer) to authenticated;
