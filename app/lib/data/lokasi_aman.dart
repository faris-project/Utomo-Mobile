import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../models/models.dart';

/// Hanya untuk uji widget: pengganti GPS karena plugin tidak ada di lingkungan uji.
// ignore: avoid_setters_without_getters
Future<LokasiAman> Function()? lokasiUji;

/// Ambil posisi GPS beserta bukti untuk server. Menolak posisi dari mock location
/// (aplikasi lokasi palsu) di Android. Melempar [Exception] berpesan bila gagal.
Future<LokasiAman> ambilLokasi() async {
  final uji = lokasiUji;
  if (uji != null) return uji();
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw Exception('Layanan lokasi (GPS) belum aktif.');
  }
  var izin = await Geolocator.checkPermission();
  if (izin == LocationPermission.denied) {
    izin = await Geolocator.requestPermission();
  }
  if (izin == LocationPermission.denied ||
      izin == LocationPermission.deniedForever) {
    throw Exception('Izin lokasi ditolak. Aktifkan di pengaturan.');
  }
  final p = await Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
  );
  if (p.isMocked) {
    throw Exception(
      'Lokasi palsu (mock location) terdeteksi. Matikan aplikasi lokasi palsu lalu coba lagi.',
    );
  }
  return LokasiAman(
    posisi: LatLng(p.latitude, p.longitude),
    akurasi: p.accuracy,
    waktu: DateTime.now(),
  );
}
