import 'package:flutter_test/flutter_test.dart';
import 'package:utomo_mobile/models/belanja.dart';
import 'package:utomo_mobile/models/models.dart';

Pesanan _p(
  String id,
  DateTime tgl, {
  String customer = 'c1',
  PesananStatus status = PesananStatus.disetujui,
  DateTime? terkirim,
  List<(String, double)> item = const [('genteng', 100)],
  double total = 1000,
}) => Pesanan(
  id: id,
  customerId: customer,
  customerNama: 'Toko $customer',
  salesId: 's1',
  tanggal: tgl,
  status: status,
  total: total,
  terkirimAt: terkirim,
  items: [
    for (final (nama, qty) in item)
      PesananItem(
        produkId: nama,
        produkNama: nama,
        satuan: 'pcs',
        qty: qty,
        harga: 10,
      ),
  ],
);

void main() {
  final now = DateTime(2026, 12, 31);

  test('order tiap 10 hari, terakhir 25 hari lalu: terlambat', () {
    final h = hitungBelanja([
      _p('a', DateTime(2026, 11, 1)),
      _p('b', DateTime(2026, 11, 11)),
      _p('c', DateTime(2026, 11, 21)),
      _p('d', DateTime(2026, 12, 6)),
    ], now)['c1']!;
    expect(h.jeda, 12, reason: '(10 + 10 + 15) / 3 dibulatkan');
    expect(h.hariSejak, 25);
    expect(h.status, StatusRetensi.terlambat);
    expect(h.lewatHari, 13);
    expect(h.perkiraan, DateTime(2026, 12, 18));
    expect(h.ringkas, contains('lewat 13 hari'));
  });

  test('batas status: sampai jeda aman, sampai 1,5x jatuh tempo, lebihnya terlambat', () {
    BelanjaCustomer di(int hariSejak) => hitungBelanja([
      _p('a', now.subtract(Duration(days: hariSejak + 10))),
      _p('b', now.subtract(Duration(days: hariSejak))),
    ], now)['c1']!;
    expect(di(10).status, StatusRetensi.aman);
    expect(di(11).status, StatusRetensi.jatuhTempo);
    expect(di(15).status, StatusRetensi.jatuhTempo);
    expect(di(16).status, StatusRetensi.terlambat);
  });

  test('satu order: belum cukup riwayat; tanpa order tidak ada di hasil', () {
    final m = hitungBelanja([_p('a', DateTime(2026, 12, 1))], now);
    expect(m['c1']!.status, StatusRetensi.belumCukup);
    expect(m['c1']!.jeda, isNull);
    expect(m['c1']!.perkiraan, isNull);
    expect(m['c2'], isNull);
    expect(BelanjaCustomer.kosong('c2').status, StatusRetensi.tanpaRiwayat);
  });

  test('hanya pesanan disetujui yang dihitung; tanggal beli memakai terkirim bila ada', () {
    final m = hitungBelanja([
      _p('a', DateTime(2026, 12, 1), status: PesananStatus.dibatalkan),
      _p('b', DateTime(2026, 12, 2), status: PesananStatus.diajukan),
      _p('c', DateTime(2026, 12, 3), status: PesananStatus.ditolak),
      _p('d', DateTime(2026, 12, 4), terkirim: DateTime(2026, 12, 9)),
    ], now);
    expect(m['c1']!.jumlahOrder, 1);
    expect(m['c1']!.terakhir, DateTime(2026, 12, 9));
  });

  test('daftar belanja per produk: sering dibeli dulu, rata-rata jumlah, lewat kebiasaan', () {
    final h = hitungBelanja([
      _p('a', DateTime(2026, 10, 1), item: [('genteng', 100), ('paku', 5)]),
      _p('b', DateTime(2026, 11, 1), item: [('genteng', 200)]),
      _p('c', DateTime(2026, 12, 1), item: [('genteng', 150)]),
    ], now)['c1']!;
    expect(h.produk.map((e) => e.nama), ['genteng', 'paku']);
    final g = h.produk.first;
    expect(g.jumlahOrder, 3);
    expect(g.rataQty, 150);
    expect(g.jeda, 31, reason: '(31 + 30) / 2 = 30,5 dibulatkan ke atas');
    expect(g.hariSejak, 30);
    expect(g.lewatKebiasaan, isFalse, reason: '30 hari belum melewati jeda 31');
    final paku = h.produk.last;
    expect(paku.jeda, isNull, reason: 'baru sekali dibeli');
    expect(paku.lewatKebiasaan, isFalse);
  });

  test('ringkasan retensi menghitung status dan nilai yang berisiko', () {
    BelanjaCustomer b(String id, StatusRetensi s, double nilai) =>
        BelanjaCustomer(customerId: id, status: s, rataNilai: nilai);
    final r = RingkasanRetensi.dari([
      b('1', StatusRetensi.terlambat, 500),
      b('2', StatusRetensi.terlambat, 300),
      b('3', StatusRetensi.jatuhTempo, 900),
      b('4', StatusRetensi.aman, 100),
    ]);
    expect(r.jumlah[StatusRetensi.terlambat], 2);
    expect(r.perluDihubungi, 3);
    expect(r.berisiko, 800, reason: 'hanya yang terlambat');
  });

  test('urutan: terlambat paling lama dulu', () {
    BelanjaCustomer b(String id, StatusRetensi s, int? lewat) =>
        BelanjaCustomer(
          customerId: id,
          status: s,
          jeda: 10,
          hariSejak: lewat == null ? null : 10 + lewat,
        );
    final urut = [
      b('aman', StatusRetensi.aman, 0),
      b('tl5', StatusRetensi.terlambat, 5),
      b('tl20', StatusRetensi.terlambat, 20),
      b('jt', StatusRetensi.jatuhTempo, 2),
    ]..sort(bandingRetensi);
    expect(urut.map((e) => e.customerId), ['tl20', 'tl5', 'jt', 'aman']);
  });
}
