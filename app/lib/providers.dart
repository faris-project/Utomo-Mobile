import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'data/demo_repository.dart';
import 'data/repository.dart';
import 'data/supabase_repository.dart';
import 'models/belanja.dart';
import 'models/cuti.dart';
import 'models/karyawan.dart';
import 'models/models.dart';

final repositoryProvider = Provider<Repository>(
  (ref) => AppConfig.useSupabase
      ? SupabaseRepository(Supabase.instance.client)
      : DemoRepository(contoh: true, banyakCabang: true),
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

/// Kantor yang sedang dipilih Owner atau RM untuk menyaring Beranda, Customer, Pesanan, dan
/// Analisa. null = semua kantor. Kembali ke semua kantor saat sesi berganti.
class CabangFilterNotifier extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(sessionProvider);
    return null;
  }

  void pilih(String? id) => state = id;
}

final cabangFilterProvider = NotifierProvider<CabangFilterNotifier, String?>(
  CabangFilterNotifier.new,
);

final customersProvider = FutureProvider<List<Customer>>((ref) async {
  final profile = ref.watch(sessionProvider).value;
  final cabang = ref.watch(cabangFilterProvider);
  return ref
      .read(repositoryProvider)
      .customers(milikSaya: profile?.role == UserRole.sales, cabangId: cabang);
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

final stokProvider = FutureProvider<List<StokItem>>((ref) async {
  final cabang =
      ref.watch(sessionProvider).value?.cabangId ??
      ref.watch(cabangFilterProvider);
  if (cabang == null) return const [];
  return ref.read(repositoryProvider).stok(cabang);
});

final kampanyeProvider = FutureProvider<List<Kampanye>>((ref) async {
  final profile = ref.watch(sessionProvider).value;
  final cabang = profile?.cabangId;
  if (cabang == null) return const [];
  return ref.read(repositoryProvider).kampanye(cabang);
});

final penggunaProvider = FutureProvider<List<Pengguna>>((ref) async {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).pengguna();
});

final cabangProvider = FutureProvider<List<Cabang>>(
  (ref) => ref.read(repositoryProvider).cabangAktif(),
);

final pengirimanProvider = FutureProvider<List<Pengiriman>>((ref) async {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).pengiriman();
});

final returProvider = FutureProvider<List<ReturBarang>>((ref) async {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).retur();
});

/// Pesanan siap angkut (disetujui penuh dan dikonfirmasi inventory) yang belum masuk
/// pengiriman mana pun (stop gagal dihitung bebas).
final siapKirimProvider = FutureProvider<List<Pesanan>>((ref) async {
  final pesanan = await ref.watch(pesananProvider.future);
  final pengiriman = await ref.watch(pengirimanProvider.future);
  final retur = await ref.watch(returProvider.future);
  final terpakai = {
    for (final p in pengiriman)
      for (final s in p.stops)
        if (s.status != StopStatus.gagal) s.pesananId,
    // Barang yang masih pulang belum bisa dijadwalkan lagi.
    for (final r in retur)
      if (!r.diterima) r.pesananId,
  };
  return [
    for (final o in pesanan)
      if (o.status == PesananStatus.disetujui &&
          o.siap &&
          !o.terkirim &&
          !terpakai.contains(o.id))
        o,
  ];
});

/// Daftar belanja dan status retensi tiap customer, dihitung dari pesanan yang boleh dibaca
/// peran ini (sales hanya miliknya, supervisor timnya, dan seterusnya).
final belanjaProvider = Provider<AsyncValue<Map<String, BelanjaCustomer>>>(
  (ref) => ref
      .watch(pesananProvider)
      .whenData((l) => hitungBelanja(l, DateTime.now())),
);

/// Tampilan halaman Customer: daftar biasa atau retensi, dan filter status awalnya. Dipakai
/// kartu di Beranda untuk membuka halaman Customer langsung di daftar yang dimaksud.
class TampilanCustomer {
  const TampilanCustomer({this.retensi = false, this.status});
  final bool retensi;
  final StatusRetensi? status;
}

class TampilanCustomerNotifier extends Notifier<TampilanCustomer> {
  @override
  TampilanCustomer build() => const TampilanCustomer();
  void set(TampilanCustomer t) => state = t;
}

final tampilanCustomerProvider =
    NotifierProvider<TampilanCustomerNotifier, TampilanCustomer>(
      TampilanCustomerNotifier.new,
    );

final pesananProvider = FutureProvider<List<Pesanan>>((ref) async {
  ref.watch(sessionProvider);
  final cabang = ref.watch(cabangFilterProvider);
  final semua = await ref.read(repositoryProvider).pesanan();
  if (cabang == null) return semua;
  return [
    for (final p in semua)
      if (p.cabangId == cabang) p,
  ];
});

final analisaProvider = FutureProvider<List<WilayahStat>>((ref) async {
  ref.watch(sessionProvider);
  final cabang = ref.watch(cabangFilterProvider);
  final semua = await ref
      .read(repositoryProvider)
      .analisaWilayah(cabangId: cabang);
  return cabang == null
      ? semua
      : [
          for (final w in semua)
            if (w.cabangId == null || w.cabangId == cabang) w,
        ];
});

final salesStatProvider = FutureProvider<List<SalesStat>>((ref) async {
  ref.watch(sessionProvider);
  final cabang = ref.watch(cabangFilterProvider);
  final semua = await ref.read(repositoryProvider).monitoringSales();
  return cabang == null
      ? semua
      : [
          for (final s in semua)
            if (s.cabangId == cabang) s,
        ];
});

/// Filter daftar customer.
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
  CustomerFilter build() {
    ref.watch(sessionProvider); // ganti peran = filter bersih
    return const CustomerFilter();
  }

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

final semuaTimProvider = FutureProvider<List<AnggotaTim>>((ref) async {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).semuaTim();
});

final absensiHariIniProvider = FutureProvider<Absensi?>((ref) async {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).absensiHariIni();
});

/// Riwayat absensi; argumen true = tim di bawah user (supervisor, BM).
final riwayatAbsensiProvider = FutureProvider.family<List<Absensi>, bool>((
  ref,
  tim,
) async {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).riwayatAbsensi(tim: tim);
});

final riwayatKunjunganProvider =
    FutureProvider.family<List<KunjunganRiwayat>, bool>((ref, tim) async {
      ref.watch(sessionProvider);
      return ref.read(repositoryProvider).riwayatKunjungan(tim: tim);
    });

final riwayatPersetujuanProvider = FutureProvider.autoDispose
    .family<List<Persetujuan>, (String, int, PesananStatus)>(
      (ref, k) => ref.read(repositoryProvider).riwayatPersetujuan(k.$1),
    );

/// Struktur tim yang terlihat oleh jenjang manajerial: supervisor melihat timnya, BM dan Owner
/// semua supervisor dan sales. Kosong bila peran ini tidak boleh membacanya.
final strukturTimProvider = FutureProvider<List<AnggotaTim>>((ref) async {
  final role = ref.watch(sessionProvider).value?.role;
  final repo = ref.read(repositoryProvider);
  return switch (role) {
    UserRole.supervisor => repo.tim(),
    UserRole.branchManager || UserRole.owner => repo.semuaTim(),
    _ => const <AnggotaTim>[],
  };
});

/// Absensi anggota tim (supervisor dan BM), untuk melihat siapa yang sudah clock in.
final absensiTimProvider = FutureProvider<List<Absensi>>((ref) async {
  final role = ref.watch(sessionProvider).value?.role;
  if (role != UserRole.supervisor && role != UserRole.branchManager) {
    return const [];
  }
  return ref.read(repositoryProvider).riwayatAbsensi(tim: true);
});

/// Percobaan kirim gagal untuk satu tujuan.
final percobaanProvider = FutureProvider.family<List<PercobaanKirim>, String>((
  ref,
  stopId,
) {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).percobaan(stopId);
});

/// Pengajuan pulang: kurir melihat miliknya, sales pemilik pesanan yang harus memutuskan.
final permintaanPulangProvider = FutureProvider<List<PermintaanPulang>>((ref) {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).permintaanPulang();
});

/// Profil lengkap user yang sedang masuk.
final profilSayaProvider = FutureProvider<Karyawan>((ref) {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).profilSaya();
});

/// Semua karyawan dengan datanya (HR dan Owner).
final karyawanProvider = FutureProvider<List<Karyawan>>((ref) {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).karyawan();
});

final saldoCutiProvider = FutureProvider<List<SaldoCuti>>((ref) {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).saldoCuti();
});

final kebijakanProvider = FutureProvider<Map<String, Kebijakan>>((ref) {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).kebijakan();
});

/// Pengecualian kebijakan satu cabang (kode -> nilai).
final kebijakanCabangProvider = FutureProvider.family<Map<String, int>, String>(
  (ref, cabangId) {
    ref.watch(sessionProvider);
    return ref.read(repositoryProvider).kebijakanCabang(cabangId);
  },
);

/// Bukti terima satu tujuan; kosong bila belum terkirim.
final buktiTerimaProvider = FutureProvider.family<BuktiTerima?, String>((
  ref,
  stopId,
) {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).buktiTerima(stopId);
});

final harusGantiSandiProvider = FutureProvider<bool>((ref) {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).harusGantiSandi();
});

final logAkunProvider = FutureProvider<List<LogAkun>>((ref) {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).logAkun();
});

final alasanGagalProvider = FutureProvider<List<AlasanGagal>>((ref) {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).alasanGagal();
});

final statusKerjaProvider = FutureProvider<List<StatusKerja>>((ref) {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).statusKerja();
});

final jenisPeringatanProvider = FutureProvider<List<JenisPeringatan>>((ref) {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).jenisPeringatan();
});

final suratPeringatanProvider =
    FutureProvider.family<List<SuratPeringatan>, String>((ref, profileId) {
      ref.watch(sessionProvider);
      return ref.read(repositoryProvider).suratPeringatan(profileId);
    });

final jenisCutiProvider = FutureProvider<List<JenisCuti>>((ref) {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).jenisCuti();
});

final pengajuanCutiProvider = FutureProvider<List<PengajuanCuti>>((ref) {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).pengajuanCuti();
});

/// Rekap kehadiran per bulan (argumen = tanggal pertama bulan).
final rekapKehadiranProvider =
    FutureProvider.family<List<RekapHadir>, DateTime>((ref, bulan) {
      ref.watch(sessionProvider);
      return ref.read(repositoryProvider).rekapKehadiran(bulan);
    });

final jamKerjaProvider = FutureProvider<List<JamKerja>>((ref) {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).jamKerja();
});

final liburNasionalProvider = FutureProvider<List<LiburNasional>>((ref) {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).liburNasional();
});

final permintaanUbahHrProvider = FutureProvider<List<PermintaanUbahHr>>((ref) {
  ref.watch(sessionProvider);
  return ref.read(repositoryProvider).permintaanUbahHr();
});
