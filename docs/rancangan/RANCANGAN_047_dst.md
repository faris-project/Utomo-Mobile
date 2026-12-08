# Rancangan migrasi 047 dst. (inventory terbatas, A-017, A-018, provinsi cabang, kebijakan)

Tanggal 2026-12-08. Dasar: K-005, audit A-017/A-018, PROGRESS 2026-12-07 sampai 2026-12-08, migrasi 042/045/046.
Semua migrasi diuji di localhost dan lewat transaksi rollback; **tidak diterapkan ke produksi oleh agen**.
Sebelum penerapan, skema produksi dibandingkan dulu dengan `supabase/migrations` (produksi pernah menerima perubahan tanpa commit), khususnya `private.lihat_customer(uuid,uuid,uuid)`, `private.lihat_pesanan_baris`, `cek_transisi_pesanan`, `cek_item_pesanan`, kolom `cabang`.

## Ringkasan temuan

| No | Butuh migrasi? | Temuan |
|---|---|---|
| 1 Inventory terbatas | Ya, 047 | `private.lihat_customer(c, pemegang)` (018) memberi inventory semua customer dan pesanan cabangnya. |
| 2 A-017 pemutus cuti | Tidak | `private.pemutus_cuti` (035, tidak diubah sesudahnya) sudah: Owner, BM cabang yang sama untuk semua peran selain owner, atau atasan langsung. BM sudah bisa memutus cuti Inventory dan Kurir. Hanya demo yang berbeda (lihat langkah 5). |
| 3 A-018 | Ya, 048 | Server mengizinkan sales mengubah item dan kolom pesanan selama `diajukan` dan `tahap_setuju = 0`, juga menarik `diajukan -> draft`. Status `dibatalkan` sudah ada (027), tetapi transisi `diajukan -> dibatalkan` ditolak trigger, jadi tombol Batalkan di app (memanggil `ubahStatusPesanan(dibatalkan)`) hanya jalan di demo dan gagal di Supabase. |
| 4 Provinsi cabang | Ya, 049 | Tabel `cabang` tidak punya `provinsi`. `customers.provinsi` ada (015, teks bebas dari data lama). `cabangAktif()` Supabase hanya memilih `id, nama`. |
| 5 Layar kebijakan | Tidak | `DialogKebijakan` (kelola_page.dart) sudah ada untuk Owner dan memanggil `atur_kebijakan`. Celah kecil: label dari `const _nama` di Dart, bukan kolom `keterangan` (aturan 7). |

## 047 `inventory_pesanan_terbatas`

Pola sama dengan 042: fungsi baru plus `create or replace` dua fungsi gerbang; policy `customers_select`, `pesanan_select` tidak disentuh (signature tetap).

- `private.adalah_inventory()`: salinan `adalah_kurir()` dengan `role = 'inventory'`.
- `private.inventory_lihat_pesanan(p_pesanan uuid)`: `exists` pesanan dengan `status = 'disetujui'` (mencakup Perlu disiapkan, Siap angkut, Terkirim, karena terkirim hanya `terkirim_at`), atau `status = 'dibatalkan'` dan ada `stok_mutasi.pesanan_id` untuknya (barang pernah keluar gudang, jadi retur dan riwayat stok tetap terbaca). Indeks `stok_mutasi_pesanan_idx` sudah ada (039).
- `private.inventory_lihat_customer(p_customer uuid)`: `exists` pesanan milik customer itu yang lolos `inventory_lihat_pesanan`. Tujuan pengiriman selalu pesanan siap angkut, jadi sudah tercakup. Indeks `pesanan_customer_idx` ada.
- `private.lihat_customer(c, pemegang, cid)` dan `private.lihat_pesanan_baris(c, pemegang, pid)`: tambah cabang `when private.adalah_inventory() then private.lihat_customer(c, pemegang) and private.inventory_lihat_*(...)`.
- Grant execute ke `authenticated` seperti 042.

Nama customer pada daftar gudang tetap jalan tanpa view: setiap pesanan yang terlihat inventory punya customer yang juga terlihat, jadi relasi `customer:customers(nama)` di `_kolomPesanan`, `_kolomPengiriman`, `retur()` dan `permintaanPulang()` tetap terisi. Inventory membaca seluruh kolom customer itu (alamat, WhatsApp), yang memang dipakai saat menyusun pengiriman.

Aturan tabel referensi: tidak ada angka kebijakan (tanpa jendela hari), jadi `kebijakan` tidak dipakai. Status `disetujui`/`dibatalkan` adalah status alur (aturan 5), boleh ditulis di fungsi.

Tes G26 (`60_skenario_operasional.sql`):
1. Inventory melihat pesanan disetujui belum siap, siap angkut, dan terkirim di cabangnya.
2. Inventory tidak melihat draft, diajukan, ditolak; tidak melihat pesanan cabang lain.
3. Dibatalkan tanpa mutasi stok tidak terlihat; dibatalkan sesudah siap angkut (ada mutasi) terlihat.
4. Customer dengan pesanan terlihat terbaca; customer tanpa pesanan gudang tidak (jumlah 0).
5. Join pesanan terlihat ke customers: 0 baris dengan nama kosong.
6. `pesanan_item` dan `pesanan_persetujuan` untuk pesanan tak terlihat: 0 baris.
7. `siapkan_item`, `konfirmasi_siap`, `buat_pengiriman`, `terima_retur` tetap berhasil sebagai inventory.
8. Jumlah customer dan pesanan yang terlihat Owner, BM, supervisor, sales, kurir sama sebelum dan sesudah 047.

## 048 `pesanan_kunci_dan_batal_pemilik` (A-018)

Satu perubahan (satu temuan audit), dua fungsi diganti dan satu fungsi baru:

- `cek_item_pesanan`: bila bukan alur sistem, item hanya boleh berubah saat `draft` (sebelumnya `draft`, atau `diajukan` dengan tahap 0). Berlaku untuk semua peran; app memang hanya membuka form Ubah untuk draft milik sendiri.
- `cek_transisi_pesanan` (salin dari 045, isi lain tetap):
  - status tetap dan `old.status = 'diajukan'` dan bukan sistem: tolak ("Pesanan sudah diajukan; batalkan bila perlu diubah"). Dengan begitu `simpan_pesanan` pada pesanan diajukan gagal.
  - cabang `draft/diajukan <-> draft/diajukan` diganti menjadi hanya `draft -> diajukan` untuk non-sistem (menutup tarik ke draft lalu ubah). App tidak punya tombol tarik.
  - tambah `old.status = 'diajukan' and new.status = 'dibatalkan' and sistem`.
- `batalkan_pesanan(p_pesanan uuid, p_alasan text)`, security definer: pemanggil aktif dan `o.sales_id = auth.uid()`; `o.status = 'diajukan'` (draft dihapus, disetujui lewat `ajukan_pembatalan`); alasan wajib; `for update`. Catat ke `pesanan_pembatalan` dengan `status = 'disetujui'`, `diputus_oleh = pemanggil`, `diputus_at = now()`, lalu nyalakan `app.alur_sistem` dan ubah status ke `dibatalkan`. App sudah menampilkan alasan dari baris pembatalan yang disetujui. Stok dan omzet tidak tersentuh (dipesan hanya menghitung `disetujui`, omzet dicatat saat terkirim). Revoke dari public, anon; grant ke authenticated.

Aturan tabel referensi: tidak berlaku (status alur kerja, aturan 5; tidak ada angka kebijakan).

Tes G27:
1. Sales mengubah item, catatan, tanggal, customer pesanan diajukan (tahap 0): ERR. `simpan_pesanan` dengan `p_id` diajukan: ERR.
2. Sales menarik diajukan ke draft: ERR. Draft tetap bisa diubah dan diajukan: OK.
3. BM mengubah item pesanan diajukan: ERR (sebelumnya boleh).
4. `batalkan_pesanan` oleh pemilik: tahap 0 OK, tahap 1 OK; status `dibatalkan`, satu baris `pesanan_pembatalan` beralasan.
5. Oleh sales lain, supervisor, BM: ERR. Pada draft, disetujui, ditolak: ERR. Alasan kosong: ERR.
6. Sesudah batal: `setujui_pesanan` ERR; `penjualan` dan `stok_cabang(...).dipesan` tidak berubah; inventory tidak melihatnya (G26).
7. Alur resmi tetap: persetujuan 3 tingkat, `ajukan_pembatalan`/`putuskan_pembatalan`, gagal kirim yang membatalkan (038) masih lulus (G lama).

## 049 `cabang_provinsi`

- `alter table cabang add column provinsi text check (provinsi is null or length(trim(provinsi)) > 0)`.
- Isi awal tanpa menebak: hanya cabang yang customernya punya tepat satu nilai `lower(trim(provinsi))` yang tidak kosong; selain itu null. Nilai disalin apa adanya (tidak diubah huruf besar kecilnya).
- Penulisan oleh Owner lewat policy `cabang_write` yang sudah ada (owner, `for all`); tidak perlu fungsi baru.

Aturan tabel referensi: aturan 1 tidak dipakai. Provinsi adalah fakta geografis, bukan kebijakan yang diatur HR atau Owner, dan `customers.provinsi` sudah teks bebas. Risiko ejaan berbeda diatasi di layar (saran nilai yang sudah ada).

Tes G28: kolom ada; tiap cabang berprovinsi sama dengan nilai unik customernya atau null bila nilainya campur; Owner mengubah provinsi OK:1; BM, HR, RM mengubah OK:0; semua peran tetap membaca cabang yang terlihat.

## Tes tambahan tanpa migrasi (A-017)

G29: BM memutus cuti Inventory dan Kurir di cabangnya OK; BM cabang lain ERR; supervisor yang bukan atasan Inventory ERR; Inventory/Kurir tidak memutus cutinya sendiri ERR.

## Perubahan app

- `models.dart`: model `Kebijakan(kode, nilai, minimum, maksimum, keterangan)`. `Cabang.provinsi` sudah ada. Tidak ada enum baru.
- `repository.dart`: `batalkanPesanan(String id, String alasan)`; `aturProvinsiCabang(String cabangId, String? provinsi)`; `kebijakan()` mengembalikan `Map<String, Kebijakan>`.
- `supabase_repository.dart`: `batalkanPesanan` → rpc `batalkan_pesanan`; `aturProvinsiCabang` → `update cabang set provinsi` dengan `.select('id')` dan lempar bila 0 baris (pola `simpanPengguna`); `cabangAktif()` memilih `id, nama, provinsi`; `kebijakan()` memilih `kode, nilai, minimum, maksimum, keterangan`.
- `demo_repository.dart`:
  - `pesanan()` dan `customers()` untuk sesi inventory menyaring sama dengan 047 (disetujui; dibatalkan hanya bila pernah siap angkut atau punya retur).
  - `ubahStatusPesanan` hanya mengizinkan `draft -> diajukan`; `batalkanPesanan` dengan aturan 048 dan menyimpan alasan sebagai `alasanBatal`; `simpanPesanan` menolak pesanan yang bukan draft.
  - `_bolehPutusCuti`: supervisor hanya untuk target yang atasannya dia (server memakai `atasan_id`), BM dan Owner tetap.
  - `aturProvinsiCabang` hanya Owner; `kebijakan()` membawa keterangan, minimum, maksimum.
- `pesanan_detail.dart`: tombol Batalkan memakai `batalkanPesanan` dengan isian alasan; syarat tampil `milikSendiri && status == diajukan` (tanpa syarat tahap 0).
- `kelola_page.dart`: `DialogKebijakan` memakai `keterangan` dari tabel dan memeriksa minimum/maksimum sebelum simpan (hapus `const _nama`). Entri baru Owner "Provinsi kantor": daftar `cabangAktif`, ubah lewat dialog teks dengan saran nilai provinsi kantor lain.
- `pengiriman_page.dart`: sesuaikan pembacaan `kebijakanProvider` ke `.nilai`.

## Langkah untuk flutter-dev

1. Tulis 047 dan G26. Selesai bila G26 dan seluruh grup lama lulus di localhost.
2. Tulis 048 dan G27. Selesai bila G27 lulus dan G24 (045) tetap lulus.
3. Tulis 049 dan G28, lalu G29. Selesai bila semua lulus; catat berapa cabang terisi provinsi di data uji.
4. Repository, Supabase, Demo, model sesuai daftar di atas. Selesai bila `flutter analyze` bersih dan tes lama lulus (`TMPDIR=$HOME/.cache/flutter-tmp flutter test`).
5. UI: Batalkan dengan alasan, Provinsi kantor, DialogKebijakan dari keterangan. Tambah tes: sales membatalkan pesanan diajukan (demo), sales tak bisa simpan pesanan diajukan, inventory demo tidak melihat pesanan diajukan, supervisor demo tak memutus cuti inventory. Selesai bila tes baru dan lama lulus.
6. Perbarui `PROGRESS.md` dan `docs/KEPUTUSAN.md`.

## Risiko

- Produksi (per 2026-12-08): 0 pesanan, belum ada akun inventory atau kurir, jadi 047 dan 048 tidak mengubah data yang ada. Tetap dibandingkan skema dan diuji rollback dulu.
- 047: layar inventory yang memanggil `customers()` atau fungsi analisa invoker akan menerima lebih sedikit baris. Pesanan dibatalkan sebelum siap angkut hilang dari daftar gudang begitu dibatalkan (memang tidak perlu disiapkan lagi).
- 048: setiap pembaruan pesanan `diajukan` oleh non-sistem kini ditolak. Bila ada fungsi lain yang memperbarui pesanan diajukan tanpa `app.alur_sistem`, ia akan gagal; tes G lama menjadi penjaganya. BM kehilangan hak ubah item pesanan diajukan lewat API (tidak dipakai app).
- 049: isi awal bergantung pada mutu `customers.provinsi` di produksi (400 customer); uji rollback harus melaporkan nilai yang terisi sebelum diterapkan.

## KEPUTUSAN DIPERLUKAN

1. **047, cakupan baca Inventory (hak akses data customer).** Opsi A: baris customer penuh untuk customer yang punya pesanan gudang (rancangan ini, pola 042). Opsi B: Inventory tidak membaca tabel customers sama sekali; nama dan alamat lewat view atau fungsi ringkas. B lebih ketat tetapi mengubah empat kueri relasi di app. Rekomendasi: A.
2. **048, menutup hak yang sekarang ada.** Sales tidak bisa lagi menarik pesanan diajukan ke draft, dan BM/supervisor tidak bisa lagi mengubah item pesanan diajukan lewat API. Opsi: tutup keduanya (rekomendasi, sesuai "tidak bisa mengubah setelah diajukan"), atau biarkan tarik ke draft selama tahap 0.
3. **048, batas Batalkan oleh pemilik.** K-005 menyebut "selama belum disetujui"; app saat ini hanya mengizinkan saat menunggu BM (tahap 0). Opsi: selama `diajukan` di tahap mana pun (rekomendasi, sesuai permintaan "belum disetujui penuh"), atau hanya tahap 0 (BM yang sudah menyetujui tidak dilangkahi).
4. **049, menulis data cabang produksi.** Opsi: isi provinsi dari customer bila nilainya tunggal (rekomendasi), atau biarkan semua null dan Owner mengisi dari layar.

Rekomendasi (bukan krusial): tanpa jendela waktu untuk riwayat pesanan Inventory; bila nanti diminta, tambah baris `kebijakan`, bukan angka di fungsi.
