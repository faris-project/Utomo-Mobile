import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'data/demo_repository.dart';
import 'data/repository.dart';
import 'data/supabase_repository.dart';
import 'models/models.dart';

final repositoryProvider = Provider<Repository>(
  (ref) => AppConfig.useSupabase
      ? SupabaseRepository(Supabase.instance.client)
      : DemoRepository(),
);

/// Sesi login. null = belum login.
class SessionNotifier extends AsyncNotifier<Profile?> {
  @override
  Future<Profile?> build() => ref.read(repositoryProvider).currentProfile();

  Future<void> login(String email, String password) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(repositoryProvider).login(email, password),
    );
  }

  Future<void> logout() async {
    await ref.read(repositoryProvider).logout();
    // Provider data meng-watch sesi, jadi otomatis dihitung ulang (cache user lama terbuang).
    state = const AsyncData(null);
  }
}

final sessionProvider = AsyncNotifierProvider<SessionNotifier, Profile?>(
  SessionNotifier.new,
);

final customersProvider = FutureProvider<List<Customer>>((ref) async {
  final profile = ref.watch(sessionProvider).value;
  return ref
      .read(repositoryProvider)
      .customers(milikSaya: profile?.role == UserRole.sales);
});

final produkProvider = FutureProvider<List<Produk>>((ref) async {
  final profile = ref.watch(sessionProvider).value;
  return ref.read(repositoryProvider).produk(cabangId: profile?.cabangId);
});

/// Semua SKU, termasuk yang nonaktif, untuk layar pengaturan.
final produkSemuaProvider = FutureProvider<List<Produk>>((ref) async {
  final profile = ref.watch(sessionProvider).value;
  return ref
      .read(repositoryProvider)
      .produk(semua: true, cabangId: profile?.cabangId);
});

final kampanyeProvider = FutureProvider<List<Kampanye>>((ref) async {
  final profile = ref.watch(sessionProvider).value;
  final cabang = profile?.cabangId;
  if (cabang == null) return const [];
  return ref.read(repositoryProvider).kampanye(cabang);
});

final pesananProvider = FutureProvider<List<Pesanan>>((ref) async {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).pesanan();
});

final analisaProvider = FutureProvider<List<WilayahStat>>((ref) async {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).analisaWilayah();
});

final salesStatProvider = FutureProvider<List<SalesStat>>((ref) async {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).monitoringSales();
});

/// Filter bersama untuk peta dan daftar customer.
class CustomerFilter {
  const CustomerFilter({
    this.kategori = const {},
    this.status = const {},
    this.kecamatan,
    this.query = '',
  });
  final Set<Kategori> kategori;
  final Set<CustomerStatus> status;
  final String? kecamatan;
  final String query;

  bool get kosong =>
      kategori.isEmpty && status.isEmpty && kecamatan == null && query.isEmpty;

  bool cocok(Customer c) {
    if (kategori.isNotEmpty && !kategori.contains(c.kategori)) return false;
    if (status.isNotEmpty && !status.contains(c.status)) return false;
    if (kecamatan != null && c.kecamatan != kecamatan) return false;
    if (query.isNotEmpty &&
        !c.nama.toLowerCase().contains(query.toLowerCase())) {
      return false;
    }
    return true;
  }

  CustomerFilter copyWith({
    Set<Kategori>? kategori,
    Set<CustomerStatus>? status,
    Object? kecamatan = _unset,
    String? query,
  }) => CustomerFilter(
    kategori: kategori ?? this.kategori,
    status: status ?? this.status,
    kecamatan: identical(kecamatan, _unset)
        ? this.kecamatan
        : kecamatan as String?,
    query: query ?? this.query,
  );
}

const _unset = Object();

class FilterNotifier extends Notifier<CustomerFilter> {
  @override
  CustomerFilter build() => const CustomerFilter();

  void set(CustomerFilter f) => state = f;
  void reset() => state = const CustomerFilter();
}

final filterProvider = NotifierProvider<FilterNotifier, CustomerFilter>(
  FilterNotifier.new,
);

final customersTerfilterProvider = Provider<AsyncValue<List<Customer>>>((ref) {
  final f = ref.watch(filterProvider);
  return ref
      .watch(customersProvider)
      .whenData((l) => l.where(f.cocok).toList());
});

/// Area peta yang sudah dimuat (kotak barat daya - timur laut), sedikit lebih
/// luas dari layar supaya geser kecil tidak memicu query baru.
typedef AreaPeta = ({LatLng barat, LatLng timur});

class AreaPetaNotifier extends Notifier<AreaPeta?> {
  @override
  AreaPeta? build() => null;

  /// Dipanggil saat kamera berhenti. Query baru hanya bila layar keluar dari
  /// area yang sudah dimuat (geser jauh atau zoom out).
  void lihat(LatLng barat, LatLng timur) {
    final a = state;
    if (a != null &&
        barat.latitude >= a.barat.latitude &&
        barat.longitude >= a.barat.longitude &&
        timur.latitude <= a.timur.latitude &&
        timur.longitude <= a.timur.longitude) {
      return;
    }
    final dLat = (timur.latitude - barat.latitude) * 0.5;
    final dLng = (timur.longitude - barat.longitude) * 0.5;
    state = (
      barat: LatLng(barat.latitude - dLat, barat.longitude - dLng),
      timur: LatLng(timur.latitude + dLat, timur.longitude + dLng),
    );
  }
}

final areaPetaProvider = NotifierProvider<AreaPetaNotifier, AreaPeta?>(
  AreaPetaNotifier.new,
);

/// Customer ber-lokasi di area peta saat ini (tanpa filter).
final customersPetaProvider = FutureProvider<List<Customer>>((ref) async {
  final profile = ref.watch(sessionProvider).value;
  final area = ref.watch(areaPetaProvider);
  if (area == null) return const [];
  return ref
      .read(repositoryProvider)
      .customersDiArea(
        area.barat,
        area.timur,
        milikSaya: profile?.role == UserRole.sales,
      );
});
