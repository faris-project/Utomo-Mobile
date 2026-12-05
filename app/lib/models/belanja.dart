import 'models.dart';

/// Sebuah customer dianggap terlambat bila sudah lewat dari jeda order biasanya sebanyak ini kali.
const faktorTerlambat = 1.5;

enum StatusRetensi {
  terlambat('Terlambat order'),
  jatuhTempo('Jatuh tempo'),
  aman('Sesuai kebiasaan'),
  belumCukup('Belum cukup riwayat'),
  tanpaRiwayat('Belum pernah order');

  const StatusRetensi(this.label);
  final String label;

  /// Perlu ditindaklanjuti sales: sudah lewat atau mendekati jeda biasanya.
  bool get perluDihubungi => this == terlambat || this == jatuhTempo;
}

/// Satu produk dalam daftar belanja seorang customer.
class ProdukBelanja {
  const ProdukBelanja({
    required this.produkId,
    required this.nama,
    required this.satuan,
    required this.jumlahOrder,
    required this.totalQty,
    required this.terakhir,
    required this.hariSejak,
    this.jeda,
  });
  final String produkId;
  final String nama;
  final String satuan;

  /// Berapa order yang memuat produk ini.
  final int jumlahOrder;
  final double totalQty;
  final DateTime terakhir;
  final int hariSejak;

  /// Jeda rata-rata antar pembelian produk ini dalam hari; null bila baru dibeli sekali.
  final int? jeda;

  double get rataQty => totalQty / jumlahOrder;

  /// Produk ini sudah lebih lama tidak dibeli daripada kebiasaannya sendiri.
  bool get lewatKebiasaan => jeda != null && hariSejak > jeda!;
}

/// Riwayat belanja dan perkiraan order berikutnya satu customer. Dihitung dari pesanan yang
/// disetujui penuh dan tidak dibatalkan; tanggal belinya tanggal terkirim bila ada, bila belum
/// (data lama) tanggal pesanan.
class BelanjaCustomer {
  const BelanjaCustomer({
    required this.customerId,
    required this.status,
    this.jumlahOrder = 0,
    this.terakhir,
    this.hariSejak,
    this.jeda,
    this.perkiraan,
    this.rataNilai = 0,
    this.salesId,
    this.salesNama,
    this.produk = const [],
  });

  factory BelanjaCustomer.kosong(String customerId) => BelanjaCustomer(
    customerId: customerId,
    status: StatusRetensi.tanpaRiwayat,
  );

  final String customerId;
  final StatusRetensi status;
  final int jumlahOrder;
  final DateTime? terakhir;
  final int? hariSejak;

  /// Jeda rata-rata antar order dalam hari; null bila order kurang dari dua.
  final int? jeda;
  final DateTime? perkiraan;
  final double rataNilai;
  final String? salesId;
  final String? salesNama;
  final List<ProdukBelanja> produk;

  /// Hari melewati jeda biasanya; nol atau negatif berarti belum lewat.
  int? get lewatHari =>
      jeda == null || hariSejak == null ? null : hariSejak! - jeda!;

  /// Penjelasan satu kalimat yang bisa dibaca sales tanpa membuka rincian.
  String get ringkas {
    final h = hariSejak;
    return switch (status) {
      StatusRetensi.tanpaRiwayat => 'Belum ada order yang disetujui',
      StatusRetensi.belumCukup =>
        'Baru ${jumlahOrder}x order, terakhir ${_hari(h!)}. Jeda order belum bisa dihitung',
      StatusRetensi.aman =>
        'Biasa order tiap $jeda hari, terakhir ${_hari(h!)}',
      StatusRetensi.jatuhTempo =>
        'Biasa order tiap $jeda hari, sudah ${_hari(h!)} sejak order terakhir',
      StatusRetensi.terlambat =>
        'Biasa order tiap $jeda hari, sudah ${_hari(h!)} sejak order terakhir '
            '(lewat ${lewatHari!} hari)',
    };
  }
}

String _hari(int h) => h <= 0 ? 'hari ini' : '$h hari lalu';

DateTime _tgl(DateTime d) => DateTime(d.year, d.month, d.day);

int _selisihHari(DateTime a, DateTime b) => _tgl(a).difference(_tgl(b)).inDays;

/// Menghitung daftar belanja semua customer yang muncul di [pesanan].
/// Customer tanpa pesanan disetujui tidak ada di hasil; gunakan [BelanjaCustomer.kosong].
Map<String, BelanjaCustomer> hitungBelanja(
  Iterable<Pesanan> pesanan,
  DateTime now,
) {
  final perCustomer = <String, List<(DateTime, Pesanan)>>{};
  for (final p in pesanan) {
    if (p.status != PesananStatus.disetujui) continue;
    (perCustomer[p.customerId] ??= []).add((p.terkirimAt ?? p.tanggal, p));
  }
  final hasil = <String, BelanjaCustomer>{};
  for (final e in perCustomer.entries) {
    final order = e.value..sort((a, b) => a.$1.compareTo(b.$1));
    final tanggal = [for (final o in order) _tgl(o.$1)];
    final terakhir = tanggal.last;
    final hariSejak = _selisihHari(now, terakhir);
    int? jeda;
    if (tanggal.length >= 2) {
      var total = 0;
      for (var i = 1; i < tanggal.length; i++) {
        total += _selisihHari(tanggal[i], tanggal[i - 1]);
      }
      jeda = (total / (tanggal.length - 1)).round().clamp(1, 100000);
    }
    final status = jeda == null
        ? StatusRetensi.belumCukup
        : hariSejak <= jeda
        ? StatusRetensi.aman
        : hariSejak <= jeda * faktorTerlambat
        ? StatusRetensi.jatuhTempo
        : StatusRetensi.terlambat;

    final perProduk = <String, List<(DateTime, PesananItem)>>{};
    for (final o in order) {
      for (final i in o.$2.items) {
        (perProduk[i.produkId] ??= []).add((_tgl(o.$1), i));
      }
    }
    final produk = <ProdukBelanja>[];
    for (final pe in perProduk.entries) {
      final beli = pe.value..sort((a, b) => a.$1.compareTo(b.$1));
      final harinya = {for (final b in beli) b.$1}.toList()..sort();
      int? jedaProduk;
      if (harinya.length >= 2) {
        var total = 0;
        for (var i = 1; i < harinya.length; i++) {
          total += _selisihHari(harinya[i], harinya[i - 1]);
        }
        jedaProduk = (total / (harinya.length - 1)).round().clamp(1, 100000);
      }
      produk.add(
        ProdukBelanja(
          produkId: pe.key,
          nama: beli.last.$2.produkNama,
          satuan: beli.last.$2.satuan,
          jumlahOrder: harinya.length,
          totalQty: beli.fold(0.0, (a, b) => a + b.$2.qty),
          terakhir: harinya.last,
          hariSejak: _selisihHari(now, harinya.last),
          jeda: jedaProduk,
        ),
      );
    }
    produk.sort((a, b) {
      final c = b.jumlahOrder.compareTo(a.jumlahOrder);
      return c != 0 ? c : b.totalQty.compareTo(a.totalQty);
    });
    hasil[e.key] = BelanjaCustomer(
      customerId: e.key,
      status: status,
      jumlahOrder: order.length,
      terakhir: terakhir,
      hariSejak: hariSejak,
      jeda: jeda,
      perkiraan: jeda == null ? null : terakhir.add(Duration(days: jeda)),
      rataNilai: order.fold(0.0, (a, b) => a + b.$2.total) / order.length,
      salesId: order.last.$2.salesId,
      salesNama: order.last.$2.salesNama,
      produk: produk,
    );
  }
  return hasil;
}

/// Urutan daftar retensi: yang paling terlambat dulu, lalu jatuh tempo, aman, belum cukup riwayat.
int bandingRetensi(BelanjaCustomer a, BelanjaCustomer b) {
  final s = a.status.index.compareTo(b.status.index);
  if (s != 0) return s;
  return (b.lewatHari ?? -1).compareTo(a.lewatHari ?? -1);
}

/// Hitungan per status untuk sekumpulan customer, dan nilai order yang berisiko hilang.
class RingkasanRetensi {
  RingkasanRetensi._(this.jumlah, this.berisiko);
  final Map<StatusRetensi, int> jumlah;

  /// Jumlah rata-rata nilai satu order dari customer yang terlambat. Perkiraan kasar, bukan omzet pasti.
  final double berisiko;

  int get perluDihubungi =>
      (jumlah[StatusRetensi.terlambat] ?? 0) +
      (jumlah[StatusRetensi.jatuhTempo] ?? 0);

  factory RingkasanRetensi.dari(Iterable<BelanjaCustomer> semua) {
    final j = {for (final s in StatusRetensi.values) s: 0};
    var risiko = 0.0;
    for (final b in semua) {
      j[b.status] = j[b.status]! + 1;
      if (b.status == StatusRetensi.terlambat) risiko += b.rataNilai;
    }
    return RingkasanRetensi._(j, risiko);
  }
}
