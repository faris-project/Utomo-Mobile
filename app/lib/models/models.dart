import 'package:latlong2/latlong.dart';

enum UserRole {
  owner('Owner'),
  manajemen('Manajemen'),
  admin('Admin'),
  sales('Sales');

  const UserRole(this.label);
  final String label;

  /// Boleh melihat dashboard analisa dan monitoring sales.
  bool get bisaAnalisa => this != sales;

  static UserRole parse(String v) =>
      UserRole.values.firstWhere((e) => e.name == v, orElse: () => sales);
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

  static Kategori parse(String v) =>
      Kategori.values.firstWhere((e) => e.kode == v, orElse: () => tokoBangunan);
}

enum CustomerStatus {
  aktif('aktif', 'Aktif'),
  pasif('pasif', 'Pasif'),
  prospek('prospek', 'Prospek'),
  belumTergarap('belum_tergarap', 'Belum tergarap');

  const CustomerStatus(this.kode, this.label);
  final String kode;
  final String label;

  static CustomerStatus parse(String v) =>
      CustomerStatus.values.firstWhere((e) => e.kode == v, orElse: () => prospek);
}

class Profile {
  const Profile({required this.id, required this.nama, required this.role, this.cabangId});
  final String id;
  final String nama;
  final UserRole role;

  /// Kosong = akses semua cabang (owner/manajemen).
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

  static StatusPenetrasi parse(String v) => StatusPenetrasi.values
      .firstWhere((e) => e.kode == v, orElse: () => tanpaPotensi);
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
