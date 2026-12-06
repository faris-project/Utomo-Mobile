-- Tahap 5 SOP gagal kirim: batas jawab sales diatur BM per cabang (1 sampai 12 jam), dan
-- pengajuan pulang yang lewat batas tanpa jawaban dibatalkan otomatis tiap menit oleh pg_cron.
-- Pembatalan otomatis memakai jalur yang sama dengan keputusan sales, tanpa pemutus.

create extension if not exists pg_cron;

create function atur_batas_pulang(p_cabang uuid, p_jam int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists (
    select 1 from profiles
     where id = auth.uid() and aktif
       and (role = 'owner' or (role = 'branch_manager' and cabang_id = p_cabang))
  ) then
    raise exception 'Hanya Owner atau BM cabang ini yang boleh mengatur batas jawab';
  end if;
  if p_jam is null or p_jam not between 1 and 12 then
    raise exception 'Batas jawab antara 1 dan 12 jam';
  end if;
  update cabang set batas_pulang_jam = p_jam where id = p_cabang;
  if not found then raise exception 'Cabang tidak ditemukan'; end if;
end $$;

-- Satu pengajuan yang gagal diproses tidak boleh menghentikan yang lain.
create function private.proses_pulang_kadaluarsa() returns int
language plpgsql security definer set search_path = public as $$
declare
  r record;
  n int := 0;
begin
  for r in select id from permintaan_pulang
            where status = 'menunggu' and batas_at <= now()
            order by batas_at for update skip locked loop
    begin
      perform private.terapkan_pulang(r.id, 'batalkan', null, 'Batas waktu habis tanpa jawaban sales');
      n := n + 1;
    exception when others then
      raise warning 'pengajuan pulang % gagal diproses otomatis: %', r.id, sqlerrm;
    end;
  end loop;
  return n;
end $$;
revoke all on function private.proses_pulang_kadaluarsa() from public, anon, authenticated;

select cron.schedule('pulang-kadaluarsa', '* * * * *', 'select private.proses_pulang_kadaluarsa()');

revoke all on function atur_batas_pulang(uuid, int) from public, anon;
grant execute on function atur_batas_pulang(uuid, int) to authenticated;
