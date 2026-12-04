-- Perbaikan: `text[] || 'teks'` dibaca sebagai literal array dan gagal saat dijalankan. Pakai array_append.
create or replace function periksa_lokasi(
  p_user uuid, p_lokasi geography, p_akurasi numeric, p_waktu_perangkat timestamptz, p_mock boolean
) returns text[]
language plpgsql stable security definer set search_path = public as $$
declare
  tanda text[] := '{}';
  lalu record;
  jarak numeric;
  detik numeric;
begin
  if auth.uid() is not null and p_user <> auth.uid() then
    raise exception 'Hanya boleh memeriksa lokasi sendiri';
  end if;
  if coalesce(p_mock, false) then
    raise exception 'Lokasi palsu (mock location) terdeteksi. Matikan aplikasi lokasi palsu lalu coba lagi.';
  end if;
  if p_lokasi is null then
    raise exception 'Lokasi wajib diisi';
  end if;
  if p_akurasi is null or p_akurasi > 100 then
    tanda := array_append(tanda, 'akurasi_buruk');
  end if;
  if p_waktu_perangkat is null or abs(extract(epoch from now() - p_waktu_perangkat)) > 120 then
    tanda := array_append(tanda, 'jam_tidak_cocok');
  end if;

  -- Kejadian lokasi terakhir (absensi atau kunjungan) dalam 12 jam terakhir.
  select l.lokasi, l.waktu into lalu from (
    select masuk_lokasi as lokasi, masuk_at as waktu from absensi where user_id = p_user and masuk_at > now() - interval '12 hours'
    union all
    select keluar_lokasi, keluar_at from absensi where user_id = p_user and keluar_at > now() - interval '12 hours'
    union all
    select lokasi, waktu from kunjungan where sales_id = p_user and waktu > now() - interval '12 hours'
  ) l where l.lokasi is not null and l.waktu is not null
  order by l.waktu desc limit 1;
  if found then
    jarak := st_distance(lalu.lokasi, p_lokasi);
    detik := greatest(extract(epoch from now() - lalu.waktu), 60);
    if jarak > 1000 and (jarak / detik) * 3.6 > 150 then
      tanda := array_append(tanda, 'lompatan_lokasi');
    end if;
  end if;
  return tanda;
end $$;
