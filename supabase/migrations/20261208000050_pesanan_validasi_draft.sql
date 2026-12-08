-- Pesanan baru selalu lahir sebagai draft, dan draft hanya bisa diajukan bila punya item.
-- Tanpa ini pesanan diajukan tanpa item tak bisa lagi diisi (item terkunci sejak diajukan).

create function cek_pesanan_ajukan() returns trigger
language plpgsql set search_path = public as $$
declare
  sistem boolean := coalesce(current_setting('app.alur_sistem', true), '') = '1';
begin
  if sistem then return new; end if;
  if tg_op = 'INSERT' and new.status <> 'draft' then
    raise exception 'Pesanan baru harus berstatus draft';
  end if;
  if new.status = 'diajukan' and (tg_op = 'INSERT' or old.status = 'draft')
     and not exists (select 1 from pesanan_item where pesanan_id = new.id) then
    raise exception 'Pesanan harus punya minimal satu produk';
  end if;
  return new;
end $$;

create trigger pesanan_cek_ajukan before insert or update on pesanan
  for each row execute function cek_pesanan_ajukan();
