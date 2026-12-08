import 'package:latlong2/latlong.dart';

enum UserRole {
  owner('owner', 'Owner'),
  // RM memakai nilai enum 'manajemen' di database: tanpa cabang, melihat semua cabang.
  regionalManager('manajemen', 'Regional Manager (RM)'),
  // HR: satu untuk semua cabang, tanpa cabang, tanpa akses ke data penjualan, stok, atau pesanan.
  hr('hr', 'HR'),
  branchManager('branch_manager', 'Branch Manager (BM)'),
  supervisor('supervisor', 'Supervisor'),
  inventory('inventory', 'Inventory'),
  miles('miles', 'Kurir'),
  sales('sales', 'Sales');

  const UserRole(this.kode, this.label);

  /// Nilai enum `user_role` di database.
  final String kode;
  final String label;

  /// Beranda ringkasan lintas tim/cabang untuk jenjang manajerial (makin tinggi, makin luas).
  bool get dashboardKomprehensif =>
      this == owner ||
      this == regionalManager ||
      this == branchManager ||
      this == supervisor;

  /// Boleh melihat dashboard analisa dan monitoring sales.
  bool get bisaAnalisa =>
      this == owner ||
      this == regionalManager ||
      this == branchManager ||
      this == supervisor;

  /// Ikut rantai persetujuan pesanan: BM, lalu RM, lalu Owner. Supervisor tidak.
  bool get bisaMenyetujui =>
      this == branchManager || this == regionalManager || this == owner;

  /// Boleh menyiapkan barang (scan rak, jumlah, konfirmasi siap angkut). Cermin `gudang_tulis`.
  bool get bisaSiapkan => this == owner || this == inventory;

  /// Boleh mencatat barang masuk, opname, dan mencetak label. Owner lintas cabang, jadi tidak di sini.
  bool get bisaKelolaStok =>
      this == branchManager || this == supervisor || this == inventory;

  /// Melihat menu Stok. Owner dan RM baca-saja per kantor pilihan (K-005 A-025).
  bool get lihatStok =>
      bisaKelolaStok || this == owner || this == regionalManager;

  /// Punya tab Customer. Inventory dan Kurir tidak: kurir hanya melihat customer yang ia
  /// antar (bagian di Pengiriman), inventory bekerja dari pesanan.
  bool get lihatCustomer => this != inventory && this != miles;

  /// Boleh menambah atau mengubah customer. Inventory dan Miles hanya melihat.
  bool get bisaTulisCustomer => this != inventory && this != miles;

  /// Boleh membuka pengaturan produk: BM mengatur harga cabang dan kampanye.
  bool get bisaAtur => this == owner || this == branchManager;

  /// Memakai absensi harian (clock in/out).
  bool get bisaAbsen =>
      this == sales ||
      this == supervisor ||
      this == branchManager ||
      this == inventory ||
      this == miles;

  /// Melihat riwayat absensi dan kunjungan tim di bawahnya.
  bool get lihatTim => this == supervisor || this == branchManager;

  /// Melihat menu Pengiriman: kurir (tugasnya) dan semua peran gudang/manajemen.
  bool get lihatPengiriman =>
      this != sales && this != regionalManager && this != hr;

  /// Melihat dan mengelola data kepegawaian semua karyawan.
  bool get bisaLihatKaryawan => this == hr || this == owner;

  /// Menyusun, memberangkatkan, mengganti kurir, dan membatalkan pengiriman. Kurir hanya
  /// menjalankan. Cermin `gudang_tulis`.
  bool get bisaAturPengiriman => this == owner || this == inventory;

  /// Katalog global (SKU, harga dasar, batas bawah): hanya owner.
  bool get bisaAturSku => this == owner;

  /// Peran yang boleh dibuat dan diubah oleh peran ini. Cermin kebijakan RLS
  /// `profiles_*_write`; yang menjaga tetap database.
  List<UserRole> get peranDikelola => switch (this) {
    owner => UserRole.values,
    branchManager => const [supervisor, inventory, miles, sales],
    supervisor => const [sales],
    regionalManager || hr || inventory || miles || sales => const [],
  };

  bool get bisaKelolaUser => peranDikelola.isNotEmpty;

  static UserRole parse(String v) =>
      UserRole.values.firstWhere((e) => e.kode == v, orElse: () => sales);
}

enum Kategori {
  tokoBangunan('toko_bangunan', 'Toko Bangunan'),
  distributor('distributor', 'Distributor'),
  subdistributor('subdistributor', 'Subdistributor'),
  aplikator('aplikator', 'Aplikator'),
  kontraktor('kontraktor', 'Kontraktor'),
  proyek('proyek', 'Proyek');

  const Kategori(this.kode, this.label);
  final String kode;
  final String label;

  static Kategori parse(String v) => Kategori.values.firstWhere(
    (e) => e.kode == v,
    orElse: () => tokoBangunan,
  );
}

enum CustomerStatus {
  aktif('aktif', 'Aktif'),
  pasif('pasif', 'Pasif'),
  prospek('prospek', 'Prospek'),
  belumTergarap('belum_tergarap', 'Belum tergarap');

  const CustomerStatus(this.kode, this.label);
  final String kode;
  final String label;

  static CustomerStatus parse(String v) => CustomerStatus.values.firstWhere(
    (e) => e.kode == v,
    orElse: () => prospek,
  );
}

class Profile {
  const Profile({
    required this.id,
    required this.nama,
    required this.role,
    this.cabangId,
  });
  final String id;
  final String nama;
  final UserRole role;

  /// Kosong = akses semua cabang (owner).
  final String? cabangId;
}

/// Baris di layar Kelola user.
/// Satu baris jejak perubahan akun (`log_akun`).
class LogAkun {
  const LogAkun({
    required this.nama,
    required this.aksi,
    required this.waktu,
    this.olehNama,
    this.lama,
    this.baru,
  });
  final String nama;
  final String? olehNama;
  final String aksi;
  final Map<String, dynamic>? lama;
  final Map<String, dynamic>? baru;
  final DateTime waktu;

  factory LogAkun.fromJson(Map<String, dynamic> j) => LogAkun(
    nama: j['nama'] as String,
    olehNama: j['oleh_nama'] as String?,
    aksi: j['aksi'] as String,
    lama: (j['lama'] as Map?)?.cast<String, dynamic>(),
    baru: (j['baru'] as Map?)?.cast<String, dynamic>(),
    waktu: DateTime.parse(j['waktu'] as String).toLocal(),
  );

  /// Ringkasan satu baris: apa yang terjadi pada akun.
  String get ringkas {
    String nilai(String k, Object? v) => switch (k) {
      'aktif' => v == true ? 'aktif' : 'nonaktif',
      'role' =>
        UserRole.values
                .where((r) => r.kode == v)
                .map((r) => r.label)
                .firstOrNull ??
            '$v',
      _ => '${v ?? '-'}',
    };
    return switch (aksi) {
      'tambah' => 'Akun ditambahkan (${nilai('role', baru?['role'])})',
      'sandi_diganti' => 'Sandi awal diganti pemilik akun',
      _ => [
        for (final k in (baru ?? const <String, dynamic>{}).keys)
          if (lama?[k] != baru![k])
            '${k == 'cabang_id' ? 'cabang' : k}: ${nilai(k, lama?[k])} -> ${nilai(k, baru![k])}',
      ].join(', '),
    };
  }
}

class Pengguna {
  const Pengguna({
    required this.id,
    required this.nama,
    required this.role,
    required this.aktif,
    this.username,
    this.cabangId,
    this.cabangNama,
  });
  final String id;
  final String nama;
  final String? username;
  final UserRole role;
  final String? cabangId;
  final String? cabangNama;
  final bool aktif;

  Pengguna salin({
    String? nama,
    String? username,
    UserRole? role,
    bool? aktif,
  }) => Pengguna(
    id: id,
    nama: nama ?? this.nama,
    username: username,
    role: role ?? this.role,
    cabangId: cabangId,
    cabangNama: cabangNama,
    aktif: aktif ?? this.aktif,
  );
}

class Cabang {
  const Cabang({required this.id, required this.nama, this.provinsi});
  final String id;
  final String nama;

  /// Provinsi kantor, untuk mengelompokkan perbandingan per area. Kosong bila belum diisi.
  final String? provinsi;
}

/// Satu baris tabel `kebijakan`: angka yang dipakai fungsi database, dengan batas dan label.
class Kebijakan {
  const Kebijakan({
    required this.kode,
    required this.nilai,
    this.minimum,
    this.maksimum,
    this.keterangan,
    this.perCabang = false,
  });
  final String kode;
  final int nilai;

  /// Boleh dikecualikan per cabang lewat kebijakan_cabang.
  final bool perCabang;
  final int? minimum;
  final int? maksimum;
  final String? keterangan;

  factory Kebijakan.fromJson(Map<String, dynamic> j) => Kebijakan(
    kode: j['kode'] as String,
    nilai: j['nilai'] as int,
    minimum: j['minimum'] as int?,
    maksimum: j['maksimum'] as int?,
    keterangan: j['keterangan'] as String?,
    perCabang: (j['per_cabang'] as bool?) ?? false,
  );
}

/// Aturan tanda tangan penerima yang dikunci pada pesanan saat siap angkut.
enum AturanTerima {
  bebas('bebas', 'Layar atau basah'),
  basah('basah', 'Tanda tangan basah'),
  basahMaterai('basah_materai', 'Tanda tangan basah bermaterai');

  const AturanTerima(this.kode, this.label);
  final String kode;
  final String label;

  bool get bolehLayar => this == bebas;
  bool get materai => this == basahMaterai;

  static AturanTerima? parse(String? v) =>
      AturanTerima.values.where((e) => e.kode == v).firstOrNull;
}

enum MetodeTtd {
  layar('layar'),
  basah('basah');

  const MetodeTtd(this.kode);
  final String kode;

  static MetodeTtd parse(String v) =>
      MetodeTtd.values.firstWhere((e) => e.kode == v, orElse: () => basah);
}

class BuktiTerima {
  const BuktiTerima({
    required this.stopId,
    required this.metode,
    required this.waktu,
    this.namaPenerima,
    this.ttdPath,
    this.fotoPath,
    this.jarakM,
  });
  final String stopId;
  final MetodeTtd metode;
  final String? namaPenerima;
  final String? ttdPath;
  final String? fotoPath;
  final DateTime waktu;
  final double? jarakM;

  factory BuktiTerima.fromJson(Map<String, dynamic> j) => BuktiTerima(
    stopId: j['stop_id'] as String,
    metode: MetodeTtd.parse(j['metode'] as String),
    namaPenerima: j['nama_penerima'] as String?,
    ttdPath: j['ttd_path'] as String?,
    fotoPath: j['foto_path'] as String?,
    waktu: DateTime.parse(j['waktu'] as String).toLocal(),
    jarakM: (j['jarak_m'] as num?)?.toDouble(),
  );
}

class Customer {
  const Customer({
    required this.id,
    required this.cabangId,
    required this.nama,
    required this.kategori,
    required this.status,
    this.pemilik,
    this.whatsapp,
    this.alamat,
    this.kecamatan,
    this.produk = const [],
    this.potensiOmzet = 0,
    this.salesId,
    this.lokasi,
    this.kodeCustomer,
    this.desa,
    this.kotaKab,
    this.provinsi,
    this.kodeSls,
    this.sls,
    this.lokasiGps,
  });

  final String id;
  final String cabangId;
  final String nama;
  final Kategori kategori;
  final CustomerStatus status;
  final String? pemilik;
  final String? whatsapp;
  final String? alamat;
  final String? kecamatan;
  final List<String> produk;
  final double potensiOmzet;
  final String? salesId;

  /// Titik terdaftar (LATITUDE/LONGITUDE sistem lama).
  final LatLng? lokasi;

  /// Data alamat dari sistem lama.
  final String? kodeCustomer;
  final String? desa;
  final String? kotaKab;
  final String? provinsi;
  final String? kodeSls;
  final String? sls;

  /// Titik hasil GPS di lapangan (GPS-LATITUDE/GPS-LONGITUDE). Dipakai untuk
  /// validasi check-in bila ada; kalau tidak, titik terdaftar.
  final LatLng? lokasiGps;

  /// Titik acuan validasi check-in.
  LatLng? get titikAcuan => lokasiGps ?? lokasi;

  factory Customer.fromJson(Map<String, dynamic> j) {
    final lat = (j['lat'] as num?)?.toDouble();
    final lng = (j['lng'] as num?)?.toDouble();
    final latG = (j['lat_gps'] as num?)?.toDouble();
    final lngG = (j['lng_gps'] as num?)?.toDouble();
    return Customer(
      id: j['id'] as String,
      cabangId: j['cabang_id'] as String,
      nama: j['nama'] as String,
      kategori: Kategori.parse(j['kategori'] as String),
      status: CustomerStatus.parse(j['status'] as String),
      pemilik: j['pemilik'] as String?,
      whatsapp: j['whatsapp'] as String?,
      alamat: j['alamat'] as String?,
      kecamatan: j['kecamatan'] as String?,
      produk: ((j['produk'] as List?) ?? const []).cast<String>(),
      potensiOmzet: (j['potensi_omzet'] as num?)?.toDouble() ?? 0,
      salesId: j['sales_id'] as String?,
      lokasi: (lat != null && lng != null) ? LatLng(lat, lng) : null,
      kodeCustomer: j['kode_customer'] as String?,
      desa: j['desa'] as String?,
      kotaKab: j['kota_kab'] as String?,
      provinsi: j['provinsi'] as String?,
      kodeSls: j['kode_sls'] as String?,
      sls: j['sls'] as String?,
      lokasiGps: (latG != null && lngG != null) ? LatLng(latG, lngG) : null,
    );
  }
}

/// Input form customer baru.
class CustomerBaru {
  const CustomerBaru({
    required this.nama,
    required this.kategori,
    required this.status,
    this.pemilik,
    this.whatsapp,
    this.alamat,
    this.produk = const [],
    this.potensiOmzet = 0,
    this.lokasi,
    this.kodeCustomer,
    this.desa,
    this.kotaKab,
    this.provinsi,
    this.kodeSls,
    this.sls,
  });
  final String nama;
  final Kategori kategori;
  final CustomerStatus status;
  final String? pemilik;
  final String? whatsapp;
  final String? alamat;
  final List<String> produk;
  final double potensiOmzet;
  final LatLng? lokasi;
  final String? kodeCustomer;
  final String? desa;
  final String? kotaKab;
  final String? provinsi;
  final String? kodeSls;
  final String? sls;
}

/// Posisi GPS beserta bukti yang dikirim ke server untuk pemeriksaan GPS palsu.
class LokasiAman {
  const LokasiAman({
    required this.posisi,
    required this.akurasi,
    required this.waktu,
    this.mock = false,
  });
  final LatLng posisi;

  /// Perkiraan galat dalam meter.
  final double akurasi;

  /// Jam perangkat saat posisi diambil; server membandingkannya dengan jamnya sendiri.
  final DateTime waktu;

  /// Android melaporkan posisi ini berasal dari mock location.
  final bool mock;
}

/// Tanda hasil pemeriksaan GPS di server, dengan bahasa yang mudah dibaca.
String artiTanda(String t) => switch (t) {
  'akurasi_buruk' => 'akurasi GPS rendah',
  'jam_tidak_cocok' => 'jam HP tidak cocok',
  'lompatan_lokasi' => 'lompatan lokasi tak wajar',
  _ => t,
};

/// Satu hari absensi. Tanda tidak kosong berarti perlu ditinjau atasan.
class Absensi {
  const Absensi({
    required this.id,
    required this.userId,
    required this.nama,
    required this.tanggal,
    required this.masuk,
    this.keluar,
    this.masukTanda = const [],
    this.keluarTanda = const [],
  });
  final String id;
  final String userId;
  final String nama;
  final DateTime tanggal;
  final DateTime masuk;
  final DateTime? keluar;
  final List<String> masukTanda;
  final List<String> keluarTanda;

  List<String> get tanda => {...masukTanda, ...keluarTanda}.toList();
  bool get perluTinjau => tanda.isNotEmpty;

  factory Absensi.fromJson(Map<String, dynamic> j) => Absensi(
    id: j['id'] as String,
    userId: j['user_id'] as String,
    nama: (j['user'] as Map?)?['nama'] as String? ?? '',
    tanggal: DateTime.parse(j['tanggal'] as String),
    masuk: DateTime.parse(j['masuk_at'] as String).toLocal(),
    keluar: j['keluar_at'] == null
        ? null
        : DateTime.parse(j['keluar_at'] as String).toLocal(),
    masukTanda: ((j['masuk_tanda'] as List?) ?? const []).cast<String>(),
    keluarTanda: ((j['keluar_tanda'] as List?) ?? const []).cast<String>(),
  );
}

/// Satu check-in kunjungan di customer.
class KunjunganRiwayat {
  const KunjunganRiwayat({
    required this.id,
    required this.salesNama,
    required this.customerNama,
    required this.waktu,
    required this.jarakM,
    required this.valid,
    this.tanda = const [],
  });
  final String id;
  final String salesNama;
  final String customerNama;
  final DateTime waktu;
  final double? jarakM;
  final bool valid;
  final List<String> tanda;

  factory KunjunganRiwayat.fromJson(Map<String, dynamic> j) => KunjunganRiwayat(
    id: j['id'] as String,
    salesNama: (j['sales'] as Map?)?['nama'] as String? ?? '',
    customerNama: (j['customer'] as Map?)?['nama'] as String? ?? '',
    waktu: DateTime.parse(j['waktu'] as String).toLocal(),
    jarakM: (j['jarak_m'] as num?)?.toDouble(),
    valid: j['valid'] as bool,
    tanda: ((j['tanda'] as List?) ?? const []).cast<String>(),
  );
}

class AnggotaTim {
  const AnggotaTim({
    required this.id,
    required this.nama,
    required this.role,
    this.atasanId,
  });
  final String id;
  final String nama;
  final UserRole role;

  /// Supervisor yang membawahi (untuk sales).
  final String? atasanId;
}

enum StatusPenetrasi {
  tergarap('tergarap', 'Tergarap'),
  berkembang('berkembang', 'Berkembang'),
  belumTergarap('belum_tergarap', 'Belum tergarap'),
  tanpaPotensi('tanpa_potensi', 'Data potensi kosong');

  const StatusPenetrasi(this.kode, this.label);
  final String kode;
  final String label;

  static StatusPenetrasi parse(String v) => StatusPenetrasi.values.firstWhere(
    (e) => e.kode == v,
    orElse: () => tanpaPotensi,
  );
}

/// Satu baris hasil `analisa_wilayah` (per kecamatan).
class WilayahStat {
  const WilayahStat({
    required this.kecamatanId,
    required this.kecamatan,
    required this.jumlahCustomer,
    required this.customerAktif,
    required this.potensi,
    required this.penetrasiPersen,
    required this.omzet,
    required this.kontribusiPersen,
    required this.status,
    required this.skorPrioritas,
    this.cabangId,
  });

  /// Kantor tempat kecamatan ini dilayani; kosong bila tidak diketahui (tidak ikut disaring).
  final String? cabangId;
  final String kecamatanId;
  final String kecamatan;
  final int jumlahCustomer;
  final int customerAktif;
  final int potensi;
  final double? penetrasiPersen;
  final double omzet;
  final double? kontribusiPersen;
  final StatusPenetrasi status;
  final double? skorPrioritas;

  factory WilayahStat.fromJson(Map<String, dynamic> j) => WilayahStat(
    kecamatanId: j['kecamatan_id'] as String,
    kecamatan: j['kecamatan'] as String,
    jumlahCustomer: (j['jumlah_customer'] as num).toInt(),
    customerAktif: (j['customer_aktif'] as num).toInt(),
    potensi: (j['potensi'] as num).toInt(),
    penetrasiPersen: (j['penetrasi_persen'] as num?)?.toDouble(),
    omzet: (j['omzet'] as num?)?.toDouble() ?? 0,
    kontribusiPersen: (j['kontribusi_persen'] as num?)?.toDouble(),
    status: StatusPenetrasi.parse(j['status_penetrasi'] as String),
    skorPrioritas: (j['skor_prioritas'] as num?)?.toDouble(),
  );

  /// Kalimat ringkasan otomatis untuk membantu analisa.
  String get insight {
    switch (status) {
      case StatusPenetrasi.tanpaPotensi:
        return '$kecamatan: data potensi belum diisi — $jumlahCustomer customer terdaftar.';
      case StatusPenetrasi.belumTergarap:
        return '$kecamatan: potensi $potensi, baru $customerAktif aktif '
            '(${penetrasiPersen?.toStringAsFixed(0)}%) — prioritas tambah sales/subdistributor.';
      case StatusPenetrasi.berkembang:
        return '$kecamatan: penetrasi ${penetrasiPersen?.toStringAsFixed(0)}% '
            '($customerAktif dari $potensi) — masih bisa dikembangkan.';
      case StatusPenetrasi.tergarap:
        return '$kecamatan: sudah tergarap ${penetrasiPersen?.toStringAsFixed(0)}% '
            '— fokus menjaga customer aktif.';
    }
  }
}

/// Satu baris hasil `monitoring_sales`.
class SalesStat {
  const SalesStat({
    required this.salesId,
    required this.sales,
    required this.jumlahCustomer,
    required this.kunjunganTotal,
    required this.kunjunganValid,
    required this.customerDikunjungi,
    required this.customerBelumDikunjungi,
    required this.omzet,
    this.cabangId,
  });

  final String? cabangId;
  final String salesId;
  final String sales;
  final int jumlahCustomer;
  final int kunjunganTotal;
  final int kunjunganValid;
  final int customerDikunjungi;
  final int customerBelumDikunjungi;
  final double omzet;

  factory SalesStat.fromJson(Map<String, dynamic> j) => SalesStat(
    salesId: j['sales_id'] as String,
    sales: j['sales'] as String,
    jumlahCustomer: (j['jumlah_customer'] as num).toInt(),
    kunjunganTotal: (j['kunjungan_total'] as num).toInt(),
    kunjunganValid: (j['kunjungan_valid'] as num).toInt(),
    customerDikunjungi: (j['customer_dikunjungi'] as num).toInt(),
    customerBelumDikunjungi: (j['customer_belum_dikunjungi'] as num).toInt(),
    omzet: (j['omzet'] as num?)?.toDouble() ?? 0,
  );
}

class Produk {
  const Produk({
    required this.id,
    required this.kode,
    required this.nama,
    required this.satuan,
    required this.hargaDefault,
    this.aktif = true,
    this.hargaMinimum = 0,
    this.hargaCabang,
    this.hargaBerlaku,
    this.kampanye = false,
  });
  final String id;
  final String kode;
  final String nama;
  final String satuan;

  /// Harga dasar, dipakai bila cabang belum punya harga sendiri.
  final double hargaDefault;
  final bool aktif;

  /// Batas bawah: satu angka untuk semua cabang, diatur owner.
  final double hargaMinimum;

  /// Harga yang diatur BM untuk cabang ini (kosong = ikut harga dasar).
  final double? hargaCabang;

  /// Harga yang dipakai di pesanan cabang ini (sudah memperhitungkan kampanye).
  final double? hargaBerlaku;

  /// Ada kampanye aktif hari ini untuk cabang ini.
  final bool kampanye;

  double get harga => hargaBerlaku ?? hargaDefault;

  factory Produk.fromJson(Map<String, dynamic> j) => Produk(
    id: j['id'] as String,
    kode: j['kode'] as String,
    nama: j['nama'] as String,
    satuan: j['satuan'] as String,
    hargaDefault: (j['harga_default'] as num).toDouble(),
    aktif: j['aktif'] as bool? ?? true,
    hargaMinimum: (j['harga_minimum'] as num?)?.toDouble() ?? 0,
    hargaCabang: (j['harga_cabang'] as num?)?.toDouble(),
    hargaBerlaku: (j['harga_berlaku'] as num?)?.toDouble(),
    kampanye: j['kampanye'] as bool? ?? false,
  );
}

/// Stok satu produk di satu cabang. Saldo = jumlah mutasi; dipesan = pesanan
/// disetujui yang belum dikeluarkan dari gudang.
class StokItem {
  const StokItem({
    required this.produk,
    required this.saldo,
    required this.dipesan,
  });
  final Produk produk;
  final double saldo;
  final double dipesan;

  double get tersedia => saldo - dipesan;
}

/// Isi QR pada label barang: "UTM|KODE". Dipakai pembuat label dan pemindai.
String isiLabel(Produk p) => 'UTM|${p.kode}';
String? kodeDariLabel(String raw) =>
    raw.startsWith('UTM|') && raw.length > 4 ? raw.substring(4) : null;

/// QR pesanan memuat kodenya dengan awalan, supaya tidak tertukar dengan label produk.
String isiLabelPesanan(String kode) => 'UTM-PSN|$kode';

/// Kode pesanan dari hasil scan QR atau teks yang diketik; huruf besar, tanpa spasi tepi.
String kodePesananDariIsi(String raw) {
  final t = raw.trim();
  final i = t.indexOf('|');
  return (t.startsWith('UTM-PSN|') ? t.substring(i + 1) : t)
      .trim()
      .toUpperCase();
}

/// Kampanye harga cabang: selama aktif, harganya boleh di bawah batas bawah.
class Kampanye {
  const Kampanye({
    required this.id,
    required this.produkId,
    required this.produkNama,
    required this.nama,
    required this.harga,
    required this.mulai,
    required this.selesai,
    required this.aktif,
  });
  final String id;
  final String produkId;
  final String produkNama;
  final String nama;
  final double harga;
  final DateTime mulai;
  final DateTime selesai;
  final bool aktif;

  bool berjalanPada(DateTime t) {
    final d = DateTime(t.year, t.month, t.day);
    DateTime hari(DateTime x) => DateTime(x.year, x.month, x.day);
    return aktif && !d.isBefore(hari(mulai)) && !d.isAfter(hari(selesai));
  }

  factory Kampanye.fromJson(Map<String, dynamic> j) => Kampanye(
    id: j['id'] as String,
    produkId: j['produk_id'] as String,
    produkNama: (j['produk'] as Map?)?['nama'] as String? ?? '',
    nama: j['nama'] as String,
    harga: (j['harga'] as num).toDouble(),
    mulai: DateTime.parse(j['mulai'] as String),
    selesai: DateTime.parse(j['selesai'] as String),
    aktif: j['aktif'] as bool,
  );
}

enum PesananStatus {
  draft('draft', 'Draft'),
  diajukan('diajukan', 'Diajukan'),
  disetujui('disetujui', 'Disetujui'),
  ditolak('ditolak', 'Ditolak'),
  dibatalkan('dibatalkan', 'Dibatalkan');

  const PesananStatus(this.kode, this.label);
  final String kode;
  final String label;

  /// Sales boleh mengubah isi pesanan hanya selama masih draft; setelah diajukan, isinya dikunci.
  bool get bisaDiedit => this == draft;

  static PesananStatus parse(String v) =>
      PesananStatus.values.firstWhere((e) => e.kode == v, orElse: () => draft);
}

class PesananItem {
  const PesananItem({
    required this.produkId,
    required this.produkNama,
    required this.satuan,
    required this.qty,
    required this.harga,
    this.id = '',
    this.produkKode = '',
    this.qtySiap,
  });

  /// Id baris item; dipakai inventory saat mencocokkan barang di rak.
  final String id;
  final String produkKode;

  /// Jumlah yang dikonfirmasi inventory (null = belum dicocokkan).
  final double? qtySiap;
  final String produkId;
  final String produkNama;
  final String satuan;
  final double qty;
  final double harga;

  double get subtotal => qty * harga;

  PesananItem copyWith({double? qtySiap, bool hapusQtySiap = false}) =>
      PesananItem(
        id: id,
        produkKode: produkKode,
        produkId: produkId,
        produkNama: produkNama,
        satuan: satuan,
        qty: qty,
        harga: harga,
        qtySiap: hapusQtySiap ? null : (qtySiap ?? this.qtySiap),
      );

  factory PesananItem.fromJson(Map<String, dynamic> j) {
    final produk = (j['produk'] as Map?) ?? const {};
    return PesananItem(
      id: (j['id'] as String?) ?? '',
      produkKode: (produk['kode'] as String?) ?? '',
      qtySiap: (j['qty_siap'] as num?)?.toDouble(),
      produkId: j['produk_id'] as String,
      produkNama: (produk['nama'] as String?) ?? '',
      satuan: (produk['satuan'] as String?) ?? '',
      qty: (j['qty'] as num).toDouble(),
      harga: (j['harga'] as num).toDouble(),
    );
  }
}

class Pesanan {
  const Pesanan({
    required this.id,
    required this.customerId,
    required this.customerNama,
    required this.salesId,
    required this.tanggal,
    required this.status,
    required this.total,
    this.cabangId,
    this.kode,
    this.salesNama,
    this.catatan,
    this.items = const [],
    this.tahapSetuju = 0,
    this.siapAt,
    this.terkirimAt,
    this.pembatalan,
    this.alasanBatal,
    this.aturanTerima,
    this.siapOlehNama,
  });
  final String id;

  /// Nama inventory yang mengonfirmasi siap angkut, untuk surat jalan.
  final String? siapOlehNama;

  /// Terkunci saat siap angkut; kosong sebelum itu.
  final AturanTerima? aturanTerima;

  /// Waktu tujuan pengiriman ditutup Terkirim; omzet diakui pada saat ini.
  final DateTime? terkirimAt;
  bool get terkirim => terkirimAt != null;

  /// Pengajuan pembatalan yang menunggu keputusan, bila ada.
  final PembatalanPesanan? pembatalan;

  /// Alasan pembatalan yang sudah disetujui, untuk pesanan Dibatalkan.
  final String? alasanBatal;

  /// Peran yang memutuskan pengajuan pembatalan: BM untuk pengaju sales/supervisor,
  /// RM untuk pengaju BM. Owner selalu boleh.
  UserRole? get giliranPutusBatal => pembatalan == null
      ? null
      : (pembatalan!.peran == UserRole.branchManager
            ? UserRole.regionalManager
            : UserRole.branchManager);

  /// Berapa tingkat persetujuan yang sudah lewat saat status Diajukan (0 = menunggu BM).
  final int tahapSetuju;

  /// Waktu inventory mengonfirmasi siap angkut; stok keluar pada saat itu.
  final DateTime? siapAt;
  bool get siap => siapAt != null;

  /// Peran yang sedang ditunggu bila pesanan Diajukan.
  UserRole? get giliranSetuju => status != PesananStatus.diajukan
      ? null
      : switch (tahapSetuju) {
          0 => UserRole.branchManager,
          1 => UserRole.regionalManager,
          _ => UserRole.owner,
        };

  /// Label status untuk tampilan: Diajukan dirinci per tingkat, Disetujui per kesiapan.
  String get labelStatus => switch (status) {
    PesananStatus.diajukan => switch (tahapSetuju) {
      0 => 'Menunggu BM',
      1 => 'Menunggu RM',
      _ => 'Menunggu Owner',
    },
    PesananStatus.disetujui =>
      terkirim ? 'Terkirim' : (siap ? 'Siap angkut' : 'Perlu disiapkan'),
    _ => status.label,
  };

  /// Kode pendek (PSN-0001) untuk QR dan pengambilan barang; dibuat database.
  final String? kode;
  final String? cabangId;
  final String customerId;
  final String customerNama;
  final String salesId;
  final String? salesNama;
  final DateTime tanggal;
  final PesananStatus status;
  final String? catatan;
  final double total;
  final List<PesananItem> items;

  Pesanan copyWith({
    PesananStatus? status,
    int? tahapSetuju,
    List<PesananItem>? items,
    DateTime? siapAt,
    bool hapusSiap = false,
    DateTime? terkirimAt,
    PembatalanPesanan? pembatalan,
    bool hapusPembatalan = false,
    String? alasanBatal,
    AturanTerima? aturanTerima,
  }) => Pesanan(
    id: id,
    siapOlehNama: siapOlehNama,
    aturanTerima: aturanTerima ?? this.aturanTerima,
    terkirimAt: terkirimAt ?? this.terkirimAt,
    pembatalan: hapusPembatalan ? null : (pembatalan ?? this.pembatalan),
    alasanBatal: alasanBatal ?? this.alasanBatal,
    tahapSetuju: tahapSetuju ?? this.tahapSetuju,
    siapAt: hapusSiap ? null : (siapAt ?? this.siapAt),
    kode: kode,
    cabangId: cabangId,
    customerId: customerId,
    customerNama: customerNama,
    salesId: salesId,
    salesNama: salesNama,
    tanggal: tanggal,
    status: status ?? this.status,
    catatan: catatan,
    total: total,
    items: items ?? this.items,
  );

  factory Pesanan.fromJson(Map<String, dynamic> j) {
    final batal = [
      for (final e in (j['batal'] as List?) ?? const [])
        Map<String, dynamic>.from(e as Map),
    ];
    final menunggu = batal.where((b) => b['status'] == 'menunggu').firstOrNull;
    final disetujui = batal.where((b) => b['status'] == 'disetujui').lastOrNull;
    return Pesanan._dariJson(j, menunggu, disetujui);
  }

  factory Pesanan._dariJson(
    Map<String, dynamic> j,
    Map<String, dynamic>? menunggu,
    Map<String, dynamic>? disetujui,
  ) => Pesanan(
    id: j['id'] as String,
    aturanTerima: AturanTerima.parse(j['aturan_terima'] as String?),
    siapOlehNama: (j['siap_oleh_profil'] as Map?)?['nama'] as String?,
    terkirimAt: j['terkirim_at'] == null
        ? null
        : DateTime.parse(j['terkirim_at'] as String),
    alasanBatal: disetujui?['alasan'] as String?,
    pembatalan: menunggu == null
        ? null
        : PembatalanPesanan(
            alasan: menunggu['alasan'] as String,
            diajukanOleh: (menunggu['diajukan_oleh'] as String?) ?? '',
            nama: (menunggu['pengaju'] as Map?)?['nama'] as String?,
            peran: UserRole.values.firstWhere(
              (r) => r.kode == (menunggu['pengaju'] as Map?)?['role'],
              orElse: () => UserRole.sales,
            ),
            waktu: DateTime.parse(menunggu['created_at'] as String).toLocal(),
          ),
    tahapSetuju: (j['tahap_setuju'] as num?)?.toInt() ?? 0,
    siapAt: j['siap_at'] == null
        ? null
        : DateTime.parse(j['siap_at'] as String),
    kode: j['kode'] as String?,
    cabangId: j['cabang_id'] as String?,
    customerId: j['customer_id'] as String,
    customerNama: ((j['customer'] as Map?)?['nama'] as String?) ?? '',
    salesId: j['sales_id'] as String,
    salesNama: (j['sales'] as Map?)?['nama'] as String?,
    tanggal: DateTime.parse(j['tanggal'] as String),
    status: PesananStatus.parse(j['status'] as String),
    catatan: j['catatan'] as String?,
    total: (j['total'] as num).toDouble(),
    items: [
      for (final e in (j['items'] as List?) ?? const [])
        PesananItem.fromJson(Map<String, dynamic>.from(e as Map)),
    ],
  );
}

enum PengirimanStatus {
  disiapkan('disiapkan', 'Disiapkan'),
  berangkat('berangkat', 'Dalam perjalanan'),
  selesai('selesai', 'Selesai');

  const PengirimanStatus(this.kode, this.label);
  final String kode;
  final String label;

  static PengirimanStatus parse(String v) => PengirimanStatus.values.firstWhere(
    (e) => e.kode == v,
    orElse: () => disiapkan,
  );
}

enum StopStatus {
  menunggu('menunggu', 'Menunggu'),
  terkirim('terkirim', 'Terkirim'),
  gagal('gagal', 'Gagal');

  const StopStatus(this.kode, this.label);
  final String kode;
  final String label;

  static StopStatus parse(String v) =>
      StopStatus.values.firstWhere((e) => e.kode == v, orElse: () => menunggu);
}

/// Satu tujuan dalam pengiriman: satu pesanan untuk satu customer.
class PengirimanStop {
  const PengirimanStop({
    required this.id,
    required this.pesananId,
    required this.urutan,
    required this.status,
    required this.customerNama,
    required this.total,
    this.kode,
    this.selesaiAt,
    this.diambil = false,
    this.alamat,
    this.whatsapp,
    this.catatan,
    this.items = const [],
    this.aturanTerima,
    this.bukti,
  });
  final String id;
  final String pesananId;
  final String? kode;
  final AturanTerima? aturanTerima;
  final BuktiTerima? bukti;

  /// Kapan tujuan ini selesai (terkirim atau gagal); kosong selama masih menunggu.
  final DateTime? selesaiAt;

  /// Sudah dicocokkan lewat scan QR atau ketik kode saat ambil barang.
  final bool diambil;
  final int urutan;
  final StopStatus status;
  final String customerNama;
  final String? alamat;
  final String? whatsapp;
  final String? catatan;
  final double total;
  final List<PesananItem> items;

  PengirimanStop copyWith({
    StopStatus? status,
    String? catatan,
    bool? diambil,
    DateTime? selesaiAt,
    BuktiTerima? bukti,
  }) => PengirimanStop(
    id: id,
    aturanTerima: aturanTerima,
    bukti: bukti ?? this.bukti,
    pesananId: pesananId,
    kode: kode,
    selesaiAt: selesaiAt ?? this.selesaiAt,
    diambil: diambil ?? this.diambil,
    urutan: urutan,
    status: status ?? this.status,
    customerNama: customerNama,
    alamat: alamat,
    whatsapp: whatsapp,
    catatan: catatan ?? this.catatan,
    total: total,
    items: items,
  );

  factory PengirimanStop.fromJson(Map<String, dynamic> j) {
    final pesanan = (j['pesanan'] as Map?) ?? const {};
    final customer = (pesanan['customer'] as Map?) ?? const {};
    final bukti = j['bukti'];
    final buktiMap = bukti is List ? bukti.firstOrNull : bukti;
    return PengirimanStop(
      aturanTerima: AturanTerima.parse(pesanan['aturan_terima'] as String?),
      bukti: buktiMap == null
          ? null
          : BuktiTerima.fromJson(Map<String, dynamic>.from(buktiMap as Map)),
      id: j['id'] as String,
      pesananId: j['pesanan_id'] as String,
      kode: pesanan['kode'] as String?,
      selesaiAt: j['selesai_at'] == null
          ? null
          : DateTime.parse(j['selesai_at'] as String).toLocal(),
      diambil: j['diambil_at'] != null,
      urutan: j['urutan'] as int,
      status: StopStatus.parse(j['status'] as String),
      catatan: j['catatan'] as String?,
      customerNama: (customer['nama'] as String?) ?? '',
      alamat: customer['alamat'] as String?,
      whatsapp: customer['whatsapp'] as String?,
      total: ((pesanan['total'] as num?) ?? 0).toDouble(),
      items: [
        for (final e in (pesanan['items'] as List?) ?? const [])
          PesananItem.fromJson(Map<String, dynamic>.from(e as Map)),
      ],
    );
  }
}

class Pengiriman {
  const Pengiriman({
    required this.id,
    required this.kurirId,
    required this.kurirNama,
    required this.status,
    required this.dibuat,
    required this.stops,
    this.catatan,
  });
  final String id;
  final String kurirId;
  final String kurirNama;
  final PengirimanStatus status;
  final DateTime dibuat;
  final String? catatan;
  final List<PengirimanStop> stops;

  int get selesai => stops.where((s) => s.status != StopStatus.menunggu).length;

  Pengiriman copyWith({
    PengirimanStatus? status,
    List<PengirimanStop>? stops,
    String? kurirId,
    String? kurirNama,
  }) => Pengiriman(
    id: id,
    kurirId: kurirId ?? this.kurirId,
    kurirNama: kurirNama ?? this.kurirNama,
    status: status ?? this.status,
    dibuat: dibuat,
    catatan: catatan,
    stops: stops ?? this.stops,
  );

  factory Pengiriman.fromJson(Map<String, dynamic> j) => Pengiriman(
    id: j['id'] as String,
    kurirId: j['kurir_id'] as String,
    kurirNama: ((j['kurir'] as Map?)?['nama'] as String?) ?? '',
    status: PengirimanStatus.parse(j['status'] as String),
    dibuat: DateTime.parse(j['created_at'] as String).toLocal(),
    catatan: j['catatan'] as String?,
    stops: [
      for (final e in (j['stops'] as List?) ?? const [])
        PengirimanStop.fromJson(Map<String, dynamic>.from(e as Map)),
    ]..sort((a, b) => a.urutan.compareTo(b.urutan)),
  );
}

class ItemBaru {
  const ItemBaru({
    required this.produk,
    required this.qty,
    required this.harga,
  });
  final Produk produk;
  final double qty;
  final double harga;
}

/// Isi form pesanan. [id] kosong = pesanan baru.
class PesananBaru {
  const PesananBaru({
    required this.customerId,
    required this.tanggal,
    required this.items,
    this.id,
    this.catatan,
    this.ajukan = false,
  });
  final String? id;
  final String customerId;
  final DateTime tanggal;
  final String? catatan;
  final List<ItemBaru> items;
  final bool ajukan;
}

/// Satu keputusan di rantai persetujuan pesanan (tingkat 1 BM, 2 RM, 3 Owner).
class Persetujuan {
  const Persetujuan({
    required this.tingkat,
    required this.setuju,
    required this.waktu,
    this.nama,
    this.catatan,
  });
  final int tingkat;
  final bool setuju;
  final DateTime waktu;
  final String? nama;
  final String? catatan;

  String get peran => switch (tingkat) {
    1 => 'BM',
    2 => 'RM',
    _ => 'Owner',
  };
}

/// Pengajuan pembatalan pesanan yang sudah disetujui penuh, menunggu keputusan atasan pengaju.
class PembatalanPesanan {
  const PembatalanPesanan({
    required this.alasan,
    required this.diajukanOleh,
    required this.peran,
    required this.waktu,
    this.nama,
  });
  final String alasan;
  final String diajukanOleh;
  final UserRole peran;
  final DateTime waktu;
  final String? nama;
}

/// Barang gagal kirim yang pulang ke gudang. Stok bertambah hanya setelah inventory
/// menerima dan memeriksa kondisinya.
class ReturBarang {
  const ReturBarang({
    required this.id,
    required this.pesananId,
    required this.customerNama,
    required this.items,
    required this.dibuat,
    this.kode,
    this.diterima = false,
    this.catatan,
  });
  final String id;
  final String pesananId;
  final String? kode;
  final String customerNama;
  final bool diterima;
  final String? catatan;
  final DateTime dibuat;
  final List<ReturItem> items;

  factory ReturBarang.fromJson(Map<String, dynamic> j) {
    final pesanan = (j['pesanan'] as Map?) ?? const {};
    final customer = (pesanan['customer'] as Map?) ?? const {};
    return ReturBarang(
      id: j['id'] as String,
      pesananId: j['pesanan_id'] as String,
      kode: pesanan['kode'] as String?,
      customerNama: (customer['nama'] as String?) ?? '',
      diterima: j['status'] == 'diterima',
      catatan: j['catatan'] as String?,
      dibuat: DateTime.parse(j['created_at'] as String).toLocal(),
      items: [
        for (final e in (j['items'] as List?) ?? const [])
          ReturItem.fromJson(Map<String, dynamic>.from(e as Map)),
      ],
    );
  }
}

class ReturItem {
  const ReturItem({
    required this.produkId,
    required this.produkNama,
    required this.satuan,
    required this.qty,
  });
  final String produkId;
  final String produkNama;
  final String satuan;
  final double qty;

  factory ReturItem.fromJson(Map<String, dynamic> j) {
    final produk = (j['produk'] as Map?) ?? const {};
    return ReturItem(
      produkId: j['produk_id'] as String,
      produkNama: (produk['nama'] as String?) ?? '',
      satuan: (produk['satuan'] as String?) ?? '',
      qty: (j['qty'] as num).toDouble(),
    );
  }
}

/// Hasil pemeriksaan inventory untuk satu barang retur.
typedef HasilRetur = ({double baik, double rusak});

/// Satu baris tabel `alasan_gagal`. Alasan yang tidak dihitung (mis. kendala kendaraan atau
/// cuaca, bukan salah customer) tidak memakai jatah percobaan.
class AlasanGagal {
  const AlasanGagal({
    required this.kode,
    required this.nama,
    required this.dihitung,
    this.aktif = true,
  });
  final String kode;
  final String nama;
  final bool dihitung;
  final bool aktif;

  String get label => nama;

  factory AlasanGagal.fromJson(Map<String, dynamic> j) => AlasanGagal(
    kode: j['kode'] as String,
    nama: j['nama'] as String,
    dihitung: j['dihitung'] as bool,
    aktif: j['aktif'] as bool,
  );
}

/// Batas percobaan per tujuan, ditambah satu tiap sales menolak pengajuan pulang.
const batasPercobaan = 3;
const maksTolakPulang = 2;

/// Satu baris tabel `daftar_status_kerja`.
class StatusKerja {
  const StatusKerja({
    required this.kode,
    required this.nama,
    this.aktif = true,
  });
  final String kode;
  final String nama;
  final bool aktif;

  factory StatusKerja.fromJson(Map<String, dynamic> j) => StatusKerja(
    kode: j['kode'] as String,
    nama: j['nama'] as String,
    aktif: j['aktif'] as bool,
  );
}

class PercobaanKirim {
  const PercobaanKirim({
    required this.id,
    required this.stopId,
    required this.nomor,
    required this.alasan,
    required this.waktu,
    required this.fotoPath,
    this.jarakM,
  });
  final String id;
  final String stopId;
  final int nomor;
  final AlasanGagal alasan;
  final DateTime waktu;
  final String fotoPath;

  /// Jarak titik GPS kurir ke lokasi customer; kosong bila customer belum punya lokasi.
  final double? jarakM;

  factory PercobaanKirim.fromJson(Map<String, dynamic> j) => PercobaanKirim(
    id: j['id'] as String,
    stopId: j['stop_id'] as String,
    nomor: (j['nomor'] as num).toInt(),
    // `dihitung` dan nama dibaca dari catatan saat kejadian, jadi riwayat tak berubah
    // bila kebijakan alasan diubah kemudian.
    alasan: AlasanGagal(
      kode: j['alasan'] as String,
      nama:
          (j['alasan_gagal'] as Map?)?['nama'] as String? ??
          j['alasan'] as String,
      dihitung: j['dihitung'] as bool? ?? true,
    ),
    waktu: DateTime.parse(j['waktu'] as String).toLocal(),
    fotoPath: j['foto_path'] as String,
    jarakM: (j['jarak_m'] as num?)?.toDouble(),
  );
}

enum KeputusanPulang {
  batalkan('batalkan', 'Batalkan pesanan'),
  tunda('tunda', 'Tunda, jadwalkan ulang'),
  tolak('tolak', 'Tolak');

  const KeputusanPulang(this.kode, this.label);
  final String kode;
  final String label;
}

/// Kurir mengajukan pulang setelah percobaan habis; sales pemilik pesanan memutuskan.
class PermintaanPulang {
  const PermintaanPulang({
    required this.id,
    required this.stopId,
    required this.pesananId,
    required this.status,
    required this.dibuat,
    required this.batasAt,
    this.cabangId,
    this.customerNama = '',
    this.kurirNama = '',
    this.catatan,
  });
  final String id;
  final String stopId;
  final String pesananId;

  /// menunggu, batalkan, tunda, atau ditolak.
  final String status;
  final DateTime dibuat;
  final DateTime batasAt;
  final String? cabangId;
  final String customerNama;
  final String kurirNama;
  final String? catatan;

  bool get menunggu => status == 'menunggu';

  PermintaanPulang copyWith({String? status, String? catatan}) =>
      PermintaanPulang(
        id: id,
        stopId: stopId,
        pesananId: pesananId,
        status: status ?? this.status,
        dibuat: dibuat,
        batasAt: batasAt,
        cabangId: cabangId,
        customerNama: customerNama,
        kurirNama: kurirNama,
        catatan: catatan ?? this.catatan,
      );

  factory PermintaanPulang.fromJson(Map<String, dynamic> j) => PermintaanPulang(
    id: j['id'] as String,
    stopId: j['stop_id'] as String,
    pesananId: j['pesanan_id'] as String,
    status: j['status'] as String,
    dibuat: DateTime.parse(j['created_at'] as String).toLocal(),
    batasAt: DateTime.parse(j['batas_at'] as String).toLocal(),
    cabangId: (j['pesanan'] as Map?)?['cabang_id'] as String?,
    customerNama:
        ((j['pesanan'] as Map?)?['customer'] as Map?)?['nama'] as String? ?? '',
    kurirNama: (j['kurir'] as Map?)?['nama'] as String? ?? '',
    catatan: j['catatan'] as String?,
  );
}
