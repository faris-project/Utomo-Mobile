# Rancangan migrasi 052 dst. (surat jalan dan bukti terima)

Tanggal 2026-12-08. Dasar: keputusan pemilik 1 sampai 7 (brief pm), A-023 di audit presentasi (ditunda di K-005), template `app/lib/ui/surat_jalan.dart`, migrasi 021, 026, 029, 030, 042, 045, 048, 050.
Rencana saja: belum ada kode atau migrasi yang ditulis, dan tidak ada yang diterapkan ke produksi. Sebelum penerapan, skema produksi dibandingkan dulu dengan `supabase/migrations` (produksi pernah menerima perubahan tanpa commit), terutama `konfirmasi_siap`, `selesaikan_stop`, `cek_transisi_pesanan`, `cek_pesanan_ajukan`, `atur_kebijakan`, `private.bukti_boleh_baca`, dan policy `storage.objects` untuk bucket `bukti-kirim`.

## 1. Tujuan dan batas

Masuk lingkup:
- Aturan tanda tangan penerima per pesanan (layar atau basah, materai atau tidak), dihitung dari `pesanan.total` dan kebijakan cabang, lalu dikunci saat siap angkut.
- Kebijakan bawaan global dan pengecualian per cabang, diatur Owner (semua) dan BM (cabangnya), tercatat di log.
- Bukti terima yang disimpan kurir yang ditugaskan, tidak bisa diganti, dan menjadi syarat Terkirim di database.
- Tombol cetak surat jalan (dan cetak ulang dengan tanda tangan layar), lembar bukti terima untuk kurir, dialog pengaturan untuk BM dan Owner.

Di luar lingkup (tidak diminta): antrean offline yang bertahan setelah app ditutup, layar riwayat log kebijakan, verifikasi materai asli, nominal materai sebagai kebijakan (tetap teks "Rp10.000" di PDF), pengiriman parsial, retensi atau penghapusan berkas bukti.

Fakta model yang membatasi kasus tepi:
- Tidak ada pengiriman parsial. `siapkan_item` menolak `qty_siap <> qty`, satu pesanan satu `pengiriman_stop` aktif (`pengiriman_stop_pesanan_aktif`), dan stop ditutup utuh `terkirim` atau `gagal`. Kolom "Kurang" di PDF tidak akan terisi dari data nyata.
- App belum punya mode offline (PROGRESS bagian 4).
- `kebijakan.nilai` bertipe `integer` (maks 2.147.483.647). Batas rupiah muat sampai sekitar Rp2,1 miliar.

## 2. Migrasi

Nomor terakhir di folder: `20261208000051_absensi_gudang.sql` (belum di-commit, bukan bagian tugas ini, tetapi nomornya sudah terpakai). Rancangan ini memakai **052, 053, 054**. Awalan tanggal mengikuti hari penulisan. Bila 051 dibuang atau diganti nomor sebelum migrasi ini ditulis, periksa ulang urutannya.

### 052 `kebijakan_cabang`

Infrastruktur kebijakan per cabang; belum menyentuh pesanan.

- `alter table kebijakan add column per_cabang boolean not null default false` (aturan 2: apakah boleh dikecualikan per cabang adalah sifat per kode).
- Isi dua kode baru:
  - `ttd_layar_aktif`: nilai 1, minimum 0, maksimum 1, `per_cabang = true`, keterangan "Tanda tangan penerima boleh digambar di layar HP kurir (1 = boleh, 0 = hanya tanda tangan basah)".
  - `batas_materai_rupiah`: nilai 20000000, minimum 0, maksimum 2000000000, `per_cabang = true`, keterangan "Nilai pesanan di atas angka ini wajib tanda tangan basah di atas materai".
- Tabel jarang `kebijakan_cabang (cabang_id uuid references cabang, kode text references kebijakan, nilai integer not null, diubah_oleh uuid references profiles, diubah_at timestamptz not null default now(), primary key (cabang_id, kode))`. Baris hanya ada bila berbeda dari bawaan (aturan 3).
- Tabel `kebijakan_log (id bigserial pk, kode text not null references kebijakan, cabang_id uuid null references cabang, nilai_lama integer, nilai_baru integer, oleh uuid not null, waktu timestamptz not null default now())`. `cabang_id` kosong = bawaan global; `nilai_baru` kosong = pengecualian dihapus (kembali ke bawaan). Indeks `(cabang_id, waktu desc)`.
- `private.nilai_kebijakan(p_kode text, p_cabang uuid) returns integer`, stable security definer: `coalesce(nilai kebijakan_cabang, nilai kebijakan)`. Pola sama dengan `private.jatah_efektif` (037).
- `atur_kebijakan(p_kode, p_nilai)` (`create or replace`, isi dari 042): tambah satu `insert into kebijakan_log` dengan nilai lama dan baru. Signature tetap.
- `atur_kebijakan_cabang(p_cabang uuid, p_kode text, p_nilai integer) returns void`, security definer:
  - Pemanggil: `private.bm_cabang(p_cabang)` (011: Owner aktif, atau BM aktif yang `cabang_id = p_cabang`). Peran lain ditolak.
  - Kode harus ada dan `per_cabang`; cabang harus ada.
  - `p_nilai` null: hapus baris pengecualian. Selain itu harus di antara `minimum` dan `maksimum` kode itu; `insert ... on conflict do update`. Bila nilai sama dengan bawaan, baris dihapus saja (menjaga tabel tetap jarang).
  - Selalu catat ke `kebijakan_log` bila nilai efektif berubah.
  - `revoke all ... from public, anon; grant execute ... to authenticated`.
- RLS:
  - `kebijakan_cabang`: `select` untuk `authenticated` `using (true)` (aturan 6: tabel referensi dibaca semua yang login), `revoke insert, update, delete`.
  - `kebijakan_log`: `select using (private.owner_aktif() or (cabang_id is not null and private.bm_cabang(cabang_id)))`, `revoke insert, update, delete` (ditulis hanya oleh fungsi).

### 053 `aturan_terima_pesanan`

Kolom kunci di pesanan, fungsi aturan, dan penguncian saat siap angkut.

- `alter table pesanan add column aturan_terima text check (aturan_terima in ('bebas', 'basah', 'basah_materai'))`, nullable.
  - `bebas`: layar atau basah, tanpa materai. `basah`: hanya basah, tanpa materai. `basah_materai`: basah di atas materai.
  - Kombinasi layar + materai tidak ada, sesuai keputusan 2. Nilai ini dibaca kode dengan percabangan, jadi `check` (aturan 5).
- `private.aturan_terima_hitung(p_cabang uuid, p_total numeric) returns text`:
  `case when p_total > nilai_kebijakan('batas_materai_rupiah', cabang) then 'basah_materai' when nilai_kebijakan('ttd_layar_aktif', cabang) = 1 then 'bebas' else 'basah' end`. Tidak ada angka di badan fungsi.
- `aturan_ttd(p_pesanan uuid) returns table (metode text[], materai boolean)`, stable security definer, grant ke `authenticated`:
  - Tidak mengembalikan baris bila `not private.lihat_pesanan(p_pesanan)` (042/047 sudah mencakup kurir, inventory, sales, manajemen).
  - Memakai `pesanan.aturan_terima` bila sudah terkunci; bila belum, menghitung dari kebijakan saat ini (pratinjau).
  - Pemetaan: `bebas` -> `{layar,basah}`, false; `basah` -> `{basah}`, false; `basah_materai` -> `{basah}`, true.
- `konfirmasi_siap` (`create or replace`, isi dari 026 tanpa perubahan lain): pada `update pesanan set siap_at ...` yang sudah memakai `app.alur_sistem`, tambah `aturan_terima = coalesce(o.aturan_terima, private.aturan_terima_hitung(o.cabang_id, o.total))`. Kunci hanya diisi sekali (lihat bagian 3 dan Keputusan 3).
- `cek_transisi_pesanan` (`create or replace`, salin dari 048): tambah `or new.aturan_terima is distinct from old.aturan_terima` ke daftar kolom alur yang ditolak untuk non-sistem.
- `cek_pesanan_ajukan` (`create or replace`, salin dari 050): untuk `INSERT` non-sistem, tolak bila `new.aturan_terima is not null`. Insert tidak lewat `cek_transisi_pesanan`, jadi celah ini harus ditutup di sini.
- Isi awal (memindahkan data dulu, aturan 9): untuk pesanan `status = 'disetujui' and siap_at is not null and terkirim_at is null`, isi `aturan_terima` dari kebijakan bawaan saat migrasi, dengan `app.alur_sistem` menyala. Pesanan yang sudah terkirim dibiarkan null (riwayat, tanpa bukti). Lihat Keputusan 4.

### 054 `bukti_terima`

- Tabel `bukti_terima`:
  - `id uuid pk`, `stop_id uuid not null unique references pengiriman_stop`, `pesanan_id uuid not null references pesanan`
  - `metode text not null check (metode in ('layar', 'basah'))` (aturan 5)
  - `nama_penerima text`, `ttd_path text`, `foto_path text`
  - `waktu timestamptz not null`, `lat double precision`, `lng double precision`, `jarak_m numeric(10,1)`
  - `dibuat_oleh uuid not null default auth.uid() references profiles`, `created_at timestamptz not null default now()`
  - `check ((metode = 'layar' and ttd_path is not null and length(trim(nama_penerima)) > 0 and foto_path is null) or (metode = 'basah' and foto_path is not null and ttd_path is null))`
  - `check ((lat is null) = (lng is null))`, rentang lat/lng seperti `percobaan_kirim`.
  - Indeks `pesanan_id`.
  - Materai tidak disimpan di sini: sudah ada di `pesanan.aturan_terima` (aturan 4).
- Tidak bisa diganti: `revoke insert, update, delete` dari `authenticated`, ditambah trigger `before update or delete` yang selalu `raise` (menutup jalur fungsi security definer di masa depan).
- RLS `select`: `private.lihat_pesanan(pesanan_id) or private.kurir_stop(stop_id) or private.gudang_stop(stop_id)`, sama dengan `percobaan_kirim` (Keputusan 1).
- Storage: **bucket `bukti-kirim` dipakai ulang**, tanpa bucket baru. Jalur `<pengiriman_id>/<stop_id>/terima-<ms>.png` (tanda tangan) atau `.jpg` (foto lembar).
  - Tulis: policy `bukti_kirim_tulis` dan `private.bukti_boleh_tulis` (030) sudah membatasi ke kurir pemilik pengiriman. Tidak diubah.
  - Ganti atau hapus: bucket ini tidak punya policy `update`/`delete`, jadi berkas tidak bisa ditimpa. Pastikan sama di produksi.
  - Baca: `private.bukti_boleh_baca` (`create or replace`) ditambah cabang `or exists (select 1 from bukti_terima b where p_path in (b.foto_path, b.ttd_path) and (lihat_pesanan(b.pesanan_id) or kurir_stop(b.stop_id) or gudang_stop(b.stop_id)))`.
- `terima_stop(p_stop uuid, p_metode text, p_nama text, p_ttd text, p_foto text, p_waktu timestamptz, p_lat double precision, p_lng double precision, p_catatan text default null) returns void`, security definer:
  1. Kunci stop `for update`, ambil pengiriman dan pesanan. Pemeriksaan sama dengan `selesaikan_stop` (030): kurir ditugaskan dan `kurir_aktif()`, pengiriman `berangkat`, stop `menunggu`, tidak ada `permintaan_pulang` menunggu. Tambah: pesanan `status = 'disetujui'`.
  2. `o.aturan_terima` wajib terisi ("Aturan tanda tangan belum terkunci; hubungi inventory").
  3. `p_metode` harus `layar` atau `basah`; `layar` hanya bila `aturan_terima = 'bebas'`. Pesan tolak menyebut "basah" atau "basah di atas materai".
  4. Berkas sesuai metode: jalur berawalan `<pengiriman>/<stop>/`, dan **ada di `storage.objects`** (`bucket_id = 'bukti-kirim'`). Tanpa ini kurir bisa mengirim jalur tanpa mengunggah apa pun.
  5. `waktu := greatest(g.berangkat_at, least(coalesce(p_waktu, now()), now()))`: jam HP yang maju dipotong ke waktu server, tanpa angka toleransi.
  6. `jarak_m` dihitung seperti `catat_percobaan` bila lokasi dikirim.
  7. Insert `bukti_terima`, lalu `perform selesaikan_stop(p_stop, true, p_catatan)`. Fungsi lama dipakai ulang apa adanya; `auth.uid()` tetap kurir yang sama.
- Trigger `before update of status on pengiriman_stop`: bila `new.status = 'terkirim'` dan `old.status <> 'terkirim'`, wajib ada `bukti_terima` untuk stop itu yang cocok dengan `pesanan.aturan_terima` (`metode = 'basah'` atau aturan `bebas`); kalau tidak, tolak "Terkirim butuh bukti terima sesuai aturan pesanan". Dengan begitu `selesaikan_stop(..., true)` yang dipanggil langsung (app lama) atau fungsi lain di masa depan tetap ditolak database. `selesaikan_stop` sendiri tidak diubah.
- Grant: `revoke all on function terima_stop(...) from public, anon; grant execute ... to authenticated`.

### Aturan tabel referensi CLAUDE.md, satu per satu

1. Daftar yang bisa bertambah: tidak ada daftar baru. Batas dan sakelar adalah angka di `kebijakan`. `aturan_terima` dan `metode` bukan daftar kebijakan (lihat 5).
2. Aturan per jenis jadi kolom: `per_cabang` di `kebijakan`. Batas rupiah dan sakelar tanda tangan layar ada di baris `kebijakan`, bukan literal di fungsi.
3. Pengecualian jarang: `kebijakan_cabang (cabang, kode, nilai)`. Tidak ada kolom baru di `cabang`. (`cabang.batas_pulang_jam` dari 031 adalah pola lama; tidak disentuh di sini.)
4. Angka turunan tidak disimpan: aturan efektif dihitung lewat `nilai_kebijakan`. `pesanan.aturan_terima` disimpan karena keputusan pemilik 4: ia potret yang sengaja dibekukan, bukan cache. Materai tidak disimpan ulang di `bukti_terima`.
5. `check` untuk nilai yang menentukan perilaku kode: `aturan_terima` (3 nilai) dan `metode` (2 nilai).
6. Pengatur: `atur_kebijakan` (Owner, bawaan) dan `atur_kebijakan_cabang` (Owner semua cabang, BM cabangnya). HR tidak terlibat karena ini kebijakan logistik, bukan HR. Klausul "tidak boleh untuk dirinya sendiri" berlaku untuk pengecualian per orang, jadi tidak relevan. BM yang mengatur cabangnya sendiri adalah keputusan pemilik 7 (lihat Keputusan 2).
7. Label dari tabel: dialog membaca `kebijakan.keterangan`. Label metode dan aturan memakai enum Dart karena nilainya aturan 5, sama seperti `PesananStatus`.
8. Nonaktif, bukan hapus: kode kebijakan tidak pernah dihapus. Baris `kebijakan_cabang` yang dihapus berarti "kembali ke bawaan", dan jejaknya ada di `kebijakan_log`.
9. Objek produksi yang dipakai banyak tempat: `pesanan` mendapat kolom nullable plus isi awal di migrasi yang sama (053). Uji rollback di produksi dulu, lalu terapkan.

## 3. Cara kerja kunci dan kasus tepi

| Kasus | Perilaku |
|---|---|
| Normal | `konfirmasi_siap` mengisi `aturan_terima` dari total terkunci (045) dan kebijakan cabang saat itu. Surat cetak, lembar kurir, `terima_stop`, dan trigger stop membaca kolom yang sama. |
| BM mengubah batas atau sakelar di tengah jalan | Pesanan yang sudah siap angkut tidak berubah. Pesanan yang belum siap memakai nilai baru saat dikonfirmasi. `aturan_ttd` sebelum siap hanya pratinjau. |
| Batal siap angkut (`batalkan_siap`) atau retur diterima (`terima_retur` mengosongkan `siap_at`), lalu siap lagi | Rekomendasi: kunci pertama dipertahankan (`coalesce`). Lembar lama yang sudah bermaterai tetap sah, dan total tidak bisa berubah. Lihat Keputusan 3. |
| Cetak ulang | Selalu boleh setelah siap. Isi ditentukan `aturan_terima`, jadi hasilnya sama. Setelah Terkirim dengan metode layar, cetak ulang mengisi PNG, nama, dan waktu dari `bukti_terima`. Untuk basah, foto lembar adalah buktinya; PDF tidak memuat foto. |
| Pesanan batal | Hanya bisa saat tidak di jalan (`pesanan_di_jalan`, 029), jadi tidak bertabrakan dengan stop yang sedang menunggu. `terima_stop` juga menolak status selain `disetujui`. `aturan_terima` tetap tersimpan sebagai riwayat. |
| Gagal kirim lalu dijadwalkan ulang | Stop baru, pesanan sama, kunci sama. Bukti melekat ke stop yang terkirim (`stop_id unique`). |
| Pengiriman parsial | Tidak didukung model (bagian 1). Bila nanti ada, bukti per stop sudah cocok. |
| Total 0 | `0 > batas` salah, jadi tanpa materai. Layar boleh bila sakelar aktif. Batas 0 membuat setiap pesanan bernilai > 0 wajib materai. |
| Pesanan lama yang sudah siap saat 053 diterapkan | Diisi dari kebijakan bawaan oleh migrasi (Keputusan 4). Pesanan terkirim lama tetap null. |
| Kurir offline atau sinyal putus | Tidak ada antrean offline. Gambar tanda tangan dan foto disimpan di memori lembar. Bila unggah atau RPC gagal, lembar tetap terbuka dengan tombol Coba lagi. Unggahan memakai nama berkas baru tiap percobaan, karena nama lama yang sudah terunggah akan ditolak (tidak ada upsert). Berkas yatim dari percobaan gagal dibiarkan. Waktu tanda tangan diambil dari HP saat menandatangani, lalu dipotong server (langkah 5). Bila app tertutup sebelum tersimpan, kurir mengulang (lembar basah masih ada di tangan). |
| Kurir lain, Owner, atau inventory mencoba menutup | Ditolak `terima_stop` (kurir ditugaskan saja) dan policy tulis storage. |
| Kirim ulang ganda | Kunci baris stop dan `unique (stop_id)`: yang kedua gagal "sudah diselesaikan". |

## 4. Perubahan app

### Model (`models/models.dart`)
- `Kebijakan`: tambah `perCabang` (bool).
- `enum AturanTerima { bebas, basah, basahMaterai }` dengan `kode`, `parse`, getter `bolehLayar`, `materai`, dan label singkat. Ini aturan 5, setara `PesananStatus`.
- `enum MetodeTtd { layar, basah }`.
- `Pesanan.aturanTerima` (`AturanTerima?`) dari `aturan_terima`; ikut `copyWith`.
- `PengirimanStop`: `aturanTerima` (dari relasi `pesanan`) dan `bukti` (`BuktiTerima?`).
- Kelas baru `BuktiTerima(stopId, metode, namaPenerima, ttdPath, fotoPath, waktu, jarakM)` dengan `fromJson`.

### Repository (`data/repository.dart`, Supabase, Demo)
- Hapus `selesaikanStop` dari antarmuka; ganti dengan `terimaStop(String stopId, {required MetodeTtd metode, Uint8List? ttdPng, Uint8List? foto, String? namaPenerima, required DateTime waktu, double? lat, double? lng})`.
  - Supabase: ambil `pengiriman_id` (pola `catatPercobaan`), unggah ke `bukti-kirim` dengan nama `terima-<ms>`, lalu rpc `terima_stop`.
  - Demo: periksa aturan yang sama (kurir ditugaskan, aturan pesanan, metode, berkas wajib, nama untuk layar), simpan `BuktiTerima` di map memori, lalu jalankan isi `selesaikanStop` lama. Seed demo (baris sekitar 148) dan `test/logic_test.dart` (3 pemanggilan) diubah ke `terimaStop` dengan metode basah dan bita contoh.
- `buktiTerima(String stopId) -> Future<BuktiTerima?>` dan `unduhBukti(String path) -> Future<Uint8List?>` (untuk PNG di PDF; demo mengembalikan bita yang disimpan). `urlBukti` dipakai ulang untuk gambar kecil.
- `kebijakan()`: pilih juga `per_cabang`. Demo: tambah dua kode baru dengan nilai yang sama dengan migrasi.
- `kebijakanCabang(String cabangId) -> Future<Map<String, int>>` (hanya pengecualian) dan `aturKebijakanCabang(String cabangId, String kode, int? nilai)` -> rpc `atur_kebijakan_cabang`. Demo: Owner semua, BM hanya cabangnya, null menghapus.
- Kueri pesanan dan pengiriman (`_kolomPesanan`, `_kolomPengiriman`): tambah `aturan_terima`, dan nama `siap_oleh` bila belum ada (untuk `inventoryNama` di PDF). Relasi stop: `bukti:bukti_terima(*)`.
- Demo `konfirmasiSiap`: isi `aturanTerima` dengan rumus yang sama dari `_kebijakan` dan pengecualian cabang demo, hanya bila belum ada.

### Provider (`providers.dart`)
- `kebijakanCabangProvider = FutureProvider.family<Map<String, int>, String>`.
- `buktiTerimaProvider = FutureProvider.family<BuktiTerima?, String>` (stopId), dipakai untuk cetak ulang dan tampilan.
- `_segarkan` di `gagal_kirim.dart` ikut meng-invalidate `buktiTerimaProvider`.
- `kebijakanProvider` tetap.

### Layar (tanpa kode di sini)
- **Lembar bukti terima** (berkas baru `ui/bukti_terima.dart`): dibuka dari tombol Terkirim di `AksiTujuanKurir`, yang kini tidak menutup langsung.
  - Baris aturan di atas: "Tanda tangan basah di atas materai", "Tanda tangan basah", atau pilihan Layar/Basah untuk `bebas`.
  - Layar: kanvas tanda tangan dari `CustomPaint` + `GestureDetector`, ekspor PNG lewat `PictureRecorder`, tanpa paket baru. Ada tombol Ulangi, kanvas kosong ditolak, dan isian nama penerima wajib.
  - Basah: foto lembar lewat `ambilFotoBukti` yang sudah ada, dengan pratinjau.
  - Lokasi dari `ambilLokasi()`; bila gagal, simpan tanpa lokasi.
  - Tombol Simpan dan tutup aktif hanya bila syarat terpenuhi. Galat tampil di lembar, isian tidak hilang.
  - Target sentuh 44 px, lembar radius 12 (DESIGN.md).
- **Kartu stop** (`pengiriman_page.dart`):
  - Untuk `bisaAturPengiriman` (Owner, Inventory): tombol "Cetak surat jalan" (pola `Printing.layoutPdf` di `pesanan_detail.dart`) dengan `materai: aturanTerima == basahMaterai`, nama kurir, alamat, dan nama inventory. Label kecil "Perlu materai" bila berlaku, supaya inventory menempelnya sebelum berangkat.
  - Stop terkirim: baris "Diterima <nama>, <jam>, tanda tangan layar/basah" dengan gambar kecil lewat `urlBukti`. Untuk metode layar ada tombol "Cetak bukti terima" (PDF dengan PNG).
- **Pengaturan BM** (`kelola_page.dart`, grup Logistik, di samping "Batas jawab pulang"): entri "Tanda tangan penerima" membuka dialog berisi sakelar tanda tangan layar dan isian batas materai (rupiah). Nilai bawaan ditampilkan di sampingnya, dengan tombol "Pakai bawaan" (kirim null). Owner memakai dialog yang sama dengan pilihan kantor dari `cabangAktif`.
- **DialogKebijakan** (Owner, bawaan): kode dengan `minimum = 0` dan `maksimum = 1` tampil sebagai sakelar, bukan isian angka. Aturannya umum, tanpa nama kode di Dart.

## 5. Uji SQL (`60_skenario_operasional.sql`, grup baru setelah G31)

Penyesuaian wajib di tes lama: setiap `selesaikan_stop(..., true)` (sekitar 12 tempat, G4 sampai G25) diganti helper `pg_temp.terkirim(stop)` yang memasukkan baris palsu ke `storage.objects` (sebagai pemilik transaksi, ikut rollback) lalu memanggil `terima_stop` metode basah. Semua grup lama harus tetap lulus.

- **G32 kebijakan cabang (052)**
  1. BM cabang A mengatur `batas_materai_rupiah` cabang A: OK, satu baris log. BM cabang B pada cabang A: ERR. Supervisor, inventory, kurir, sales, HR, RM: ERR.
  2. Owner mengatur cabang mana pun dan bawaan: OK, keduanya tercatat di log.
  3. Nilai di luar min/maks: ERR. Kode `kurir_customer_hari` (bukan `per_cabang`): ERR. Kode tak dikenal: ERR.
  4. Nilai sama dengan bawaan: tidak ada baris di `kebijakan_cabang`. Null: baris terhapus dan log mencatat `nilai_baru` kosong.
  5. Insert, update, atau delete langsung ke `kebijakan_cabang` dan `kebijakan_log` oleh `authenticated`: ERR. BM membaca log cabang lain: 0 baris.
- **G33 aturan dan kunci (053)**
  1. Total di bawah batas dan layar aktif menghasilkan `bebas`. Total di atas batas menghasilkan `basah_materai`. Total sama dengan batas menghasilkan `bebas`. Layar mati di bawah batas menghasilkan `basah`, di atas batas `basah_materai`. Total 0 menghasilkan `bebas`.
  2. `konfirmasi_siap` mengisi kolom. BM menurunkan batas sesudahnya: `aturan_ttd` dan kolom tidak berubah.
  3. `batalkan_siap` lalu siap lagi sesudah batas diubah: kolom tetap nilai pertama (sesuai Keputusan 3).
  4. Sales, BM, dan inventory meng-update `aturan_terima` langsung: ERR. Insert pesanan dengan `aturan_terima` terisi: ERR.
  5. `aturan_ttd` oleh sales lain, kurir yang tidak mengantar, atau inventory cabang lain: 0 baris. Pemilik, BM, inventory cabang, dan kurir yang mengantar: 1 baris.
  6. Isi awal: pesanan siap belum terkirim di data uji terisi, pesanan terkirim tetap null.
- **G34 bukti dan penutupan (054)**
  1. `selesaikan_stop(true)` tanpa bukti: ERR "butuh bukti terima".
  2. `basah_materai` dengan metode layar: ERR. Basah dengan foto yang ada di storage: OK, stop terkirim, `terkirim_at` terisi, omzet tercatat.
  3. `bebas` dengan layar: OK dengan PNG dan nama. Tanpa nama: ERR. Tanpa berkas di storage: ERR. Jalur ke stop lain: ERR.
  4. Kurir lain, inventory, dan Owner memanggil `terima_stop`: ERR. Kurir nonaktif: ERR. Pengiriman belum berangkat: ERR. Ada pengajuan pulang menunggu: ERR.
  5. `terima_stop` kedua untuk stop yang sama: ERR. Update atau delete `bukti_terima` oleh siapa pun, termasuk lewat security definer (trigger): ERR.
  6. Waktu dari HP di masa depan disimpan sebagai `now()`. Waktu sebelum berangkat disimpan sebagai `berangkat_at`.
  7. Stop terakhir terkirim membuat pengiriman `selesai` (perilaku lama tetap).
- **G35 baca bukti (054)**
  1. `bukti_terima` terbaca oleh pemilik pesanan, BM/supervisor cabang, Owner, RM yang ditugaskan, inventory cabang, dan kurir pengantar. Sales lain dan cabang lain: 0 baris.
  2. `storage.objects` untuk jalur bukti terima mengikuti hal yang sama (`bukti_boleh_baca`).
  3. Jumlah baris `percobaan_kirim` yang terlihat per peran sama sebelum dan sesudah 054.

Uji Flutter (demo): kurir menutup `basah_materai` dengan layar ditolak; basah tanpa foto ditolak; layar tanpa nama ditolak; BM mengatur cabang lain ditolak; kunci tidak berubah setelah batas diubah; PDF `materai: true` dihasilkan (tes contoh yang ada).

## 6. Langkah untuk flutter-dev

1. Tulis 052 dan G32. Selesai bila G32 dan seluruh grup lama lulus dalam transaksi rollback.
2. Tulis 053 dan G33. Selesai bila G33 lulus dan G24, G27, G30, G31 tetap lulus.
3. Tulis 054, helper `pg_temp.terkirim`, ganti pemanggilan `selesaikan_stop(true)` di tes lama, lalu G34 dan G35. Selesai bila seluruh `60_skenario_operasional.sql` lulus dan tidak ada data tersisa setelah rollback.
4. Model, repository (Supabase dan Demo), dan provider sesuai bagian 4. Selesai bila `flutter analyze` bersih dan `TMPDIR=$HOME/.cache/flutter-tmp flutter test` lulus dengan `logic_test.dart` yang sudah disesuaikan.
5. UI: lembar bukti terima, tombol cetak dan cetak bukti, dialog BM/Owner, sakelar di DialogKebijakan. Tambah tes demo di bagian 5. Selesai bila tes baru dan lama lulus dan alur diperiksa di Chrome localhost (K-003) untuk peran kurir, inventory, BM, dan Owner.
6. Perbarui `PROGRESS.md`, `docs/PANDUAN_PENGGUNA.md` (kurir dan inventory), dan `docs/KEPUTUSAN.md` (oleh pm).

## 7. Risiko

- **App lama berhenti bisa menutup Terkirim** begitu 054 diterapkan: trigger menolak `selesaikan_stop(true)` tanpa bukti. Migrasi 054 dan rilis app (web dan APK) harus berbarengan. Per 2026-12-08 produksi punya 0 pesanan dan belum ada akun kurir (RANCANGAN_047_dst), jadi dampak nyatanya kecil. Tetap cek ulang sebelum menerapkan.
- Isi awal 053 menulis kolom pesanan produksi. Uji rollback harus melaporkan berapa baris terisi.
- `terima_stop` bergantung pada `storage.objects`. Tes rollback di produksi menyisipkan baris palsu ke tabel itu di dalam transaksi (ikut batal). Bila tidak diizinkan, pemeriksaan keberadaan berkas hanya bisa diuji manual.
- Bucket `bukti-kirim` tanpa policy update/delete adalah syarat "tidak bisa diganti". Bila produksi punya policy tambahan di luar repo, jaminan itu gugur. Wajib dibandingkan.
- Grup tes lama berubah banyak (helper Terkirim). Salah ganti bisa menyembunyikan regresi. Bandingkan jumlah skenario sebelum dan sesudah.
- Batas rupiah dibatasi `integer` (maks Rp2 miliar). Bila pesanan bisa lebih besar, ubah `kebijakan.nilai` ke `bigint` di migrasi tersendiri (menyentuh `atur_kebijakan` dan model Dart).
- Materai fisik tidak bisa diverifikasi sistem. Buktinya hanya foto lembar, yang ditinjau manusia.
- Tanda tangan dan nama penerima adalah data pribadi pelanggan, dan desain ini sengaja tidak bisa dihapus (Keputusan 5).

## KEPUTUSAN DIPERLUKAN

1. **Siapa membaca bukti terima (RLS, data pelanggan).** A: sama dengan `percobaan_kirim`, yaitu yang melihat pesanan, inventory cabang, dan kurir pengantar (kurir tetap bisa membuka bukti miliknya tanpa batas hari, sama dengan foto percobaan). B: seperti A, tetapi kurir dibatasi `kurir_customer_hari`. **Rekomendasi A** (pola terbukti, tanpa fungsi baru). B lebih ketat dan hanya perlu satu fungsi tambahan.
2. **BM mengatur batas materai cabangnya sendiri (hak akses).** Ini sesuai keputusan pemilik 7. Catatan: BM juga penyetuju tingkat 1, jadi ia bisa menaikkan batas supaya pesanan besar lolos tanpa materai. A: seperti diputuskan, dibatasi `maksimum` kode (Rp2 miliar) dan terlihat di log Owner. B: Owner menurunkan `maksimum` di baris kebijakan sebagai pagar (butuh `atur_kebijakan` bisa mengubah maksimum, yang belum ada). **Rekomendasi A**, dan pertimbangkan B bila log menunjukkan penyalahgunaan.
3. **Siap angkut ulang (alur bisnis).** A: kunci pertama dipertahankan (lembar bermaterai lama tetap berlaku). B: kunci dihitung ulang setiap siap (perlu mengosongkan kolom di `kembalikan_stok` dan `terima_retur`). **Rekomendasi A**: lebih sedikit fungsi yang disentuh dan sesuai tujuan "aturan sama walau BM mengubah batas".
4. **Isi awal pesanan produksi (data produksi).** A: pesanan siap belum terkirim dikunci dengan kebijakan bawaan saat migrasi, lalu wajib bukti. B: dibiarkan null dan boleh Terkirim tanpa bukti (pengecualian lama, trigger mengizinkan bila `aturan_terima` null). **Rekomendasi A**. Hampir pasti 0 baris, tetapi B membuka celah permanen.
5. **Retensi dan penghapusan bukti (data pelanggan, penghapusan data).** Desain ini membuat bukti dan berkasnya tidak bisa diubah atau dihapus siapa pun lewat API. A: biarkan permanen (bukti hukum). B: tambah prosedur penghapusan oleh Owner untuk permintaan pelanggan (fitur baru). **Rekomendasi A** untuk sekarang, dicatat sebagai pertanyaan kebijakan privasi.
6. **Waktu penerapan (produksi).** 054 harus diterapkan bersama rilis app baru (web deploy dan APK). Kurir dengan APK lama tidak bisa menutup Terkirim. **Rekomendasi**: terapkan 052 dan 053 kapan saja (aman untuk app lama), lalu 054 hanya pada hari deploy app.
7. **Uji rollback yang menyisipkan `storage.objects` di produksi.** **Rekomendasi**: izinkan, sesuai pola K-017 (satu transaksi berakhir ROLLBACK).

Rekomendasi (bukan krusial):
- Nama penerima opsional untuk metode basah (nama tertulis di kertas). Tidak diwajibkan karena tidak diminta.
- Tanpa antrean offline. Coba lagi hanya selama lembar terbuka.
- Bawaan `ttd_layar_aktif = 1` (fitur aktif, cabang mematikan bila perlu).
- Cetak surat jalan dari kartu pengiriman (nama kurir sudah diketahui), bukan dari halaman penyiapan.
- Tanpa layar riwayat log kebijakan untuk saat ini. Data log sudah tersimpan dan terbaca Owner/BM lewat RLS.

### Draf entri untuk `docs/KEPUTUSAN.md` (dicatat pm)
K-0xx · Surat jalan dan bukti terima (SENSITIF: RLS, hak akses, alur bisnis). Jenis KRUSIAL untuk Keputusan 1, 2, 4, 5, 6, dan 7 di atas; OTOMATIS untuk Keputusan 3 dan bagian Rekomendasi. Status: menunggu. Dampak: migrasi 052 sampai 054, `pengiriman_page.dart`, `gagal_kirim.dart`, `kelola_page.dart`, berkas baru `bukti_terima.dart`, repository, dan tes G32 sampai G35.
