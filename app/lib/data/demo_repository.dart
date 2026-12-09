import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

import 'package:material_ui/material_ui.dart' show TimeOfDay;

import '../models/cuti.dart';
import '../models/karyawan.dart';
import '../models/models.dart';
import 'repository.dart';

/// Data TIRUAN Purbalingga untuk demo. Titik pusat kecamatan hanya perkiraan
/// kasar (bukan batas resmi), customer dan omzet dibuat acak dengan seed tetap.
class DemoRepository implements Repository {
  /// [contoh] mengisi pesanan dan pengiriman di berbagai tahap (lihat [isiContoh]).
  DemoRepository({bool contoh = false, this.banyakCabang = false}) {
    _generate();
    if (banyakCabang) _generateCabangLain();
    if (contoh) unawaited(isiContoh());
  }

  /// Menambah tiga kantor di kabupaten dan provinsi lain, dengan data sedikit saja, supaya
  /// tampilan Owner dan RM terlihat penuh (filter, perbandingan cabang dan provinsi).
  final bool banyakCabang;

  /// Data contoh alur pesanan lewat API repository yang sama dengan aplikasi, supaya
  /// tiap kondisi bisa dilihat di demo: draft, menunggu BM/RM/Owner, ditolak (tingkat 1
  /// dan 3), perlu disiapkan, siap angkut, pengiriman
  /// disiapkan, di jalan (terkirim, gagal, menunggu), dan selesai. Berakhir logout.
  Future<void> isiContoh() async {
    _mengisi = true;
    try {
      await _isiContoh();
    } finally {
      _session = null;
      _mengisi = false;
    }
  }

  Future<void> _isiContoh() async {
    final sales = await login('sales@demo', 'x');
    final produk = await this.produk(cabangId: sales.cabangId);
    final cust = (await customers()).take(14).toList();
    var hariLalu = 14;
    Future<String> psn(
      int ci,
      List<(int, double)> isi, {
      bool ajukan = true,
    }) async {
      await simpanPesanan(
        PesananBaru(
          customerId: cust[ci].id,
          tanggal: DateTime.now().subtract(Duration(days: hariLalu--)),
          ajukan: ajukan,
          items: [
            for (final (pi, q) in isi)
              ItemBaru(produk: produk[pi], qty: q, harga: produk[pi].harga),
          ],
        ),
        sales,
      );
      return _pesanan.last.id;
    }

    Future<void> setuju(String akun, List<String> ids, {String? tolak}) async {
      await login('$akun@demo', 'x');
      for (final id in ids) {
        await setujuiPesanan(id, setuju: tolak == null, catatan: tolak);
      }
    }

    Future<void> siap(List<String> ids, {bool konfirmasi = true}) async {
      await login('inventory@demo', 'x');
      for (final id in ids) {
        final o = _pesanan.firstWhere((x) => x.id == id);
        for (final i in o.items) {
          await siapkanItem(i.id, i.produkKode, i.qty);
        }
        if (konfirmasi) await konfirmasiSiap(id);
      }
    }

    await psn(0, [(0, 5)], ajukan: false); // draft
    await psn(1, [(0, 8)]); // menunggu BM
    final menungguRm = await psn(2, [(1, 6)]);
    final menungguOwner = await psn(3, [(2, 4)]);
    final tolakBm = await psn(4, [(0, 3)]);
    final tolakOwner = await psn(5, [(1, 12)]);
    final perlu = await psn(6, [(0, 10), (2, 5)]);
    final sebagian = await psn(7, [(1, 7), (3, 2)]);
    final stokKurang = await psn(8, [(0, 150)]);
    final angkut = await psn(9, [(2, 6)]);
    final kirim = [
      for (var n = 10; n < 14; n++) await psn(n, [(n % 4, 3.0 + n)]),
    ];
    final besar = await psn(0, [
      (0, 250),
    ]); // di atas batas materai: tanda tangan basah
    final besarJalan = await psn(1, [
      (2, 80),
      (1, 70),
    ]); // sama, tetapi masih di jalan: bisa dicoba menerima

    await setuju('bm', [
      menungguRm,
      menungguOwner,
      tolakOwner,
      perlu,
      sebagian,
      stokKurang,
      angkut,
      ...kirim,
      besar,
      besarJalan,
    ]);
    await setuju('bm', [tolakBm], tolak: 'Harga di bawah batas cabang');
    await setuju('rm', [
      menungguOwner,
      tolakOwner,
      perlu,
      sebagian,
      stokKurang,
      angkut,
      ...kirim,
      besar,
      besarJalan,
    ]);
    await setuju('owner', [
      perlu,
      sebagian,
      stokKurang,
      angkut,
      ...kirim,
      besar,
      besarJalan,
    ]);
    await setuju('owner', [
      tolakOwner,
    ], tolak: 'Batas kredit customer terlampaui');

    await siap([angkut, ...kirim, besar, besarJalan]);
    // Pesanan 'perlu', 'sebagian', dan 'stokKurang' sengaja belum dipindai: penyiapan
    // (scan lalu isi jumlah) bisa didemokan dari awal, dan stok C-Truss cukup untuk 150.

    // Pengiriman A: menunggu dimuat. Pengiriman B: di jalan. Pengiriman C: selesai.
    await buatPengiriman(kurirId: 'u-miles', pesananIds: [angkut]);
    await buatPengiriman(kurirId: 'u-miles', pesananIds: kirim.sublist(0, 3));
    await buatPengiriman(kurirId: 'u-miles', pesananIds: [kirim[3], besar]);
    await buatPengiriman(kurirId: 'u-miles', pesananIds: [besarJalan]);
    await login('miles@demo', 'x');
    Map<String, double> muatan(PengirimanStop st) => {
      for (final i in _pesanan.firstWhere((x) => x.id == st.pesananId).items)
        i.produkId: i.qtySiap!,
    };
    final gs = await pengiriman();
    final b = gs.firstWhere((g) => g.stops.length == 3);
    final c = gs.firstWhere((g) => g.stops.any((st) => st.pesananId == besar));
    final d = gs.firstWhere(
      (g) => g.stops.any((st) => st.pesananId == besarJalan),
    );
    for (final g in [b, c, d]) {
      for (final st in g.stops) {
        await ambilPesanan(g.id, st.kode!, muatan(st));
      }
      await berangkatPengiriman(g.id);
    }
    final lembar = base64Decode(_ttdContoh);
    Future<void> terima(String stopId, String pesananId) async {
      final layar = (await aturanTtd(pesananId))!.bolehLayar;
      await terimaStop(
        stopId,
        metode: layar ? MetodeTtd.layar : MetodeTtd.basah,
        ttdPng: layar ? lembar : null,
        foto: layar ? null : lembar,
        namaPenerima: layar ? 'Penerima contoh' : null,
        waktu: DateTime.now(),
      );
    }

    for (final st in c.stops) {
      await terima(st.id, st.pesananId);
    }
    await terima(b.stops[0].id, b.stops[0].pesananId);
    final gagal = b.stops[1].id;
    for (var n = 0; n < batasPercobaan; n++) {
      await catatPercobaan(
        gagal,
        'toko_tutup',
        Uint8List.fromList(const [1]),
        lat: -7.388,
        lng: 109.364,
      );
    }
    await ajukanPulang(gagal);
    _isiRiwayatOrder(DateTime.now());
  }

  static const cabangId = 'pbg';

  /// Gambar tanda tangan contoh (PNG kecil yang sah), dipakai bukti terima di data contoh.
  static const _ttdContoh =
      'iVBORw0KGgoAAAANSUhEUgAAAPAAAABaCAYAAACG0tsaAAACjklEQVR42u3dMVLEMAwFUB+CmjNx/8tAQbdDQ9aJ9aX3ZtIxA2j114kTO2sBAAAAAOd8fH59vx6qAqHhFWRoEF4hhvDwCjGEh1eIoXh4r/4cUCy8Zqehye0iIYbA0depNDR5WEOAIfhJK6MwhD8qKcAQ/JyzURjCFyoIMASvMjIKQ/gyQQGGwvd9jcLQfJG+AEPg6CvA0GSLHCEGAQZOBMtkFoTvMCnAEDwqGoUhfEQUYN7tH1UQYML7VTEOns4KMXomuCA+DMydNAtwhQ9Ek+hVBQn8UGxSr1cVJXQU9qYJp86KEvpF4nUxBhpFaXYdLsT6VGFW3r3ov363EDtLFN5if9OV5pjQUJXOOoQ3rDAJK6K6hrja5YPwBjbgqfXIO9444b3PTp3Hn5ac2NJn54b1k8Jr04dDKy6qFydlT64Oo8SO8No37cEVFynFSdmXOrnZdk7i2Xr4ocaYGuA7GyOx4d6txx1BbnXde8c/k1aclMboUNfdtfUa2odGoe6NZtLlzMCw45R8Lbd74r/hUm73TJ5b2D0Z1up2kVse1/72E40xeXa/8i2plqNQ59lSTw6drYnwPjBj2Olhg0rXU9MfUa38aGbkB9CpUAnf6imLRCot11zLI5BjpuYTvtUt0+S2a8EJy90mb04gvOHXglNOVaqfltlrDPs3/bMey4ovo2/HEKuWiSO9EBpiVbJhvl4Ivz/KrFFYP7gWxFsfgQp7SfkUICRUAgyho7DwQrOlfCoPodvlqjoE74ah4jB0u1wgfLtc4MDbIVQYAia0hBdsVAic3ueswt5fJw5dRKuGnnjoPg3tEGIhcjiEV3gdDuF1OARHiB0PN7TwUCLEqm+fMwAAAAAAAAAAAPj1Ax4p7ocQoL3RAAAAAElFTkSuQmCC';

  /// Nama orang untuk tiap peran yang login di demo (nama peran tampil terpisah).
  static const _namaDemo = {
    'owner': 'Hendra Utomo',
    'manajemen': 'Rina Kusuma',
    'hr': 'Maya Puspita',
    'branch_manager': 'Bambang Wicaksono',
    'supervisor': 'Eko Prasetyo',
    'inventory': 'Joko Santoso',
    'miles': 'Rudi Hartono',
  };

  static const _usaha = [
    'Maju Jaya',
    'Sumber Rejeki',
    'Berkah Abadi',
    'Karya Mandiri',
    'Sinar Baja',
    'Cahaya Makmur',
    'Putra Mulya',
    'Surya Atap',
    'Tunas Baru',
    'Mitra Konstruksi',
    'Harapan Jaya',
    'Bumi Raya',
    'Gunung Mas',
    'Sejahtera',
    'Anugerah',
    'Prima Teknik',
    'Lancar Jaya',
    'Citra Bangun',
    'Rizki Barokah',
    'Graha Utama',
  ];

  // id, nama kabupaten/kota, provinsi
  static const _cabangLain = <(String, String, String)>[
    ('cbn', 'Cirebon', 'Jawa Barat'),
    ('mlg', 'Malang', 'Jawa Timur'),
    ('smn', 'Sleman', 'DI Yogyakarta'),
  ];

  // cabang, kecamatan, lat, lng
  static const _kecamatanLain = <(String, String, double, double)>[
    ('cbn', 'Harjamukti', -6.760, 108.540),
    ('cbn', 'Kesambi', -6.730, 108.550),
    ('cbn', 'Lemahwungkuk', -6.715, 108.570),
    ('cbn', 'Kejaksan', -6.705, 108.555),
    ('mlg', 'Klojen', -7.980, 112.630),
    ('mlg', 'Lowokwaru', -7.940, 112.620),
    ('mlg', 'Blimbing', -7.950, 112.650),
    ('mlg', 'Sukun', -8.000, 112.610),
    ('smn', 'Depok', -7.760, 110.400),
    ('smn', 'Mlati', -7.740, 110.350),
    ('smn', 'Gamping', -7.800, 110.320),
    ('smn', 'Kalasan', -7.770, 110.470),
  ];

  static const _jarakValidM = 100.0;

  // nama, lat, lng, bobot sebaran customer
  static const _kecamatan = <(String, double, double, int)>[
    ('Purbalingga', -7.388, 109.364, 10),
    ('Kalimanah', -7.400, 109.310, 8),
    ('Padamara', -7.430, 109.400, 6),
    ('Kutasari', -7.350, 109.300, 6),
    ('Bojongsari', -7.370, 109.330, 5),
    ('Mrebet', -7.280, 109.330, 4),
    ('Bobotsari', -7.270, 109.410, 4),
    ('Karanganyar', -7.340, 109.430, 3),
    ('Kaligondang', -7.420, 109.250, 3),
    ('Kemangkon', -7.480, 109.380, 3),
    ('Bukateja', -7.470, 109.440, 2),
    ('Kejobong', -7.400, 109.480, 2),
    ('Pengadegan', -7.380, 109.520, 1),
    ('Rembang', -7.230, 109.380, 1),
    ('Karangmoncol', -7.300, 109.480, 1),
    ('Karangreja', -7.250, 109.280, 0),
    ('Karangjambu', -7.220, 109.440, 0),
    ('Kertanegara', -7.320, 109.260, 1),
  ];

  static const _sales = <(String, String)>[
    ('s1', 'Agus Setiawan'),
    ('s2', 'Budi Santoso'),
    ('s3', 'Citra Lestari'),
    ('s4', 'Dewi Anggraini'),
  ];

  static const _produk = ['C-Truss', 'Spandex', 'Bondex', 'Reng', 'Screw'];

  final _customers = <Customer>[];
  final _potensi = <String, int>{}; // kecamatan -> total potensi
  final _omzetBulanan =
      <String, List<double>>{}; // customerId -> 6 bulan terakhir
  final _kunjungan =
      <
        ({
          String customerId,
          String salesId,
          DateTime waktu,
          bool valid,
          double? jarak,
          List<String> tanda,
        })
      >[];
  Profile? _session;

  /// Selama data contoh diisi, sesi sementara (login berganti peran) tidak terlihat aplikasi.
  bool _mengisi = false;
  final _rnd = Random(42);

  void _generate() {
    for (final k in _kecamatan) {
      _potensi[k.$1] = 15 + _rnd.nextInt(45);
    }
    final total = _kecamatan.fold<int>(0, (a, k) => a + k.$4);
    const kategori = [
      Kategori.tokoBangunan,
      Kategori.tokoBangunan,
      Kategori.kontraktor,
      Kategori.aplikator,
      Kategori.subdistributor,
      Kategori.proyek,
    ];
    const status = [
      CustomerStatus.aktif,
      CustomerStatus.aktif,
      CustomerStatus.aktif,
      CustomerStatus.pasif,
      CustomerStatus.prospek,
    ];
    for (var g = 1; g <= 400; g++) {
      var pick = _rnd.nextInt(total);
      var kec = _kecamatan.first;
      for (final k in _kecamatan) {
        if (pick < k.$4) {
          kec = k;
          break;
        }
        pick -= k.$4;
      }
      final kat = kategori[g % kategori.length];
      final st = status[g % status.length];
      final potensi = (5 + g % 20) * 1000000.0;
      final sales = _sales[g % _sales.length].$1;
      _customers.add(
        Customer(
          id: 'c$g',
          cabangId: cabangId,
          nama: '${kat.label} ${_usaha[g % _usaha.length]} ${kec.$1}',
          pemilik: 'Pemilik $g',
          whatsapp: '08${(1000000000 + g * 7919).toString().padLeft(10, '0')}',
          alamat: 'Kec. ${kec.$1}, Purbalingga',
          kecamatan: kec.$1,
          kategori: kat,
          status: st,
          produk: [
            for (var i = 0; i <= g % 3; i++) _produk[(g + i) % _produk.length],
          ],
          potensiOmzet: potensi,
          salesId: sales,
          lokasi: LatLng(
            kec.$2 + (_rnd.nextDouble() - 0.5) * 0.04,
            kec.$3 + (_rnd.nextDouble() - 0.5) * 0.04,
          ),
        ),
      );
      if (st == CustomerStatus.aktif) {
        _omzetBulanan['c$g'] = [
          for (var m = 0; m < 6; m++)
            (potensi * (0.3 + _rnd.nextDouble() * 0.9) / 1000).round() * 1000.0,
        ];
      }
    }
    // Riwayat kunjungan acak dalam 30 hari terakhir.
    final now = DateTime.now();
    for (var i = 0; i < _customers.length; i++) {
      if (i % 3 == 0) continue; // sepertiga customer belum pernah dikunjungi
      final c = _customers[i];
      _kunjungan.add((
        customerId: c.id,
        salesId: c.salesId!,
        waktu: now.subtract(
          Duration(days: _rnd.nextInt(28), hours: _rnd.nextInt(8)),
        ),
        valid: _rnd.nextDouble() > 0.15,
        jarak: null,
        tanda: const [],
      ));
    }
    _isiAbsensiDemo(now);
  }

  /// Riwayat order terkirim di kantor utama: customer langganan dengan jeda 14 hari yang
  /// terlambat, jatuh tempo, atau masih sesuai (kartu Retensi), dan order bulanan lima
  /// bulan ke belakang supaya grafik omzet BM terisi.
  void _isiRiwayatOrder(DateTime now) {
    final aktif = [
      for (final c in _customers)
        if (c.status == CustomerStatus.aktif && c.cabangId == cabangId) c,
    ];
    void order(Customer c, int hariLalu, String id, double total) {
      final kirim = now.subtract(Duration(days: hariLalu));
      _pesanan.add(
        Pesanan(
          id: id,
          kode: id.toUpperCase(),
          cabangId: c.cabangId,
          customerId: c.id,
          customerNama: c.nama,
          salesId: c.salesId!,
          salesNama: _sales.firstWhere((s) => s.$1 == c.salesId).$2,
          tanggal: kirim.subtract(const Duration(days: 3)),
          status: PesananStatus.disetujui,
          tahapSetuju: 3,
          total: total,
          siapAt: kirim.subtract(const Duration(days: 2)),
          terkirimAt: kirim,
        ),
      );
    }

    // Order terakhir 60 hari lalu (terlambat), 20 (jatuh tempo), 5 (sesuai).
    const terakhir = [60, 20, 5];
    for (final (k, c) in aktif.skip(20).take(12).indexed) {
      for (var n = 0; n < 4; n++) {
        order(c, terakhir[k % 3] + n * 14, 'rw-$k-$n', (6 + k % 5) * 1e6);
      }
    }
    for (final (k, c) in aktif.skip(60).take(10).indexed) {
      for (var m = 1; m <= 5; m++) {
        order(c, m * 30 - k, 'rb-$k-$m', (8 + (k + m) % 7) * 1e6);
      }
    }
  }

  /// Tiga kantor tambahan: BM dan dua sales per kantor, 24 customer, dan 10 pesanan terkirim
  /// yang tersebar dalam lima bulan, dengan skala omzet berbeda per kantor.
  void _generateCabangLain() {
    final skala = {'cbn': 1.0, 'mlg': 1.5, 'smn': 0.7};
    final rnd = Random(7);
    const kategori = [
      Kategori.tokoBangunan,
      Kategori.kontraktor,
      Kategori.aplikator,
      Kategori.subdistributor,
    ];
    const status = [
      CustomerStatus.aktif,
      CustomerStatus.aktif,
      CustomerStatus.aktif,
      CustomerStatus.pasif,
      CustomerStatus.prospek,
    ];
    final sekarang = DateTime.now();
    for (final (id, kab, _) in _cabangLain) {
      final kec = _kecamatanLain.where((k) => k.$1 == id).toList();
      final sales = ['$id-s1', '$id-s2'];
      _pengguna.addAll([
        Pengguna(
          id: '$id-bm',
          nama: 'BM $kab',
          role: UserRole.branchManager,
          cabangId: id,
          cabangNama: kab,
          aktif: true,
        ),
        for (final (i, s) in sales.indexed)
          Pengguna(
            id: s,
            nama: 'Sales $kab ${i + 1}',
            role: UserRole.sales,
            cabangId: id,
            cabangNama: kab,
            aktif: true,
          ),
      ]);
      for (final k in kec) {
        _potensi[k.$2] = 18 + rnd.nextInt(30);
      }
      final milik = <Customer>[];
      for (var g = 1; g <= 24; g++) {
        final k = kec[g % kec.length];
        final kat = kategori[g % kategori.length];
        final st = status[g % status.length];
        final potensi = (6 + g % 14) * 1000000.0 * skala[id]!;
        final c = Customer(
          id: '$id-c$g',
          cabangId: id,
          nama: '${kat.label} ${_usaha[(g * 3) % _usaha.length]} $kab',
          pemilik: 'Pemilik $kab $g',
          whatsapp: '08${(2000000000 + g * 7919).toString().padLeft(10, '0')}',
          alamat: 'Kec. ${k.$2}, $kab',
          kecamatan: k.$2,
          kategori: kat,
          status: st,
          produk: [_produk[g % _produk.length]],
          potensiOmzet: potensi,
          salesId: sales[g % 2],
          lokasi: LatLng(
            k.$3 + (rnd.nextDouble() - 0.5) * 0.03,
            k.$4 + (rnd.nextDouble() - 0.5) * 0.03,
          ),
        );
        milik.add(c);
        _customers.add(c);
        if (st == CustomerStatus.aktif) {
          _omzetBulanan[c.id] = [
            for (var m = 0; m < 6; m++)
              (potensi * (0.3 + rnd.nextDouble() * 0.9) / 1000).round() *
                  1000.0,
          ];
        }
        if (g % 3 != 0) {
          _kunjungan.add((
            customerId: c.id,
            salesId: c.salesId!,
            waktu: sekarang.subtract(
              Duration(days: rnd.nextInt(28), hours: rnd.nextInt(8)),
            ),
            valid: rnd.nextDouble() > 0.15,
            jarak: null,
            tanda: const [],
          ));
        }
      }
      final aktif = milik
          .where((c) => c.status == CustomerStatus.aktif)
          .toList();
      for (var n = 0; n < 10; n++) {
        final c = aktif[n % aktif.length];
        final hariLalu = 3 + n * 15 + rnd.nextInt(6);
        final tanggal = sekarang.subtract(Duration(days: hariLalu));
        final total = ((4 + rnd.nextInt(14)) * 1000000 * skala[id]!)
            .roundToDouble();
        _pesanan.add(
          Pesanan(
            id: 'ps-$id-$n',
            kode:
                'PS-${id.toUpperCase()}-${(n + 1).toString().padLeft(3, '0')}',
            cabangId: c.cabangId,
            customerId: c.id,
            customerNama: c.nama,
            salesId: c.salesId!,
            salesNama: c.salesId!.endsWith('1')
                ? 'Sales $kab 1'
                : 'Sales $kab 2',
            tanggal: tanggal,
            status: PesananStatus.disetujui,
            tahapSetuju: 3,
            total: total,
            siapAt: tanggal.add(const Duration(days: 1)),
            terkirimAt: tanggal.add(const Duration(days: 3)),
          ),
        );
      }
    }
  }

  // Riwayat absensi tiruan 5 hari terakhir; sebagian ditandai agar tampilan tinjauan terlihat.
  void _isiAbsensiDemo(DateTime now) {
    final orang = <(String, String)>[
      ..._sales,
      ('u-supervisor', 'Eko Prasetyo'),
    ];
    for (final (i, o) in orang.indexed) {
      for (var h = 1; h <= 5; h++) {
        final hari = DateTime(now.year, now.month, now.day - h);
        final tanda = (i * 5 + h) % 7 == 0
            ? const ['jam_tidak_cocok']
            : const <String>[];
        _absensi.add(
          Absensi(
            id: 'a-${o.$1}-$h',
            userId: o.$1,
            nama: o.$2,
            tanggal: hari,
            masuk: hari.add(Duration(hours: 8, minutes: (i * 5 + h) % 25)),
            keluar: hari.add(
              Duration(hours: 16, minutes: (i * 7 + h * 3) % 40),
            ),
            masukTanda: tanda,
          ),
        );
      }
    }
  }

  final _absensi = <Absensi>[];

  // ------------------------------------------------------------ auth
  @override
  Future<Profile?> currentProfile() async => _mengisi ? null : _session;

  /// Mode demo: peran ditentukan dari isi email (owner/manajemen/admin/lainnya = sales).
  @override
  Future<Profile> login(String email, String password) async {
    final e = email.toLowerCase();
    final role = e.startsWith('rm@')
        ? UserRole.regionalManager
        : e.startsWith('hr@') || e.startsWith('hrcabang@')
        ? UserRole.hr
        : e.contains('owner')
        ? UserRole.owner
        : e.contains('bm')
        ? UserRole.branchManager
        : e.contains('supervisor')
        ? UserRole.supervisor
        : e.contains('inventory')
        ? UserRole.inventory
        : e.contains('miles')
        ? UserRole.miles
        : UserRole.sales;
    final hrCabang = e.startsWith('hrcabang@');
    return _session = Profile(
      id: role == UserRole.sales
          ? 's1'
          : hrCabang
          ? 'u-hr-cabang'
          : 'u-${role.kode}',
      nama: role == UserRole.sales
          ? _sales.first.$2
          : _namaDemo[role.kode] ?? role.label,
      role: role,
      cabangId:
          role == UserRole.owner ||
              role == UserRole.regionalManager ||
              (role == UserRole.hr && !hrCabang)
          ? null
          : cabangId,
    );
  }

  @override
  Future<void> logout() async => _session = null;

  // ------------------------------------------------------------ customer
  @override
  Future<List<Customer>> customers({
    bool milikSaya = false,
    String? cabangId,
  }) async {
    final p = _session;
    if (milikSaya) return _customers.where((c) => c.salesId == p?.id).toList();
    if (cabangId != null) {
      return (await customers()).where((c) => c.cabangId == cabangId).toList();
    }
    if (p?.cabangId == null) return List.of(_customers);
    final cabang = _customers.where((c) => c.cabangId == p!.cabangId);
    // Sama dengan RLS: sales hanya miliknya, supervisor miliknya + timnya; BM, inventory, miles satu cabang.
    return switch (p!.role) {
      UserRole.sales => cabang.where((c) => c.salesId == p.id).toList(),
      UserRole.supervisor => () {
        final tim = {p.id, ..._sales.map((s) => s.$1)};
        return cabang.where((c) => tim.contains(c.salesId)).toList();
      }(),
      UserRole.inventory => cabang.where((c) {
        return _pesanan.any((o) => o.customerId == c.id && _inventoryLihat(o));
      }).toList(),
      _ => cabang.toList(),
    };
  }

  /// Sama dengan `private.inventory_lihat_pesanan` (047): disetujui, atau dibatalkan
  /// setelah barang pernah keluar gudang (siap angkut atau ada retur).
  bool _inventoryLihat(Pesanan o) =>
      o.status == PesananStatus.disetujui ||
      (o.status == PesananStatus.dibatalkan &&
          (o.siapAt != null || _retur.any((r) => r.pesananId == o.id)));

  @override
  Future<void> addCustomer(CustomerBaru c, Profile oleh) async {
    _customers.add(
      Customer(
        id: 'c${_customers.length + 1}',
        cabangId: oleh.cabangId ?? cabangId,
        nama: c.nama,
        pemilik: c.pemilik,
        whatsapp: c.whatsapp,
        alamat: c.alamat,
        kodeCustomer: c.kodeCustomer,
        desa: c.desa,
        kotaKab: c.kotaKab,
        provinsi: c.provinsi,
        kodeSls: c.kodeSls,
        sls: c.sls,
        kategori: c.kategori,
        status: c.status,
        produk: c.produk,
        potensiOmzet: c.potensiOmzet,
        salesId:
            oleh.role == UserRole.branchManager || oleh.role == UserRole.owner
            ? null
            : oleh.id,
        lokasi: c.lokasi,
        kecamatan: c.lokasi == null ? null : _kecamatanTerdekat(c.lokasi!),
      ),
    );
  }

  String _kecamatanTerdekat(LatLng p) {
    const d = Distance();
    return _kecamatan
        .reduce(
          (a, b) =>
              d(p, LatLng(a.$2, a.$3)) <= d(p, LatLng(b.$2, b.$3)) ? a : b,
        )
        .$1;
  }

  @override
  Future<({double jarakM, bool valid})> checkIn(
    Customer c,
    LokasiAman lokasi,
    Profile oleh,
  ) async {
    final tanda = _periksa(lokasi, oleh.id);
    final acuan = c.titikAcuan;
    final jarak = acuan == null
        ? double.infinity
        : const Distance()(lokasi.posisi, acuan);
    final valid =
        jarak <= _jarakValidM &&
        !tanda.contains('lompatan_lokasi') &&
        !tanda.contains('jam_tidak_cocok');
    _kunjungan.add((
      customerId: c.id,
      salesId: oleh.id,
      waktu: DateTime.now(),
      valid: valid,
      jarak: jarak.isFinite ? jarak : null,
      tanda: tanda,
    ));
    return (jarakM: jarak, valid: valid);
  }

  /// Sama dengan pemeriksaan di server: tolak mock, tandai jam, akurasi, dan lompatan.
  List<String> _periksa(LokasiAman l, String userId) {
    if (l.mock) {
      throw Exception(
        'Lokasi palsu (mock location) terdeteksi. Matikan aplikasi lokasi palsu lalu coba lagi.',
      );
    }
    final tanda = <String>[];
    if (l.akurasi > 100) tanda.add('akurasi_buruk');
    if (DateTime.now().difference(l.waktu).abs() > const Duration(minutes: 2)) {
      tanda.add('jam_tidak_cocok');
    }
    final terakhir = _lokasiTerakhir[userId];
    if (terakhir != null) {
      final jarak = const Distance()(terakhir.$1, l.posisi);
      final detik = max(DateTime.now().difference(terakhir.$2).inSeconds, 60);
      if (jarak > 1000 && jarak / detik * 3.6 > 150) {
        tanda.add('lompatan_lokasi');
      }
    }
    _lokasiTerakhir[userId] = (l.posisi, DateTime.now());
    return tanda;
  }

  final _lokasiTerakhir = <String, (LatLng, DateTime)>{};

  // ------------------------------------------------------------ absensi
  DateTime _hari(DateTime t) => DateTime(t.year, t.month, t.day);

  @override
  Future<Absensi?> absensiHariIni() async {
    final me = _session;
    final hariIni = _hari(DateTime.now());
    return _absensi
        .where((a) => a.userId == me?.id && _hari(a.tanggal) == hariIni)
        .firstOrNull;
  }

  @override
  Future<void> clockIn(LokasiAman lokasi, Profile oleh) async {
    if (!oleh.role.bisaAbsen) {
      throw Exception('Peran Anda tidak memakai absensi');
    }
    final tanda = _periksa(lokasi, oleh.id);
    if (await absensiHariIni() != null) {
      throw Exception('Anda sudah clock in hari ini');
    }
    final sekarang = DateTime.now();
    _absensi.add(
      Absensi(
        id: 'a-${oleh.id}-${sekarang.millisecondsSinceEpoch}',
        userId: oleh.id,
        nama: oleh.nama,
        tanggal: _hari(sekarang),
        masuk: sekarang,
        masukTanda: tanda,
      ),
    );
  }

  @override
  Future<void> clockOut(LokasiAman lokasi, Profile oleh) async {
    final a = await absensiHariIni();
    if (a == null || a.keluar != null) {
      throw Exception('Belum clock in hari ini, atau sudah clock out');
    }
    final tanda = _periksa(lokasi, oleh.id);
    _absensi[_absensi.indexOf(a)] = Absensi(
      id: a.id,
      userId: a.userId,
      nama: a.nama,
      tanggal: a.tanggal,
      masuk: a.masuk,
      keluar: DateTime.now(),
      masukTanda: a.masukTanda,
      keluarTanda: tanda,
    );
  }

  final _atasan = <String, String?>{};

  @override
  Future<List<AnggotaTim>> semuaTim() async => [
    const AnggotaTim(
      id: 'u-supervisor',
      nama: 'Eko Prasetyo',
      role: UserRole.supervisor,
    ),
    for (final s in _sales)
      AnggotaTim(
        id: s.$1,
        nama: s.$2,
        role: UserRole.sales,
        atasanId: _atasan.containsKey(s.$1) ? _atasan[s.$1] : 'u-supervisor',
      ),
  ];

  @override
  Future<void> setAtasan(String salesId, String? atasanId) async {
    _atasan[salesId] = atasanId;
  }

  @override
  Future<List<AnggotaTim>> tim() async {
    final me = _session;
    if (me == null || !me.role.lihatTim) return const [];
    return [
      if (me.role == UserRole.branchManager)
        const AnggotaTim(
          id: 'u-supervisor',
          nama: 'Eko Prasetyo',
          role: UserRole.supervisor,
        ),
      for (final s in _sales)
        if (me.role == UserRole.branchManager ||
            (_atasan.containsKey(s.$1) ? _atasan[s.$1] : 'u-supervisor') ==
                me.id)
          AnggotaTim(id: s.$1, nama: s.$2, role: UserRole.sales),
    ];
  }

  @override
  Future<List<Absensi>> riwayatAbsensi({bool tim = false}) async {
    final me = _session;
    final ids = tim ? (await this.tim()).map((a) => a.id).toSet() : {me?.id};
    return _absensi.where((a) => ids.contains(a.userId)).toList()
      ..sort((a, b) => b.masuk.compareTo(a.masuk));
  }

  @override
  Future<List<KunjunganRiwayat>> riwayatKunjungan({bool tim = false}) async {
    final me = _session;
    final ids = tim ? (await this.tim()).map((a) => a.id).toSet() : {me?.id};
    final nama = {
      for (final s in _sales) s.$1: s.$2,
      'u-supervisor': 'Supervisor',
    };
    final cust = {for (final c in _customers) c.id: c.nama};
    final hasil = [
      for (final k in _kunjungan)
        if (ids.contains(k.salesId))
          KunjunganRiwayat(
            id: '${k.customerId}-${k.waktu.microsecondsSinceEpoch}',
            salesNama: nama[k.salesId] ?? me?.nama ?? '',
            customerNama: cust[k.customerId] ?? '',
            waktu: k.waktu,
            jarakM: k.jarak,
            valid: k.valid,
            tanda: k.tanda,
          ),
    ]..sort((a, b) => b.waktu.compareTo(a.waktu));
    return hasil.take(100).toList();
  }

  // ------------------------------------------------------------ analisa
  /// Meniru fungsi SQL `analisa_wilayah` (ambang 60% / 25%, skor 60:40).
  @override
  Future<List<WilayahStat>> analisaWilayah({
    DateTime? dari,
    DateTime? sampai,
    String? cabangId,
  }) async {
    final list = await customers();
    final maxPotensi = _potensi.values.fold<int>(0, max);
    final omzetKec = <String, double>{};
    for (final c in list) {
      final bulan = _omzetBulanan[c.id];
      if (bulan == null || c.kecamatan == null) continue;
      // indeks 0 = bulan ini, 5 = 5 bulan lalu
      final now = DateTime.now();
      var sum = 0.0;
      for (var m = 0; m < bulan.length; m++) {
        final periode = DateTime(now.year, now.month - m);
        if (dari != null && periode.isBefore(DateTime(dari.year, dari.month))) {
          continue;
        }
        if (sampai != null && periode.isAfter(sampai)) continue;
        sum += bulan[m];
      }
      omzetKec[c.kecamatan!] = (omzetKec[c.kecamatan!] ?? 0) + sum;
    }
    final totalOmzet = omzetKec.values.fold<double>(0, (a, b) => a + b);

    final hasil = <WilayahStat>[];
    final semuaKecamatan = [
      for (final k in _kecamatan) (k.$1, cabangId),
      if (banyakCabang)
        for (final k in _kecamatanLain) (k.$2, k.$1),
    ];
    for (final (kecNama, kecCabang) in semuaKecamatan) {
      final k = (kecNama,);
      final cust = list.where((c) => c.kecamatan == k.$1);
      final aktif = cust.where((c) => c.status == CustomerStatus.aktif).length;
      // Potensi tiruan tidak boleh lebih kecil dari customer aktif (penetrasi > 100% menyesatkan).
      final potensi = max(_potensi[k.$1] ?? 0, (aktif * 1.25).ceil());
      final pen = potensi > 0 ? aktif / potensi * 100 : null;
      final omzet = omzetKec[k.$1] ?? 0;
      hasil.add(
        WilayahStat(
          cabangId: kecCabang,
          kecamatanId: k.$1,
          kecamatan: k.$1,
          jumlahCustomer: cust.length,
          customerAktif: aktif,
          potensi: potensi,
          penetrasiPersen: pen == null ? null : (pen * 10).round() / 10,
          omzet: omzet,
          kontribusiPersen: totalOmzet > 0
              ? ((omzet / totalOmzet * 1000).round() / 10)
              : null,
          status: pen == null
              ? StatusPenetrasi.tanpaPotensi
              : pen >= 60
              ? StatusPenetrasi.tergarap
              : pen >= 25
              ? StatusPenetrasi.berkembang
              : StatusPenetrasi.belumTergarap,
          skorPrioritas: pen == null
              ? null
              : (((0.6 * (1 - min(pen / 100, 1)) +
                                0.4 * (potensi / maxPotensi)) *
                            1000)
                        .round() /
                    10),
        ),
      );
    }
    hasil.sort(
      (a, b) => (b.skorPrioritas ?? -1).compareTo(a.skorPrioritas ?? -1),
    );
    return hasil;
  }

  @override
  Future<List<SalesStat>> monitoringSales({
    DateTime? dari,
    DateTime? sampai,
  }) async {
    final d = dari ?? DateTime.now().subtract(const Duration(days: 30));
    final s = sampai ?? DateTime.now();
    final hasil = <SalesStat>[];
    final semuaSales = <(String, String, String?)>[
      for (final s in _sales) (s.$1, s.$2, cabangId),
      for (final u in _pengguna)
        if (u.role == UserRole.sales && !_sales.any((s) => s.$1 == u.id))
          (u.id, u.nama, u.cabangId),
    ];
    for (final sales in semuaSales) {
      final cust = _customers.where((c) => c.salesId == sales.$1).toList();
      final visits = _kunjungan
          .where(
            (k) =>
                k.salesId == sales.$1 &&
                !k.waktu.isBefore(d) &&
                !k.waktu.isAfter(s.add(const Duration(days: 1))),
          )
          .toList();
      final dikunjungi = visits.map((v) => v.customerId).toSet().length;
      hasil.add(
        SalesStat(
          salesId: sales.$1,
          sales: sales.$2,
          cabangId: sales.$3,
          jumlahCustomer: cust.length,
          kunjunganTotal: visits.length,
          kunjunganValid: visits.where((v) => v.valid).length,
          customerDikunjungi: dikunjungi,
          customerBelumDikunjungi: cust.length - dikunjungi,
          omzet: cust.fold<double>(
            0,
            (a, c) =>
                a +
                (_omzetBulanan[c.id]?.fold<double>(0, (x, y) => x + y) ?? 0),
          ),
        ),
      );
    }
    hasil.sort((a, b) => b.omzet.compareTo(a.omzet));
    return hasil;
  }

  // ------------------------------------------------------------ pesanan
  final _katalog = <Produk>[
    Produk(
      id: 'p1',
      kode: 'CTRUSS',
      nama: 'C-Truss',
      satuan: 'batang',
      hargaDefault: 85000,
      hargaMinimum: 77000,
    ),
    Produk(
      id: 'p2',
      kode: 'SPANDEX',
      nama: 'Spandex',
      satuan: 'lembar',
      hargaDefault: 120000,
      hargaMinimum: 108000,
    ),
    Produk(
      id: 'p3',
      kode: 'BONDEX',
      nama: 'Bondex',
      satuan: 'lembar',
      hargaDefault: 150000,
      hargaMinimum: 135000,
    ),
    Produk(
      id: 'p4',
      kode: 'RENG',
      nama: 'Reng',
      satuan: 'batang',
      hargaDefault: 22000,
      hargaMinimum: 20000,
    ),
    Produk(
      id: 'p5',
      kode: 'SCREW',
      nama: 'Screw',
      satuan: 'dus',
      hargaDefault: 65000,
      hargaMinimum: 59000,
    ),
  ];
  final _pesanan = <Pesanan>[];
  int _noKode = 0;

  // Satu cabang demo: harga cabang dan kampanye disimpan langsung per produk.
  final _hargaCabang = <String, double>{};
  final _kampanye = <Kampanye>[];

  Produk _asli(String id) => _katalog.firstWhere((p) => p.id == id);

  double? _hargaKampanye(String produkId, DateTime t) {
    final h = _kampanye
        .where((k) => k.produkId == produkId && k.berjalanPada(t))
        .map((k) => k.harga);
    return h.isEmpty ? null : h.reduce(min);
  }

  double _berlaku(Produk p, DateTime t) {
    final dasar = max(_hargaCabang[p.id] ?? p.hargaDefault, p.hargaMinimum);
    final k = _hargaKampanye(p.id, t);
    return k == null ? dasar : min(k, dasar);
  }

  /// Terendah yang diizinkan: batas bawah, atau harga kampanye bila lebih rendah.
  double _batas(Produk p, DateTime t) =>
      min(p.hargaMinimum, _hargaKampanye(p.id, t) ?? p.hargaMinimum);

  @override
  Future<List<Produk>> produk({bool semua = false, String? cabangId}) async {
    final hariIni = DateTime.now();
    return [
      for (final p in _katalog)
        if (semua || p.aktif)
          Produk(
            id: p.id,
            kode: p.kode,
            nama: p.nama,
            satuan: p.satuan,
            hargaDefault: p.hargaDefault,
            aktif: p.aktif,
            hargaMinimum: p.hargaMinimum,
            hargaCabang: cabangId == null ? null : _hargaCabang[p.id],
            hargaBerlaku: cabangId == null
                ? max(p.hargaDefault, p.hargaMinimum)
                : _berlaku(p, hariIni),
            kampanye: cabangId != null && _hargaKampanye(p.id, hariIni) != null,
          ),
    ];
  }

  @override
  Future<void> simpanProduk(Produk p) async {
    final bersih = Produk(
      id: p.id,
      kode: p.kode,
      nama: p.nama,
      satuan: p.satuan,
      hargaDefault: p.hargaDefault,
      aktif: p.aktif,
      hargaMinimum: p.hargaMinimum,
    );
    final i = _katalog.indexWhere((e) => e.id == p.id);
    if (i >= 0) {
      _katalog[i] = bersih;
    } else {
      if (_katalog.any((e) => e.kode == p.kode)) {
        throw Exception('Kode ${p.kode} sudah dipakai.');
      }
      _katalog.add(
        Produk(
          id: 'p${_katalog.length + 1}',
          kode: p.kode,
          nama: p.nama,
          satuan: p.satuan,
          hargaDefault: p.hargaDefault,
          aktif: p.aktif,
          hargaMinimum: p.hargaMinimum,
        ),
      );
    }
  }

  @override
  Future<void> simpanHargaCabang(
    String produkId,
    String cabangId,
    double harga,
  ) async {
    final p = _asli(produkId);
    if (harga < p.hargaMinimum) {
      throw Exception(
        'Harga di bawah batas bawah (${p.hargaMinimum.round()}).',
      );
    }
    _hargaCabang[produkId] = harga;
  }

  // Stok demo: awalnya 100 per produk; mutasi dicatat langsung ke saldo.
  late final _saldo = {
    for (final p in _katalog) p.id: p.kode == 'CTRUSS' ? 400.0 : 100.0,
  };

  @override
  Future<List<StokItem>> stok(String cabangId) async {
    double dipesan(String produkId) => _pesanan
        .where((o) => o.status == PesananStatus.disetujui && !o.siap)
        .expand((o) => o.items)
        .where((i) => i.produkId == produkId)
        .fold<double>(0, (a, i) => a + i.qty);
    final katalog = await produk(cabangId: cabangId);
    return [
      for (final p in katalog)
        StokItem(produk: p, saldo: _saldo[p.id] ?? 0, dipesan: dipesan(p.id)),
    ];
  }

  @override
  Future<void> catatStok(
    String cabangId,
    Map<String, double> qtyPerProduk, {
    bool koreksi = false,
    String? catatan,
  }) async {
    for (final e in qtyPerProduk.entries) {
      if (e.value == 0 || (!koreksi && e.value < 0)) {
        throw Exception('Jumlah tidak valid.');
      }
    }
    for (final e in qtyPerProduk.entries) {
      _saldo[e.key] = (_saldo[e.key] ?? 0) + e.value;
    }
  }

  @override
  Future<List<Kampanye>> kampanye(String cabangId) async =>
      List.of(_kampanye.reversed);

  late final _pengguna = <Pengguna>[
    const Pengguna(
      id: 'u-owner',
      nama: 'Hendra Utomo',
      role: UserRole.owner,
      aktif: true,
    ),
    const Pengguna(
      id: 'u-hr',
      nama: 'Maya Puspita',
      role: UserRole.hr,
      aktif: true,
    ),
    const Pengguna(
      id: 'u-hr-cabang',
      nama: 'Lilis Suryani',
      role: UserRole.hr,
      cabangId: cabangId,
      cabangNama: 'Purbalingga',
      aktif: true,
    ),
    const Pengguna(
      id: 'u-branch_manager',
      nama: 'Bambang Wicaksono',
      role: UserRole.branchManager,
      cabangId: cabangId,
      cabangNama: 'Purbalingga',
      aktif: true,
    ),
    const Pengguna(
      id: 'u-supervisor',
      nama: 'Eko Prasetyo',
      role: UserRole.supervisor,
      cabangId: cabangId,
      cabangNama: 'Purbalingga',
      aktif: true,
    ),
    const Pengguna(
      id: 'u-inventory',
      nama: 'Dewi Lestari',
      role: UserRole.inventory,
      cabangId: cabangId,
      cabangNama: 'Purbalingga',
      aktif: true,
    ),
    const Pengguna(
      id: 'u-miles',
      nama: 'Rudi Hartono',
      role: UserRole.miles,
      cabangId: cabangId,
      cabangNama: 'Purbalingga',
      aktif: true,
    ),
    const Pengguna(
      id: 'u-miles2',
      nama: 'Slamet Riyadi',
      role: UserRole.miles,
      cabangId: cabangId,
      cabangNama: 'Purbalingga',
      aktif: true,
    ),
    for (final s in _sales)
      Pengguna(
        id: s.$1,
        nama: s.$2,
        role: UserRole.sales,
        cabangId: cabangId,
        cabangNama: 'Purbalingga',
        aktif: true,
      ),
  ];

  @override
  Future<List<Pengguna>> pengguna() async => _session?.cabangId == null
      ? List.of(_pengguna)
      : _pengguna.where((u) => u.cabangId == _session!.cabangId).toList();

  final _cabangRm = <String, List<String>>{};

  @override
  Future<List<String>> cabangRm(String rmId) async =>
      List.of(_cabangRm[rmId] ?? const []);

  // Demo hanya punya satu cabang, jadi penugasan RM disimpan tanpa membatasi data.
  @override
  Future<void> aturCabangRm(String rmId, List<String> cabangIds) async {
    if (_session?.role != UserRole.owner) {
      throw Exception('Hanya Owner yang mengatur cabang RM');
    }
    _cabangRm[rmId] = List.of(cabangIds);
  }

  final _provinsiCabang = <String, String?>{};

  @override
  Future<void> aturProvinsiCabang(String cabangId, String? provinsi) async {
    if (_session?.role != UserRole.owner) {
      throw Exception('Hanya Owner yang mengubah provinsi.');
    }
    final v = provinsi?.trim();
    _provinsiCabang[cabangId] = v == null || v.isEmpty ? null : v;
  }

  @override
  Future<List<Cabang>> cabangAktif() async {
    final semua = [
      for (final c in [
        const Cabang(
          id: cabangId,
          nama: 'Purbalingga',
          provinsi: 'Jawa Tengah',
        ),
        if (banyakCabang)
          for (final c in _cabangLain)
            Cabang(id: c.$1, nama: c.$2, provinsi: c.$3),
      ])
        Cabang(
          id: c.id,
          nama: c.nama,
          provinsi: _provinsiCabang.containsKey(c.id)
              ? _provinsiCabang[c.id]
              : c.provinsi,
        ),
    ];
    final milikku = _session?.cabangId;
    return milikku == null
        ? semua
        : semua.where((c) => c.id == milikku).toList();
  }

  @override
  Future<void> simpanPengguna(Pengguna p) async {
    final i = _pengguna.indexWhere((u) => u.id == p.id);
    if (i < 0) return;
    final lama = _pengguna[i];
    if (lama.aktif != p.aktif ||
        lama.role != p.role ||
        lama.username != p.username ||
        lama.nama != p.nama) {
      _logAkun.insert(
        0,
        LogAkun(
          nama: p.nama,
          olehNama: _session?.nama,
          aksi: 'ubah',
          lama: {
            'aktif': lama.aktif,
            'role': lama.role.kode,
            'username': lama.username,
          },
          baru: {'aktif': p.aktif, 'role': p.role.kode, 'username': p.username},
          waktu: DateTime.now(),
        ),
      );
    }
    _pengguna[i] = p;
  }

  final _logAkun = <LogAkun>[];

  final _kebijakan = {
    'kurir_customer_hari': const Kebijakan(
      kode: 'kurir_customer_hari',
      nilai: 3,
      minimum: 0,
      maksimum: 30,
      keterangan: 'Berapa hari kurir masih melihat customer dan pesanan yang sudah selesai ia antar',
    ),
    'ttd_layar_aktif': const Kebijakan(
      kode: 'ttd_layar_aktif',
      nilai: 1,
      minimum: 0,
      maksimum: 1,
      perCabang: true,
      keterangan: 'Tanda tangan penerima boleh digambar di layar HP kurir (1 = boleh, 0 = hanya tanda tangan basah)',
    ),
    'batas_materai_rupiah': const Kebijakan(
      kode: 'batas_materai_rupiah',
      nilai: 20000000,
      minimum: 0,
      maksimum: 2000000000,
      perCabang: true,
      keterangan: 'Nilai pesanan di atas angka ini wajib tanda tangan basah di atas materai',
    ),
  };

  /// cabangId -> kode -> nilai; hanya yang berbeda dari bawaan.
  final _kebijakanCabang = <String, Map<String, int>>{};

  int _nilaiKebijakan(String kode, String? cabangId) =>
      _kebijakanCabang[cabangId]?[kode] ?? _kebijakan[kode]!.nilai;

  AturanTerima _hitungAturanTerima(String? cabangId, double total) {
    if (total > _nilaiKebijakan('batas_materai_rupiah', cabangId)) {
      return AturanTerima.basahMaterai;
    }
    return _nilaiKebijakan('ttd_layar_aktif', cabangId) == 1
        ? AturanTerima.bebas
        : AturanTerima.basah;
  }

  @override
  Future<Map<String, int>> kebijakanCabang(String cabangId) async =>
      Map.of(_kebijakanCabang[cabangId] ?? const {});

  @override
  Future<void> aturKebijakanCabang(
    String cabangId,
    String kode,
    int? nilai,
  ) async {
    final r = _session?.role;
    if (r != UserRole.owner &&
        !(r == UserRole.branchManager && _session?.cabangId == cabangId)) {
      throw Exception(
        'Hanya Owner atau BM cabang ini yang mengatur kebijakan cabang',
      );
    }
    final k = _kebijakan[kode];
    if (k == null) throw Exception('Kebijakan $kode tidak dikenal');
    if (!k.perCabang) {
      throw Exception('Kebijakan $kode tidak bisa dikecualikan per cabang');
    }
    if (nilai != null &&
        (nilai < (k.minimum ?? nilai) || nilai > (k.maksimum ?? nilai))) {
      throw Exception('Nilai di luar batas ${k.minimum}-${k.maksimum}');
    }
    final peta = _kebijakanCabang.putIfAbsent(cabangId, () => {});
    if (nilai == null || nilai == k.nilai) {
      peta.remove(kode);
    } else {
      peta[kode] = nilai;
    }
  }

  @override
  Future<Map<String, Kebijakan>> kebijakan() async => Map.of(_kebijakan);

  @override
  Future<void> aturKebijakan(String kode, int nilai) async {
    if (_session?.role != UserRole.owner) {
      throw Exception('Hanya Owner yang mengatur kebijakan');
    }
    if (!_kebijakan.containsKey(kode)) {
      throw Exception('Kebijakan $kode tidak dikenal');
    }
    final k = _kebijakan[kode]!;
    if ((k.minimum != null && nilai < k.minimum!) ||
        (k.maksimum != null && nilai > k.maksimum!)) {
      throw Exception('Nilai di luar batas ${k.minimum}-${k.maksimum}');
    }
    _kebijakan[kode] = Kebijakan(
      kode: kode,
      nilai: nilai,
      minimum: k.minimum,
      maksimum: k.maksimum,
      keterangan: k.keterangan,
      perCabang: k.perCabang,
    );
  }

  @override
  Future<bool> harusGantiSandi() async => false;

  @override
  Future<void> gantiSandi(String lama, String baru) async {
    if (lama.isEmpty) throw Exception('Sandi lama salah');
    if (baru.length < 12) throw Exception('Sandi baru minimal 12 karakter');
    if (baru == lama) {
      throw Exception('Sandi baru harus berbeda dari yang lama');
    }
  }

  @override
  Future<List<LogAkun>> logAkun() async {
    final me = _session!;
    if (me.role != UserRole.owner && me.role != UserRole.hr) return const [];
    return List.of(_logAkun);
  }

  @override
  Future<void> tambahPengguna({
    required String email,
    required String nama,
    String? username,
    required UserRole role,
    String? cabangId,
  }) async {
    _logAkun.insert(
      0,
      LogAkun(
        nama: nama,
        olehNama: _session?.nama,
        aksi: 'tambah',
        baru: {'role': role.kode, 'aktif': true},
        waktu: DateTime.now(),
      ),
    );
    _pengguna.add(
      Pengguna(
        id: 'u${_pengguna.length + 1}',
        nama: nama,
        username: username,
        role: role,
        cabangId: role == UserRole.regionalManager ? null : cabangId,
        cabangNama: role == UserRole.regionalManager ? null : 'Purbalingga',
        aktif: true,
      ),
    );
  }

  @override
  Future<void> simpanKampanye(Kampanye k, String cabangId) async {
    final baru = Kampanye(
      id: k.id.isEmpty ? 'k${_kampanye.length + 1}' : k.id,
      produkId: k.produkId,
      produkNama: _asli(k.produkId).nama,
      nama: k.nama,
      harga: k.harga,
      mulai: k.mulai,
      selesai: k.selesai,
      aktif: k.aktif,
    );
    final i = _kampanye.indexWhere((e) => e.id == baru.id);
    if (i >= 0) {
      _kampanye[i] = baru;
    } else {
      _kampanye.add(baru);
    }
  }

  // Pengiriman demo. Stok keluar saat inventory konfirmasi siap angkut dan kembali bila
  // gagal kirim setelah berangkat, sama seperti database.
  final _pengiriman = <Pengiriman>[];

  @override
  Future<List<Pengiriman>> pengiriman() async {
    final p = _session;
    return p?.role == UserRole.miles
        ? _pengiriman.where((x) => x.kurirId == p!.id).toList()
        : List.of(_pengiriman);
  }

  @override
  Future<void> buatPengiriman({
    required String kurirId,
    required List<String> pesananIds,
    String? catatan,
  }) async {
    if (!(_session?.role.bisaAturPengiriman ?? false)) {
      throw Exception('Tidak boleh membuat pengiriman');
    }
    final kurir = _pengguna
        .where((u) => u.id == kurirId && u.role == UserRole.miles && u.aktif)
        .firstOrNull;
    if (kurir == null) {
      throw Exception('Kurir tidak ditemukan atau tidak aktif');
    }
    if (pesananIds.isEmpty) throw Exception('Pilih minimal satu pesanan');
    final terpakai = {
      for (final g in _pengiriman)
        for (final s in g.stops)
          if (s.status != StopStatus.gagal) s.pesananId,
    };
    final stops = <PengirimanStop>[];
    for (final (i, id) in pesananIds.indexed) {
      final o = _pesanan
          .where((x) => x.id == id && x.status == PesananStatus.disetujui)
          .firstOrNull;
      if (o == null || terpakai.contains(id)) {
        throw Exception(
          'Hanya pesanan disetujui yang belum dikirim bisa dipilih',
        );
      }
      if (_returMenunggu(id)) {
        throw Exception(
          'Ada pesanan yang barangnya masih dalam perjalanan pulang',
        );
      }
      if (!o.siap) {
        throw Exception(
          'Ada pesanan yang belum dikonfirmasi siap angkut oleh inventory',
        );
      }
      final c = _customers.firstWhere((c) => c.id == o.customerId);
      stops.add(
        PengirimanStop(
          id: 'st${_pengiriman.length + 1}-$i',
          pesananId: id,
          kode: o.kode,
          urutan: i + 1,
          status: StopStatus.menunggu,
          customerNama: o.customerNama,
          alamat: c.alamat,
          whatsapp: c.whatsapp,
          total: o.total,
          items: o.items,
          aturanTerima:
              o.aturanTerima ?? _hitungAturanTerima(o.cabangId, o.total),
        ),
      );
    }
    _pengiriman.insert(
      0,
      Pengiriman(
        id: 'pg${_pengiriman.length + 1}',
        kurirId: kurirId,
        kurirNama: kurir.nama,
        status: PengirimanStatus.disiapkan,
        dibuat: DateTime.now(),
        catatan: catatan,
        stops: stops,
      ),
    );
  }

  int _cariPengiriman(String id) => _pengiriman.indexWhere((g) => g.id == id);

  @override
  Future<void> ambilPesanan(
    String pengirimanId,
    String kode,
    Map<String, double> muatan,
  ) async {
    final i = _cariPengiriman(pengirimanId);
    if (i < 0 || _pengiriman[i].kurirId != _session?.id) {
      throw Exception('Pengiriman ini bukan tugas Anda');
    }
    final g = _pengiriman[i];
    if (g.status != PengirimanStatus.disiapkan) {
      throw Exception('Pengiriman sudah berangkat');
    }
    final k = kode.trim().toUpperCase();
    final stop = g.stops
        .where((s) => s.status == StopStatus.menunggu && s.kode == k)
        .firstOrNull;
    if (stop == null) throw Exception('Kode $k tidak ada di pengiriman ini');
    if (stop.diambil) throw Exception('Pesanan $k sudah diambil');
    if (muatan.isEmpty) {
      throw Exception('Centang barang dan isi jumlah yang dimuat');
    }
    final o = _pesanan.firstWhere((x) => x.id == stop.pesananId);
    final harap = <String, double>{};
    for (final it in o.items) {
      harap[it.produkId] = (harap[it.produkId] ?? 0) + (it.qtySiap ?? 0);
    }
    for (final id in {...harap.keys, ...muatan.keys}) {
      if ((harap[id] ?? 0) != (muatan[id] ?? 0)) {
        throw Exception('Jumlah tidak cocok. Hitung ulang muatan.');
      }
    }
    _pengiriman[i] = g.copyWith(
      stops: [
        for (final s in g.stops)
          s.id == stop.id ? s.copyWith(diambil: true) : s,
      ],
    );
  }

  @override
  Future<void> berangkatPengiriman(String id) async {
    final i = _cariPengiriman(id);
    if (i < 0) throw Exception('Pengiriman tidak ditemukan');
    if (_pengiriman[i].status != PengirimanStatus.disiapkan) {
      throw Exception('Pengiriman sudah berangkat');
    }
    if (_pengiriman[i].stops.any((s) => !s.diambil)) {
      throw Exception('Masih ada pesanan yang belum dimuat');
    }
    _pengiriman[i] = _pengiriman[i].copyWith(
      status: PengirimanStatus.berangkat,
    );
  }

  @override
  Future<void> gantiKurir(String pengirimanId, String kurirId) async {
    if (!(_session?.role.bisaAturPengiriman ?? false)) {
      throw Exception('Pengiriman tidak ditemukan');
    }
    final i = _cariPengiriman(pengirimanId);
    if (i < 0) throw Exception('Pengiriman tidak ditemukan');
    final g = _pengiriman[i];
    if (g.status != PengirimanStatus.disiapkan) {
      throw Exception(
        'Kurir hanya bisa diganti sebelum berangkat; bila sudah jalan, batalkan pengiriman',
      );
    }
    final k = _pengguna
        .where((u) => u.id == kurirId && u.role == UserRole.miles && u.aktif)
        .firstOrNull;
    if (k == null) {
      throw Exception('Kurir tidak ditemukan atau tidak aktif di cabang ini');
    }
    _pengiriman[i] = g.copyWith(
      kurirId: k.id,
      kurirNama: k.nama,
      stops: [for (final s in g.stops) s.copyWith(diambil: false)],
    );
  }

  @override
  Future<void> batalkanPengiriman(String pengirimanId, String alasan) async {
    if (!(_session?.role.bisaAturPengiriman ?? false)) {
      throw Exception('Pengiriman tidak ditemukan');
    }
    final i = _cariPengiriman(pengirimanId);
    if (i < 0) throw Exception('Pengiriman tidak ditemukan');
    final g = _pengiriman[i];
    if (g.status == PengirimanStatus.selesai) {
      throw Exception('Pengiriman sudah selesai');
    }
    if (alasan.trim().isEmpty) throw Exception('Isi alasan pembatalan');
    if (g.status == PengirimanStatus.berangkat) {
      for (final s in g.stops.where((s) => s.status == StopStatus.menunggu)) {
        _kembalikanStok(s.pesananId);
      }
    }
    _pengiriman[i] = g.copyWith(
      status: PengirimanStatus.selesai,
      stops: [
        for (final s in g.stops)
          s.status == StopStatus.menunggu
              ? s.copyWith(
                  status: StopStatus.gagal,
                  catatan: 'Dibatalkan: ${alasan.trim()}',
                )
              : s,
      ],
    );
  }

  int _cariGiliran(String stopId) {
    final i = _pengiriman.indexWhere((g) => g.stops.any((s) => s.id == stopId));
    if (i < 0 || _pengiriman[i].kurirId != _session?.id) {
      throw Exception('Tujuan ini bukan tugas Anda');
    }
    final g = _pengiriman[i];
    if (g.status != PengirimanStatus.berangkat) {
      throw Exception('Pengiriman belum berangkat');
    }
    if (g.stops.firstWhere((s) => s.id == stopId).status !=
        StopStatus.menunggu) {
      throw Exception('Tujuan ini sudah diselesaikan');
    }
    return i;
  }

  bool _pulangMenunggu(String stopId) =>
      _pulang.any((p) => p.stopId == stopId && p.menunggu);

  /// Bita bukti yang diunggah, menurut jalur; sama perannya dengan bucket bukti-kirim.
  final _berkasBukti = <String, Uint8List>{};

  @override
  Future<BuktiTerima?> buktiTerima(String stopId) async => _bukti[stopId];

  final _bukti = <String, BuktiTerima>{};

  @override
  Future<Uint8List?> unduhBukti(String path) async => _berkasBukti[path];

  @override
  Future<AturanTerima?> aturanTtd(String pesananId) async {
    final o = _pesanan.where((x) => x.id == pesananId).firstOrNull;
    if (o == null) return null;
    return o.aturanTerima ?? _hitungAturanTerima(o.cabangId, o.total);
  }

  @override
  Future<void> terimaStop(
    String stopId, {
    required MetodeTtd metode,
    Uint8List? ttdPng,
    Uint8List? foto,
    String? namaPenerima,
    required DateTime waktu,
    double? lat,
    double? lng,
  }) async {
    final i = _cariGiliran(stopId);
    if (_pulangMenunggu(stopId)) {
      throw Exception('Pengajuan pulang menunggu keputusan sales');
    }
    final g = _pengiriman[i];
    final stop = g.stops.firstWhere((s) => s.id == stopId);
    final k = _pesanan.indexWhere((o) => o.id == stop.pesananId);
    final aturan = k < 0 ? null : _pesanan[k].aturanTerima;
    if (aturan == null) {
      throw Exception('Aturan tanda tangan belum terkunci; hubungi inventory');
    }
    if (metode == MetodeTtd.layar) {
      if (!aturan.bolehLayar) {
        throw Exception(
          'Pesanan ini wajib tanda tangan basah${aturan.materai ? ' di atas materai' : ''}',
        );
      }
      if (foto != null) {
        throw Exception('Tanda tangan layar tidak disertai foto lembar');
      }
      if (ttdPng == null || ttdPng.isEmpty) {
        throw Exception('Berkas bukti belum terunggah');
      }
      if ((namaPenerima ?? '').trim().isEmpty) {
        throw Exception('Isi nama penerima');
      }
    } else {
      if (ttdPng != null) {
        throw Exception(
          'Tanda tangan basah dibuktikan dengan foto lembar, bukan gambar layar',
        );
      }
      if (foto == null || foto.isEmpty) {
        throw Exception('Berkas bukti belum terunggah');
      }
    }
    final ms = DateTime.now().microsecondsSinceEpoch;
    final path =
        '${g.id}/$stopId/terima-$ms.${metode == MetodeTtd.layar ? 'png' : 'jpg'}';
    _berkasBukti[path] = (metode == MetodeTtd.layar ? ttdPng : foto)!;
    final sekarang = DateTime.now();
    final nama = (namaPenerima ?? '').trim();
    _bukti[stopId] = BuktiTerima(
      stopId: stopId,
      metode: metode,
      namaPenerima: nama.isEmpty ? null : nama,
      ttdPath: metode == MetodeTtd.layar ? path : null,
      fotoPath: metode == MetodeTtd.basah ? path : null,
      waktu: waktu.isAfter(sekarang) ? sekarang : waktu,
    );
    if (k >= 0 && !_pesanan[k].terkirim) {
      _pesanan[k] = _pesanan[k].copyWith(terkirimAt: DateTime.now());
    }
    _tutupStop(i, stopId, StopStatus.terkirim, null, bukti: _bukti[stopId]);
  }

  void _tutupStop(
    int i,
    String stopId,
    StopStatus hasil,
    String? catatan, {
    BuktiTerima? bukti,
  }) {
    final g = _pengiriman[i];
    final stops = [
      for (final s in g.stops)
        s.id == stopId
            ? s.copyWith(
                status: hasil,
                catatan: catatan,
                selesaiAt: DateTime.now(),
                bukti: bukti,
              )
            : s,
    ];
    _pengiriman[i] = g.copyWith(
      stops: stops,
      status: stops.every((s) => s.status != StopStatus.menunggu)
          ? PengirimanStatus.selesai
          : g.status,
    );
  }

  final _alasanGagal = <AlasanGagal>[
    const AlasanGagal(kode: 'toko_tutup', nama: 'Toko tutup', dihitung: true),
    const AlasanGagal(
      kode: 'penerima_tidak_ada',
      nama: 'Penerima tidak ada',
      dihitung: true,
    ),
    const AlasanGagal(
      kode: 'alamat_salah',
      nama: 'Alamat salah atau tidak ketemu',
      dihitung: true,
    ),
    const AlasanGagal(
      kode: 'customer_menolak',
      nama: 'Customer menolak barang',
      dihitung: true,
    ),
    const AlasanGagal(
      kode: 'kendala_internal',
      nama: 'Kendala kendaraan atau cuaca',
      dihitung: false,
    ),
  ];
  final _statusKerja = <StatusKerja>[
    const StatusKerja(kode: 'tetap', nama: 'Tetap'),
    const StatusKerja(kode: 'kontrak', nama: 'Kontrak'),
    const StatusKerja(kode: 'percobaan', nama: 'Percobaan'),
    const StatusKerja(kode: 'magang', nama: 'Magang'),
    const StatusKerja(kode: 'berhenti', nama: 'Berhenti'),
  ];

  @override
  Future<List<AlasanGagal>> alasanGagal() async => List.of(_alasanGagal);

  @override
  Future<void> aturAlasanGagal(
    String kode,
    String nama,
    bool dihitung,
    bool aktif,
  ) async {
    if (_session!.role != UserRole.owner) {
      throw Exception('Hanya Owner yang mengatur alasan gagal kirim');
    }
    if (!RegExp(r'^[a-z_]{2,30}$').hasMatch(kode)) {
      throw Exception('Kode alasan 2 sampai 30 huruf kecil');
    }
    if (nama.trim().isEmpty) throw Exception('Isi nama alasan');
    final a = AlasanGagal(
      kode: kode,
      nama: nama.trim(),
      dihitung: dihitung,
      aktif: aktif,
    );
    final i = _alasanGagal.indexWhere((e) => e.kode == kode);
    i >= 0 ? _alasanGagal[i] = a : _alasanGagal.add(a);
  }

  @override
  Future<List<StatusKerja>> statusKerja() async => List.of(_statusKerja);

  @override
  Future<void> aturStatusKerja(String kode, String nama, bool aktif) async {
    final me = _session!;
    if (me.role != UserRole.owner &&
        !(me.role == UserRole.hr && me.cabangId == null)) {
      throw Exception('Hanya Owner atau HR pusat yang mengatur status kerja');
    }
    if (!RegExp(r'^[a-z_]{2,30}$').hasMatch(kode)) {
      throw Exception('Kode status 2 sampai 30 huruf kecil');
    }
    if (nama.trim().isEmpty) throw Exception('Isi nama status kerja');
    final s = StatusKerja(kode: kode, nama: nama.trim(), aktif: aktif);
    final i = _statusKerja.indexWhere((e) => e.kode == kode);
    i >= 0 ? _statusKerja[i] = s : _statusKerja.add(s);
  }

  final _jenisPeringatan = <JenisPeringatan>[
    const JenisPeringatan(
      kode: 'sp1',
      nama: 'Surat Peringatan 1',
      berlakuHari: 180,
    ),
    const JenisPeringatan(
      kode: 'sp2',
      nama: 'Surat Peringatan 2',
      berlakuHari: 180,
    ),
    const JenisPeringatan(
      kode: 'sp3',
      nama: 'Surat Peringatan 3',
      berlakuHari: 180,
    ),
  ];
  late final _surat = <SuratPeringatan>[
    SuratPeringatan(
      id: 'sp-0',
      profileId: _sales[1].$1,
      jenis: 'sp1',
      jenisNama: 'Surat Peringatan 1',
      berlakuHari: 180,
      tanggal: DateTime.now().subtract(const Duration(days: 30)),
      alasan: 'Tiga kali tidak mengisi laporan kunjungan dalam sebulan.',
      penerbitNama: 'Maya Puspita',
    ),
  ];

  @override
  Future<List<JenisPeringatan>> jenisPeringatan() async =>
      List.of(_jenisPeringatan);

  @override
  Future<List<SuratPeringatan>> suratPeringatan(String profileId) async {
    final me = _session!;
    if (me.id != profileId && !_lingkupHrAtauOwner(profileId)) {
      return const [];
    }
    return [
      for (final s in _surat.reversed)
        if (s.profileId == profileId) s,
    ];
  }

  bool _bisaPeringatan(String profileId) =>
      profileId != _session!.id &&
      _hrAtauOwner &&
      _lingkupHrAtauOwner(profileId);

  @override
  Future<void> terbitkanPeringatan(
    String profileId,
    String jenis,
    String alasan,
    DateTime tanggal,
  ) async {
    if (!_bisaPeringatan(profileId)) {
      throw Exception(
        'Anda tidak berwenang menerbitkan peringatan untuk karyawan ini',
      );
    }
    final j = _jenisPeringatan
        .where((e) => e.kode == jenis && e.aktif)
        .firstOrNull;
    if (j == null) throw Exception('Pilih jenis peringatan dari daftar');
    if (alasan.trim().length < 10) {
      throw Exception('Alasan minimal 10 karakter');
    }
    if (!_pengguna.firstWhere((u) => u.id == profileId).aktif) {
      throw Exception('Karyawan nonaktif tidak bisa diberi peringatan');
    }
    if (tanggal.isAfter(DateTime.now())) {
      throw Exception('Tanggal tidak boleh di masa depan');
    }
    _surat.add(
      SuratPeringatan(
        id: 'sp-${_surat.length + 1}',
        profileId: profileId,
        jenis: j.kode,
        jenisNama: j.nama,
        berlakuHari: j.berlakuHari,
        tanggal: DateTime(tanggal.year, tanggal.month, tanggal.day),
        alasan: alasan.trim(),
        penerbitNama: _session!.nama,
      ),
    );
  }

  @override
  Future<void> batalkanPeringatan(String id, String alasan) async {
    final i = _surat.indexWhere((s) => s.id == id);
    if (i < 0) throw Exception('Surat tidak ditemukan');
    final s = _surat[i];
    if (!_bisaPeringatan(s.profileId)) {
      throw Exception('Anda tidak berwenang membatalkan peringatan ini');
    }
    if (s.dibatalkan) throw Exception('Surat sudah dibatalkan');
    if (alasan.trim().length < 5) throw Exception('Isi alasan pembatalan');
    _surat[i] = SuratPeringatan(
      id: s.id,
      profileId: s.profileId,
      jenis: s.jenis,
      jenisNama: s.jenisNama,
      berlakuHari: s.berlakuHari,
      tanggal: s.tanggal,
      alasan: s.alasan,
      penerbitNama: s.penerbitNama,
      dibatalkanAt: DateTime.now(),
      alasanBatal: alasan.trim(),
    );
  }

  @override
  Future<void> aturJenisPeringatan(
    String kode,
    String nama,
    int berlakuHari,
    bool aktif,
  ) async {
    final me = _session!;
    if (me.role != UserRole.owner &&
        !(me.role == UserRole.hr && me.cabangId == null)) {
      throw Exception(
        'Hanya Owner atau HR pusat yang mengatur jenis peringatan',
      );
    }
    if (!RegExp(r'^[a-z0-9_]{2,30}$').hasMatch(kode)) {
      throw Exception('Kode 2 sampai 30 huruf kecil atau angka');
    }
    if (nama.trim().isEmpty) throw Exception('Isi nama jenis');
    if (berlakuHari < 1 || berlakuHari > 3650) {
      throw Exception('Masa berlaku 1 sampai 3650 hari');
    }
    final j = JenisPeringatan(
      kode: kode,
      nama: nama.trim(),
      berlakuHari: berlakuHari,
      aktif: aktif,
    );
    final i = _jenisPeringatan.indexWhere((e) => e.kode == kode);
    i >= 0 ? _jenisPeringatan[i] = j : _jenisPeringatan.add(j);
  }

  final _percobaan = <PercobaanKirim>[];
  final _pulang = <PermintaanPulang>[];

  int _dihitung(String stopId) =>
      _percobaan.where((p) => p.stopId == stopId && p.alasan.dihitung).length;

  int _diizinkan(String stopId) =>
      batasPercobaan +
      _pulang.where((p) => p.stopId == stopId && p.status == 'ditolak').length;

  @override
  Future<List<PercobaanKirim>> percobaan(String stopId) async => [
    for (final p in _percobaan)
      if (p.stopId == stopId) p,
  ];

  @override
  Future<int> catatPercobaan(
    String stopId,
    String kodeAlasan,
    Uint8List foto, {
    required double lat,
    required double lng,
  }) async {
    _cariGiliran(stopId);
    if (_pulangMenunggu(stopId)) {
      throw Exception('Pengajuan pulang menunggu keputusan sales');
    }
    final alasan = _alasanGagal
        .where((a) => a.kode == kodeAlasan && a.aktif)
        .firstOrNull;
    if (alasan == null) throw Exception('Pilih alasan dari daftar');
    if (foto.isEmpty) throw Exception('Foto bukti wajib');
    if (alasan.dihitung && _dihitung(stopId) >= _diizinkan(stopId)) {
      throw Exception('Batas percobaan tercapai; ajukan pulang ke sales');
    }
    final urut = _percobaan.where((p) => p.stopId == stopId).length + 1;
    _percobaan.add(
      PercobaanKirim(
        id: 'pc-${_percobaan.length + 1}',
        stopId: stopId,
        nomor: urut,
        alasan: alasan,
        waktu: DateTime.now(),
        fotoPath: 'demo/$stopId/$urut.jpg',
      ),
    );
    return _dihitung(stopId);
  }

  @override
  Future<void> ajukanPulang(String stopId) async {
    final i = _cariGiliran(stopId);
    if (_pulangMenunggu(stopId)) {
      throw Exception('Pengajuan pulang sudah dikirim');
    }
    final pernahKendala = _percobaan.any(
      (p) => p.stopId == stopId && !p.alasan.dihitung,
    );
    if (_dihitung(stopId) < _diizinkan(stopId) && !pernahKendala) {
      throw Exception(
        'Belum boleh pulang: baru ${_dihitung(stopId)} dari ${_diizinkan(stopId)} percobaan',
      );
    }
    final stop = _pengiriman[i].stops.firstWhere((s) => s.id == stopId);
    final o = _pesanan.firstWhere((x) => x.id == stop.pesananId);
    final sekarang = DateTime.now();
    final p = PermintaanPulang(
      id: 'pp-${_pulang.length + 1}',
      stopId: stopId,
      pesananId: o.id,
      status: 'menunggu',
      dibuat: sekarang,
      batasAt: sekarang.add(Duration(hours: _batasJam)),
      cabangId: o.cabangId,
      customerNama: o.customerNama,
      kurirNama: _pengiriman[i].kurirNama,
    );
    _pulang.insert(0, p);
    if (_pulang
            .where((x) => x.stopId == stopId && x.status == 'ditolak')
            .length >=
        maksTolakPulang) {
      _terapkanPulang(
        p.id,
        KeputusanPulang.tunda,
        'Batas penolakan sales habis',
      );
    }
  }

  @override
  Future<List<PermintaanPulang>> permintaanPulang() async {
    final me = _session;
    return [
      for (final p in _pulang)
        if (me?.role != UserRole.sales ||
            _pesanan.any((o) => o.id == p.pesananId && o.salesId == me!.id))
          if (me?.role != UserRole.miles ||
              _pengiriman.any(
                (g) =>
                    g.kurirId == me!.id && g.stops.any((s) => s.id == p.stopId),
              ))
            p,
    ];
  }

  @override
  Future<void> putuskanPulang(
    String permintaanId,
    KeputusanPulang keputusan, {
    String? catatan,
  }) async {
    final me = _session;
    final k = _pulang.indexWhere((p) => p.id == permintaanId);
    if (me == null || k < 0) {
      throw Exception('Pengajuan pulang tidak ditemukan');
    }
    final p = _pulang[k];
    final o = _pesanan.firstWhere((x) => x.id == p.pesananId);
    if (!(me.role == UserRole.owner ||
        (me.role == UserRole.sales && o.salesId == me.id))) {
      throw Exception('Hanya sales pemilik pesanan yang memutuskan');
    }
    if (!p.menunggu) throw Exception('Pengajuan ini sudah diputuskan');
    if (keputusan == KeputusanPulang.tolak) {
      if ((catatan ?? '').trim().isEmpty) {
        throw Exception('Isi alasan penolakan');
      }
      final tolak = _pulang
          .where((x) => x.stopId == p.stopId && x.status == 'ditolak')
          .length;
      if (tolak >= maksTolakPulang) {
        throw Exception(
          'Batas penolakan sudah dipakai; pilih batalkan atau tunda',
        );
      }
      _pulang[k] = p.copyWith(status: 'ditolak', catatan: catatan!.trim());
      return;
    }
    _terapkanPulang(p.id, keputusan, catatan);
  }

  void _terapkanPulang(String id, KeputusanPulang keputusan, String? catatan) {
    final k = _pulang.indexWhere((p) => p.id == id);
    final p = _pulang[k];
    final i = _pengiriman.indexWhere(
      (g) => g.stops.any((s) => s.id == p.stopId),
    );
    final stop = _pengiriman[i].stops.firstWhere((s) => s.id == p.stopId);
    final o = _pesanan.firstWhere((x) => x.id == stop.pesananId);
    final terakhir = _percobaan.where((x) => x.stopId == p.stopId).lastOrNull;
    final alasan = terakhir == null
        ? 'Gagal kirim'
        : 'Gagal kirim: ${terakhir.alasan.label.toLowerCase()}';
    _pulang[k] = p.copyWith(status: keputusan.kode, catatan: catatan?.trim());
    _tutupStop(i, p.stopId, StopStatus.gagal, alasan);
    _retur.add(
      ReturBarang(
        id: 'rt-${_retur.length + 1}',
        pesananId: o.id,
        kode: o.kode,
        customerNama: o.customerNama,
        dibuat: DateTime.now(),
        items: [
          for (final it in o.items)
            if ((it.qtySiap ?? 0) > 0)
              ReturItem(
                produkId: it.produkId,
                produkNama: it.produkNama,
                satuan: it.satuan,
                qty: it.qtySiap!,
              ),
        ],
      ),
    );
    if (keputusan == KeputusanPulang.batalkan) {
      final n = _pesanan.indexWhere((x) => x.id == o.id);
      _pesanan[n] = _pesanan[n].copyWith(
        status: PesananStatus.dibatalkan,
        hapusPembatalan: true,
        alasanBatal: alasan,
      );
    }
  }

  int _batasJam = 3;

  @override
  Future<int> batasPulangJam(String cabangId) async => _batasJam;

  @override
  Future<void> aturBatasPulang(String cabangId, int jam) async {
    if (_session?.role != UserRole.owner &&
        _session?.role != UserRole.branchManager) {
      throw Exception(
        'Hanya Owner atau BM cabang ini yang boleh mengatur batas jawab',
      );
    }
    if (jam < 1 || jam > 12) throw Exception('Batas jawab antara 1 dan 12 jam');
    _batasJam = jam;
  }

  @override
  Future<String?> urlBukti(String fotoPath) async => null;

  @override
  Future<List<Pesanan>> pesanan() async {
    final p = _session;
    final tim = {p?.id, ..._sales.map((s) => s.$1)};
    final lihat = p?.role == UserRole.sales
        ? _pesanan.where((o) => o.salesId == p!.id)
        : p?.role == UserRole.supervisor
        ? _pesanan.where((o) => tim.contains(o.salesId))
        : _pesanan.where(
            (o) =>
                (p?.cabangId == null ||
                    _customerCabang(o.customerId) == p!.cabangId) &&
                (p?.role != UserRole.inventory || _inventoryLihat(o)),
          );
    return lihat.toList().reversed.toList();
  }

  String? _customerCabang(String customerId) =>
      _customers.where((c) => c.id == customerId).firstOrNull?.cabangId;

  @override
  Future<void> simpanPesanan(PesananBaru p, Profile oleh) async {
    if (p.items.isEmpty) {
      throw Exception('Pesanan harus punya minimal satu produk');
    }
    final customer = _customers.firstWhere((c) => c.id == p.customerId);
    for (final i in p.items) {
      final asli = _asli(i.produk.id);
      if (i.harga < _batas(asli, p.tanggal)) {
        throw Exception('Harga ${asli.nama} di bawah batas bawah.');
      }
      if (oleh.role == UserRole.sales && i.harga != _berlaku(asli, p.tanggal)) {
        throw Exception('Harga ${asli.nama} mengikuti harga cabang.');
      }
    }
    final pid = p.id ?? 'o${_pesanan.length + 1}';
    final items = [
      for (final (n, i) in p.items.indexed)
        PesananItem(
          id: '$pid-i$n',
          produkKode: i.produk.kode,
          produkId: i.produk.id,
          produkNama: i.produk.nama,
          satuan: i.produk.satuan,
          qty: i.qty,
          harga: i.harga,
        ),
    ];
    final lama = p.id == null ? null : _pesanan.indexWhere((o) => o.id == p.id);
    if (lama != null &&
        lama >= 0 &&
        _pesanan[lama].status != PesananStatus.draft) {
      throw Exception('Pesanan tidak ditemukan atau sudah tidak bisa diubah');
    }
    final status = p.ajukan
        ? PesananStatus.diajukan
        : (lama != null && lama >= 0
              ? _pesanan[lama].status
              : PesananStatus.draft);
    final baru = Pesanan(
      id: pid,
      kode: lama != null && lama >= 0
          ? _pesanan[lama].kode
          : 'PSN-${(++_noKode).toString().padLeft(4, '0')}',
      cabangId: customer.cabangId,
      customerId: customer.id,
      customerNama: customer.nama,
      salesId: lama != null && lama >= 0 ? _pesanan[lama].salesId : oleh.id,
      salesNama: oleh.nama,
      tanggal: p.tanggal,
      status: status,
      catatan: p.catatan,
      total: items.fold<double>(0, (a, i) => a + i.subtotal),
      items: items,
    );
    if (lama != null && lama >= 0) {
      _pesanan[lama] = baru;
    } else {
      _pesanan.add(baru);
    }
  }

  @override
  Future<void> ubahStatusPesanan(String id, PesananStatus status) async {
    final i = _pesanan.indexWhere((o) => o.id == id);
    if (i < 0) throw Exception('Pesanan tidak ditemukan.');
    if (status != PesananStatus.diajukan ||
        _pesanan[i].status != PesananStatus.draft) {
      throw Exception(
        'Status pesanan hanya bisa diubah dari draft ke diajukan',
      );
    }
    _pesanan[i] = _pesanan[i].copyWith(status: status);
  }

  @override
  Future<void> batalkanPesanan(String id, String alasan) async {
    final i = _pesanan.indexWhere((o) => o.id == id);
    final o = i < 0 ? null : _pesanan[i];
    if (o == null || o.salesId != _session?.id) {
      throw Exception('Pesanan tidak ditemukan');
    }
    if (o.status != PesananStatus.diajukan || o.tahapSetuju != 0) {
      throw Exception(
        'Pesanan hanya bisa dibatalkan selagi menunggu persetujuan BM',
      );
    }
    if (alasan.trim().isEmpty) throw Exception('Isi alasan pembatalan');
    _pesanan[i] = o.copyWith(
      status: PesananStatus.dibatalkan,
      alasanBatal: alasan.trim(),
    );
  }

  @override
  Future<void> setujuiPesanan(
    String id, {
    required bool setuju,
    String? catatan,
  }) async {
    final i = _pesanan.indexWhere((o) => o.id == id);
    final me = _session;
    if (i < 0 || me == null) throw Exception('Pesanan tidak ditemukan');
    final o = _pesanan[i];
    if (o.status != PesananStatus.diajukan) {
      throw Exception(
        'Pesanan ${o.status.label.toLowerCase()} tidak sedang menunggu persetujuan',
      );
    }
    final giliran = o.giliranSetuju!;
    if (me.role != giliran) {
      throw Exception(
        'Giliran persetujuan tingkat ${o.tahapSetuju + 1} (${giliran == UserRole.branchManager
            ? 'BM'
            : giliran == UserRole.regionalManager
            ? 'RM'
            : 'Owner'}), bukan peran Anda',
      );
    }
    if (!setuju && (catatan ?? '').trim().isEmpty) {
      throw Exception('Isi alasan penolakan');
    }
    (_riwayat[id] ??= []).add(
      Persetujuan(
        tingkat: o.tahapSetuju + 1,
        setuju: setuju,
        waktu: DateTime.now(),
        nama: me.nama,
        catatan: (catatan ?? '').trim().isEmpty ? null : catatan!.trim(),
      ),
    );
    if (!setuju) {
      _pesanan[i] = o.copyWith(status: PesananStatus.ditolak);
    } else if (o.tahapSetuju < 2) {
      _pesanan[i] = o.copyWith(tahapSetuju: o.tahapSetuju + 1);
    } else {
      _pesanan[i] = o.copyWith(status: PesananStatus.disetujui);
    }
  }

  final _riwayat = <String, List<Persetujuan>>{};

  final _retur = <ReturBarang>[];

  bool _returMenunggu(String pesananId) =>
      _retur.any((r) => r.pesananId == pesananId && !r.diterima);

  bool _pesananDiJalan(String id) =>
      _returMenunggu(id) ||
      _pengiriman.any(
        (g) =>
            g.status == PengirimanStatus.berangkat &&
            g.stops.any(
              (s) => s.pesananId == id && s.status == StopStatus.menunggu,
            ),
      );

  @override
  Future<List<ReturBarang>> retur() async {
    final role = _session?.role;
    if (role == null || role == UserRole.sales) return const [];
    return [..._retur.reversed];
  }

  @override
  Future<void> terimaRetur(
    String returId,
    Map<String, HasilRetur> hasil, {
    String? catatan,
  }) async {
    final i = _retur.indexWhere((r) => r.id == returId);
    if (i < 0 || !(_session?.role.bisaSiapkan ?? false)) {
      throw Exception('Retur tidak ditemukan');
    }
    final r = _retur[i];
    if (r.diterima) throw Exception('Retur ini sudah diterima');
    var rusak = 0.0;
    for (final it in r.items) {
      final h = hasil[it.produkId];
      if (h == null) throw Exception('Barang retur belum lengkap diperiksa');
      if (h.baik < 0 || h.rusak < 0) {
        throw Exception('Jumlah tidak boleh negatif');
      }
      if (h.baik + h.rusak != it.qty) {
        throw Exception(
          'Jumlah baik + rusak harus sama dengan yang dibawa pulang (${it.qty})',
        );
      }
      rusak += h.rusak;
    }
    if (rusak > 0 && (catatan ?? '').trim().isEmpty) {
      throw Exception('Isi catatan kondisi barang rusak');
    }
    for (final it in r.items) {
      _saldo[it.produkId] =
          (_saldo[it.produkId] ?? 0) + hasil[it.produkId]!.baik;
    }
    _retur[i] = ReturBarang(
      id: r.id,
      pesananId: r.pesananId,
      kode: r.kode,
      customerNama: r.customerNama,
      dibuat: r.dibuat,
      items: r.items,
      diterima: true,
      catatan: catatan?.trim(),
    );
    // Penyiapan direset tanpa menambah stok lagi: stok sudah dihitung dari hasil periksa.
    final k = _pesanan.indexWhere((o) => o.id == r.pesananId);
    if (k >= 0) {
      _pesanan[k] = _pesanan[k].copyWith(
        hapusSiap: true,
        items: [
          for (final x in _pesanan[k].items) x.copyWith(hapusQtySiap: true),
        ],
      );
    }
  }

  @override
  Future<void> ajukanPembatalan(String pesananId, String alasan) async {
    final me = _session;
    final i = _pesanan.indexWhere((o) => o.id == pesananId);
    final o = i < 0 ? null : _pesanan[i];
    final boleh =
        me != null &&
        o != null &&
        ((me.role == UserRole.sales && o.salesId == me.id) ||
            me.role == UserRole.supervisor ||
            me.role == UserRole.branchManager);
    if (!boleh) throw Exception('Pesanan tidak ditemukan');
    if (o.status != PesananStatus.disetujui) {
      throw Exception(
        'Hanya pesanan yang sudah disetujui penuh yang diajukan batal',
      );
    }
    if (o.terkirim) {
      throw Exception('Pesanan sudah terkirim, tangani lewat retur');
    }
    if (_pesananDiJalan(o.id)) {
      throw Exception(
        'Pesanan sedang dalam perjalanan; tangani lewat gagal kirim dan retur',
      );
    }
    if (alasan.trim().isEmpty) throw Exception('Isi alasan pembatalan');
    if (o.pembatalan != null) {
      throw Exception('Pembatalan pesanan ini sudah diajukan');
    }
    _pesanan[i] = o.copyWith(
      pembatalan: PembatalanPesanan(
        alasan: alasan.trim(),
        diajukanOleh: me.id,
        peran: me.role,
        nama: me.nama,
        waktu: DateTime.now(),
      ),
    );
  }

  @override
  Future<void> putuskanPembatalan(
    String pesananId, {
    required bool setuju,
    String? catatan,
  }) async {
    final me = _session;
    final i = _pesanan.indexWhere((o) => o.id == pesananId);
    final o = i < 0 ? null : _pesanan[i];
    final r = o?.pembatalan;
    if (me == null || o == null || r == null) {
      throw Exception('Tidak ada pengajuan pembatalan untuk pesanan ini');
    }
    if (r.diajukanOleh == me.id) {
      throw Exception('Pengaju tidak boleh memutuskan pembatalannya sendiri');
    }
    final ok =
        me.role == UserRole.owner ||
        (r.peran != UserRole.branchManager &&
            me.role == UserRole.branchManager) ||
        (r.peran == UserRole.branchManager &&
            me.role == UserRole.regionalManager);
    if (!ok) throw Exception('Bukan giliran Anda memutuskan pembatalan ini');
    if (!setuju) {
      if ((catatan ?? '').trim().isEmpty) {
        throw Exception('Isi alasan penolakan');
      }
      _pesanan[i] = o.copyWith(hapusPembatalan: true);
      return;
    }
    if (o.status != PesananStatus.disetujui ||
        o.terkirim ||
        _pesananDiJalan(o.id)) {
      throw Exception(
        'Pesanan sudah berubah, pembatalan tidak bisa dilanjutkan',
      );
    }
    _kembalikanStok(o.id, tetapSiap: true);
    for (var k = 0; k < _pengiriman.length; k++) {
      final g = _pengiriman[k];
      if (!g.stops.any(
        (s) => s.pesananId == o.id && s.status == StopStatus.menunggu,
      )) {
        continue;
      }
      final stops = [
        for (final s in g.stops)
          s.pesananId == o.id && s.status == StopStatus.menunggu
              ? s.copyWith(
                  status: StopStatus.gagal,
                  catatan: 'Dibatalkan: pesanan dibatalkan',
                )
              : s,
      ];
      _pengiriman[k] = g.copyWith(
        stops: stops,
        status: stops.every((s) => s.status != StopStatus.menunggu)
            ? PengirimanStatus.selesai
            : g.status,
      );
    }
    _pesanan[i] = _pesanan[i].copyWith(
      status: PesananStatus.dibatalkan,
      hapusPembatalan: true,
      alasanBatal: r.alasan,
    );
  }

  @override
  Future<List<Persetujuan>> riwayatPersetujuan(String pesananId) async =>
      List.of(_riwayat[pesananId] ?? const []);

  @override
  Future<void> siapkanItem(String itemId, String kodeProduk, double qty) async {
    final i = _pesanan.indexWhere((o) => o.items.any((x) => x.id == itemId));
    if (i < 0 || !(_session?.role.bisaSiapkan ?? false)) {
      throw Exception('Barang tidak ditemukan');
    }
    final o = _pesanan[i];
    if (o.status != PesananStatus.disetujui) {
      throw Exception('Pesanan belum disetujui penuh');
    }
    if (o.siap) throw Exception('Pesanan sudah dikonfirmasi siap angkut');
    final item = o.items.firstWhere((x) => x.id == itemId);
    final k = kodeProduk.trim().toUpperCase();
    if (k.isEmpty) throw Exception('Scan QR di rak dulu');
    if (k != item.produkKode.toUpperCase()) {
      throw Exception('Yang discan $k bukan ${item.produkNama}');
    }
    if (qty <= 0) throw Exception('Isi jumlah barang');
    if (qty != item.qty) {
      throw Exception('Jumlah $qty harus sama dengan pesanan (${item.qty})');
    }
    _pesanan[i] = o.copyWith(
      items: [
        for (final x in o.items) x.id == itemId ? x.copyWith(qtySiap: qty) : x,
      ],
    );
  }

  @override
  Future<void> konfirmasiSiap(String pesananId) async {
    final i = _pesanan.indexWhere((o) => o.id == pesananId);
    if (i < 0 || !(_session?.role.bisaSiapkan ?? false)) {
      throw Exception('Pesanan tidak ditemukan');
    }
    final o = _pesanan[i];
    if (o.status != PesananStatus.disetujui) {
      throw Exception('Pesanan belum disetujui penuh');
    }
    if (o.siap) throw Exception('Pesanan sudah dikonfirmasi siap angkut');
    if (o.items.isEmpty) throw Exception('Pesanan tidak punya barang');
    if (o.items.any((x) => x.qtySiap != x.qty)) {
      throw Exception('Masih ada barang yang belum dicocokkan');
    }
    final butuh = <String, double>{};
    for (final it in o.items) {
      butuh[it.produkId] = (butuh[it.produkId] ?? 0) + it.qty;
    }
    for (final e in butuh.entries) {
      final ada = _saldo[e.key] ?? 0;
      if (e.value > ada) {
        final nama = _katalog.firstWhere((p) => p.id == e.key).nama;
        throw Exception(
          'Stok $nama kurang: butuh ${e.value}, tersedia ${ada < 0 ? 0 : ada}',
        );
      }
    }
    for (final e in butuh.entries) {
      _saldo[e.key] = (_saldo[e.key] ?? 0) - e.value;
    }
    // Kunci sekali: siap ulang setelah batal atau retur memakai aturan pertama.
    _pesanan[i] = o.copyWith(
      siapAt: DateTime.now(),
      aturanTerima: o.aturanTerima ?? _hitungAturanTerima(o.cabangId, o.total),
    );
  }

  @override
  Future<void> batalkanSiap(String pesananId, String alasan) async {
    final i = _pesanan.indexWhere((o) => o.id == pesananId);
    if (i < 0 || !(_session?.role.bisaSiapkan ?? false)) {
      throw Exception('Pesanan tidak ditemukan');
    }
    if (!_pesanan[i].siap) {
      throw Exception('Pesanan belum dikonfirmasi siap angkut');
    }
    if (_returMenunggu(pesananId)) {
      throw Exception(
        'Barang pesanan ini masih dalam perjalanan pulang; terima barangnya dulu',
      );
    }
    if (_pengiriman.any(
      (g) => g.stops.any(
        (s) => s.pesananId == pesananId && s.status != StopStatus.gagal,
      ),
    )) {
      throw Exception(
        'Pesanan sudah masuk pengiriman; batalkan pengirimannya dulu',
      );
    }
    if (alasan.trim().isEmpty) throw Exception('Isi alasan');
    _kembalikanStok(pesananId);
  }

  /// Barang kembali ke gudang dan penyiapan direset (gagal kirim, batal siap).
  void _kembalikanStok(String pesananId, {bool tetapSiap = false}) {
    final i = _pesanan.indexWhere((o) => o.id == pesananId);
    if (i < 0 || !_pesanan[i].siap) return;
    final o = _pesanan[i];
    for (final it in o.items) {
      _saldo[it.produkId] = (_saldo[it.produkId] ?? 0) + (it.qtySiap ?? 0);
    }
    // Pesanan dibatalkan setelah siap angkut tetap terbaca inventory (server: ada stok_mutasi).
    _pesanan[i] = o.copyWith(
      hapusSiap: !tetapSiap,
      items: [for (final x in o.items) x.copyWith(hapusQtySiap: true)],
    );
  }

  @override
  Future<void> hapusPesanan(String id) async {
    final i = _pesanan.indexWhere((o) => o.id == id);
    if (i < 0 || _pesanan[i].status != PesananStatus.draft) {
      throw Exception('Pesanan tidak bisa dihapus. Hanya draft milik sendiri.');
    }
    _pesanan.removeAt(i);
  }

  // ------------------------------------------------------------ profil karyawan
  late final _dataKaryawan = <String, Karyawan>{
    'u-branch_manager': const Karyawan(
      id: 'u-branch_manager',
      nama: 'Branch Manager (BM)',
      role: UserRole.branchManager,
      aktif: true,
      cabangId: cabangId,
      cabangNama: 'Purbalingga',
      hr: {
        'nomor_id': 'EMP-002',
        'nama_lengkap': 'Branch Manager Purbalingga',
        'status_kerja': 'tetap',
      },
    ),
    // s1 (login demo Sales) dibiarkan kosong supaya alur "isi data diri" tetap bisa dicoba.
    for (final (i, (id, nama)) in [
      for (final s in _sales.skip(1)) s,
      ('u-supervisor', _namaDemo['supervisor']!),
      ('u-miles2', 'Slamet Riyadi'),
    ].indexed)
      id: _hrLengkap(id, nama, i),
  };

  /// Data HR lengkap untuk karyawan demo supaya daftar dan detail HR tidak kosong.
  static Karyawan _hrLengkap(String id, String nama, int i) => Karyawan(
    id: id,
    nama: nama,
    role: UserRole.sales,
    aktif: true,
    cabangId: cabangId,
    cabangNama: 'Purbalingga',
    hr: {
      'nomor_id': 'EMP-30$i',
      'nama_lengkap': nama,
      'jenis_kelamin': i.isEven ? 'L' : 'P',
      'tanggal_lahir': '199${i + 1}-0${i + 2}-1${i + 2}',
      'nik_ktp': '33030${i}1209910001',
      'tanggal_masuk': '202${i % 3}-03-01',
      'status_kerja': 'tetap',
      'bank': 'BRI',
      'rekening_no': '0123${i}4567890',
      'rekening_nama': nama,
      'npwp': '09.254.294.$i-407.000',
      'bpjs_kesehatan': '000123456${i}78',
      'bpjs_ketenagakerjaan': '2200987${i}6543',
    },
  );
  final _ubahHr = <PermintaanUbahHr>[];

  Karyawan _karyawan(String id) {
    final p = _pengguna.firstWhere(
      (u) => u.id == id,
      orElse: () => throw Exception('Karyawan tidak ditemukan'),
    );
    final k = _dataKaryawan[id];
    return Karyawan(
      id: p.id,
      nama: p.nama,
      role: p.role,
      aktif: p.aktif,
      cabangId: p.cabangId,
      cabangNama: p.cabangNama,
      hr: k?.hr ?? const {},
      diri: k?.diri ?? const {},
      fotoPath: k?.diri['foto_path'],
    );
  }

  void _simpanKaryawan(Karyawan k) => _dataKaryawan[k.id] = k;

  bool get _hrAtauOwner =>
      _session?.role == UserRole.hr || _session?.role == UserRole.owner;

  /// HR pusat berwenang atas semua orang; HR cabang hanya atas karyawan cabangnya.
  bool _hrBerwenang(String profileId) {
    final me = _session;
    if (me?.role != UserRole.hr) return false;
    if (me!.cabangId == null) return true;
    return _pengguna.any((u) => u.id == profileId && u.cabangId == me.cabangId);
  }

  bool _lingkupHrAtauOwner(String profileId) =>
      _session?.role == UserRole.owner || _hrBerwenang(profileId);

  @override
  Future<Karyawan> profilSaya() async => _karyawan(_session!.id);

  @override
  Future<List<Karyawan>> karyawan() async {
    if (!_hrAtauOwner) {
      throw Exception('Hanya HR dan Owner yang melihat data karyawan');
    }
    return [
      for (final p in _pengguna)
        if (_lingkupHrAtauOwner(p.id)) _karyawan(p.id),
    ];
  }

  @override
  Future<void> simpanProfilSaya(Map<String, String?> data) async {
    final k = _karyawan(_session!.id);
    final diri = Map.of(k.diri);
    for (final e in data.entries) {
      if (!KolomDiri.values.any((d) => d.kode == e.key) &&
          e.key != 'foto_path') {
        throw Exception('Kolom ${e.key} tidak bisa diubah sendiri');
      }
      final v = e.value?.trim() ?? '';
      if (v.length > 300) throw Exception('Isian ${e.key} terlalu panjang');
      if (e.key == 'foto_path' && v.isNotEmpty && !v.startsWith('${k.id}/')) {
        throw Exception('Foto harus diunggah ke folder sendiri');
      }
      v.isEmpty ? diri.remove(e.key) : diri[e.key] = v;
    }
    _simpanKaryawan(k.salin(diri: diri));
  }

  @override
  Future<String> unggahFotoProfil(Uint8List foto) async =>
      '${_session!.id}/foto.jpg';

  @override
  Future<String?> urlFotoProfil(String path) async => null;

  String _periksaHr(KolomHr k, String nilai) {
    final v = nilai.trim();
    if (v.isEmpty) throw Exception('Nilai baru wajib diisi');
    if (v.length > 200) throw Exception('Nilai terlalu panjang');
    if (k.tipe == TipeIsi.tanggal && DateTime.tryParse(v) == null) {
      throw Exception('Tanggal harus berformat YYYY-MM-DD');
    }
    if (k == KolomHr.nikKtp && !RegExp(r'^[0-9]{16}$').hasMatch(v)) {
      throw Exception('NIK KTP harus 16 digit');
    }
    if (k == KolomHr.statusKerja) {
      if (!_statusKerja.any((s) => s.kode == v && s.aktif)) {
        throw Exception('${k.label} tidak dikenal');
      }
    } else if (k.tipe == TipeIsi.pilihan && !k.opsi.any((o) => o.$1 == v)) {
      throw Exception('${k.label} tidak dikenal');
    }
    return v;
  }

  void _terapkanHr(String id, KolomHr kolom, String nilai) {
    final k = _karyawan(id);
    final p = _pengguna.indexWhere((u) => u.id == id);
    switch (kolom) {
      case KolomHr.jabatan:
        _pengguna[p] = _pengguna[p].salin(role: UserRole.parse(nilai));
      case KolomHr.cabang:
        break; // demo hanya punya satu cabang
      default:
        final hr = Map.of(k.hr);
        if (kolom == KolomHr.nomorId &&
            _dataKaryawan.values.any(
              (x) => x.id != id && x.hr['nomor_id'] == nilai,
            )) {
          throw Exception('Nomor ID karyawan sudah dipakai karyawan lain');
        }
        hr[kolom.kode] = nilai;
        _simpanKaryawan(k.salin(hr: hr));
        if (kolom == KolomHr.namaLengkap) {
          _pengguna[p] = _pengguna[p].salin(nama: nilai);
        }
    }
  }

  @override
  Future<void> isiDataHr(String profileId, Map<String, String> data) async {
    if (!_lingkupHrAtauOwner(profileId)) {
      throw Exception(
        'Hanya HR yang berwenang atas karyawan ini boleh mengisi data HR',
      );
    }
    final k = _karyawan(profileId);
    for (final e in data.entries) {
      final kolom = KolomHr.values.where((x) => x.kode == e.key).firstOrNull;
      if (kolom == null || kolom.diProfiles) {
        throw Exception('Kolom ${e.key} tidak bisa diisi di sini');
      }
      if (k.hr[kolom.kode] != null ||
          _karyawan(profileId).hr[kolom.kode] != null) {
        throw Exception(
          '${e.key} sudah terisi; ubah lewat permintaan perubahan',
        );
      }
      _terapkanHr(profileId, kolom, _periksaHr(kolom, e.value));
    }
  }

  @override
  Future<void> ajukanUbahHr(
    String profileId,
    KolomHr kolom,
    String nilai,
    String alasan,
  ) async {
    final me = _session!;
    if (!(me.id == profileId || _hrBerwenang(profileId))) {
      throw Exception(
        'Hanya yang bersangkutan atau HR yang berwenang boleh mengajukan perubahan',
      );
    }
    if (me.role == UserRole.owner && me.id == profileId) {
      throw Exception('Minta HR mengajukan perubahan data Owner');
    }
    final hrCabang = me.role == UserRole.hr && me.cabangId != null;
    if (hrCabang && me.id != profileId && kolom.diProfiles) {
      throw Exception('Perubahan jabatan atau cabang diajukan oleh HR pusat');
    }
    if (alasan.trim().isEmpty) throw Exception('Isi alasan perubahan');
    final baru = _periksaHr(kolom, nilai);
    final k = _karyawan(profileId);
    final lama = k.nilaiHr(kolom);
    if (lama == baru) throw Exception('Nilainya sama dengan yang sekarang');
    if (_ubahHr.any(
      (r) => r.profileId == profileId && r.kolom == kolom && r.status.menunggu,
    )) {
      throw Exception(
        'Sudah ada permintaan perubahan ${kolom.kode} yang menunggu',
      );
    }
    final hr = me.role == UserRole.hr && !(hrCabang && kolom.diProfiles);
    _ubahHr.insert(
      0,
      PermintaanUbahHr(
        id: 'uh-${_ubahHr.length + 1}',
        profileId: profileId,
        karyawanNama: k.nama,
        kolom: kolom,
        lama: lama,
        baru: baru,
        alasan: alasan.trim(),
        status: hr ? StatusUbahHr.menungguOwner : StatusUbahHr.menungguHr,
        diajukanOleh: me.id,
        pengajuNama: me.nama,
        dibuat: DateTime.now(),
      ),
    );
  }

  @override
  Future<List<PermintaanUbahHr>> permintaanUbahHr() async {
    final me = _session!;
    return [
      for (final r in _ubahHr)
        if (_lingkupHrAtauOwner(r.profileId) ||
            r.profileId == me.id ||
            r.diajukanOleh == me.id)
          r,
    ];
  }

  @override
  Future<void> putuskanUbahHr(String id, bool setuju, {String? catatan}) async {
    final me = _session!;
    final i = _ubahHr.indexWhere((r) => r.id == id);
    if (i < 0) throw Exception('Permintaan tidak ditemukan');
    final r = _ubahHr[i];
    if (!r.status.menunggu) throw Exception('Permintaan ini sudah diputuskan');
    if (r.diajukanOleh == me.id) {
      throw Exception('Pengaju tidak boleh memutuskan permintaannya sendiri');
    }
    if (!setuju && (catatan ?? '').trim().isEmpty) {
      throw Exception('Isi alasan penolakan');
    }
    if (r.status == StatusUbahHr.menungguHr) {
      if (me.role != UserRole.hr) {
        throw Exception('Giliran HR memutuskan permintaan ini');
      }
      if (!_hrBerwenang(r.profileId)) {
        throw Exception('Karyawan ini di luar cabang Anda');
      }
      if (me.cabangId != null && r.kolom.diProfiles) {
        throw Exception('Perubahan jabatan atau cabang diputuskan HR pusat');
      }
      _ubahHr[i] = r.salin(
        status: setuju ? StatusUbahHr.menungguOwner : StatusUbahHr.ditolak,
        catatan: setuju ? null : catatan!.trim(),
      );
      return;
    }
    if (me.role != UserRole.owner) {
      throw Exception('Giliran Owner memutuskan permintaan ini');
    }
    if (!setuju) {
      _ubahHr[i] = r.salin(
        status: StatusUbahHr.ditolak,
        catatan: catatan!.trim(),
      );
      return;
    }
    if (_karyawan(r.profileId).nilaiHr(r.kolom) != r.lama) {
      throw Exception('Data sudah berubah sejak diajukan; ajukan ulang');
    }
    _terapkanHr(r.profileId, r.kolom, r.baru);
    _ubahHr[i] = r.salin(status: StatusUbahHr.disetujui);
  }

  @override
  Future<void> aturAkunAktif(String profileId, bool aktif) async {
    if (_session?.role != UserRole.hr) {
      throw Exception('Hanya HR yang boleh mengatur akun karyawan');
    }
    if (profileId == _session!.id) {
      throw Exception('Tidak bisa mengubah akun sendiri');
    }
    final p = _pengguna.indexWhere((u) => u.id == profileId);
    if (p < 0) throw Exception('Karyawan tidak ditemukan');
    if (_pengguna[p].role == UserRole.owner) {
      throw Exception('Akun Owner tidak diatur dari sini');
    }
    if (!_hrBerwenang(profileId)) {
      throw Exception('Karyawan ini di luar cabang Anda');
    }
    if (_pengguna[p].role == UserRole.hr && _session!.cabangId != null) {
      throw Exception('Akun HR hanya diatur HR pusat');
    }
    _pengguna[p] = _pengguna[p].salin(aktif: aktif);
  }

  // ------------------------------------------------------------ cuti dan izin
  final _cuti = <PengajuanCuti>[];

  DateTime get _hariIni {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  /// Sama dengan `private.pemutus_cuti`: Owner, BM cabang yang sama, atau atasan langsung.
  bool _bolehPutusCuti(String targetId) {
    final me = _session;
    final t = _pengguna.where((u) => u.id == targetId).firstOrNull;
    if (me == null || t == null || t.id == me.id) return false;
    if (me.role == UserRole.supervisor) {
      // Server memakai atasan_id: hanya sales yang ditugaskan padanya.
      final atasan = _atasan.containsKey(t.id)
          ? _atasan[t.id]
          : (t.role == UserRole.sales ? 'u-supervisor' : null);
      return atasan == me.id;
    }
    return me.role == UserRole.owner ||
        (me.role == UserRole.branchManager &&
            t.cabangId == me.cabangId &&
            t.role != UserRole.owner);
  }

  final _jenisCuti = <JenisCuti>[
    const JenisCuti(kode: 'cuti', nama: 'Cuti tahunan', jatah: 12),
    const JenisCuti(kode: 'sakit', nama: 'Sakit', maksMundur: 7),
    const JenisCuti(kode: 'izin', nama: 'Izin', maksMundur: 7),
    const JenisCuti(kode: 'melahirkan', nama: 'Cuti melahirkan', jatah: 78),
    const JenisCuti(kode: 'menikah', nama: 'Cuti menikah', jatah: 3),
    const JenisCuti(kode: 'duka', nama: 'Cuti duka', jatah: 2, maksMundur: 7),
  ];
  final _jatahKhusus = <(String, String), int>{};

  int? _jatahEfektif(String profileId, JenisCuti j) =>
      j.jatah == null ? null : _jatahKhusus[(profileId, j.kode)] ?? j.jatah;

  int _terpakaiCuti(String profileId, String kode) => _cuti
      .where(
        (c) =>
            c.profileId == profileId &&
            c.jenis == kode &&
            c.mulai.year == _hariIni.year &&
            (c.status == StatusCuti.menunggu ||
                c.status == StatusCuti.disetujui),
      )
      .fold<int>(0, (a, c) => a + c.hari);

  @override
  Future<List<JenisCuti>> jenisCuti() async => List.of(_jenisCuti);

  @override
  Future<List<SaldoCuti>> saldoCuti([String? profileId]) async {
    final me = _session!;
    final id = profileId ?? me.id;
    if (id != me.id &&
        !(me.role == UserRole.owner ||
            _bolehPutusCuti(id) ||
            _hrBerwenang(id))) {
      throw Exception('Tidak boleh melihat sisa cuti ini');
    }
    return [
      for (final j in _jenisCuti)
        if (j.aktif && j.jatah != null)
          SaldoCuti(
            kode: j.kode,
            nama: j.nama,
            jatah: _jatahEfektif(id, j)!,
            terpakai: _terpakaiCuti(id, j.kode),
            khusus: _jatahKhusus.containsKey((id, j.kode)),
          ),
    ];
  }

  @override
  Future<void> aturJenisCuti(
    String kode,
    String nama,
    int? jatah,
    int maksMundur,
    bool aktif,
  ) async {
    final me = _session!;
    if (me.role != UserRole.owner &&
        !(me.role == UserRole.hr && me.cabangId == null)) {
      throw Exception('Hanya Owner atau HR pusat yang mengatur jenis cuti');
    }
    if (!RegExp(r'^[a-z_]{2,20}$').hasMatch(kode)) {
      throw Exception('Kode jenis 2 sampai 20 huruf kecil');
    }
    if (nama.trim().isEmpty) throw Exception('Isi nama jenis cuti');
    if (jatah != null && (jatah < 0 || jatah > 366)) {
      throw Exception('Jatah 0 sampai 366 hari');
    }
    if (maksMundur < 0 || maksMundur > 60) {
      throw Exception('Batas mundur 0 sampai 60 hari');
    }
    final j = JenisCuti(
      kode: kode,
      nama: nama.trim(),
      jatah: jatah,
      maksMundur: maksMundur,
      aktif: aktif,
    );
    final i = _jenisCuti.indexWhere((e) => e.kode == kode);
    if (i >= 0) {
      _jenisCuti[i] = j;
    } else {
      _jenisCuti.add(j);
    }
    if (jatah == null) _jatahKhusus.removeWhere((k, _) => k.$2 == kode);
  }

  @override
  Future<void> aturJatahKaryawan(
    String profileId,
    String kode,
    int? jatah,
  ) async {
    final me = _session!;
    if (profileId == me.id && me.role != UserRole.owner) {
      throw Exception('Jatah cuti sendiri tidak bisa diubah sendiri');
    }
    if (!(me.role == UserRole.owner || _hrBerwenang(profileId))) {
      throw Exception(
        'Hanya HR yang berwenang atas karyawan ini yang mengatur jatah cuti',
      );
    }
    if (!_jenisCuti.any((j) => j.kode == kode && j.jatah != null)) {
      throw Exception('Jenis itu tidak berjatah');
    }
    if (jatah == null) {
      _jatahKhusus.remove((profileId, kode));
    } else {
      if (jatah < 0 || jatah > 366) throw Exception('Jatah 0 sampai 366 hari');
      _jatahKhusus[(profileId, kode)] = jatah;
    }
  }

  @override
  Future<List<PengajuanCuti>> pengajuanCuti() async {
    final me = _session!;
    return [
      for (final c in _cuti)
        if (c.profileId == me.id ||
            me.role == UserRole.owner ||
            _bolehPutusCuti(c.profileId) ||
            _hrBerwenang(c.profileId))
          c,
    ];
  }

  @override
  Future<void> ajukanCuti(
    String kode,
    DateTime mulai,
    DateTime selesai,
    String alasan,
  ) async {
    final me = _session!;
    final m = DateTime(mulai.year, mulai.month, mulai.day);
    final s = DateTime(selesai.year, selesai.month, selesai.day);
    if (me.role == UserRole.owner) {
      throw Exception('Owner tidak mengajukan cuti');
    }
    if (s.isBefore(m)) throw Exception('Periksa tanggal mulai dan selesai');
    final jenis = _jenisCuti
        .where((j) => j.kode == kode && j.aktif)
        .firstOrNull;
    if (jenis == null) throw Exception('Jenis cuti tidak dikenal');
    final jatah = _jatahEfektif(me.id, jenis);
    if (jatah == null && s.difference(m).inDays > 30) {
      throw Exception('Satu pengajuan paling lama 31 hari');
    }
    if (alasan.trim().isEmpty) throw Exception('Isi alasan');
    if (m.isBefore(_hariIni.subtract(Duration(days: jenis.maksMundur)))) {
      throw Exception(
        jenis.maksMundur == 0
            ? '${jenis.nama} tidak bisa diajukan untuk tanggal yang sudah lewat'
            : '${jenis.nama} hanya bisa dicatat sampai ${jenis.maksMundur} hari ke belakang',
      );
    }
    final hari = hariKerja(m, s);
    if (hari == 0) throw Exception('Rentang itu tidak berisi hari kerja');
    final tabrak = _cuti.any(
      (c) =>
          c.profileId == me.id &&
          (c.status == StatusCuti.menunggu ||
              c.status == StatusCuti.disetujui) &&
          !c.mulai.isAfter(s) &&
          !c.selesai.isBefore(m),
    );
    if (tabrak) throw Exception('Tanggalnya bertabrakan dengan pengajuan lain');
    if (jatah != null) {
      final sisa = jatah - _terpakaiCuti(me.id, kode);
      if (sisa < hari) {
        throw Exception('Sisa ${jenis.nama.toLowerCase()} tidak cukup ($sisa)');
      }
    }
    _cuti.insert(
      0,
      PengajuanCuti(
        id: 'cu-${_cuti.length + 1}',
        profileId: me.id,
        nama: me.nama,
        jenis: kode,
        mulai: m,
        selesai: s,
        hari: hari,
        alasan: alasan.trim(),
        status: StatusCuti.menunggu,
        dibuat: DateTime.now(),
      ),
    );
  }

  @override
  Future<void> putuskanCuti(String id, bool setuju, {String? catatan}) async {
    final i = _cuti.indexWhere((c) => c.id == id);
    if (i < 0) throw Exception('Pengajuan tidak ditemukan');
    final c = _cuti[i];
    if (c.status != StatusCuti.menunggu) {
      throw Exception('Pengajuan ini sudah diputuskan');
    }
    if (!_bolehPutusCuti(c.profileId)) {
      throw Exception('Anda bukan pemutus pengajuan ini');
    }
    if (!setuju && (catatan ?? '').trim().isEmpty) {
      throw Exception('Isi alasan penolakan');
    }
    _cuti[i] = c.salin(
      status: setuju ? StatusCuti.disetujui : StatusCuti.ditolak,
      catatan: (catatan ?? '').trim().isEmpty ? null : catatan!.trim(),
    );
  }

  @override
  Future<void> batalkanCuti(String id) async {
    final i = _cuti.indexWhere((c) => c.id == id);
    if (i < 0 || _cuti[i].profileId != _session!.id) {
      throw Exception('Pengajuan tidak ditemukan');
    }
    final c = _cuti[i];
    if (c.status != StatusCuti.menunggu && c.status != StatusCuti.disetujui) {
      throw Exception('Pengajuan ini sudah selesai diproses');
    }
    if (c.status == StatusCuti.disetujui && !c.mulai.isAfter(_hariIni)) {
      throw Exception(
        'Yang sudah dimulai tidak bisa dibatalkan; hubungi atasan',
      );
    }
    _cuti[i] = c.salin(status: StatusCuti.dibatalkan);
  }

  @override
  Future<List<RekapHadir>> rekapKehadiran(DateTime bulan) async {
    final me = _session!;
    if (!{
      UserRole.owner,
      UserRole.hr,
      UserRole.branchManager,
      UserRole.supervisor,
    }.contains(me.role)) {
      throw Exception('Tidak boleh melihat rekap kehadiran');
    }
    final awal = DateTime(bulan.year, bulan.month);
    final akhir = DateTime(bulan.year, bulan.month + 1, 0);
    final batas = akhir.isAfter(_hariIni) ? _hariIni : akhir;
    int hariJenis(String id, bool Function(String) jenis) => _cuti
        .where(
          (c) =>
              c.profileId == id &&
              jenis(c.jenis) &&
              c.status == StatusCuti.disetujui &&
              !c.mulai.isAfter(akhir) &&
              !c.selesai.isBefore(awal),
        )
        .fold<int>(
          0,
          (a, c) =>
              a +
              hariKerja(
                c.mulai.isBefore(awal) ? awal : c.mulai,
                c.selesai.isAfter(akhir) ? akhir : c.selesai,
              ),
        );
    return [
      for (final p in _pengguna)
        if (p.aktif &&
            p.role != UserRole.owner &&
            (me.role == UserRole.owner ||
                _hrBerwenang(p.id) ||
                _bolehPutusCuti(p.id)))
          () {
            // kolom cuti = semua jenis selain sakit dan izin
            final cu = hariJenis(p.id, (k) => k != 'sakit' && k != 'izin');
            final sa = hariJenis(p.id, (k) => k == 'sakit');
            final iz = hariJenis(p.id, (k) => k == 'izin');
            final lewat = batas.isBefore(awal) ? 0 : hariKerja(awal, batas);
            final hadir = (lewat - cu - sa - iz).clamp(0, lewat);
            return RekapHadir(
              profileId: p.id,
              nama: p.nama,
              role: p.role,
              cabangNama: p.cabangNama,
              hariKerja: hariKerja(awal, akhir),
              hadir: hadir,
              cuti: cu,
              sakit: sa,
              izin: iz,
              alpa: 0,
              perluTinjau: 0,
            );
          }(),
    ];
  }

  final Map<DateTime, String> _libur = {
    for (final y in [2026, 2027]) ...{
      DateTime(y, 1, 1): 'Tahun Baru Masehi',
      DateTime(y, 5, 1): 'Hari Buruh',
      DateTime(y, 6, 1): 'Hari Lahir Pancasila',
      DateTime(y, 8, 17): 'Hari Kemerdekaan RI',
      DateTime(y, 12, 25): 'Hari Raya Natal',
    },
  };

  void _wajibLibur() {
    final me = _session!;
    if (me.role != UserRole.owner &&
        !(me.role == UserRole.hr && me.cabangId == null)) {
      throw Exception(
        'Hanya Owner atau HR pusat yang boleh mengatur hari libur',
      );
    }
  }

  @override
  Future<List<LiburNasional>> liburNasional() async =>
      (_libur.entries.map((e) => LiburNasional(e.key, e.value)).toList()
        ..sort((a, b) => a.tanggal.compareTo(b.tanggal)));

  @override
  Future<void> tambahLibur(DateTime tanggal, String nama) async {
    _wajibLibur();
    if (nama.trim().isEmpty) {
      throw Exception('Tanggal dan nama libur wajib diisi');
    }
    final k = DateTime(tanggal.year, tanggal.month, tanggal.day);
    if (_libur.containsKey(k)) {
      throw Exception('Tanggal itu sudah ada di kalender libur');
    }
    _libur[k] = nama.trim();
  }

  TimeOfDay _jamMasuk = const TimeOfDay(hour: 8, minute: 0);
  int _toleransi = 15;

  @override
  Future<List<JamKerja>> jamKerja() async => [
    JamKerja(cabangId, 'Purbalingga', _jamMasuk, _toleransi),
    if (banyakCabang)
      for (final c in _cabangLain) JamKerja(c.$1, c.$2, _jamMasuk, _toleransi),
  ];

  @override
  Future<void> aturJamKerja(String cb, TimeOfDay jam, int toleransi) async {
    _wajibLibur();
    if (toleransi < 0 || toleransi > 120) {
      throw Exception('Isi jam masuk dan toleransi 0 sampai 120 menit');
    }
    _jamMasuk = jam;
    _toleransi = toleransi;
  }

  @override
  Future<void> hapusLibur(DateTime tanggal) async {
    _wajibLibur();
    if (_libur.remove(DateTime(tanggal.year, tanggal.month, tanggal.day)) ==
        null) {
      throw Exception('Hari libur tidak ditemukan');
    }
  }
}
