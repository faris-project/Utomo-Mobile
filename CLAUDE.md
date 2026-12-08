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

## Tim agen (`.claude/agents/`)
- `pm` mengoordinasi dan memutuskan; `market-researcher` meriset pasar; `flutter-architect` merancang; `flutter-dev` menulis kode dan debugging; `scenario-tester` mensimulasikan pengguna; `qa-reviewer` meninjau terakhir.
- Agen hanya aktif bila pemilik memanggilnya (menyebut namanya atau memintanya eksplisit). Sesi utama tidak mendelegasikan ke agen sendiri. Agen yang dipanggil boleh memanggil agen lain di timnya sesuai alur (mis. `pm` ke `qa-reviewer`).
- Alur: riset (bila fitur baru) → architect (bila menyentuh skema atau struktur) → dev → scenario-tester → qa-reviewer → perbarui `PROGRESS.md`.
- Keputusan: `pm` mewakili pemilik dan memutuskan sendiri semua hal pengembangan dan pengujian lokal yang ada dalam konteks proyek dan tidak mengganggu proyek lain. Keputusan sensitif (RLS, hak akses, alur bisnis, dependensi besar) tetap diputuskan `pm` tetapi ditandai untuk ditinjau. Semuanya dicatat di `docs/KEPUTUSAN.md`.
- Yang selalu menunggu persetujuan pemilik: deploy, penerapan migrasi ke produksi, commit, push, data atau layanan produksi, rahasia. Pengajuan deploy wajib dilampiri laporan perubahan dan hasil testing. Pertanyaan dikumpulkan dan diajukan sekali dalam rekap bernomor di akhir satu set pekerjaan, bukan satu per satu.
- Telegram (`tools/tanya_telegram.py`) ditunda; rekap disampaikan lewat laporan akhir `pm`. Token Telegram tetap di `~/.config/utomo-telegram.env`, bukan di repo. Jangan kirim rahasia atau data pelanggan lewat Telegram.
- Agen boleh membaca proyek lain di `/home/faris/Projects` sebagai acuan, hanya baca. Mengedit proyek lain ditolak di `.claude/settings.json`. Berkas rahasia dan `RT Mobile Data` tidak boleh dibuka.
- Hook di `.claude/settings.json` menjalankan `dart format` otomatis tiap berkas `.dart` diubah.
- `PROGRESS.md` besar: baca bagian terbaru saja.
