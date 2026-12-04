import 'package:latlong2/latlong.dart';

import '../models/models.dart';

/// Satu-satunya pintu data untuk UI. Ada dua implementasi:
/// [DemoRepository] (data tiruan) dan SupabaseRepository.
abstract class Repository {
  Future<Profile?> currentProfile();
  Future<Profile> login(String email, String password);
  Future<void> logout();

  Future<List<Customer>> customers();
  Future<void> addCustomer(CustomerBaru c, Profile oleh);

  /// Check-in kunjungan. Mengembalikan jarak (meter) dan apakah valid (<= 100 m).
  Future<({double jarakM, bool valid})> checkIn(Customer c, LatLng posisi, Profile oleh);

  Future<List<WilayahStat>> analisaWilayah({DateTime? dari, DateTime? sampai});
  Future<List<SalesStat>> monitoringSales({DateTime? dari, DateTime? sampai});
}
