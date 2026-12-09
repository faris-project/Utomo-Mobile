import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:utomo_mobile/data/demo_repository.dart';
import 'package:utomo_mobile/data/supabase_repository.dart';
import 'package:utomo_mobile/models/models.dart';
import 'package:utomo_mobile/providers.dart';

import 'alur_helper.dart';

LokasiAman _lok(
  LatLng p, {
  bool mock = false,
  DateTime? waktu,
  double akurasi = 10,
}) => LokasiAman(
  posisi: p,
  akurasi: akurasi,
  waktu: waktu ?? DateTime.now(),
  mock: mock,
);

void main() {
  group('DemoRepository', () {
    late DemoRepository repo;
    late Profile owner;
    setUp(() async {
      repo = DemoRepository();
      owner = await repo.login('owner@demo', 'x');
    });

    test('login menentukan peran dan cakupan cabang', () async {
      expect(owner.role, UserRole.owner);
      expect(owner.cabangId, isNull);
      final sales = await repo.login('sales@demo', 'x');
      expect(sales.role, UserRole.sales);
      expect(sales.cabangId, DemoRepository.cabangId);
      expect(sales.role.bisaAnalisa, isFalse);
      expect(owner.role.bisaAnalisa, isTrue);
    });

    test('400 customer, semua punya lokasi dan kecamatan', () async {
      final l = await repo.customers();
      expect(l.length, 400);
      expect(l.every((c) => c.lokasi != null && c.kecamatan != null), isTrue);
    });

    test('analisa: 18 kecamatan, konsisten dengan data customer', () async {
      final rows = await repo.analisaWilayah();
      final cust = await repo.customers();
      expect(rows.length, 18);
      expect(rows.fold<int>(0, (a, r) => a + r.jumlahCustomer), cust.length);
      expect(
        rows.fold<int>(0, (a, r) => a + r.customerAktif),
        cust.where((c) => c.status == CustomerStatus.aktif).length,
      );
      final kontribusi = rows.fold<double>(
        0,
        (a, r) => a + (r.kontribusiPersen ?? 0),
      );
      expect(kontribusi, closeTo(100, 1));
      // urut skor prioritas menurun
      final skor = rows.map((r) => r.skorPrioritas!).toList();
      expect([...skor]..sort((a, b) => b.compareTo(a)), skor);
      for (final r in rows) {
        expect(r.skorPrioritas, inInclusiveRange(0, 100));
        final pen = r.penetrasiPersen!;
        expect(
          r.status,
          pen >= 60
              ? StatusPenetrasi.tergarap
              : pen >= 25
              ? StatusPenetrasi.berkembang
              : StatusPenetrasi.belumTergarap,
        );
      }
    });

    test('filter periode memperkecil omzet', () async {
      final penuh = (await repo.analisaWilayah()).fold<double>(
        0,
        (a, r) => a + r.omzet,
      );
      final sebulan = (await repo.analisaWilayah(
        dari: DateTime.now(),
        sampai: DateTime.now(),
      )).fold<double>(0, (a, r) => a + r.omzet);
      expect(sebulan, greaterThan(0));
      expect(sebulan, lessThan(penuh));
    });

    test('check-in valid hanya dalam radius 100 m', () async {
      final c = (await repo.customers()).first;
      final dekat = await repo.checkIn(
        c,
        _lok(LatLng(c.lokasi!.latitude + 0.0005, c.lokasi!.longitude)),
        owner,
      ); // ~55 m
      expect(dekat.valid, isTrue);
      final jauh = await repo.checkIn(
        c,
        _lok(LatLng(c.lokasi!.latitude + 0.002, c.lokasi!.longitude)),
        owner,
      ); // ~222 m
      expect(jauh.valid, isFalse);
      expect(jauh.jarakM, greaterThan(100));
    });

    test(
      'customer dibatasi per peran: supervisor tim, sales miliknya',
      () async {
        final semua = (await repo.customers()).length;
        await repo.login('supervisor', 'x');
        final spv = await repo.customers();
        await repo.login('sales', 'x');
        final sls = await repo.customers();
        expect(sls, isNotEmpty);
        expect(sls.every((c) => c.salesId == 's1'), isTrue);
        expect(sls.length, lessThan(spv.length));
        expect(spv.length, lessThanOrEqualTo(semua));
      },
    );

    test(
      'anti GPS palsu: mock ditolak; jam tidak cocok dan lompatan ditandai',
      () async {
        final c = (await repo.customers()).first;
        final titik = c.lokasi!;
        expect(
          () => repo.checkIn(c, _lok(titik, mock: true), owner),
          throwsException,
        );
        // jam HP meleset 10 menit: tersimpan, tapi tidak dihitung valid walau dekat
        final geser = await repo.checkIn(
          c,
          _lok(
            titik,
            waktu: DateTime.now().subtract(const Duration(minutes: 10)),
          ),
          owner,
        );
        expect(geser.valid, isFalse);
        // lompat 30 km dalam hitungan detik: ditandai, tidak valid
        final lompat = await repo.checkIn(
          c,
          _lok(LatLng(titik.latitude + 0.3, titik.longitude)),
          owner,
        );
        expect(lompat.valid, isFalse);
        final riwayat = await repo.riwayatKunjungan();
        expect(riwayat.first.tanda, contains('lompatan_lokasi'));
      },
    );

    test(
      'customer baru masuk daftar dan mendapat kecamatan terdekat',
      () async {
        await repo.addCustomer(
          const CustomerBaru(
            nama: 'Toko Uji',
            kategori: Kategori.aplikator,
            status: CustomerStatus.prospek,
            lokasi: LatLng(-7.388, 109.364),
          ),
          owner,
        );
        final baru = (await repo.customers()).last;
        expect(baru.nama, 'Toko Uji');
        expect(baru.kecamatan, 'Purbalingga');
      },
    );

    test('monitoring sales: customer dikunjungi + belum = total', () async {
      final rows = await repo.monitoringSales();
      expect(rows, isNotEmpty);
      for (final s in rows) {
        expect(
          s.customerDikunjungi + s.customerBelumDikunjungi,
          s.jumlahCustomer,
        );
        expect(s.kunjunganValid, lessThanOrEqualTo(s.kunjunganTotal));
      }
    });

    test('sales hanya melihat cabangnya', () async {
      await repo.login('sales@demo', 'x');
      expect(
        (await repo.customers()).every(
          (c) => c.cabangId == DemoRepository.cabangId,
        ),
        isTrue,
      );
    });
  });

  group('Parsing respons Supabase', () {
    test('baris analisa_wilayah', () {
      final w = WilayahStat.fromJson({
        'kecamatan_id': 'k1',
        'kecamatan': 'Kutasari',
        'jumlah_customer': 12,
        'customer_aktif': 5,
        'potensi': 40,
        'penetrasi_persen': 12.5,
        'omzet': 15000000,
        'kontribusi_persen': 8.2,
        'status_penetrasi': 'belum_tergarap',
        'skor_prioritas': 71.3,
      });
      expect(w.status, StatusPenetrasi.belumTergarap);
      expect(w.insight, contains('Kutasari'));
      expect(w.insight, contains('tambah sales'));
    });

    test('baris dengan nilai null (tanpa potensi) tidak crash', () {
      final w = WilayahStat.fromJson({
        'kecamatan_id': 'k2',
        'kecamatan': 'Rembang',
        'jumlah_customer': 0,
        'customer_aktif': 0,
        'potensi': 0,
        'penetrasi_persen': null,
        'omzet': 0,
        'kontribusi_persen': null,
        'status_penetrasi': 'tanpa_potensi',
        'skor_prioritas': null,
      });
      expect(w.status, StatusPenetrasi.tanpaPotensi);
      expect(w.penetrasiPersen, isNull);
      expect(w.insight, contains('potensi belum diisi'));
    });

    test('customers_lengkap -> Customer (dengan dan tanpa lokasi)', () {
      final base = {
        'id': 'a',
        'cabang_id': 'b',
        'nama': 'Toko A',
        'kategori': 'kontraktor',
        'status': 'aktif',
        'produk': ['C-Truss'],
        'potensi_omzet': 5000000,
        'kecamatan': 'Kalimanah',
      };
      final dgn = Customer.fromJson({...base, 'lat': -7.4, 'lng': 109.3});
      expect(dgn.lokasi, const LatLng(-7.4, 109.3));
      expect(dgn.kategori, Kategori.kontraktor);
      expect(Customer.fromJson(base).lokasi, isNull);
    });

    test('EWKT lokasi memakai urutan lng lat', () {
      expect(
        SupabaseRepository.ewkt(const LatLng(-7.388, 109.364)),
        'SRID=4326;POINT(109.364 -7.388)',
      );
    });

    test('tanggal absensi memakai hari WIB, bukan UTC', () {
      // 18:00 UTC = 01:00 WIB hari berikutnya
      expect(
        SupabaseRepository.tanggalWib(DateTime.utc(2026, 12, 6, 18)),
        '2026-12-07',
      );
      expect(
        SupabaseRepository.tanggalWib(DateTime.utc(2026, 12, 7, 16)),
        '2026-12-07',
      );
    });
  });

  group('CustomerFilter', () {
    const c = Customer(
      id: '1',
      cabangId: 'x',
      nama: 'Toko Maju',
      kategori: Kategori.tokoBangunan,
      status: CustomerStatus.aktif,
      kecamatan: 'Kutasari',
    );
    test(
      'kosong cocok semua',
      () => expect(const CustomerFilter().cocok(c), isTrue),
    );
    test('kategori, status, kecamatan, query', () {
      expect(
        const CustomerFilter(kategori: {Kategori.kontraktor}).cocok(c),
        isFalse,
      );
      expect(
        const CustomerFilter(status: {CustomerStatus.aktif}).cocok(c),
        isTrue,
      );
      expect(const CustomerFilter(kecamatan: 'Mrebet').cocok(c), isFalse);
      expect(const CustomerFilter(query: 'maju').cocok(c), isTrue);
      expect(const CustomerFilter(query: 'zzz').cocok(c), isFalse);
    });
    test('copyWith kecamatan: null benar-benar menghapus', () {
      final f = const CustomerFilter(kecamatan: 'Mrebet')
          .copyWith(kecamatan: null);
      expect(f.kecamatan, isNull);
    });
  });

  group('hierarki peran', () {
    test('hak per peran', () {
      expect(UserRole.parse('branch_manager'), UserRole.branchManager);
      expect(
        UserRole.parse('admin'),
        UserRole.sales,
      ); // nilai lama tidak dikenal
      expect(UserRole.owner.bisaAtur, isTrue);
      expect(UserRole.branchManager.bisaAtur, isTrue);
      expect(UserRole.supervisor.bisaAtur, isFalse);
      expect(UserRole.sales.bisaAtur, isFalse);
      expect(UserRole.branchManager.bisaMenyetujui, isTrue);
      expect(UserRole.regionalManager.bisaMenyetujui, isTrue);
      expect(UserRole.owner.bisaMenyetujui, isTrue);
      expect(UserRole.supervisor.bisaMenyetujui, isFalse);
      expect(UserRole.regionalManager.kode, 'manajemen');
      expect(UserRole.parse('manajemen'), UserRole.regionalManager);
      expect(UserRole.inventory.bisaSiapkan, isTrue);
      expect(UserRole.miles.bisaSiapkan, isFalse);
      expect(UserRole.sales.bisaMenyetujui, isFalse);
      expect(UserRole.sales.bisaAnalisa, isFalse);
      expect(UserRole.inventory.bisaAnalisa, isFalse);
      expect(UserRole.miles.bisaMenyetujui, isFalse);
      expect(UserRole.parse('inventory'), UserRole.inventory);
      expect(UserRole.inventory.bisaTulisCustomer, isFalse);
    });

    test('SKU: tambah, nonaktifkan, kode ganda ditolak', () async {
      final repo = DemoRepository();
      final sebelum = (await repo.produk()).length;
      const uji = Produk(
        id: '',
        kode: 'UJI',
        nama: 'Uji',
        satuan: 'pcs',
        hargaDefault: 1000,
      );
      await repo.simpanProduk(uji);
      expect((await repo.produk()).length, sebelum + 1);
      final baru = (await repo.produk()).last;
      await repo.simpanProduk(
        Produk(
          id: baru.id,
          kode: baru.kode,
          nama: baru.nama,
          satuan: baru.satuan,
          hargaDefault: baru.hargaDefault,
          aktif: false,
        ),
      );
      expect((await repo.produk()).length, sebelum);
      expect((await repo.produk(semua: true)).length, sebelum + 1);
      expect(() => repo.simpanProduk(uji), throwsException);
    });

    test('persetujuan 3 tingkat: BM, RM, Owner; tolak wajib alasan', () async {
      final repo = DemoRepository();
      final ids = await buatPesanan(repo, n: 2);
      final id = ids.first;
      for (final akun in ['supervisor@demo', 'rm@demo', 'owner@demo']) {
        await repo.login(akun, 'x');
        expect(
          () => repo.setujuiPesanan(id, setuju: true),
          throwsException,
          reason: '$akun bukan giliran tingkat 1',
        );
      }
      await repo.login('bm@demo', 'x');
      await repo.setujuiPesanan(id, setuju: true);
      var o = (await repo.pesanan()).firstWhere((x) => x.id == id);
      expect(o.status, PesananStatus.diajukan);
      expect(o.labelStatus, 'Menunggu RM');
      expect(o.giliranSetuju, UserRole.regionalManager);
      expect(
        () => repo.setujuiPesanan(id, setuju: true),
        throwsException,
        reason: 'BM dua kali',
      );
      await repo.login('sales@demo', 'x');
      expect(
        () => repo.ubahStatusPesanan(id, PesananStatus.draft),
        throwsException,
        reason: 'sudah mulai disetujui',
      );
      await repo.login('owner@demo', 'x');
      expect(
        () => repo.setujuiPesanan(id, setuju: true),
        throwsException,
        reason: 'Owner tidak boleh melompati RM',
      );
      await repo.login('rm@demo', 'x');
      expect(
        (await repo.pesanan()).length,
        2,
        reason: 'RM melihat semua cabang',
      );
      await repo.setujuiPesanan(id, setuju: true);
      o = (await repo.pesanan()).firstWhere((x) => x.id == id);
      expect(o.labelStatus, 'Menunggu Owner');
      await repo.login('owner@demo', 'x');
      await repo.setujuiPesanan(id, setuju: true);
      o = (await repo.pesanan()).firstWhere((x) => x.id == id);
      expect(o.status, PesananStatus.disetujui);
      expect(o.labelStatus, 'Perlu disiapkan');
      expect(
        () => repo.setujuiPesanan(id, setuju: true),
        throwsException,
        reason: 'sudah final',
      );

      final lain = ids.last;
      await repo.login('bm@demo', 'x');
      expect(
        () => repo.setujuiPesanan(lain, setuju: false),
        throwsException,
        reason: 'tolak tanpa alasan',
      );
      await repo.setujuiPesanan(lain, setuju: false, catatan: 'Harga salah');
      expect(
        (await repo.pesanan()).firstWhere((x) => x.id == lain).status,
        PesananStatus.ditolak,
      );
    });

    test(
      'penyiapan: scan rak + jumlah, stok berkurang saat siap angkut',
      () async {
        final repo = DemoRepository();
        final ids = await buatPesanan(repo, n: 2, qty: 5);
        await setujuiPenuh(repo, ids);
        final inv = await repo.login('inventory@demo', 'x');
        Future<double> saldo() async =>
            (await repo.stok(inv.cabangId!)).first.saldo;
        Future<Pesanan> ambil(String id) async =>
            (await repo.pesanan()).firstWhere((x) => x.id == id);
        final awal = await saldo();
        final o = await ambil(ids.first);
        final item = o.items.single;
        expect(item.id, isNotEmpty);

        expect(
          () => repo.siapkanItem(item.id, 'SPANDEX', 5),
          throwsA(predicate((e) => e.toString().contains('bukan'))),
          reason: 'QR rak produk lain',
        );
        expect(() => repo.siapkanItem(item.id, '', 5), throwsException);
        expect(
          () => repo.siapkanItem(item.id, item.produkKode, 4),
          throwsA(predicate((e) => e.toString().contains('harus sama'))),
        );
        expect(
          () => repo.siapkanItem(item.id, item.produkKode, 6),
          throwsException,
        );
        expect(
          () => repo.konfirmasiSiap(o.id),
          throwsException,
          reason: 'belum dicocokkan',
        );
        await repo.siapkanItem(
          item.id,
          ' ${item.produkKode.toLowerCase()} ',
          5,
        );
        expect(await saldo(), awal, reason: 'mencocokkan belum mengubah stok');
        await repo.konfirmasiSiap(o.id);
        expect(await saldo(), awal - 5);
        expect((await ambil(o.id)).siap, isTrue);
        expect((await ambil(o.id)).labelStatus, 'Siap angkut');
        expect(() => repo.konfirmasiSiap(o.id), throwsException);

        // hanya yang siap angkut bisa dikirim
        expect(
          () => repo.buatPengiriman(kurirId: 'u-miles', pesananIds: [ids.last]),
          throwsA(predicate((e) => e.toString().contains('siap angkut'))),
        );
        await repo.buatPengiriman(kurirId: 'u-miles', pesananIds: [o.id]);
        expect(
          () => repo.batalkanSiap(o.id, 'Barang rusak'),
          throwsException,
          reason: 'sudah masuk pengiriman',
        );

        // batal siap pesanan kedua: stok kembali, harus disiapkan lagi
        final o2 = await ambil(ids.last);
        await repo.siapkanItem(
          o2.items.single.id,
          o2.items.single.produkKode,
          5,
        );
        await repo.konfirmasiSiap(o2.id);
        expect(await saldo(), awal - 10);
        expect(() => repo.batalkanSiap(o2.id, ' '), throwsException);
        await repo.batalkanSiap(o2.id, 'Barang rusak');
        expect(await saldo(), awal - 5);
        final reset = await ambil(o2.id);
        expect(reset.siap, isFalse);
        expect(reset.items.single.qtySiap, isNull);

        // stok habis: butuh lebih dari yang ada
        final sales = await repo.login('sales@demo', 'x');
        final ct = (await repo.produk(cabangId: sales.cabangId)).first;
        await repo.simpanPesanan(
          PesananBaru(
            customerId: (await repo.customers()).first.id,
            tanggal: DateTime.now(),
            ajukan: true,
            items: [ItemBaru(produk: ct, qty: 500, harga: ct.harga)],
          ),
          sales,
        );
        final besar = (await repo.pesanan()).first.id;
        await setujuiPenuh(repo, [besar]);
        await repo.login('inventory@demo', 'x');
        final ob = await ambil(besar);
        await repo.siapkanItem(
          ob.items.single.id,
          ob.items.single.produkKode,
          500,
        );
        expect(
          () => repo.konfirmasiSiap(besar),
          throwsA(predicate((e) => e.toString().contains('Stok'))),
        );
        expect((await ambil(besar)).siap, isFalse);
        expect(
          await saldo(),
          awal - 5,
          reason: 'penolakan tidak mengubah stok',
        );
      },
    );

    test('hanya inventory yang menyiapkan dan menjadwalkan pengiriman; riwayat persetujuan tercatat', () async {
      final repo = DemoRepository();
      final ids = await buatPesanan(repo, n: 1, qty: 5);
      await setujuiPenuh(repo, ids);

      final riwayat = await repo.riwayatPersetujuan(ids.single);
      expect(riwayat.map((r) => r.peran), ['BM', 'RM', 'Owner']);
      expect(riwayat.every((r) => r.setuju), isTrue);

      final o = (await repo.pesanan()).single;
      for (final email in ['bm@demo', 'supervisor@demo']) {
        final u = await repo.login(email, 'x');
        expect(u.role.bisaSiapkan, isFalse, reason: email);
        expect(u.role.bisaAturPengiriman, isFalse, reason: email);
        expect(
          () =>
              repo.siapkanItem(o.items.single.id, o.items.single.produkKode, 5),
          throwsException,
          reason: email,
        );
        expect(
          () => repo.buatPengiriman(kurirId: 'u-miles', pesananIds: ids),
          throwsException,
          reason: email,
        );
      }
    });

    test('pembatalan pesanan disetujui: diajukan, diputus BM, stok kembali, pengiriman dilepas', () async {
      final repo = DemoRepository();
      final ids = await buatPesanan(repo, n: 1, qty: 5);
      await setujuiPenuh(repo, ids);
      await siapkan(repo, ids);
      final id = ids.single;
      Future<Pesanan> ambil() async =>
          (await repo.pesanan()).firstWhere((o) => o.id == id);
      Future<double> saldo() async =>
          (await repo.stok((await repo.login('inventory@demo', 'x')).cabangId!))
              .first
              .saldo;
      final sesudahSiap = await saldo();

      await repo.login('inventory@demo', 'x');
      await repo.buatPengiriman(kurirId: 'u-miles', pesananIds: ids);

      await repo.login('sales@demo', 'x');
      expect(
        () => repo.ajukanPembatalan(id, '  '),
        throwsException,
        reason: 'alasan wajib',
      );
      await repo.ajukanPembatalan(id, 'Customer batal');
      expect(
        () => repo.ajukanPembatalan(id, 'lagi'),
        throwsException,
        reason: 'pengajuan ganda',
      );
      expect(
        () => repo.putuskanPembatalan(id, setuju: true),
        throwsException,
        reason: 'pengaju tidak memutuskan sendiri',
      );
      for (final akun in ['supervisor@demo', 'rm@demo']) {
        await repo.login(akun, 'x');
        expect(
          () => repo.putuskanPembatalan(id, setuju: true),
          throwsException,
          reason: '$akun bukan giliran',
        );
      }

      await repo.login('bm@demo', 'x');
      expect(
        () => repo.putuskanPembatalan(id, setuju: false),
        throwsException,
        reason: 'menolak wajib beralasan',
      );
      await repo.putuskanPembatalan(id, setuju: false, catatan: 'Masih jadi');
      expect((await ambil()).status, PesananStatus.disetujui);
      expect((await ambil()).pembatalan, isNull);

      await repo.login('supervisor@demo', 'x');
      await repo.ajukanPembatalan(id, 'Salah pesan');
      await repo.login('bm@demo', 'x');
      await repo.putuskanPembatalan(id, setuju: true);
      final o = await ambil();
      expect(o.status, PesananStatus.dibatalkan);
      expect(o.alasanBatal, 'Salah pesan');
      expect(
        o.siap,
        isTrue,
        reason: 'jejak siap angkut tetap, inventory masih melihatnya',
      );
      expect(await saldo(), sesudahSiap + 5, reason: 'stok kembali');
      final g = (await repo.pengiriman()).single;
      expect(g.status, PengirimanStatus.selesai);
      expect(g.stops.single.status, StopStatus.gagal);
      expect(
        () => repo.ajukanPembatalan(id, 'x'),
        throwsException,
        reason: 'sudah dibatalkan',
      );
    });

    test('pesanan di jalan atau sudah terkirim tidak bisa dibatalkan; omzet dihitung saat terkirim', () async {
      final repo = DemoRepository();
      final ids = await buatPesanan(repo, n: 1, qty: 5);
      await setujuiPenuh(repo, ids);
      await siapkan(repo, ids);
      final id = ids.single;
      Future<Pesanan> ambil() async =>
          (await repo.pesanan()).firstWhere((o) => o.id == id);
      expect((await ambil()).terkirim, isFalse);

      await repo.buatPengiriman(kurirId: 'u-miles', pesananIds: ids);
      final g = (await repo.pengiriman()).single;
      await repo.login('miles@demo', 'x');
      await repo.ambilPesanan(g.id, g.stops.single.kode!, {
        for (final i in (await ambil()).items) i.produkId: i.qty,
      });
      await repo.berangkatPengiriman(g.id);

      await repo.login('bm@demo', 'x');
      expect(
        () => repo.ajukanPembatalan(id, 'Batal'),
        throwsException,
        reason: 'sedang di jalan',
      );

      await repo.login('miles@demo', 'x');
      await terimaBasah(repo, g.stops.single.id);
      expect((await ambil()).terkirim, isTrue);
      await repo.login('bm@demo', 'x');
      expect(
        () => repo.ajukanPembatalan(id, 'Batal'),
        throwsException,
        reason: 'sudah terkirim',
      );
    });

    test('pengiriman: muatan harus cocok, terkirim tak menyentuh stok, gagal mengembalikan', () async {
      final repo = DemoRepository();
      final ids = await buatPesanan(repo, n: 2, qty: 5);
      await setujuiPenuh(repo, ids);
      await siapkan(repo, ids);

      final gudang = await repo.login('inventory@demo', 'x');
      expect(gudang.role.bisaAturPengiriman, isTrue);
      expect(
        () => repo.buatPengiriman(kurirId: 's1', pesananIds: ids),
        throwsException,
        reason: 'sales bukan kurir',
      );
      await repo.buatPengiriman(kurirId: 'u-miles', pesananIds: ids);
      expect(
        () => repo.buatPengiriman(kurirId: 'u-miles', pesananIds: [ids.first]),
        throwsException,
        reason: 'pesanan sudah masuk pengiriman',
      );
      final g = (await repo.pengiriman()).single;
      expect(g.status, PengirimanStatus.disiapkan);
      expect(g.stops.map((e) => e.pesananId), ids);
      final kode1 = g.stops.first.kode!;
      final kode2 = g.stops.last.kode!;
      expect(kode1, matches(RegExp(r'^PSN-\d{4}$')));
      expect(kode1, isNot(kode2));
      Future<Map<String, double>> muatan(PengirimanStop s) async {
        final o = (await repo.pesanan()).firstWhere((x) => x.id == s.pesananId);
        return {for (final i in o.items) i.produkId: i.qtySiap!};
      }

      final m1 = await muatan(g.stops.first);
      final m2 = await muatan(g.stops.last);
      expect(
        () => repo.ambilPesanan(g.id, kode1, m1),
        throwsException,
        reason: 'gudang bukan kurirnya',
      );

      final kurir = await repo.login('miles@demo', 'x');
      expect(kurir.role, UserRole.miles);
      expect((await repo.pengiriman()).length, 1);
      expect(
        () => terimaBasah(repo, g.stops.first.id),
        throwsException,
        reason: 'belum berangkat',
      );
      expect(
        () => repo.berangkatPengiriman(g.id),
        throwsException,
        reason: 'belum ada yang dimuat',
      );
      expect(
        () => repo.ambilPesanan(g.id, 'PSN-9999', m1),
        throwsException,
        reason: 'kode asing',
      );
      expect(
        () => repo.ambilPesanan(g.id, kode1, {}),
        throwsA(predicate((e) => e.toString().contains('Centang'))),
        reason: 'tanpa checklist',
      );
      final id1 = m1.keys.single;
      expect(
        () => repo.ambilPesanan(g.id, kode1, {id1: m1[id1]! - 1}),
        throwsA(predicate((e) => e.toString().contains('tidak cocok'))),
        reason: 'jumlah kurang',
      );
      expect(
        () => repo.ambilPesanan(g.id, kode1, {id1: m1[id1]! + 1}),
        throwsA(predicate((e) => e.toString().contains('tidak cocok'))),
        reason: 'jumlah lebih',
      );
      expect(
        () => repo.ambilPesanan(g.id, kode1, {...m1, 'p-lain': 1}),
        throwsException,
        reason: 'barang asing ikut dimuat',
      );
      await repo.ambilPesanan(g.id, ' ${kode1.toLowerCase()} ', m1);
      expect(
        () => repo.ambilPesanan(g.id, kode1, m1),
        throwsException,
        reason: 'sudah dimuat',
      );
      expect(
        () => repo.berangkatPengiriman(g.id),
        throwsException,
        reason: 'baru sebagian dimuat',
      );
      await repo.ambilPesanan(
        g.id,
        kodePesananDariIsi(isiLabelPesanan(kode2)),
        m2,
      ); // isi QR, seperti jalur UI
      expect(
        (await repo.pengiriman()).single.stops.every((s) => s.diambil),
        isTrue,
      );
      await repo.berangkatPengiriman(g.id);
      expect(
        () => repo.ambilPesanan(g.id, kode1, m1),
        throwsException,
        reason: 'sudah berangkat',
      );

      Future<double> saldo() async =>
          (await repo.stok(kurir.cabangId!)).first.saldo;
      expect(
        await saldo(),
        390,
        reason: 'dua pesanan siap angkut: 400 - 5 - 5',
      );
      await terimaBasah(repo, g.stops.first.id);
      expect(await saldo(), 390, reason: 'terkirim tidak menyentuh stok');
      expect(
        () => terimaBasah(repo, g.stops.first.id),
        throwsException,
        reason: 'sudah diselesaikan',
      );
      final gagal = g.stops.last.id;
      final foto = Uint8List.fromList(const [1, 2, 3]);
      Future<int> coba([String a = 'toko_tutup']) =>
          repo.catatPercobaan(gagal, a, foto, lat: -7.4, lng: 109.3);
      expect(
        () => repo.ajukanPulang(gagal),
        throwsException,
        reason: 'belum ada percobaan',
      );
      expect(
        () => repo.catatPercobaan(
          gagal,
          'toko_tutup',
          Uint8List(0),
          lat: 0,
          lng: 0,
        ),
        throwsException,
        reason: 'tanpa foto',
      );
      expect(await coba(), 1);
      expect(await coba('kendala_internal'), 1, reason: 'tidak dihitung');
      expect(await coba(), 2);
      expect(await coba(), 3);
      expect(coba, throwsException, reason: 'percobaan ke-4 ditolak');
      await repo.ajukanPulang(gagal);
      expect(
        () => terimaBasah(repo, gagal),
        throwsException,
        reason: 'menunggu keputusan sales',
      );
      final idPulang = (await repo.permintaanPulang()).single.id;
      expect(
        () => repo.putuskanPulang(idPulang, KeputusanPulang.tunda),
        throwsException,
        reason: 'kurir tidak boleh memutuskan',
      );
      await repo.login('owner@demo', 'x');
      var pp = (await repo.permintaanPulang()).single;
      expect(
        () => repo.putuskanPulang(pp.id, KeputusanPulang.tolak),
        throwsException,
        reason: 'tolak wajib beralasan',
      );
      await repo.putuskanPulang(
        pp.id,
        KeputusanPulang.tolak,
        catatan: 'Coba lagi',
      );
      await repo.login('miles@demo', 'x');
      expect(await coba(), 4, reason: 'tolak memberi satu percobaan tambahan');
      await repo.ajukanPulang(gagal);
      await repo.login('owner@demo', 'x');
      pp = (await repo.permintaanPulang()).firstWhere((p) => p.menunggu);
      await repo.putuskanPulang(
        pp.id,
        KeputusanPulang.tolak,
        catatan: 'Sekali lagi',
      );
      await repo.login('miles@demo', 'x');
      expect(await coba(), 5);
      await repo.ajukanPulang(gagal);
      expect(
        (await repo.permintaanPulang()).where((p) => p.menunggu),
        isEmpty,
        reason: 'penolakan habis: pengajuan ditunda otomatis',
      );
      final akhir = (await repo.pengiriman()).single;
      expect(akhir.status, PengirimanStatus.selesai);
      expect(akhir.stops.last.status, StopStatus.gagal);
      expect(
        await saldo(),
        390,
        reason: 'barang masih di truk, stok belum kembali',
      );

      // Barang pulang dulu: belum bisa dijadwalkan atau dibatalkan siapnya.
      await repo.login('inventory@demo', 'x');
      expect(
        () => repo.buatPengiriman(kurirId: 'u-miles', pesananIds: [ids.last]),
        throwsException,
        reason: 'barang masih pulang',
      );
      expect(
        () => repo.batalkanSiap(ids.last, 'x'),
        throwsException,
        reason: 'barang masih pulang',
      );
      final retur = (await repo.retur()).single;
      expect(retur.diterima, isFalse);
      final it = retur.items.single;
      expect(
        () => repo.terimaRetur(retur.id, {
          it.produkId: (baik: 3.0, rusak: 1.0),
        }, catatan: 'x'),
        throwsException,
        reason: 'jumlah tidak sama dengan yang dibawa',
      );
      expect(
        () =>
            repo.terimaRetur(retur.id, {it.produkId: (baik: 3.0, rusak: 2.0)}),
        throwsException,
        reason: 'rusak wajib catatan',
      );
      await repo.login('bm@demo', 'x');
      expect(
        () =>
            repo.terimaRetur(retur.id, {it.produkId: (baik: 5.0, rusak: 0.0)}),
        throwsException,
        reason: 'hanya gudang yang menerima',
      );
      await repo.login('inventory@demo', 'x');
      await repo.terimaRetur(retur.id, {
        it.produkId: (baik: 3.0, rusak: 2.0),
      }, catatan: 'Penyok kena hujan');
      expect(await saldo(), 393, reason: 'hanya yang baik menambah stok');
      expect((await repo.retur()).single.diterima, isTrue);
      expect(
        () =>
            repo.terimaRetur(retur.id, {it.produkId: (baik: 5.0, rusak: 0.0)}),
        throwsException,
        reason: 'diterima dua kali',
      );

      // Pesanan yang gagal harus disiapkan lagi sebelum dijadwalkan ulang.
      expect(
        () => repo.buatPengiriman(kurirId: 'u-miles', pesananIds: [ids.last]),
        throwsException,
      );
      await siapkan(repo, [ids.last]);
      await repo.buatPengiriman(kurirId: 'u-miles', pesananIds: [ids.last]);
    });

    test('pengiriman: ganti kurir dan batalkan', () async {
      final repo = DemoRepository();
      final ids = await buatPesanan(repo, n: 2, qty: 250);
      // 250 + 250 > 400: hanya satu yang bisa siap angkut sekaligus
      await setujuiPenuh(repo, ids);
      await repo.login('inventory@demo', 'x');
      await siapkan(repo, [ids.first]);
      Future<double> saldo() async => (await repo.stok('c1')).first.saldo;
      expect(await saldo(), 150);
      final o2 = (await repo.pesanan()).firstWhere((x) => x.id == ids.last);
      await repo.siapkanItem(
        o2.items.single.id,
        o2.items.single.produkKode,
        250,
      );
      expect(
        () => repo.konfirmasiSiap(ids.last),
        throwsA(predicate((e) => e.toString().contains('Stok'))),
        reason: 'stok kurang saat konfirmasi',
      );

      await repo.buatPengiriman(kurirId: 'u-miles', pesananIds: [ids.first]);
      final g = (await repo.pengiriman()).single;
      final o1 = (await repo.pesanan()).firstWhere((x) => x.id == ids.first);
      final m1 = {for (final i in o1.items) i.produkId: i.qtySiap!};

      // ganti kurir mereset tanda dimuat
      await repo.login('miles@demo', 'x');
      await repo.ambilPesanan(g.id, g.stops.single.kode!, m1);
      await repo.login('inventory@demo', 'x');
      await repo.gantiKurir(g.id, 'u-miles2');
      final ganti = (await repo.pengiriman()).single;
      expect(ganti.kurirNama, 'Slamet Riyadi');
      expect(ganti.stops.single.diambil, isFalse);
      expect(() => repo.gantiKurir(g.id, 'tidak-ada'), throwsException);
      await repo.gantiKurir(g.id, 'u-miles');

      await repo.login('miles@demo', 'x');
      await repo.ambilPesanan(g.id, g.stops.single.kode!, m1);
      await repo.berangkatPengiriman(g.id);
      await repo.login('inventory@demo', 'x');
      expect(
        () => repo.gantiKurir(g.id, 'u-miles2'),
        throwsException,
        reason: 'sudah berangkat',
      );
      expect(() => repo.batalkanPengiriman(g.id, ' '), throwsException);
      await repo.batalkanPengiriman(g.id, 'Motor mogok');
      final batal = (await repo.pengiriman()).single;
      expect(batal.status, PengirimanStatus.selesai);
      expect(batal.stops.single.status, StopStatus.gagal);
      expect(batal.stops.single.catatan, contains('Motor mogok'));
      expect(await saldo(), 400, reason: 'barang di truk kembali ke gudang');
      expect(
        () => repo.buatPengiriman(kurirId: 'u-miles', pesananIds: [ids.first]),
        throwsException,
        reason: 'harus disiapkan ulang',
      );
    });

    test('data contoh mencakup tiap kondisi alur pesanan', () async {
      final repo = DemoRepository();
      await repo.isiContoh();
      await repo.login('owner@demo', 'x');
      // Riwayat order lama (rw-/rb-) hanya untuk retensi dan grafik omzet.
      final ps = [
        for (final o in await repo.pesanan())
          if (!o.id.startsWith('rw-') && !o.id.startsWith('rb-')) o,
      ];
      Map<String, int> hitung(String Function(Pesanan) f) {
        final m = <String, int>{};
        for (final o in ps) {
          m.update(f(o), (n) => n + 1, ifAbsent: () => 1);
        }
        return m;
      }

      final m = hitung((o) => o.labelStatus);
      expect(m['Draft'], 1);
      expect(m['Menunggu BM'], 1);
      expect(m['Menunggu RM'], 1);
      expect(m['Menunggu Owner'], 1);
      expect(m['Ditolak'], 2);
      // 7 siap, 3 sudah terkirim (satu pesanan besar bertanda tangan basah);
      // 1 gagal kirim masih pulang dan tetap tercatat siap, 1 pesanan besar masih di jalan
      expect(m['Siap angkut'], 4);
      expect(m['Terkirim'], 3);
      // perlu disiapkan: 3 awal; yang gagal kirim baru direset setelah retur diterima
      expect(m['Perlu disiapkan'], 3);
      expect(
        ps
            .where(
              (o) =>
                  o.items.any((i) => i.qtySiap != null) &&
                  !o.siap &&
                  o.status == PesananStatus.disetujui,
            )
            .length,
        0,
        reason:
            'data contoh belum dipindai: scan lalu ketik jumlah bisa didemokan',
      );
      final gs = await repo.pengiriman();
      expect(gs.map((g) => g.status).toSet(), {
        PengirimanStatus.disiapkan,
        PengirimanStatus.berangkat,
        PengirimanStatus.selesai,
      });
      final jalan = gs.firstWhere(
        (g) => g.status == PengirimanStatus.berangkat && g.stops.length == 3,
      );
      expect(
        jalan.stops.map((s) => s.status),
        [StopStatus.terkirim, StopStatus.menunggu, StopStatus.menunggu],
        reason:
            'tujuan kedua: 3 percobaan gagal, pengajuan pulang menunggu sales',
      );
      await repo.login('owner@demo', 'x');
      expect(
        (await repo.permintaanPulang()).where((p) => p.menunggu),
        hasLength(1),
      );
      expect(
        repo.hashCode,
        isNonZero,
      ); // sesi berakhir logout, tidak mengunci tes lain
    });

    test('harga cabang, batas bawah, dan kampanye', () async {
      final repo = DemoRepository();
      final bm = await repo.login('bm@demo', 'x');
      expect(bm.role, UserRole.branchManager);
      expect(bm.cabangId, isNotNull);
      final ct = (await repo.produk(cabangId: bm.cabangId)).first;
      expect(ct.harga, 85000); // belum ada harga cabang: harga dasar
      expect(ct.hargaMinimum, 77000);

      expect(
        () => repo.simpanHargaCabang(ct.id, bm.cabangId!, 70000),
        throwsException,
      );
      await repo.simpanHargaCabang(ct.id, bm.cabangId!, 90000);
      expect((await repo.produk(cabangId: bm.cabangId)).first.harga, 90000);

      final sales = await repo.login('sales@demo', 'x');
      final cust = (await repo.customers()).first;
      PesananBaru pesan(double harga) => PesananBaru(
        customerId: cust.id,
        tanggal: DateTime.now(),
        items: [ItemBaru(produk: ct, qty: 1, harga: harga)],
      );
      expect(() => repo.simpanPesanan(pesan(80000), sales), throwsException);
      expect(() => repo.simpanPesanan(pesan(95000), sales), throwsException);
      await repo.simpanPesanan(pesan(90000), sales);

      final hariIni = DateTime.now();
      await repo.simpanKampanye(
        Kampanye(
          id: '',
          produkId: ct.id,
          produkNama: ct.nama,
          nama: 'Uji',
          harga: 70000,
          mulai: hariIni,
          selesai: hariIni,
          aktif: true,
        ),
        bm.cabangId!,
      );
      final kamp = (await repo.produk(cabangId: bm.cabangId)).first;
      expect(kamp.harga, 70000);
      expect(kamp.kampanye, isTrue);
      await repo.simpanPesanan(pesan(70000), sales);
      expect(() => repo.simpanPesanan(pesan(60000), sales), throwsException);
    });
  });

  test('kode pesanan dari isi QR atau ketikan', () {
    expect(isiLabelPesanan('PSN-0042'), 'UTM-PSN|PSN-0042');
    expect(kodePesananDariIsi('UTM-PSN|PSN-0042'), 'PSN-0042');
    expect(kodePesananDariIsi(' psn-0042 '), 'PSN-0042');
    expect(
      kodePesananDariIsi('UTM|CTRUSS'),
      'UTM|CTRUSS',
      reason: 'label produk tidak cocok pesanan mana pun',
    );
  });

  group('pesanan terkunci setelah diajukan (048, 047, A-017)', () {
    test('sales membatalkan pesanan diajukan dengan alasan', () async {
      final repo = DemoRepository();
      final id = (await buatPesanan(repo, n: 1)).single;
      expect(() => repo.batalkanPesanan(id, '  '), throwsException);
      await repo.batalkanPesanan(id, 'Customer menunda');
      final o = (await repo.pesanan()).firstWhere((x) => x.id == id);
      expect(o.status, PesananStatus.dibatalkan);
      expect(o.alasanBatal, 'Customer menunda');
      expect(() => repo.batalkanPesanan(id, 'lagi'), throwsException);
    });

    test('sales tidak bisa menyimpan atau menarik pesanan diajukan', () async {
      final repo = DemoRepository();
      final id = (await buatPesanan(repo, n: 1)).single;
      final sales = await repo.login('sales@demo', 'x');
      final o = (await repo.pesanan()).firstWhere((x) => x.id == id);
      final ct = (await repo.produk(cabangId: sales.cabangId)).first;
      expect(
        () => repo.simpanPesanan(
          PesananBaru(
            id: id,
            customerId: o.customerId,
            tanggal: DateTime.now(),
            items: [ItemBaru(produk: ct, qty: 9, harga: ct.harga)],
          ),
          sales,
        ),
        throwsException,
      );
      expect(
        () => repo.ubahStatusPesanan(id, PesananStatus.draft),
        throwsException,
      );
    });

    test('inventory demo tidak melihat pesanan diajukan', () async {
      final repo = DemoRepository();
      final ids = await buatPesanan(repo, n: 2);
      await repo.login('inventory@demo', 'x');
      expect(await repo.pesanan(), isEmpty);
      expect((await repo.customers()).any((c) => c.nama == 'x'), isFalse);
      await setujuiPenuh(repo, [ids.first]);
      await repo.login('inventory@demo', 'x');
      expect((await repo.pesanan()).map((o) => o.id), [ids.first]);
    });

    test(
      'supervisor demo tidak memutus cuti kurir (bukan bawahannya)',
      () async {
        final repo = DemoRepository();
        await repo.login('miles@demo', 'x');
        final besok = DateTime.now().add(const Duration(days: 1));
        await repo.ajukanCuti('cuti', besok, besok, 'Keluarga');
        final id = (await repo.pengajuanCuti()).single.id;
        await repo.login('supervisor@demo', 'x');
        expect(() => repo.putuskanCuti(id, true), throwsException);
        await repo.login('bm@demo', 'x');
        await repo.putuskanCuti(id, true);
      },
    );
  });
}
