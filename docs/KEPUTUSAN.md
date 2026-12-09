# Log keputusan

Dicatat oleh agen `pm`. Tinjau seluruh daftar ini sebelum deploy.

- **Jenis:** KRUSIAL (keamanan data atau menyimpang dari permintaan; ditanyakan ke pemilik lewat Telegram) atau OTOMATIS (diputuskan sesuai rekomendasi).
- **Status:** berlaku, menunggu jawaban, atau dibatalkan.
- Jangan menulis rahasia, kunci, atau data pelanggan di sini.

## Rekap pra-deploy

Diisi `pm` sebelum menyatakan pekerjaan siap deploy.

- Jumlah keputusan: -
- Krusial dijawab pemilik: -
- Otomatis yang paling layak ditinjau: -
- Masih menunggu jawaban: -

## Entri

Format tiap entri:

```
### K-001 · 2026-12-07 · <judul singkat>
- Jenis: KRUSIAL | OTOMATIS
- Konteks: <mengapa keputusan ini muncul>
- Opsi: <A, B, ...>
- Pilihan: <yang dipilih> karena <alasan>
- Diputuskan oleh: pemilik (Telegram) | otomatis sesuai rekomendasi
- Status: berlaku | menunggu jawaban | dibatalkan
- Dampak: <berkas atau bagian aplikasi yang terpengaruh>
```

### K-001 · 2026-12-07 · Persiapan presentasi client: audit dulu, perbaikan sesudahnya
- Jenis: OTOMATIS
- Konteks: Pemilik minta app siap presentasi besok pagi; tidak ada berkas brief terpisah, jadi acuannya PROGRESS.md dan arahan pemilik (otomatisasi seluruh proses bisnis, efisien di database, backend, front end).
- Opsi: A) langsung memperbaiki; B) audit Chrome per peran dan audit efisiensi dulu, lalu perbaiki per prioritas
- Pilihan: B karena temuan jadi daftar tertulis (docs/AUDIT_PRESENTASI.md, docs/AUDIT_EFISIENSI.md) dan perbaikan bisa diurutkan menurut dampak ke presentasi.
- Diputuskan oleh: otomatis sesuai rekomendasi
- Status: berlaku
- Dampak: hanya dokumen audit; belum ada perubahan kode.

### K-002 · 2026-12-07 · Batas malam ini: tanpa migrasi produksi, commit, atau deploy
- Jenis: OTOMATIS (mengikuti aturan tetap)
- Konteks: Perbaikan malam ini bisa menyentuh skema.
- Pilihan: perbaikan yang butuh migrasi produksi hanya ditulis dan diuji rollback, lalu ditanyakan ke pemilik (KRUSIAL); commit, push, deploy menunggu persetujuan pemilik.
- Diputuskan oleh: otomatis sesuai aturan
- Status: berlaku

### K-003 · 2026-12-07 · Pengujian hanya lewat localhost; deploy menunggu persetujuan pemilik
- Jenis: KRUSIAL (arahan langsung pemilik)
- Konteks: Pemilik menegaskan semua uji lewat localhost dan deploy hanya setelah ia menyetujui besok.
- Pilihan: semua uji Chrome memakai `flutter run -d chrome` atau build lokal di localhost; tidak membuka web produksi untuk uji; tidak ada deploy.
- Diputuskan oleh: pemilik (instruksi langsung)
- Status: berlaku
- Dampak: semua agen berikutnya wajib diberi aturan ini di prompt.

### K-004 · 2026-12-07 · Migrasi keamanan/RLS (B-012, B-013, B-014, B-016)
- Jenis: KRUSIAL
- Konteks: Audit efisiensi menemukan sales bisa mengubah pesanan.total dan cabang_id lewat API, spatial_ref_sys kemungkinan bisa ditulis, BM/supervisor bisa menghapus profil, dan RLS lambat. Web live masih mode demo.
- Opsi: A) tulis dan uji rollback migrasi 045, terapkan hanya setelah pemilik setuju; B) tunda sampai setelah presentasi
- Pilihan: A. Migrasi 045 ditulis dan diuji rollback; diterapkan ke produksi hanya setelah pemilik menyetujui secara eksplisit.
- Diputuskan oleh: pemilik (chat, 2026-12-08)
- Status: berlaku (penerapan ke produksi masih menunggu persetujuan terpisah)
- Dampak: supabase/migrations/045_*.sql, tes SQL.

### K-005 · 2026-12-08 · Keputusan alur bisnis dari audit presentasi (menunggu pemilik)
- Jenis: KRUSIAL (mengubah alur bisnis/hak akses)
- Konteks: scenario-tester meminta keputusan: A-012 absensi untuk Inventory/Kurir; A-017 pemutus cuti Inventory/Kurir; A-018 sales ubah pesanan setelah diajukan tanpa Batalkan; A-023 Terkirim tanpa bukti serah terima; A-024 status pesanan saat kurir berangkat; A-025 Owner/RM tanpa tab Stok; A-026 ambang persetujuan; A-028 SP3 bisa langsung; A-031 akun dibuat lewat Supabase.
- Pilihan: pemilik menyerahkan ke rekomendasi (chat, 2026-12-08). Diputuskan otomatis:
  - A-012 ya, kartu absensi untuk Inventory dan Kurir (bila RLS menolak, masuk daftar migrasi, tidak malam ini).
  - A-017 BM memutus cuti Inventory/Kurir; baris pengajuan menampilkan "menunggu BM" dan penjelasan jatah. Perubahan hak di server hanya bila lewat migrasi 045 (tidak diterapkan otomatis).
  - A-018 kunci Ubah setelah diajukan dan tambah Batalkan oleh pemilik selama belum disetujui; penegakan di server ditunda ke migrasi terpisah.
  - A-023 pesan jadi "Jumlah tidak cocok"; bukti serah terima wajib ditunda (fitur baru).
  - A-024 status "Dalam pengiriman" ditunda (ubah alur status, butuh migrasi).
  - A-025 Owner dan RM dapat tab Stok baca-saja.
  - A-026 tampilkan "menunggu X hari" dan perbaiki kata "omzet"; ambang nilai ditunda.
  - A-028 peringatan di UI bila SP3 tanpa SP sebelumnya, tidak memblokir; PDF ditunda.
  - A-031 tidak membangun pembuatan akun dari app; dijelaskan sebagai proses admin di catatan presenter.
- Diputuskan oleh: otomatis sesuai rekomendasi (didelegasikan pemilik)
- Status: berlaku
- Dampak: UI saja malam ini; ditunda = daftar pasca-presentasi.

### K-006 · 2026-12-08 · Audit Chrome ternyata dijalankan di web workers.dev, bukan localhost
- Jenis: OTOMATIS (pencatatan pelanggaran K-003)
- Konteks: prompt audit menyebut dua opsi; laporan menyatakan sasaran web demo yang sudah di-deploy (mode demo, data tiruan, tanpa data produksi). Tidak ada perubahan data.
- Pilihan: temuan dipakai karena versi online = main 9e8ff3a; verifikasi perbaikan diulang di localhost.
- Status: berlaku

### K-007 · 2026-12-08 · Izin otomatis kecuali deploy
- Jenis: KRUSIAL (arahan langsung pemilik)
- Konteks: Pemilik menyatakan hanya deploy yang menunggu persetujuannya; hal lain (commit, push, penerapan migrasi) boleh langsung dikerjakan.
- Pilihan: commit dan push (fetch dulu, tanpa force, tidak menimpa GitHub) dan migrasi ke produksi boleh dilakukan setelah lolos uji rollback, perbandingan skema produksi, dan QA. Deploy web tetap hanya atas persetujuan eksplisit pemilik. Rahasia (env, kunci, keystore) tidak pernah ikut commit.
- Diputuskan oleh: pemilik (chat, 2026-12-08)
- Status: berlaku. Menggantikan batas "tanpa commit/migrasi produksi" di K-002; K-003 (uji lewat localhost) tetap.

### K-008 · 2026-12-08 · Pelonggaran .claude/settings.json atas permintaan pemilik
- Jenis: KRUSIAL (perizinan)
- Pilihan: hapus deny `git push`, `supabase db push`, `supabase migration up`. Tetap diblokir: `supabase functions deploy`, `wrangler deploy`, `wrangler pages deploy`, baca `.env*` dan env Telegram.
- Diputuskan oleh: pemilik (meminta langsung mengedit, chat 2026-12-08)
- Status: berlaku

### K-009 · 2026-12-08 · Izin otomatis untuk perintah rutin (kurangi permintaan persetujuan)
- Jenis: KRUSIAL (perizinan), atas permintaan pemilik
- Pilihan: di `.claude/settings.json` proyek (tidak memengaruhi proyek lain) ditambah `defaultMode: acceptEdits` dan daftar `allow` untuk flutter, dart, python3, git (status/diff/log/fetch/add/commit/push origin main), supabase db push/migration up, perintah baca berkas, psql, Chrome localhost. Tidak diizinkan: git push --force, git reset --hard, rm, deploy (tetap deny), membaca .env.
- Diputuskan oleh: pemilik (chat, 2026-12-08)
- Status: berlaku

### K-010 · 2026-12-08 · B-013 spatial_ref_sys dan B-016 RLS tidak dikerjakan malam ini
- Jenis: OTOMATIS (menunda, tidak mengubah apa pun)
- Konteks: spatial_ref_sys milik supabase_admin, REVOKE oleh postgres tidak berefek (terbukti rollback); memindahkan PostGIS ke schema extensions invasif ke kolom geography. B-016 tidak bisa diukur (400 customer, 0 pesanan) dan tidak bisa dibuktikan ekuivalen per peran.
- Pilihan: tunda keduanya; tanyakan dukungan Supabase untuk B-013; ukur B-016 setelah data nyata ada. Tidak ada perubahan skema untuk kedua item.
- Diputuskan oleh: otomatis sesuai rekomendasi (menunda adalah pilihan paling tidak berisiko)
- Status: berlaku

### K-011 · 2026-12-08 · Fase B: A-017, A-018, A-028 dilaksanakan sesuai K-005 (SENSITIF)
- Jenis: OTOMATIS, ditandai sensitif (hak akses dan alur bisnis)
- Konteks: K-005 sudah memutuskan ketiganya; rancangan di docs/rancangan/RANCANGAN_047_dst.md.
- Pilihan: A-017 tanpa migrasi (private.pemutus_cuti sudah mengizinkan BM; demo diselaraskan ke aturan server, UI menulis "menunggu BM"). A-018 ditegakkan di server lewat migrasi 048 (pesanan diajukan terkunci, tidak bisa ditarik ke draft, fungsi batalkan_pesanan oleh pemilik hanya saat status diajukan). A-028 peringatan di UI bila SP3 tanpa SP sebelumnya, tidak memblokir; ekspor PDF tetap ditunda (K-005; butuh paket pdf dan format surat dari HR).
- Status: berlaku. Migrasi 048 hanya diuji lokal/rollback, belum diterapkan ke produksi.

### K-012 · 2026-12-08 · Inventory membaca baris customer terbatas, tanpa view (SENSITIF)
- Jenis: OTOMATIS, sensitif (RLS)
- Pilihan: migrasi 047 mengikuti pola 042: Inventory hanya melihat pesanan disetujui (dan dibatalkan yang barangnya pernah keluar gudang) dan customer yang punya pesanan itu; relasi nama customer tetap dipakai. Alasan: pola sudah terbukti di 042, tanpa objek baru.
- Status: berlaku (belum diterapkan ke produksi)

### K-013 · 2026-12-08 · Batalkan pesanan hanya saat status diajukan; BM tidak mengubah item (SENSITIF)
- Jenis: OTOMATIS, sensitif (alur bisnis)
- Pilihan: sesuai K-005 "selama belum disetujui" dibaca sempit: hanya saat menunggu BM. Setelah BM menyetujui, pembatalan oleh pemilik tidak tersedia (jalur Tolak oleh penyetuju tetap). Item pesanan tak bisa diubah siapa pun sesudah diajukan; revisi lewat tolak lalu ajukan ulang.
- Status: berlaku

### K-014 · 2026-12-08 · Provinsi cabang (migrasi 049)
- Jenis: OTOMATIS
- Pilihan: kolom provinsi nullable; diisi dari customer hanya bila cabang punya tepat satu provinsi; sisanya diisi Owner lewat policy cabang_write. Penerapan ke produksi tetap menunggu persetujuan.
- Status: berlaku

### K-015 · 2026-12-08 · Batal oleh pemilik: K-013 dipertahankan, kode diselaraskan (SENSITIF)
- Jenis: OTOMATIS, sensitif (alur bisnis)
- Konteks: scenario-tester menemukan 048, demo, dan UI sempat mengizinkan batal di tahap mana pun, bertentangan dengan K-013.
- Pilihan: K-013 (hanya status diajukan dan tahap_setuju = 0) karena lebih sempit dan tidak melangkahi BM yang sudah setuju. 048, G27, demo, dan UI diselaraskan.
- Status: berlaku

### K-016 · 2026-12-08 · Migrasi 050 validasi draft (SENSITIF)
- Jenis: OTOMATIS, sensitif (RLS/trigger)
- Konteks: uji G30 membuktikan draft kosong bisa diajukan lewat update langsung (pemindahan customer lintas cabang dan qty <= 0 sudah tertolak).
- Pilihan: trigger `cek_pesanan_ajukan` (insert harus draft; ajukan butuh item), tanpa SECURITY DEFINER. Uji rollback lulus; belum diterapkan.
- Status: berlaku

### K-017 · 2026-12-08 · Uji rollback di produksi untuk migrasi 047-050
- Jenis: OTOMATIS (mengikuti arahan pemilik "uji lokal atau rollback"; tidak ada Postgres lokal)
- Pilihan: satu transaksi berakhir ROLLBACK lewat supabase CLI; diverifikasi tanpa sisa data. Tidak ada COMMIT, db push, atau migration up.
- Status: berlaku

## Rekap pra-deploy (2026-12-08, sesi lanjutan)
- Jumlah keputusan: 17 (K-001 sampai K-017).
- Paling layak ditinjau: K-012 (Inventory baca customer terbatas), K-013/K-015 (batal hanya tahap 0, item terkunci setelah diajukan), K-016 (trigger 050), K-014 (provinsi terisi otomatis).
- Menunggu: persetujuan penerapan migrasi 045 sampai 050 ke produksi dan deploy web; lihat rekap di laporan akhir.

### K-018 · 2026-12-08 · Verifikasi catatan keakuratan Buku Panduan tertahan izin Bash
- Jenis: OTOMATIS (pencatatan hambatan; tidak ada perubahan kode)
- Konteks: Catatan 1, 2, 3, 4, 6 butuh pencarian kode, flutter run di Chrome, dan flutter test. Bash ditolak untuk `pm` dan `flutter-dev` (mode "don't ask"); Read saja tidak bisa mencari atau mendaftar folder. Tidak dicari jalan memutar.
- Pilihan: tidak menebak isi kode; nomor 1, 2, 3, 4, 6 dibiarkan terbuka. Nomor 5 dijawab dari dokumen: 045 sampai 050 diuji rollback di produksi (K-017, PROGRESS 2026-12-08), belum diterapkan.
- Status: diselesaikan sebagian oleh K-019 sampai K-021 (Bash pulih untuk perintah sederhana)

### K-019 · 2026-12-08 · K-005 A-025 dan A-012 diterapkan di kode (belum teruji, migrasi belum diterapkan)
- Jenis: OTOMATIS (menjalankan K-005 yang sudah diputuskan; menyentuh hak akses, jadi SENSITIF untuk ditinjau)
- Konteks: pemeriksaan kode menunjukkan `lihatStok` tidak memuat Owner dan RM, dan `bisaAbsen` serta `clock_in` tidak memuat Inventory dan Kurir (`miles`).
- Pilihan: Owner dan RM dapat Stok baca-saja per kantor lewat `cabangFilterProvider` (RLS `stok_select` memakai `cabang_visible`, tanpa perubahan). Migrasi 051 menambah `inventory` dan `miles` ke `clock_in`; RLS baca absensi tidak diubah. Tes SQL ditambah di `40_absensi.sql`.
- Status: berlaku; migrasi 051 belum diterapkan ke produksi (menunggu persetujuan pemilik). `flutter analyze` bersih; `flutter test` dan tes SQL belum jalan (lihat PROGRESS).

### K-020 · 2026-12-08 · Cabang tanpa RM tugasan: pesanan macet di tingkat 2 (KRUSIAL, menunggu pemilik)
- Jenis: KRUSIAL (mengubah alur persetujuan)
- Konteks: `setujui_pesanan` tingkat 2 hanya menerima RM yang ada di `rm_cabang` untuk cabang pesanan (migrasi 025). Owner tidak bisa menggantikan, jadi cabang tanpa RM tugasan tidak bisa melewati tingkat 2.
- Opsi: A) Owner boleh menyetujui tingkat 2 bila cabang tidak punya RM tugasan; B) tingkat 2 dilewati otomatis; C) wajibkan setiap cabang punya RM sebelum menerima pesanan (tanpa perubahan kode).
- Pilihan: belum diputuskan. Rekomendasi A (jejak persetujuan tetap tiga baris). UI juga perlu tahu cabang punya RM atau tidak (`giliranSetuju`).
- Status: menunggu jawaban

### K-021 · 2026-12-08 · Pesanan Ditolak bersifat final; panduan dikoreksi
- Jenis: OTOMATIS (temuan, tanpa perubahan kode)
- Konteks: tombol Ubah dan Ajukan hanya untuk Draft (`bisaDiedit`, `pesanan_detail.dart`), dan trigger melarang perubahan dari `ditolak` (migrasi 024, 048). Sales harus membuat pesanan baru. Jatah cuti kembali saat ditolak karena `saldo_cuti` hanya menghitung status menunggu dan disetujui (migrasi 037).
- Pilihan: Buku Panduan dikoreksi mengikuti perilaku ini; apakah Ditolak seharusnya bisa direvisi menjadi pertanyaan untuk pemilik.
- Status: berlaku

### K-022 · 2026-12-08 · Surat jalan dan bukti terima (SENSITIF: RLS, hak akses, alur bisnis)
- Jenis: KRUSIAL untuk butir 1, 2, 4, 5, 6, 7 rancangan (RANCANGAN_052_surat_jalan.md, "Keputusan diperlukan"); OTOMATIS untuk butir 3 dan rekomendasi non-krusial. Migrasi 052 dan 053 sudah diterapkan atas persetujuan pemilik; 054 ditulis, belum dijalankan dan belum diterapkan.
- Konteks: app sebelumnya menutup Terkirim lewat `selesaikanStop`. 054 mewajibkan bukti terima (trigger di database), jadi app harus memakai `terima_stop`.
- Pilihan (kode app): `terimaStop` menggantikan `selesaikanStop` di repository Supabase dan demo; lembar bukti terima (kanvas tanda tangan tanpa paket baru, foto lembar basah); metode yang ditawarkan mengikuti `aturan_terima` terkunci; tombol Cetak surat jalan untuk Inventory/Owner; dialog BM/Owner untuk batas materai dan sakelar layar per cabang lewat `atur_kebijakan_cabang`. `terimaStop` Supabase tidak mengirim `p_catatan` (tidak ada di UI). Query pesanan memakai hint relasi `profiles!sales_id` dan `profiles!siap_oleh` agar tidak ambigu di PostgREST.
- Dua tes lama (app_test) diperbarui karena tertinggal dari K-019, bukan kodenya.
- Status: kode berlaku di lokal; butir krusial menunggu jawaban pemilik, lihat rekap.

## Rekap pra-deploy (surat jalan dan bukti terima, 2026-12-08)
- Jumlah keputusan: 22 (K-001 sampai K-022). Paling layak ditinjau: K-022 (RLS baca bukti, BM mengatur batas materai, tanpa penghapusan bukti), K-020 (menunggu).
- Menunggu pemilik: terapkan 054 bersama rilis app (setelah tes rollback G34/G35 di produksi), deploy web, commit.

### K-023 · 2026-12-09 · Audit tampilan tablet dan PC
- Jenis: OTOMATIS (tampilan saja, tanpa logika, RLS, atau migrasi).
- Pilihan: lembar bawah dibatasi lebar 640 px lewat `bottomSheetTheme.constraints` (tempat bersama); tab dan filter kantor Analisa dibatasi 800 px lewat `KolomTengah`. Tampilan HP tidak berubah.
- Status: berlaku di lokal.
