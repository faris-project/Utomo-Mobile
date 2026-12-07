# Aturan pengembangan Utomo Mobile

## Skema data: tabel referensi, bukan daftar yang ditulis keras
Berlaku untuk setiap migrasi, fungsi SQL, dan model app yang baru atau diubah.

1. **Daftar nilai yang bisa bertambah atau dikebijakan ulang jadi tabel referensi**, bukan `check (x in (...))`, bukan `if p in (...)` di fungsi, bukan `enum` di Dart. Contoh: jenis cuti, alasan gagal kirim, status kerja. Kolom pemakainya memakai foreign key ke tabel itu. Menambah nilai harus cukup dengan `insert`, tanpa migrasi dan tanpa rilis app.
2. **Aturan per jenis ikut jadi kolom di tabel referensi** (jatah, batas mundur, apakah dihitung, aktif), bukan angka literal di fungsi. Tidak ada angka kebijakan seperti 12 hari atau 7 hari yang ditulis di badan fungsi.
3. **Pengecualian per orang atau per cabang disimpan jarang**: satu tabel `(pemilik, kode, nilai)` yang barisnya hanya ada bila berbeda dari bawaan. Dilarang menambah satu kolom per jenis di `profiles` atau `cabang`.
4. **Angka turunan tidak disimpan**: saldo, sisa, jumlah terpakai dihitung dari tabel kejadian lewat fungsi. Simpan hanya kalau ada alasan kinerja yang terukur.
5. **Tetap `check` atau `enum` untuk hal yang bukan kebijakan**: status alur kerja (`menunggu`, `disetujui`, ...), peran akses (`user_role`), jenis kelamin, dan daftar yang dibaca kode dengan percabangan logika. Alasannya: nilai itu menentukan perilaku kode, bukan data yang diatur HR atau Owner.
6. **Yang mengatur tabel referensi harus jelas dan ada di fungsi `atur_*`**: Owner dan HR pusat untuk daftar dan bawaan, Owner dan HR sesuai cakupan untuk pengecualian per orang, tidak boleh untuk dirinya sendiri. Tabel referensi dibaca semua yang login, tulis hanya lewat fungsi (`revoke insert, update, delete`).
7. **Dropdown dan label di app dibaca dari tabel referensi** (provider), bukan dari enum Dart. Demo repository mengikuti bentuk yang sama.
8. **Jenis yang tak dipakai lagi dinonaktifkan (`aktif = false`), tidak dihapus**, supaya riwayat tetap terbaca.
9. Objek yang sudah ada di produksi dan dipakai lebih dari satu tempat dimigrasikan ke pola ini hanya lewat migrasi tersendiri yang memindahkan data dulu, lalu uji SQL di produksi dengan rollback, baru diterapkan.

## Umum
- Selesai satu pembaruan: perbarui `PROGRESS.md` dengan entri bertanggal.
- Sebelum menerapkan migrasi ke produksi, bandingkan skema produksi dengan `supabase/migrations` (produksi pernah menerima perubahan tanpa commit).
- Tes Flutter: `TMPDIR=$HOME/.cache/flutter-tmp flutter test` (`/tmp` tmpfs kecil).
