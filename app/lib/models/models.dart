import 'package:latlong2/latlong.dart';

enum UserRole {
  owner('owner', 'Owner'),
  branchManager('branch_manager', 'Branch Manager (BM)'),
  supervisor('supervisor', 'Supervisor'),
  sales('sales', 'Sales');

  const UserRole(this.kode, this.label);

  /// Nilai enum `user_role` di database.
  final String kode;
  final String label;

  /// Boleh melihat dashboard analisa dan monitoring sales.
  bool get bisaAnalisa => this != sales;

  /// Boleh menyetujui atau menolak pesanan yang diajukan sales.
  bool get bisaMenyetujui => this != sales;

  /// Boleh membuka pengaturan produk: BM mengatur harga cabang dan kampanye.
  bool get bisaAtur => this == owner || this == branchManager;

  /// Katalog global (SKU, harga dasar, batas bawah): hanya owner.
  bool get bisaAturSku => this == owner;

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
  final LatLng? lokasi;

  factory Customer.fromJson(Map<String, dynamic> j) {
    final lat = (j['lat'] as num?)?.toDouble();
    final lng = (j['lng'] as num?)?.toDouble();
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
  });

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
  });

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
  ditolak('ditolak', 'Ditolak');

  const PesananStatus(this.kode, this.label);
  final String kode;
  final String label;

  /// Sales masih boleh mengubah isi pesanan.
  bool get bisaDiedit => this == draft || this == diajukan;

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
  });
  final String produkId;
  final String produkNama;
  final String satuan;
  final double qty;
  final double harga;

  double get subtotal => qty * harga;

  factory PesananItem.fromJson(Map<String, dynamic> j) {
    final produk = (j['produk'] as Map?) ?? const {};
    return PesananItem(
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
    this.salesNama,
    this.catatan,
    this.items = const [],
  });
  final String id;
  final String customerId;
  final String customerNama;
  final String salesId;
  final String? salesNama;
  final DateTime tanggal;
  final PesananStatus status;
  final String? catatan;
  final double total;
  final List<PesananItem> items;

  Pesanan copyWith({PesananStatus? status}) => Pesanan(
    id: id,
    customerId: customerId,
    customerNama: customerNama,
    salesId: salesId,
    salesNama: salesNama,
    tanggal: tanggal,
    status: status ?? this.status,
    catatan: catatan,
    total: total,
    items: items,
  );

  factory Pesanan.fromJson(Map<String, dynamic> j) => Pesanan(
    id: j['id'] as String,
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
