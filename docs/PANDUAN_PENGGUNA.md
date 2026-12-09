# Panduan penggunaan Utomo Mobile

Panduan ini untuk pengguna aplikasi per peran. Diagram memakai Mermaid, jadi tampil otomatis di GitHub, VS Code (dengan ekstensi Mermaid), atau Obsidian. Bagian "Catatan keakuratan" di akhir menjelaskan hal yang belum diperiksa langsung di aplikasi.

Isi:

1. [Dasar yang sama untuk semua peran](#1-dasar-yang-sama-untuk-semua-peran)
2. [Alur besar: dari customer sampai barang terkirim](#2-alur-besar-dari-customer-sampai-barang-terkirim)
3. [Sales](#3-sales)
4. [Supervisor](#4-supervisor)
5. [Branch Manager (BM)](#5-branch-manager-bm)
6. [Regional Manager (RM)](#6-regional-manager-rm)
7. [Owner](#7-owner)
8. [Inventory](#8-inventory)
9. [Kurir](#9-kurir)
10. [HR](#10-hr)
11. [Alur gagal kirim dan retur](#11-alur-gagal-kirim-dan-retur)
12. [Pertanyaan yang sering muncul](#12-pertanyaan-yang-sering-muncul)
13. [Catatan keakuratan](#13-catatan-keakuratan)

## 1. Dasar yang sama untuk semua peran

### Masuk dan sandi
- Akun dibuat oleh atasan lewat menu Kelola user. Aplikasi tidak punya pendaftaran sendiri.
- Akun baru memakai sandi sementara. Setelah masuk pertama kali muncul dialog ganti sandi yang tidak bisa ditutup: isi sandi lama, lalu sandi baru (minimal 12 karakter dan harus berbeda). Pilihannya hanya ganti atau keluar.
- Ganti sandi lagi kapan saja lewat ikon akun di pojok kanan atas, Profil saya.
- Lupa sandi: hubungi atasan yang mengelola akunmu. Belum ada alur lupa sandi lewat email.
- Layar login juga punya "Mode uji coba" dengan data tiruan. Dipakai untuk latihan, bukan untuk pekerjaan nyata.

### Navigasi
- Menu utama ada di bawah (ponsel) atau di samping (layar lebar, mulai 600 px). Menu yang tampil berbeda per peran, lihat tabel di bawah.
- Ikon akun di pojok kanan atas berisi: Profil saya (data pribadi, ganti sandi), Cuti dan izin, dan Keluar.

| Menu | Sales | Supervisor | BM | RM | Owner | Inventory | Kurir | HR |
|---|---|---|---|---|---|---|---|---|
| Beranda | ya | ya | ya | ya | ya | ya | ya | ya (beranda HR) |
| Customer | ya | ya | ya | ya | ya | tidak | tidak | tidak |
| Stok | tidak | ya | ya | lihat saja* | lihat saja* | ya | tidak | tidak |
| Pesanan | ya | ya | ya | ya | ya | ya | ya | tidak |
| Pengiriman | tidak | ya | ya | tidak | ya | ya | ya | tidak |
| Analisa | tidak | ya | ya | ya | ya | tidak | tidak | tidak |
| Kelola | tidak | ya | ya | tidak | ya | tidak | tidak | tidak |
| Karyawan, Kehadiran, Cuti, Kebijakan | tidak | tidak | tidak | tidak | lewat Kelola | tidak | tidak | ya |

\* Lihat catatan keakuratan.

### Absensi
Sales, Supervisor, dan BM memakai kartu Absensi hari ini di Beranda: tekan masuk saat mulai kerja dan pulang saat selesai. Tombol Riwayat menampilkan riwayat sendiri (Saya) dan, untuk Supervisor dan BM, riwayat tim (Tim).

### Cuti, sakit, dan izin
Semua peran kecuali HR dan Owner mengajukan sendiri lewat ikon akun, Cuti dan izin.

```mermaid
flowchart LR
  A["Karyawan: ikon akun, Cuti dan izin, Ajukan"] --> B["Pilih jenis, tanggal, alasan"]
  B --> C{"Status: Menunggu"}
  C --> D["Atasan memutuskan"]
  D -->|Setuju| E["Jatah berkurang sesuai jenis"]
  D -->|Tolak| F["Pengajuan ditolak"]
  G["HR melihat semua pengajuan, tanpa tombol putus"] -.-> C
```

- Yang memutuskan: Supervisor untuk anggota timnya, BM untuk bawahan di cabangnya (termasuk Inventory dan Kurir, yang tidak punya Supervisor), Owner untuk tingkat atas.
- Jenis cuti dan jatahnya diatur HR atau Owner di Kebijakan. Sisa jatah tampil di Cuti dan izin.
- Sesudah mengajukan, sisa jatah sudah berkurang walau status masih Menunggu. Itu belum berarti disetujui.

## 2. Alur besar: dari customer sampai barang terkirim

```mermaid
flowchart TD
  subgraph Sales
    S1["Pilih customer di menu Customer"] --> S2["Tombol Pesan: isi produk dan jumlah"]
    S2 --> S3["Simpan sebagai Draft"]
    S3 --> S4["Ajukan"]
  end
  subgraph Persetujuan
    S4 --> P1{"Tingkat 1: BM"}
    P1 -->|Setuju| P2{"Tingkat 2: RM"}
    P2 -->|Setuju| P3{"Tingkat 3: Owner"}
    P3 -->|Setuju| D["Status Disetujui"]
    P1 -->|Tolak dan alasan| T["Ditolak"]
    P2 -->|Tolak dan alasan| T
    P3 -->|Tolak dan alasan| T
    T --> S3
  end
  subgraph Inventory
    D --> I1["Perlu disiapkan: scan rak, isi jumlah"]
    I1 --> I2["Konfirmasi siap angkut"]
    I2 --> I3["Buat pengiriman, pilih kurir, atur urutan"]
    I3 --> I4["Scan muatan, lalu Berangkat"]
  end
  subgraph Kurir
    I4 --> K1["Menuju tujuan"]
    K1 --> K2{"Hasil"}
    K2 -->|Terkirim| K3["Omzet diakui, stok berkurang"]
    K2 -->|Gagal| K4["Alur gagal kirim, bagian 11"]
  end
```

Status pesanan:

```mermaid
stateDiagram-v2
  [*] --> Draft
  Draft --> Diajukan: Sales mengajukan
  Diajukan --> Disetujui: BM, RM, dan Owner setuju
  Diajukan --> Ditolak: salah satu menolak, alasan wajib
  Diajukan --> Dibatalkan: pemilik membatalkan sebelum BM setuju
  Ditolak --> Draft: Sales merevisi
  Disetujui --> Dibatalkan: pembatalan disetujui BM, atau retur gagal kirim
  Disetujui --> [*]: Terkirim
```

Aturan yang perlu diingat:
- Setelah diajukan, isi pesanan (item dan jumlah) terkunci untuk semua orang. Mau mengubah: pesanan harus ditolak atau dibatalkan, lalu diajukan ulang.
- Omzet diakui saat barang berstatus Terkirim, bukan saat disetujui.

## 3. Sales

**Menu:** Beranda, Customer, Pesanan.

### Tugas harian
```mermaid
flowchart TD
  A["Masuk, tekan absensi masuk"] --> B["Beranda: cek pengajuan pulang dari kurir dan customer perlu dihubungi"]
  B --> C["Customer, tab Retensi: urutkan yang terlambat"]
  C --> D["Hubungi lewat WhatsApp atau kunjungi"]
  D --> E{"Customer order?"}
  E -->|Ya| F["Pesan atau Pesan ulang"]
  F --> G["Ajukan pesanan"]
  E -->|Tidak| H["Catat dan lanjut ke customer berikut"]
  G --> I["Pesanan: pantau status"]
  I --> J["Akhir hari: absensi pulang"]
```

### Customer
- **Customer baru:** tombol di Customer, lalu isi nama, alamat, lokasi, dan produk yang dipakai. Simpan.
- **Retensi:** kelompok Terlambat, Jatuh tempo, Sesuai, dan Belum pernah order. Angkanya menghitung hari sejak order terakhir terhadap jeda biasa customer itu.
  - Hubungi lewat WhatsApp.
  - Pesan ulang untuk mengisi pesanan dari daftar belanja customer.
- Kotak cari dan filter kembali kosong saat kamu pindah menu.

### Membuat pesanan
1. Dari Customer, buka satu customer, lalu Pesan.
2. Pilih produk dan jumlah. Harga mengikuti harga cabang dan kampanye yang berlaku.
3. Simpan sebagai Draft. Draft masih bisa diubah.
4. Tekan Ajukan. Sesudah ini isi pesanan terkunci.
5. Pantau di menu Pesanan. Pesanan Ditolak memuat alasan; buat revisi lalu ajukan lagi.

### Membatalkan pesanan
- Selama status Diajukan dan BM belum menyetujui, tombol Batalkan tersedia dengan alasan wajib.
- Setelah BM menyetujui, pembatalan tidak tersedia untukmu. Minta atasan menolaknya di tingkat berikutnya, atau ajukan pembatalan bila pesanan sudah Disetujui penuh (diputuskan BM).

### Jika kurir mengajukan pulang
Beranda menampilkan permintaan pulang untuk pesananmu. Kamu punya batas waktu menjawab (bawaan 3 jam, diatur BM, antara 1 dan 12 jam). Detail di [bagian 11](#11-alur-gagal-kirim-dan-retur).

| Pilihan | Akibat |
|---|---|
| Setuju, batalkan | Pesanan Dibatalkan, kurir pulang |
| Setuju, tunda | Pesanan kembali ke "perlu disiapkan" setelah retur diterima |
| Tolak, alasan wajib | Kurir mendapat satu percobaan tambahan. Maksimal 2 kali menolak. |
| Tidak menjawab sampai batas waktu | Pesanan batal otomatis |

## 4. Supervisor

**Menu:** Beranda, Customer, Stok, Pesanan, Pengiriman, Analisa, Kelola.

Supervisor memimpin sekelompok Sales dan **tidak** ikut menyetujui pesanan.

```mermaid
flowchart TD
  A["Beranda: ringkasan tim"] --> B["Analisa, tab Sales: siapa yang kurang kunjungan atau omzet"]
  B --> C["Kelola, Rekap kehadiran: hadir, terlambat, alpa"]
  C --> D["Cuti dan izin, tab Putus: setujui atau tolak anggota tim"]
  D --> E["Pesanan: pantau pesanan tim"]
  E --> F{"Perlu batalkan pesanan yang sudah disetujui?"}
  F -->|Ya| G["Ajukan pembatalan, alasan wajib"]
  G --> H["BM memutuskan"]
```

- **Analisa:** tab Wilayah (peta dan sebaran customer, potensi dan penetrasi) dan tab Sales (monitoring per sales).
- **Absensi tim:** di Beranda, Riwayat, pilih Tim.
- **Cuti:** tab Putus di Cuti dan izin berisi pengajuan anggota tim.
- **Pembatalan pesanan Disetujui:** diajukan oleh kamu atau Sales dengan alasan, **diputuskan BM**. Yang mengajukan tidak boleh memutuskan sendiri.
- **Stok:** terima barang, hitung stok (opname), dan label. Lihat [bagian 8](#8-inventory).

## 5. Branch Manager (BM)

**Menu:** Beranda, Customer, Stok, Pesanan, Pengiriman, Analisa, Kelola.

BM adalah persetujuan **tingkat 1** untuk semua pesanan cabangnya, dan pengelola utama satu cabang.

```mermaid
flowchart TD
  A["Beranda: antrean menunggu persetujuan, angka cabang"] --> B["Pesanan, filter Diajukan"]
  B --> C{"Periksa customer, produk, jumlah, harga"}
  C -->|Setuju| D["Lanjut ke RM tingkat 2"]
  C -->|Tolak| E["Isi alasan, pesanan kembali ke Sales"]
  A --> F["Cuti dan izin, tab Putus: bawahan, termasuk Inventory dan Kurir"]
  A --> G["Kelola: harga cabang, tim sales, user, kehadiran, batas jawab pulang"]
  A --> H["Pembatalan pesanan Disetujui yang diajukan Sales atau Supervisor"]
  H --> I{"Setujui pembatalan atau Tolak"}
```

### Yang dikelola di menu Kelola
| Entri | Fungsi |
|---|---|
| Harga cabang | Harga produk dan kampanye khusus cabangmu |
| Tim sales | Menugaskan sales ke supervisor |
| Kelola user | Tambah akun, ubah peran, aktif atau nonaktif, sesuai peran yang boleh kamu kelola |
| Rekap kehadiran | Hadir, terlambat, alpa tim |
| Batas jawab pulang | Berapa jam sales menjawab pengajuan pulang kurir (1 sampai 12 jam, bawaan 3) |

### Persetujuan pesanan
- Buka Pesanan; tab sudah memfilter Diajukan.
- Setujui meneruskan ke tingkat berikutnya. Tolak wajib beralasan dan mengembalikan pesanan ke Sales.
- BM tidak mengubah isi pesanan. Kalau jumlah perlu diubah, tolak dengan alasan, lalu Sales merevisi dan mengajukan lagi.
- Pembatalan pesanan yang sudah Disetujui: kamu yang memutuskan (Setujui pembatalan atau Tolak). Pesanan yang sudah berangkat tidak bisa dibatalkan di sini; pakai jalur retur.

## 6. Regional Manager (RM)

**Menu:** Beranda, Customer, Pesanan, Analisa (dan Stok baca-saja, lihat catatan).

RM mengawasi beberapa cabang. Ia hanya melihat cabang yang ditugaskan Owner kepadanya.

```mermaid
flowchart LR
  A["Beranda: bandingkan cabang tugasan"] --> B["Analisa: Wilayah dan Sales, filter per kantor atau area"]
  B --> C["Pesanan: yang sudah disetujui BM menunggu RM"]
  C --> D{"Setujui tingkat 2?"}
  D -->|Setuju| E["Lanjut ke Owner"]
  D -->|Tolak| F["Alasan wajib, kembali ke Sales"]
```

- Persetujuan tingkat 2 hanya berlaku untuk pesanan cabang yang ditugaskan kepadamu.
- Filter kantor dan area di Beranda dan Analisa membantu membandingkan cabang. Provinsi tiap kantor diisi Owner.
- **Omzet per cabang:** di Beranda, tepat di bawah grafik omzet bulanan, ada satu kartu per cabang tugasanmu: omzet terkirim bulan ini, persen perubahan dari periode sama bulan lalu, dan garis tren enam bulan. Urutan dari omzet terbesar. Sentuh satu kartu untuk menyaring Beranda ke cabang itu; kartu hilang selama filter kantor aktif dan muncul lagi saat filter dikosongkan. Tidak tampil bila hanya ada satu cabang.

## 7. Owner

**Menu:** Beranda, Customer, Pesanan, Pengiriman, Analisa, Kelola (dan Stok baca-saja, lihat catatan).

Owner melihat semua cabang, memberi persetujuan **tingkat 3** (terakhir), dan mengatur seluruh data referensi.

```mermaid
flowchart TD
  A["Beranda: omzet, cabang, antrean"] --> B["Pesanan: tingkat 3 setelah BM dan RM"]
  B --> C{"Setuju?"}
  C -->|Setuju| D["Status Disetujui, masuk antrean Inventory"]
  C -->|Tolak| E["Alasan wajib"]
  A --> F["Kelola: produk, user, kebijakan, cabang"]
  A --> G["Analisa: bandingkan cabang dan wilayah"]
```

**Omzet per cabang:** sama seperti RM, tetapi untuk semua cabang. Satu kartu per cabang di bawah grafik omzet bulanan, diurut dari terbesar, dengan garis tren enam bulan. Sentuh kartu untuk melihat satu cabang saja. Daftar "Perbandingan cabang" lebih ke bawah tetap ada untuk rincian pesanan masuk, menunggu, dan macet.

### Menu Kelola milik Owner
| Kelompok | Entri | Fungsi |
|---|---|---|
| Produk dan harga | Pengaturan produk | SKU, harga dasar, harga cabang, kampanye |
| Tim dan akun | Tim sales, Kelola user, Riwayat akun | Penugasan, akun dan peran, jejak siapa mengubah akun apa |
| Karyawan dan kehadiran | Rekap kehadiran, Data karyawan, Kebijakan HR | Data HR, surat peringatan, jenis cuti, jam masuk, hari libur, status kerja |
| Logistik | Alasan gagal kirim, Kebijakan angka | Daftar alasan dan apakah dihitung sebagai percobaan; batas angka seperti berapa hari customer terlihat oleh kurir |
| Cabang | Provinsi kantor | Dasar pengelompokan perbandingan per area |

Prinsip: daftar nilai (jenis cuti, alasan gagal kirim) disimpan sebagai data. Menambah atau menonaktifkan nilai cukup lewat menu ini tanpa rilis aplikasi. Nilai yang tidak dipakai lagi dinonaktifkan, tidak dihapus, supaya riwayat tetap terbaca.

## 8. Inventory

**Menu:** Beranda, Stok, Pesanan, Pengiriman.

Inventory bekerja dari pesanan yang sudah Disetujui di cabangnya. Inventory tidak punya tab Customer dan hanya melihat customer yang punya pesanan itu.

```mermaid
flowchart TD
  A["Beranda: antrean gudang"] --> B["Pesanan, Perlu disiapkan"]
  B --> C["Siapkan barang: Scan QR rak"]
  C --> D["Isi jumlah per produk"]
  D --> E{"Cocok?"}
  E -->|Ya| F["Konfirmasi siap angkut"]
  E -->|Rusak atau kurang| G["Isi alasan, tidak dikonfirmasi"]
  F --> H["Pengiriman: Buat pengiriman"]
  H --> I["Ketuk pesanan siap kirim sesuai urutan tujuan, pilih kurir"]
  I --> J["Saat muat: Scan QR atau Ketik kode, Konfirmasi muatan"]
  J --> K["Berangkat"]
  K --> L["Barang pulang menunggu diterima: Terima retur"]
```

### Menyiapkan barang
1. Pesanan, tab Perlu disiapkan, buka pesanan.
2. Scan QR rak. Jika kamera tidak tersedia, ketik kode produk.
3. Isi jumlah yang diambil per produk, lalu **Konfirmasi siap angkut**.
4. Salah konfirmasi atau barang ternyata rusak: **Batalkan siap angkut** dengan alasan.

### Membuat pengiriman
1. Pengiriman, Buat pengiriman.
2. Di daftar Pesanan siap kirim, ketuk pesanan berurutan. Urutan ketukan menjadi urutan tujuan.
3. Pilih kurir (hanya kurir aktif), lalu buat.
4. Saat muat: Scan QR pesanan atau Ketik kode, lalu Konfirmasi muatan. Jumlah tidak cocok akan ditandai.
5. Tekan **Berangkat**.
6. Kurir berhalangan: **Ganti kurir** dengan alasan. Pengiriman batal: **Batalkan pengiriman**.

### Terima retur
Barang yang pulang (gagal kirim) tampil di "Barang pulang, menunggu diterima". Tekan Terima, isi jumlah baik dan jumlah rusak per barang. Stok bertambah hanya sebesar jumlah baik; yang rusak masuk karantina.

### Stok
- **Terima barang:** catat barang masuk.
- **Hitung stok:** opname.
- **Label:** cetak label barang.
- Setiap produk menampilkan pesanan yang sedang menunggu barang itu.

## 9. Kurir

**Menu:** Beranda, Pesanan, Pengiriman.

Kurir hanya menjalankan pengiriman yang disusun Inventory. Kamu hanya melihat customer yang sedang atau baru kamu antar (default 3 hari terakhir).

```mermaid
flowchart TD
  A["Beranda: Menunggu dimuat, Sedang di jalan, Terkirim, Gagal"] --> B["Pengiriman: buka pengirimanmu"]
  B --> C["Tujuan nomor 1 dari daftar"]
  C --> D["Navigasi: buka aplikasi peta"]
  D --> E{"Tiba di tujuan"}
  E -->|Barang diterima| F["Terkirim"]
  E -->|Tidak bisa diserahkan| G["Gagal kirim: alasan dari daftar, foto lokasi, GPS otomatis"]
  G --> H{"Percobaan ke berapa?"}
  H -->|1 atau 2| C
  H -->|3, atau kendala kendaraan atau cuaca| I["Ajukan pulang"]
  F --> J{"Masih ada tujuan?"}
  J -->|Ya| C
  J -->|Tidak| K["Selesai, kembali ke gudang"]
  I --> L["Tunggu keputusan Sales, lalu pulang dan serahkan barang ke Inventory"]
```

### Mencatat hasil per tujuan
- **Navigasi:** membuka aplikasi peta ke lokasi customer. WhatsApp ke customer juga tersedia dari tujuan.
- **Terkirim:** tekan setelah barang diterima. Terbuka lembar **Bukti terima**; pesanan tidak menjadi Terkirim sebelum bukti tersimpan. Isinya mengikuti aturan pesanan:
  - **Tanda tangan layar:** isi nama penerima, minta penerima menggoreskan tanda tangan di kotak, tekan **Simpan dan tutup**. Dipakai bila aturan pesanan mengizinkan.
  - **Foto lembar basah:** untuk pesanan di atas batas materai atau bila cabang mematikan tanda tangan layar. Penerima menandatangani surat jalan (di atas materai Rp10.000 bila pesanan melewati batas), lalu kamu memotret lembar itu.
  - Lokasi dicatat bila izin diberikan; bila tidak dijawab, bukti tetap tersimpan setelah beberapa detik.
  - Setelah tersimpan, tombol **Cetak bukti terima** muncul di tujuan itu. Bukti tidak bisa diubah atau dihapus.
- **Gagal kirim:** wajib memilih alasan dari daftar (toko tutup, penerima tidak ada, alamat salah atau tidak ketemu, customer menolak, kendala kendaraan atau cuaca), mengambil foto lokasi, dan GPS tercatat otomatis. Tekan **Simpan percobaan**. Gagal kirim sekali ketuk tidak diterima.
- Kendala internal (kendaraan, cuaca) tidak dihitung sebagai percobaan.
- **Ajukan pulang:** muncul setelah 3 percobaan terhitung, atau setelah ada catatan kendala internal.
- Jika Sales menolak pengajuan pulang, kamu mendapat satu percobaan tambahan. Setelah Sales menolak 2 kali, kamu boleh pulang tanpa persetujuan.

## 10. HR

**Menu:** Beranda, Karyawan, Kehadiran, Cuti, Kebijakan.

HR satu untuk semua cabang. HR tidak melihat data penjualan, stok, atau pesanan.

```mermaid
flowchart TD
  A["Beranda HR: kelengkapan data, kalender libur"] --> B["Karyawan: lengkapi data HR"]
  B --> C["Detail karyawan: data pribadi, penggajian, surat peringatan"]
  C --> D{"Perlu surat peringatan?"}
  D -->|Ya| E["Terbitkan SP1, SP2, atau SP3"]
  E --> F["Surat dapat dibatalkan, karyawan membacanya di Profil saya"]
  A --> G["Kehadiran: rekap hadir, terlambat, alpa"]
  A --> H["Cuti: lihat semua pengajuan"]
  A --> I["Kebijakan: jenis cuti, jam masuk, hari libur, status kerja"]
```

### Karyawan
- Daftar karyawan dengan bilah kelengkapan data. Buka satu karyawan untuk melengkapi data HR dan bagian penggajian (bank dan rekening).
- **Surat peringatan:** Terbitkan, pilih jenis, isi alasan. Yang sudah terbit dapat dibatalkan. Aplikasi menampilkan peringatan bila menerbitkan SP3 tanpa SP sebelumnya, tetapi tidak memblokir keputusanmu.

### Cuti
HR melihat semua pengajuan (tab Semua) tetapi **tidak** memiliki tombol Setuju atau Tolak. Keputusan ada di atasan langsung.

### Kebijakan
Jenis cuti dan jatahnya, jam masuk, hari libur nasional, dan status kerja. Menambah libur atau jenis cuti baru cukup lewat sini.
- Beranda HR menampilkan kartu "Kalender libur masih kosong" saat tahun berikutnya belum diisi.
- Libur nasional 2027 yang sudah dimasukkan perlu dicocokkan dengan SKB resmi. Cuti bersama tidak ikut dimasukkan; tentukan sendiri apakah dipakai.

## 11. Alur gagal kirim dan retur

```mermaid
flowchart TD
  K1["Kurir catat percobaan 1, 2, 3 dengan foto, GPS, alasan"] --> K2["Kurir: Ajukan pulang"]
  K2 --> S{"Sales memutuskan dalam batas waktu"}
  S -->|Setuju, batalkan| B["Pesanan Dibatalkan, kurir pulang"]
  S -->|Setuju, tunda| T["Kurir pulang, pesanan kembali ke Perlu disiapkan setelah retur diterima"]
  S -->|Tolak dan alasan| R["Kurir dapat 1 percobaan tambahan"]
  R --> K2
  S -->|Tidak menjawab sampai batas waktu| A["Batal otomatis"]
  A --> P
  B --> P["Barang pulang, Inventory: Terima retur"]
  T --> P
  P --> ST["Stok bertambah sebesar jumlah baik, rusak ke karantina"]
```

| Pihak | Tugas |
|---|---|
| Kurir | Maksimal 3 percobaan per tujuan, masing-masing wajib bukti. Lalu ajukan pulang. |
| Sales | Putuskan sebelum batas waktu. Setelah 2 penolakan, kurir boleh pulang tanpa persetujuan. |
| BM | Mengatur batas waktu jawab per cabang (1 sampai 12 jam, bawaan 3). |
| Inventory | Terima retur per barang: jumlah baik dan rusak. |
| Owner | Mengatur daftar alasan gagal kirim dan apakah dihitung sebagai percobaan. |

Aturan omzet: omzet diakui saat Terkirim. Pesanan yang gagal atau batal tidak perlu menarik omzet.

## 12. Pertanyaan yang sering muncul

**Pesananku ditolak, apa yang harus kulakukan?**
Buka pesanan, baca alasan penolakan, buat revisi, lalu ajukan lagi.

**Kenapa aku tidak bisa mengubah jumlah setelah mengajukan?**
Isi pesanan terkunci setelah diajukan supaya yang disetujui sama dengan yang dikirim. Tolak atau batalkan, lalu ajukan ulang.

**Menu Customer tidak ada.**
Inventory dan Kurir memang tidak memilikinya. Kurir hanya melihat customer di tujuan pengirimannya.

**Sisa cuti sudah berkurang padahal belum disetujui.**
Jatah berkurang sejak pengajuan, sebelum disetujui.

**Kamera tidak bisa dipakai saat scan.**
Pakai Ketik kode di layar yang sama.

**Layar putih saat pertama dibuka di web.**
Aplikasi web sekitar 1,3 MB dan butuh beberapa detik untuk dimuat pertama kali.

**Akun baru tidak bisa dibuat dari aplikasi.**
Pembuatan akun dilakukan atasan lewat Kelola user, bukan pendaftaran sendiri.

## 13. Catatan keakuratan

Panduan ini disusun dari kode aplikasi, dokumen `docs/SOP_GAGAL_KIRIM.md`, `docs/KEPUTUSAN.md`, dan migrasi SQL. Belum dicek langsung di layar aplikasi per peran, karena ekstensi Chrome tidak terhubung saat panduan ditulis. Bagian yang perlu dicek ulang saat menjalankan aplikasi:

1. **Stok baca-saja untuk Owner dan RM** (tabel menu): diputuskan di K-005 (A-025), tetapi kode menu yang saya baca memberi Stok hanya untuk BM, Supervisor, dan Inventory.
2. **Absensi untuk Inventory dan Kurir** (K-005 A-012): kode peran yang saya baca hanya mengaktifkan absensi untuk Sales, Supervisor, dan BM.
3. **Tiga tingkat persetujuan (BM, RM, Owner):** dari migrasi 024 dan 025. Cabang tanpa RM yang ditugaskan mungkin tidak bisa melewati tingkat 2; belum saya periksa.
4. **Entri Kelola Supervisor:** saya hanya menyebut yang pasti (rekap kehadiran dan, bila ada, Kelola user). Isi persisnya mengikuti peran yang boleh ia kelola.
5. **Migrasi 045 sampai 050** (pesanan terkunci, batalkan oleh pemilik, Inventory terbatas, provinsi cabang) belum diterapkan ke produksi. Perilaku yang menyangkut bagian itu baru berlaku setelah migrasi diterapkan.
6. **Notifikasi** belum ada. Sales melihat pengajuan pulang dari Beranda, tidak lewat push.
7. **Revisi pesanan Ditolak:** diagram status menggambarkan Ditolak kembali ke Draft untuk direvisi. K-013 hanya menyebut "tolak lalu ajukan ulang"; langkah persis di layar (edit pesanan yang sama atau buat pesanan baru) belum saya periksa.
8. **Pengembalian jatah cuti** saat pengajuan ditolak belum diperiksa; jangan mengandalkan keterangan jatah sampai dicek.
9. **Pembayaran** (tunai di tempat, piutang) belum dimodelkan.
