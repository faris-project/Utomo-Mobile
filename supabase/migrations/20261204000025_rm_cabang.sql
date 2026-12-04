-- RM (Regional Manager, enum 'manajemen') mengelola beberapa BM: hanya cabang yang ditugaskan
-- Owner yang terlihat dan bisa disetujuinya. Sebelumnya RM (cabang_id kosong) melihat semua cabang.
--   * tabel rm_cabang (RM -> cabang), diatur Owner lewat atur_cabang_rm
--   * cabang_visible: hanya Owner yang melihat semua cabang; RM hanya cabang tugasnya
--   * setujui_pesanan tingkat 2 mewajibkan cabang pesanan ada di tugas RM tersebut

create table rm_cabang (
  rm_id     uuid not null references profiles(id) on delete cascade,
  cabang_id uuid not null references cabang(id) on delete cascade,
  primary key (rm_id, cabang_id)
);
alter table rm_cabang enable row level security;
create policy rm_cabang_select on rm_cabang for select to authenticated
  using (rm_id = auth.uid() or private.my_role() = 'owner');
revoke insert, update, delete on rm_cabang from authenticated, anon;

create function atur_cabang_rm(p_rm uuid, p_cabang uuid[]) returns void
language plpgsql security definer set search_path = public as $$
begin
  if private.my_role() is distinct from 'owner' then
    raise exception 'Hanya Owner yang mengatur cabang RM';
  end if;
  if not exists (select 1 from profiles where id = p_rm and role = 'manajemen') then
    raise exception 'Pengguna ini bukan RM';
  end if;
  if exists (select 1 from unnest(coalesce(p_cabang, '{}')) c where not exists (select 1 from cabang where id = c)) then
    raise exception 'Ada cabang yang tidak dikenal';
  end if;
  delete from rm_cabang where rm_id = p_rm;
  insert into rm_cabang (rm_id, cabang_id)
  select p_rm, c from (select distinct unnest(coalesce(p_cabang, '{}')) as c) x;
end $$;
revoke execute on function atur_cabang_rm(uuid, uuid[]) from public, anon;
grant execute on function atur_cabang_rm(uuid, uuid[]) to authenticated;

create or replace function private.cabang_visible(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles p
    where p.id = auth.uid() and p.aktif
      and (   (p.role = 'owner')
           or (p.role = 'manajemen'
               and exists (select 1 from rm_cabang r where r.rm_id = p.id and r.cabang_id = c))
           or (p.role not in ('owner', 'manajemen') and p.cabang_id = c))
  )
$$;

create or replace function setujui_pesanan(p_id uuid, p_setuju boolean, p_catatan text default null)
returns void
language plpgsql security definer set search_path = public as $$
declare
  me      profiles%rowtype;
  o       pesanan%rowtype;
  tingkat int;
  ok      boolean;
begin
  if p_setuju is null then raise exception 'Pilih setuju atau tolak'; end if;
  select * into me from profiles where id = auth.uid() and aktif;
  select * into o from pesanan where id = p_id for update;
  if not found or me.id is null then raise exception 'Pesanan tidak ditemukan'; end if;
  if o.status <> 'diajukan' then
    raise exception 'Pesanan % tidak sedang menunggu persetujuan', o.status;
  end if;

  tingkat := o.tahap_setuju + 1;
  ok := case tingkat
          when 1 then me.role = 'branch_manager' and me.cabang_id = o.cabang_id
          when 2 then me.role = 'manajemen'
                      and exists (select 1 from rm_cabang r where r.rm_id = me.id and r.cabang_id = o.cabang_id)
          else me.role = 'owner'
        end;
  if not ok then
    raise exception 'Giliran persetujuan tingkat % (%), bukan peran Anda', tingkat,
      case tingkat when 1 then 'BM' when 2 then 'RM' else 'Owner' end;
  end if;
  if not p_setuju and coalesce(trim(p_catatan), '') = '' then
    raise exception 'Isi alasan penolakan';
  end if;

  perform set_config('app.alur_sistem', '1', true);
  insert into pesanan_persetujuan (pesanan_id, tingkat, oleh, hasil, catatan)
  values (o.id, tingkat, me.id, case when p_setuju then 'setuju' else 'tolak' end, nullif(trim(p_catatan), ''));
  if not p_setuju then
    update pesanan set status = 'ditolak' where id = o.id;
  elsif tingkat < 3 then
    update pesanan set tahap_setuju = tingkat where id = o.id;
  else
    update pesanan set status = 'disetujui' where id = o.id;
  end if;
  perform set_config('app.alur_sistem', '', true);
end $$;
