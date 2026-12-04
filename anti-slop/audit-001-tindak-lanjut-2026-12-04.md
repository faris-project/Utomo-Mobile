# Tindak lanjut audit 001

Tanggal: 2026-12-04. Disetujui: semua nomor kecuali 13. Nomor 13 (logo login) akhirnya ikut dikerjakan karena pemilik mengirim logo asli setelahnya.

Verifikasi: `flutter analyze` bersih, 26 tes lulus (termasuk tampilan ponsel 360 untuk semua halaman admin dan alur sales), build web rilis berhasil, dan halaman login serta daftar customer dicek di Chrome (mode demo).

| No | Status | Yang dilakukan |
|---|---|---|
| 1 | Selesai | FAB dihapus. Tombol tambah ada di baris cari (customer) dan di baris saringan (pesanan). |
| 2 | Selesai | Status tampil sebagai titik berwarna + teks gelap (`LabelStatus`). Semua warna makna lolos 4,5:1. |
| 3 | Selesai | Tabel 8 kolom diganti baris dua tingkat per kecamatan, tanpa geser samping. |
| 4 | Selesai | Empat kartu lebar tetap diganti satu kartu ringkasan yang membagi lebar (2 atau 4 kolom). |
| 5 | Selesai | Komponen `StatusError`: kalimat biasa, tombol Coba lagi, rincian teknis disembunyikan. Dipakai di 7 tempat. |
| 6 | Selesai | `StatusKosong` memisahkan "belum ada" dari "tidak cocok filter". Spinner diganti `RangkaDaftar` (diam). |
| 7 | Selesai | Filter jadi satu baris (cari + tombol Filter + aksi). Kategori dan status di lembar bawah. Chip aktif muncul hanya bila ada. |
| 8 | Selesai | Pin: warna = status, huruf = kategori, area ketuk 44 px, legenda yang bisa dibuka. |
| 9 | Selesai | Catatan "Data uji coba" di Analisa dan Sales selama `DATA_UJI` aktif (bawaan aktif; matikan dengan `--dart-define=DATA_UJI=false`). |
| 10 | Selesai | Rail mulai 600 px. Daftar dibatasi 720 px, Analisa 800 px, di tengah. |
| 11 | Sebagian | Diukur ukuran bundel, bukan waktu muat. Lihat angka di bawah. |
| 12 | Selesai | Avatar dan ikon berulang dibuang. Detail customer memakai baris label-nilai. |
| 13 | Selesai | Logo asli dipakai di login. Ikon app dan aset pelengkap dibuat (daftar di bawah). |
| 14 | Sebagian | Skala teks 20/16/14/12 ditetapkan. Font tetap bawaan Material; menanam font butuh berkas font dari Anda. |
| 15 | Selesai | Kartu datar bergaris tipis, tint permukaan dimatikan, FAB dihapus. |
| 16 | Selesai | Satu warna merek (merah logo `#DD232E`), teks `#1A1A1A`, empat warna makna. Hal buruk memakai merah tua `#8E1B1B`. |
| 17 | Selesai | Baris customer: "Potensi Rp x/bln". |
| 18 | Selesai | Grafik dihapus. Tiap kecamatan punya batang omzet relatif. Paket `fl_chart` dibuang. |
| 19 | Selesai | Prioritas ekspansi di atas, ringkasan di bawahnya. |
| 20 | Selesai | Judul AppBar = nama halaman. Nama perusahaan pindah ke menu akun. |
| 21 | Selesai | Sales: bottom nav Customer, Pesanan, Peta. TabBar dan `beranda_sales.dart` dihapus. |
| 22 | Selesai | Gaya kolom input dipindah ke `InputDecorationTheme` (isian abu tipis, tanpa kotak). |
| 23 | Selesai | Hapus draft jadi ikon di AppBar berwarna bahaya. |
| 24 | Selesai | Hanya kata status yang diberi titik. Tanggal dan sales netral. |
| 25 | Selesai | WhatsApp bisa diketuk (buka wa.me, paket `url_launcher`). Sheet customer punya tombol Buat pesanan untuk sales. |
| 26 | Selesai | Tagline: "Customer, kunjungan, dan pesanan cabang". |

## Ukuran bundel web (diukur, build rilis)

| | Sebelum | Sesudah |
|---|---|---|
| `main.dart.js` | 3.833.786 B | 3.585.078 B (−6,5%) |
| `main.dart.js` gzip -9 | 1.117.274 B | 1.038.505 B (−7,1%) |
| `assets/` | 1.482.240 B | 1.521.997 B (+39.757 B, dua berkas logo) |

Belum diukur: waktu muat nyata, unduhan CanvasKit (sekitar 7 MB, tetap dari CDN) dan font Roboto.

## Aset logo yang dibuat

Sumber: gambar dari pemilik (`~/Downloads/Gemini_Generated_Image_r5qxjgr5qxjgr5qx.jpeg`, 1024 px). Tanda U diekstrak jadi PNG transparan bertepi halus; lockup (U + wordmark + Group) dipotong dari gambar yang sama.
- App: `assets/logo/logo_tanda.png`, `assets/logo/logo_lengkap.png`.
- Android: ikon klasik 5 kepadatan, ikon adaptif (latar putih, foreground tanda), ikon monokrom (tema Android 13), splash.
- iOS: semua ukuran `AppIcon` (opak, tanpa sudut membulat) dan gambar peluncuran.
- Web: favicon, ikon 192 dan 512, ikon maskable, manifest dan judul halaman.
- Ikon app memakai tanda U saja, karena wordmark tidak terbaca di 48 px.
- Resolusi sumber 1024 px dan tepi dihaluskan dari raster, bukan vektor asli. Untuk hasil tajam di cetak besar, minta berkas vektor (SVG atau AI) dari klien.
