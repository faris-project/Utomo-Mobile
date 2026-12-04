import 'package:latlong2/latlong.dart';

import '../models/models.dart';

/// Satu-satunya pintu data untuk UI. Ada dua implementasi:
/// [DemoRepository] (data tiruan) dan SupabaseRepository.
abstract class Repository {
  Future<Profile?> currentProfile();
  Future<Profile> login(String email, String password);
  Future<void> logout();

  /// Sales hanya mendapat customer miliknya; role lain mengikuti cakupan RLS.
  Future<List<Customer>> customers({bool milikSaya = false});

  /// Customer yang punya lokasi di dalam kotak [baratDaya]-[timurLaut].
  /// Untuk peta: hanya memuat area yang sedang dilihat.
  Future<List<Customer>> customersDiArea(
    LatLng baratDaya,
    LatLng timurLaut, {
    bool milikSaya = false,
  });
  Future<void> addCustomer(CustomerBaru c, Profile oleh);

  /// Check-in kunjungan. Mengembalikan jarak (meter) dan apakah valid (<= 100 m).
  Future<({double jarakM, bool valid})> checkIn(
    Customer c,
    LatLng posisi,
    Profile oleh,
  );

  Future<List<WilayahStat>> analisaWilayah({DateTime? dari, DateTime? sampai});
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

  /// Buat (id kosong) atau ubah kampanye. Hanya BM cabang itu atau owner.
  Future<void> simpanKampanye(Kampanye k, String cabangId);

  /// Pesanan yang boleh dilihat user ini (sales: miliknya; admin: cabangnya).
  Future<List<Pesanan>> pesanan();
  Future<void> simpanPesanan(PesananBaru p, Profile oleh);
  Future<void> ubahStatusPesanan(String id, PesananStatus status);
  Future<void> hapusPesanan(String id);
}
