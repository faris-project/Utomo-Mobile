-- Fungsi analisa (modul 2-6). Semua security invoker: hasilnya otomatis
-- dibatasi RLS sesuai user yang memanggil.

-- ---------------------------------------------------------------- peta
create view customers_peta with (security_invoker = true) as
select c.id, c.cabang_id, c.nama, c.kategori, c.status, c.sales_id,
       c.kecamatan_id, c.potensi_omzet,
       st_y(c.lokasi::geometry) as lat,
       st_x(c.lokasi::geometry) as lng
from customers c
where c.lokasi is not null;

-- ---------------------------------------------------------------- wilayah
-- Sebaran, penetrasi, omzet, dan skor prioritas per kecamatan.
--   penetrasi % = customer aktif / potensi target x 100
--   skor        = 60% x (1 - penetrasi) + 40% x (potensi / potensi tertinggi), skala 0-100
--   status      : tergarap >= p_ambang_tergarap; berkembang >= p_ambang_berkembang;
--                 selain itu belum_tergarap; 'tanpa_potensi' bila data potensi belum ada.
create function analisa_wilayah(
  p_cabang           uuid    default null,
  p_dari             date    default null,
  p_sampai           date    default null,
  p_kategori         customer_kategori default null,
  p_ambang_tergarap  numeric default 60,
  p_ambang_berkembang numeric default 25
) returns table (
  kecamatan_id      uuid,
  kecamatan         text,
  jumlah_customer   bigint,
  customer_aktif    bigint,
  potensi           bigint,
  penetrasi_persen  numeric,
  omzet             numeric,
  kontribusi_persen numeric,
  status_penetrasi  text,
  skor_prioritas    numeric
)
language sql stable security invoker set search_path = public as $$
  with kec as (
    select distinct w.id, w.nama
    from wilayah w
    join cabang_wilayah cw on cw.wilayah_id = w.id
    where w.tingkat = 'kecamatan'
      and (p_cabang is null or cw.cabang_id = p_cabang)
  ),
  cust as (
    select c.kecamatan_id,
           count(*)                                  as jumlah,
           count(*) filter (where c.status = 'aktif') as aktif
    from customers c
    where (p_cabang is null or c.cabang_id = p_cabang)
      and (p_kategori is null or c.kategori = p_kategori)
    group by c.kecamatan_id
  ),
  pot as (
    select pw.wilayah_id, sum(pw.jumlah)::bigint as jumlah
    from potensi_wilayah pw
    where p_kategori is null or pw.kategori = p_kategori
    group by pw.wilayah_id
  ),
  om as (
    select c.kecamatan_id, sum(pj.omzet) as omzet
    from penjualan pj
    join customers c on c.id = pj.customer_id
    where (p_cabang is null or c.cabang_id = p_cabang)
      and (p_kategori is null or c.kategori = p_kategori)
      and (p_dari   is null or pj.periode >= date_trunc('month', p_dari)::date)
      and (p_sampai is null or pj.periode <= p_sampai)
    group by c.kecamatan_id
  ),
  base as (
    select k.id, k.nama,
           coalesce(cust.jumlah, 0)  as jumlah,
           coalesce(cust.aktif, 0)   as aktif,
           coalesce(pot.jumlah, 0)   as potensi,
           coalesce(om.omzet, 0)     as omzet
    from kec k
    left join cust on cust.kecamatan_id = k.id
    left join pot  on pot.wilayah_id    = k.id
    left join om   on om.kecamatan_id   = k.id
  ),
  tot as (
    select nullif(sum(omzet), 0) as total_omzet,
           nullif(max(potensi), 0) as max_potensi
    from base
  )
  select b.id, b.nama, b.jumlah, b.aktif, b.potensi,
         case when b.potensi > 0 then round(b.aktif::numeric / b.potensi * 100, 1) end,
         b.omzet,
         round(b.omzet / t.total_omzet * 100, 1),
         case
           when b.potensi = 0 then 'tanpa_potensi'
           when b.aktif::numeric / b.potensi * 100 >= p_ambang_tergarap  then 'tergarap'
           when b.aktif::numeric / b.potensi * 100 >= p_ambang_berkembang then 'berkembang'
           else 'belum_tergarap'
         end,
         case when b.potensi > 0 then
           round((0.6 * (1 - least(b.aktif::numeric / b.potensi, 1))
                + 0.4 * (b.potensi::numeric / t.max_potensi)) * 100, 1)
         end
  from base b cross join tot t
  order by 10 desc nulls last, b.nama
$$;

-- ---------------------------------------------------------------- sales
-- Monitoring per sales dalam periode (default 30 hari terakhir).
create function monitoring_sales(
  p_cabang uuid default null,
  p_dari   date default (current_date - 30),
  p_sampai date default current_date
) returns table (
  sales_id              uuid,
  sales                 text,
  cabang_id             uuid,
  jumlah_customer       bigint,
  kunjungan_total       bigint,
  kunjungan_valid       bigint,
  customer_dikunjungi   bigint,
  customer_belum_dikunjungi bigint,
  omzet                 numeric
)
language sql stable security invoker set search_path = public as $$
  select p.id, p.nama, p.cabang_id,
         count(distinct c.id),
         count(k.id),
         count(k.id) filter (where k.valid),
         count(distinct k.customer_id),
         count(distinct c.id) - count(distinct k.customer_id),
         coalesce((
           select sum(pj.omzet) from penjualan pj
           join customers c2 on c2.id = pj.customer_id
           where c2.sales_id = p.id
             and pj.periode between date_trunc('month', p_dari)::date and p_sampai
         ), 0)
  from profiles p
  left join customers c on c.sales_id = p.id
  left join kunjungan k on k.sales_id = p.id and k.customer_id = c.id
                       and k.waktu::date between p_dari and p_sampai
  where p.role = 'sales' and p.aktif
    and (p_cabang is null or p.cabang_id = p_cabang)
  group by p.id, p.nama, p.cabang_id
  order by 9 desc, p.nama
$$;

-- Customer yang sudah lama tidak dikunjungi (default > 30 hari atau belum pernah).
create function customer_perlu_kunjungan(
  p_cabang uuid default null,
  p_hari   int  default 30
) returns table (
  customer_id uuid, nama text, kategori customer_kategori,
  sales_id uuid, kunjungan_terakhir timestamptz, hari_sejak_kunjungan int
)
language sql stable security invoker set search_path = public as $$
  select c.id, c.nama, c.kategori, c.sales_id,
         max(k.waktu),
         (current_date - max(k.waktu)::date)::int
  from customers c
  left join kunjungan k on k.customer_id = c.id
  where c.status in ('aktif', 'prospek')
    and (p_cabang is null or c.cabang_id = p_cabang)
  group by c.id
  having max(k.waktu) is null or max(k.waktu) < now() - make_interval(days => p_hari)
  order by max(k.waktu) nulls first, c.nama
$$;

grant execute on function analisa_wilayah, monitoring_sales, customer_perlu_kunjungan
  to authenticated;
revoke execute on function analisa_wilayah, monitoring_sales, customer_perlu_kunjungan
  from anon, public;
