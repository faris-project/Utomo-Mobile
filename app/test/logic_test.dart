import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:utomo_mobile/data/demo_repository.dart';
import 'package:utomo_mobile/data/supabase_repository.dart';
import 'package:utomo_mobile/models/models.dart';
import 'package:utomo_mobile/providers.dart';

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
      expect(UserRole.supervisor.bisaMenyetujui, isTrue);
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

    test('pengiriman: susun, berangkat, terkirim mengeluarkan stok, gagal wajib alasan', () async {
      final repo = DemoRepository();
      final sales = await repo.login('sales@demo', 'x');
      final ct = (await repo.produk(cabangId: sales.cabangId)).first;
      final cust = (await repo.customers()).take(2).toList();
      for (final c in cust) {
        await repo.simpanPesanan(
          PesananBaru(
            customerId: c.id,
            tanggal: DateTime.now(),
            ajukan: true,
            items: [ItemBaru(produk: ct, qty: 5, harga: ct.harga)],
          ),
          sales,
        );
      }
      await repo.login('supervisor@demo', 'x');
      final ids = [for (final o in await repo.pesanan()) o.id];
      expect(ids.length, 2);
      for (final id in ids) {
        await repo.ubahStatusPesanan(id, PesananStatus.disetujui);
      }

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
      expect(
        () => repo.selesaikanStop(g.stops.first.id, terkirim: true),
        throwsException,
        reason: 'gudang bukan kurirnya',
      );

      final kode1 = g.stops.first.kode!;
      final kode2 = g.stops.last.kode!;
      expect(kode1, matches(RegExp(r'^PSN-\d{4}$')));
      expect(kode1, isNot(kode2));
      expect(
        () => repo.ambilPesanan(g.id, kode1),
        throwsException,
        reason: 'gudang bukan kurirnya',
      );

      final kurir = await repo.login('miles@demo', 'x');
      expect(kurir.role, UserRole.miles);
      expect((await repo.pengiriman()).length, 1);
      expect(
        () => repo.selesaikanStop(g.stops.first.id, terkirim: true),
        throwsException,
        reason: 'belum berangkat',
      );
      expect(
        () => repo.berangkatPengiriman(g.id),
        throwsException,
        reason: 'belum ada yang diambil',
      );
      expect(
        () => repo.ambilPesanan(g.id, 'PSN-9999'),
        throwsException,
        reason: 'kode asing',
      );
      await repo.ambilPesanan(g.id, ' ${kode1.toLowerCase()} ');
      expect(
        () => repo.ambilPesanan(g.id, kode1),
        throwsException,
        reason: 'sudah diambil',
      );
      expect(
        () => repo.berangkatPengiriman(g.id),
        throwsException,
        reason: 'baru sebagian diambil',
      );
      await repo.ambilPesanan(
        g.id,
        kodePesananDariIsi(isiLabelPesanan(kode2)),
      ); // isi QR, seperti jalur UI
      expect(
        (await repo.pengiriman()).single.stops.every((s) => s.diambil),
        isTrue,
      );
      await repo.berangkatPengiriman(g.id);
      expect(
        () => repo.ambilPesanan(g.id, kode1),
        throwsException,
        reason: 'sudah berangkat',
      );

      Future<double> tersedia() async =>
          (await repo.stok(kurir.cabangId!)).first.saldo;
      expect(await tersedia(), 100);
      await repo.selesaikanStop(g.stops.first.id, terkirim: true);
      expect(await tersedia(), 95);
      expect(
        () => repo.selesaikanStop(g.stops.first.id, terkirim: true),
        throwsException,
        reason: 'sudah diselesaikan',
      );
      expect(
        () => repo.selesaikanStop(g.stops.last.id, terkirim: false),
        throwsException,
        reason: 'gagal tanpa alasan',
      );
      await repo.selesaikanStop(
        g.stops.last.id,
        terkirim: false,
        catatan: 'Toko tutup',
      );
      final akhir = (await repo.pengiriman()).single;
      expect(akhir.status, PengirimanStatus.selesai);
      expect(akhir.stops.last.status, StopStatus.gagal);
      expect(await tersedia(), 95, reason: 'gagal tidak mengubah stok');

      // Pesanan yang gagal boleh dijadwalkan lagi.
      await repo.login('inventory@demo', 'x');
      await repo.buatPengiriman(kurirId: 'u-miles', pesananIds: [ids.last]);
    });

    test(
      'pengiriman: stok kurang menahan berangkat, ganti kurir, batalkan',
      () async {
        final repo = DemoRepository();
        final sales = await repo.login('sales@demo', 'x');
        final ct = (await repo.produk(cabangId: sales.cabangId)).first;
        final cust = (await repo.customers()).take(2).toList();
        for (final c in cust) {
          await repo.simpanPesanan(
            PesananBaru(
              customerId: c.id,
              tanggal: DateTime.now(),
              ajukan: true,
              items: [ItemBaru(produk: ct, qty: 60, harga: ct.harga)],
            ),
            sales,
          );
        }
        await repo.login('supervisor@demo', 'x');
        final ids = [for (final o in await repo.pesanan()) o.id];
        for (final id in ids) {
          await repo.ubahStatusPesanan(id, PesananStatus.disetujui);
        }
        await repo.login('inventory@demo', 'x');
        await repo.buatPengiriman(kurirId: 'u-miles', pesananIds: [ids.first]);
        await repo.buatPengiriman(kurirId: 'u-miles', pesananIds: [ids.last]);
        final gs = await repo.pengiriman();
        final g1 = gs.first;
        final g2 = gs.last;

        // ganti kurir mereset tanda diambil
        await repo.login('miles@demo', 'x');
        await repo.ambilPesanan(g1.id, g1.stops.single.kode!);
        await repo.login('inventory@demo', 'x');
        await repo.gantiKurir(g1.id, 'u-miles2');
        final ganti = (await repo.pengiriman()).firstWhere(
          (g) => g.id == g1.id,
        );
        expect(ganti.kurirNama, 'Kurir 2');
        expect(ganti.stops.single.diambil, isFalse);
        expect(() => repo.gantiKurir(g1.id, 'tidak-ada'), throwsException);
        await repo.gantiKurir(g1.id, 'u-miles');

        // 60 + 60 > 100: pengiriman kedua tertahan selama yang pertama di jalan
        await repo.login('miles@demo', 'x');
        await repo.ambilPesanan(g1.id, g1.stops.single.kode!);
        await repo.ambilPesanan(g2.id, g2.stops.single.kode!);
        await repo.berangkatPengiriman(g1.id);
        expect(
          () => repo.berangkatPengiriman(g2.id),
          throwsA(predicate((e) => e.toString().contains('Stok'))),
        );
        await repo.login('inventory@demo', 'x');
        expect(
          () => repo.gantiKurir(g1.id, 'u-miles2'),
          throwsException,
          reason: 'sudah berangkat',
        );
        expect(() => repo.batalkanPengiriman(g2.id, ' '), throwsException);
        await repo.batalkanPengiriman(g2.id, 'Customer batal');
        final batal = (await repo.pengiriman()).firstWhere(
          (g) => g.id == g2.id,
        );
        expect(batal.status, PengirimanStatus.selesai);
        expect(batal.stops.single.status, StopStatus.gagal);
        expect(batal.stops.single.catatan, contains('Customer batal'));
        // pesanan yang dibatalkan boleh dijadwalkan lagi
        await repo.buatPengiriman(
          kurirId: 'u-miles',
          pesananIds: [g2.stops.single.pesananId],
        );
      },
    );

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
}
