# Arah desain Utomo Mobile

Dirangkum dari `app/lib/ui/theme.dart` dan grafik di `app/lib/ui/grafik.dart`. Bila kode berubah, perbarui berkas ini.

## Prinsip

Aplikasi kerja harian untuk sales, inventory, kurir, dan manajer. Isinya angka dan antrean, jadi tampilannya bersih, padat informasi, dan tenang: putih, garis tipis, satu warna merek. Tidak ada gradien (kecuali kartu angka utama), bayangan tebal, atau dekorasi yang tidak membawa informasi.

## Gerak dan interaksi (diperbarui 2026-12-12)

Arah baru: tetap bersih dan padat informasi, tetapi terasa hidup. Semua gerak berhenti bila `MediaQuery.disableAnimations` aktif.

- `Muncul` (`komponen.dart`): isi memudar dan naik 14 px dalam 320 ms. Item daftar dan kartu Beranda masuk berurutan (tunda 45 ms per item, maksimal 8 langkah). Dipakai pada pergantian menu, `DaftarKartu`, `StripAngka`, `KartuGrafik`, `KartuAngka`, dan formulir login.
- `Sentuh` (`komponen.dart`): kartu yang bisa diketuk naik 2 px dengan bayangan saat kursor di atasnya, mengecil ke 98,5% saat ditekan. Dipakai pada `KartuBaris` dan `KartuAngka` yang punya `onTap`.
- Peralihan halaman: `FadeForwardsPageTransitionsBuilder` di semua platform (`theme.dart`). Ripple memakai `InkSparkle`.
- Rangka muat (`RangkaDaftar`) berkedip lembut selama memuat; bukan animasi tak berujung karena berhenti saat data datang.
- Satu-satunya gradien: kartu angka utama (`KartuAngka(utama: true)`), gelap dengan sentuhan warna merek 38% di sudut kanan atas, untuk menandai angka terpenting layar. Tidak ada gradien di tempat lain.
- Kartu punya bayangan diam sangat tipis (elevasi 0,5); bayangan jelas hanya muncul saat sorot kursor. Radius kontrol 14, kartu 16.
- Snackbar gelap, indikator tab selebar label.

## Warna

| Peran | Nilai | Dipakai untuk |
|---|---|---|
| Merek | `#DD232E` | Tombol utama, fokus input, tab aktif. Bukan untuk data. |
| Teks | `#1A1A1A` | Teks utama |
| Baik | `#2E7D32` | Status baik, perubahan naik |
| Perhatian | `#9A5B00` | Menunggu, perlu ditinjau |
| Buruk | `#8E1B1B` | Gagal, ditolak, perubahan turun. Merah tua, sengaja berbeda dari merah merek |
| Netral | `#616161` | Teks sekunder, status netral |
| Garis | `#DADDE0` | Batas kartu dan pemisah |
| Isian | `#F1F3F4` | Latar input dan sorotan baris |

Semua warna teks lolos kontras 4,5:1 terhadap putih. Warna status selalu disertai label atau ikon, tidak pernah berdiri sendiri.

## Tipografi dan bentuk

- Skala: judul halaman 20, judul bagian 16, isi 14, keterangan 12. Angka utama 26 tebal.
- Radius 8 untuk kontrol dan kartu, 12 untuk dialog dan lembar bawah.
- Kartu: putih, garis 1 px, tanpa bayangan.
- Target sentuh minimal 44 px.

## Grafik

- Satu rona abu-biru yang menggelap mengikuti nilai atau tahap (`#9AA5B1` sampai `#2B3640`). Merah merek tidak dipakai untuk data.
- Batang tipis, sudut atas membulat 4 px, garis bantu sangat pucat, sumbu seminimal mungkin.
- Setiap grafik interaktif: sentuh atau arahkan ke satu bulan atau tahap untuk melihat nilainya. Nilai yang sama selalu tertulis juga di luar sorotan, supaya tidak ada angka yang hanya muncul saat disorot.
- Diagram alur memakai batang berurutan, bukan donat atau pai: warna status gagal validator pembedaan buta warna (hijau dan kuning selisih 4,3), sedangkan batang berurutan dengan jumlah tertulis tidak bergantung pada warna.
- Satu rentang waktu untuk seluruh dashboard (bulan berjalan dan 12 bulan terakhir). Tidak ada tombol rentang per grafik.
- Omzet diakui saat pesanan Terkirim; pesanan masuk dihitung dari persetujuan penuh, dan keduanya diberi label berbeda.

## Tata letak

- Kolom isi maksimal 1100 px untuk dashboard manajemen, 800 px untuk peran lain.
- Di bawah 760 px kartu bertumpuk; di atasnya dua kolom (grafik tren 3 bagian, alur pesanan 2 bagian).
- Urutan Beranda: cakupan, angka utama, grafik, perlu perhatian, perbandingan, rincian.
