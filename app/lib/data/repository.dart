import 'dart:typed_data';

import 'package:material_ui/material_ui.dart' show TimeOfDay;

import '../models/cuti.dart';
import '../models/karyawan.dart';
import '../models/models.dart';

/// Satu-satunya pintu data untuk UI. Ada dua implementasi:
/// [DemoRepository] (data tiruan) dan SupabaseRepository.
abstract class Repository {
  Future<Profile?> currentProfile();
  Future<Profile> login(String email, String password);
  Future<void> logout();

  /// Sales hanya mendapat customer miliknya; role lain mengikuti cakupan RLS.
  Future<List<Customer>> customers({bool milikSaya = false, String? cabangId});

  Future<void> addCustomer(CustomerBaru c, Profile oleh);

  /// Check-in kunjungan. Mengembalikan jarak (meter) dan apakah valid (<= 100 m).
  Future<({double jarakM, bool valid})> checkIn(
    Customer c,
    LokasiAman lokasi,
    Profile oleh,
  );

  /// Absensi hari ini milik user yang login, atau null bila belum clock in.
  Future<Absensi?> absensiHariIni();
  Future<void> clockIn(LokasiAman lokasi, Profile oleh);
  Future<void> clockOut(LokasiAman lokasi, Profile oleh);

  /// Riwayat absensi: milik sendiri, atau [tim] = anggota tim di bawahnya (RLS membatasi).
  Future<List<Absensi>> riwayatAbsensi({bool tim = false});
  Future<List<KunjunganRiwayat>> riwayatKunjungan({bool tim = false});
  Future<List<AnggotaTim>> tim();

  /// Supervisor dan sales yang bisa ditata (BM: cabangnya; owner: semua).
  Future<List<AnggotaTim>> semuaTim();
  Future<void> setAtasan(String salesId, String? atasanId);

  Future<List<WilayahStat>> analisaWilayah({
    DateTime? dari,
    DateTime? sampai,
    String? cabangId,
  });
  Future<List<SalesStat>> monitoringSales({DateTime? dari, DateTime? sampai});

  /// Katalog untuk pesanan: hanya yang aktif. [semua] untuk layar pengaturan.
  /// Harga di hasil mengikuti [cabangId] (kosong = harga dasar).
  Future<List<Produk>> produk({bool semua = false, String? cabangId});

  /// Tambah SKU baru (id kosong) atau ubah yang ada, termasuk harga dasar dan
  /// batas bawah. Hanya owner.
  Future<void> simpanProduk(Produk p);

  /// Harga produk di satu cabang. BM cabang itu atau owner; minimal batas bawah.
  Future<void> simpanHargaCabang(
    String produkId,
    String cabangId,
    double harga,
  );

  Future<List<Kampanye>> kampanye(String cabangId);

  /// Stok semua produk aktif di cabang ini.
  Future<List<StokItem>> stok(String cabangId);

  /// Catat barang masuk ([qty] > 0) atau hasil opname ([koreksi] true, [qty] = selisih
  /// bertanda) untuk beberapa produk sekaligus. Atomik: gagal satu, gagal semua.
  Future<void> catatStok(
    String cabangId,
    Map<String, double> qtyPerProduk, {
    bool koreksi = false,
    String? catatan,
  });

  /// Buat (id kosong) atau ubah kampanye. Hanya BM cabang itu atau owner.
  Future<void> simpanKampanye(Kampanye k, String cabangId);

  /// User yang terlihat oleh peran ini (owner: semua cabang).
  Future<List<Pengguna>> pengguna();
  Future<List<Cabang>> cabangAktif();

  /// Ubah nama, username, peran, atau status aktif. Peran yang boleh diatur
  /// mengikuti [UserRole.peranDikelola]; database menolak sisanya.
  Future<void> simpanPengguna(Pengguna p);

  /// Cabang yang ditugaskan ke seorang RM (hanya Owner yang boleh mengubah).
  Future<List<String>> cabangRm(String rmId);
  Future<void> aturCabangRm(String rmId, List<String> cabangIds);

  /// Tautkan akun Authentication (dicari lewat email) ke profil baru.
  Future<void> tambahPengguna({
    required String email,
    required String nama,
    String? username,
    required UserRole role,
    String? cabangId,
  });

  /// Pengiriman yang boleh dilihat: kurir miliknya, gudang dan manajemen cabangnya.
  Future<List<Pengiriman>> pengiriman();

  /// Barang gagal kirim milik cabang yang kelihatan. Yang belum diterima tampil lebih dulu.
  Future<List<ReturBarang>> retur();

  /// Inventory menerima retur: [hasil] per produk (id produk), baik + rusak harus sama
  /// dengan yang dibawa pulang. Yang baik menambah stok, yang rusak masuk karantina.
  Future<void> terimaRetur(
    String returId,
    Map<String, HasilRetur> hasil, {
    String? catatan,
  });

  /// Susun pengiriman dari pesanan disetujui; urutan daftar = urutan tujuan.
  Future<void> buatPengiriman({
    required String kurirId,
    required List<String> pesananIds,
    String? catatan,
  });

  /// Kurir memuat satu pesanan: kodenya (scan QR atau diketik) beserta checklist
  /// barang. [muatan] = jumlah terangkut per produkId; harus sama persis dengan
  /// yang dikonfirmasi inventory. Berangkat baru boleh setelah semua tujuan dimuat.
  Future<void> ambilPesanan(
    String pengirimanId,
    String kode,
    Map<String, double> muatan,
  );

  Future<void> berangkatPengiriman(String id);

  /// Gudang: ganti kurir sebelum berangkat (tanda "diambil" direset).
  Future<void> gantiKurir(String pengirimanId, String kurirId);

  /// Gudang: batalkan pengiriman; tujuan yang belum selesai menjadi gagal
  /// sehingga pesanannya bisa dijadwalkan ulang.
  Future<void> batalkanPengiriman(String pengirimanId, String alasan);

  /// Kurir menutup satu tujuan sebagai terkirim (omzet diakui) dengan bukti terima.
  /// Layar: [ttdPng] dan [namaPenerima] wajib. Basah: [foto] lembar wajib.
  /// Metode harus sesuai aturan terima pesanan. Gagal kirim lewat [catatPercobaan].
  Future<void> terimaStop(
    String stopId, {
    required MetodeTtd metode,
    Uint8List? ttdPng,
    Uint8List? foto,
    String? namaPenerima,
    required DateTime waktu,
    double? lat,
    double? lng,
  });

  Future<BuktiTerima?> buktiTerima(String stopId);

  /// Isi berkas bukti (untuk PDF); kosong bila tidak ada.
  Future<Uint8List?> unduhBukti(String path);

  /// Aturan tanda tangan pesanan: yang terkunci, atau pratinjau bila belum siap.
  Future<AturanTerima?> aturanTtd(String pesananId);

  /// Percobaan kirim gagal ke satu tujuan, urut dari yang pertama.
  Future<List<PercobaanKirim>> percobaan(String stopId);

  /// Kurir mencatat satu percobaan gagal dengan foto dan titik GPS. Mengembalikan jumlah
  /// percobaan yang dihitung sampai sekarang.
  Future<int> catatPercobaan(
    String stopId,
    String alasan,
    Uint8List foto, {
    required double lat,
    required double lng,
  });

  /// Kurir mengajukan pulang ke sales setelah percobaan habis.
  Future<void> ajukanPulang(String stopId);

  /// Pengajuan pulang yang boleh dilihat user ini, terbaru dulu.
  Future<List<PermintaanPulang>> permintaanPulang();

  /// Sales pemilik pesanan memutuskan. Tolak wajib beralasan, paling banyak [maksTolakPulang] kali.
  Future<void> putuskanPulang(
    String permintaanId,
    KeputusanPulang keputusan, {
    String? catatan,
  });

  /// Batas jawab sales atas pengajuan pulang di satu cabang, dalam jam (1 sampai 12).
  Future<int> batasPulangJam(String cabangId);

  /// Owner atau BM cabang itu mengubah batas jawab.
  Future<void> aturBatasPulang(String cabangId, int jam);

  /// Alamat sementara foto bukti, atau kosong bila tidak tersedia (mode demo).
  Future<String?> urlBukti(String fotoPath);

  /// Pesanan yang boleh dilihat user ini (sales: miliknya; admin: cabangnya).
  Future<List<Pesanan>> pesanan();
  Future<void> simpanPesanan(PesananBaru p, Profile oleh);

  /// Draft <-> Diajukan oleh sales. Persetujuan lewat [setujuiPesanan].
  Future<void> ubahStatusPesanan(String id, PesananStatus status);

  /// Giliran persetujuan: BM, lalu RM, lalu Owner. Menolak wajib beralasan.
  Future<void> setujuiPesanan(
    String id, {
    required bool setuju,
    String? catatan,
  });

  /// Sales, supervisor, atau BM mengajukan pembatalan pesanan yang sudah disetujui penuh
  /// (belum berangkat). Alasan wajib.
  Future<void> ajukanPembatalan(String pesananId, String alasan);

  /// Pemilik membatalkan pesanannya sendiri selama masih `diajukan`.
  Future<void> batalkanPesanan(String id, String alasan);

  /// Owner mengisi provinsi kantor; kosong menghapus isinya.
  Future<void> aturProvinsiCabang(String cabangId, String? provinsi);

  /// Atasan pengaju memutuskan: BM untuk pengaju sales/supervisor, RM untuk pengaju BM, Owner
  /// untuk semuanya. Pengaju tidak boleh memutuskan sendiri; menolak wajib beralasan.
  Future<void> putuskanPembatalan(
    String pesananId, {
    required bool setuju,
    String? catatan,
  });

  /// Keputusan BM, RM, dan Owner atas pesanan ini, urut waktu.
  Future<List<Persetujuan>> riwayatPersetujuan(String pesananId);

  /// Inventory mencocokkan satu barang: kode dari QR rak (atau diketik) dan jumlah.
  /// Jumlah harus sama dengan pesanan.
  Future<void> siapkanItem(String itemId, String kodeProduk, double qty);

  /// Semua barang cocok: stok gudang berkurang, pesanan siap masuk pengiriman.
  Future<void> konfirmasiSiap(String pesananId);

  /// Barang rusak atau salah ambil: stok kembali, pesanan harus disiapkan ulang.
  Future<void> batalkanSiap(String pesananId, String alasan);
  Future<void> hapusPesanan(String id);

  // ---------------------------------------------------------------- profil karyawan

  /// Profil lengkap user yang sedang masuk.
  Future<Karyawan> profilSaya();

  /// Semua karyawan beserta data HR dan data dirinya. Hanya HR dan Owner.
  Future<List<Karyawan>> karyawan();

  /// Karyawan melengkapi data dirinya. Nilai kosong menghapus isian.
  Future<void> simpanProfilSaya(Map<String, String?> data);

  /// Unggah foto profil dan kembalikan jalurnya untuk disimpan lewat [simpanProfilSaya].
  Future<String> unggahFotoProfil(Uint8List foto);
  Future<String?> urlFotoProfil(String path);

  /// HR mengisi data HR yang masih kosong. Yang sudah terisi hanya bisa diubah lewat permintaan.
  Future<void> isiDataHr(String profileId, Map<String, String> data);

  /// Karyawan (untuk dirinya) atau HR mengajukan perubahan satu data HR.
  Future<void> ajukanUbahHr(
    String profileId,
    KolomHr kolom,
    String nilai,
    String alasan,
  );

  /// Permintaan ubah data HR yang boleh dilihat user ini, terbaru dulu.
  Future<List<PermintaanUbahHr>> permintaanUbahHr();

  /// HR memutuskan tahap pertama, Owner tahap kedua. Pengaju tidak memutuskan miliknya.
  Future<void> putuskanUbahHr(String id, bool setuju, {String? catatan});

  /// HR menonaktifkan atau mengaktifkan akun karyawan.
  Future<void> aturAkunAktif(String profileId, bool aktif);

  /// Apakah akun ini masih memakai sandi awal buatan admin dan wajib menggantinya.
  Future<bool> harusGantiSandi();

  /// Ganti sandi sendiri. Sandi lama diperiksa ulang; sandi baru minimal 12 karakter.
  Future<void> gantiSandi(String lama, String baru);

  /// Jejak perubahan akun, terbaru dulu. Hanya Owner dan HR sesuai cakupan.
  Future<List<LogAkun>> logAkun();

  /// Kebijakan angka (kode -> nilai), dibaca semua yang login, diatur Owner.
  Future<Map<String, Kebijakan>> kebijakan();

  Future<void> aturKebijakan(String kode, int nilai);

  /// Pengecualian kebijakan satu cabang (hanya kode yang berbeda dari bawaan).
  Future<Map<String, int>> kebijakanCabang(String cabangId);

  /// Owner atau BM cabang itu; [nilai] kosong menghapus pengecualian.
  Future<void> aturKebijakanCabang(String cabangId, String kode, int? nilai);

  /// Alasan gagal kirim (termasuk yang nonaktif; filter `aktif` di UI).
  Future<List<AlasanGagal>> alasanGagal();

  /// Owner: tambah atau ubah alasan gagal kirim.
  Future<void> aturAlasanGagal(
    String kode,
    String nama,
    bool dihitung,
    bool aktif,
  );

  /// Status kerja karyawan (termasuk yang nonaktif; filter `aktif` di UI).
  Future<List<StatusKerja>> statusKerja();

  /// Owner atau HR pusat: tambah atau ubah status kerja.
  Future<void> aturStatusKerja(String kode, String nama, bool aktif);

  /// Jenis surat peringatan (termasuk yang nonaktif; filter `aktif` di UI).
  Future<List<JenisPeringatan>> jenisPeringatan();

  /// Surat peringatan satu karyawan, terbaru dulu. Hanya Owner, HR sesuai cakupan, dan yang bersangkutan.
  Future<List<SuratPeringatan>> suratPeringatan(String profileId);

  /// Owner atau HR sesuai cakupan; tidak untuk diri sendiri.
  Future<void> terbitkanPeringatan(
    String profileId,
    String jenis,
    String alasan,
    DateTime tanggal,
  );

  Future<void> batalkanPeringatan(String id, String alasan);

  /// Owner atau HR pusat: tambah atau ubah jenis peringatan.
  Future<void> aturJenisPeringatan(
    String kode,
    String nama,
    int berlakuHari,
    bool aktif,
  );

  /// Semua jenis cuti (termasuk yang nonaktif; filter `aktif` di UI).
  Future<List<JenisCuti>> jenisCuti();

  /// Saldo tiap jenis berjatah tahun berjalan; `profileId` kosong = milik sendiri.
  Future<List<SaldoCuti>> saldoCuti([String? profileId]);

  /// Owner atau HR pusat: tambah atau ubah jenis cuti.
  Future<void> aturJenisCuti(
    String kode,
    String nama,
    int? jatah,
    int maksMundur,
    bool aktif,
  );

  /// Kebijakan khusus satu karyawan; `jatah` kosong = kembali ke bawaan.
  Future<void> aturJatahKaryawan(String profileId, String kode, int? jatah);

  /// Pengajuan yang boleh dilihat user: miliknya, yang ia putuskan, dan cakupan HR.
  Future<List<PengajuanCuti>> pengajuanCuti();
  Future<void> ajukanCuti(
    String jenis,
    DateTime mulai,
    DateTime selesai,
    String alasan,
  );
  Future<void> putuskanCuti(String id, bool setuju, {String? catatan});
  Future<void> batalkanCuti(String id);

  /// Rekap kehadiran satu bulan untuk orang dalam cakupan user (Owner, HR, BM, supervisor).
  Future<List<RekapHadir>> rekapKehadiran(DateTime bulan);

  Future<List<LiburNasional>> liburNasional();
  Future<void> tambahLibur(DateTime tanggal, String nama);
  Future<void> hapusLibur(DateTime tanggal);
  Future<List<JamKerja>> jamKerja();
  Future<void> aturJamKerja(String cabangId, TimeOfDay jam, int toleransi);
}
