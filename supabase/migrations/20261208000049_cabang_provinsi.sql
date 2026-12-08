-- Provinsi kantor cabang (K-014). Isi awal hanya bila customer cabang itu punya tepat satu
-- provinsi (tanpa membedakan huruf besar kecil); selebihnya null, diisi Owner lewat cabang_write.
alter table cabang add column provinsi text check (provinsi is null or length(trim(provinsi)) > 0);

update cabang c set provinsi = x.nama
from (
  select cabang_id, min(trim(provinsi)) as nama
  from customers
  where provinsi is not null and length(trim(provinsi)) > 0
  group by cabang_id
  having count(distinct lower(trim(provinsi))) = 1
) x
where x.cabang_id = c.id;
