import 'models.dart';

/// Pesanan diajukan yang belum diputus lebih dari ini dianggap macet.
const hariMacet = 3;

/// Panjang riwayat omzet yang dihitung untuk grafik tren.
const bulanTren = 12;

class OmzetBulan {
  const OmzetBulan(this.bulan, this.omzet);
  final DateTime bulan;
  final double omzet;
}

/// Angka pesanan untuk satu cakupan (tim, cabang, atau semua). Murni dari daftar pesanan,
/// jadi bisa dihitung ulang per supervisor, per cabang, atau per sales dengan fungsi yang sama.
///
/// Omzet diakui saat Terkirim (`terkirimAt`), bukan saat disetujui. Disetujui penuh dihitung
/// sebagai pesanan masuk.
class RingkasanPesanan {
  RingkasanPesanan._({
    required this.omzetBulanIni,
    required this.omzetBulanLaluSepadan,
    required this.terkirimBulanIni,
    required this.disetujuiBulanIni,
    required this.nilaiMasukBulanIni,
    required this.ditolakBulanIni,
    required this.menunggu,
    required this.perluDisiapkan,
    required this.macet,
    required this.menungguBatal,
    required this.siapAngkut,
    required this.tren,
  });

  /// Total pesanan yang terkirim di bulan berjalan.
  final double omzetBulanIni;

  /// Bulan lalu sampai tanggal yang sama dengan hari ini, supaya adil dibanding bulan berjalan.
  final double omzetBulanLaluSepadan;
  final int terkirimBulanIni;

  /// Pesanan yang disetujui penuh di bulan berjalan (pesanan masuk), terkirim atau belum.
  final int disetujuiBulanIni;
  final double nilaiMasukBulanIni;
  final int ditolakBulanIni;

  /// Pesanan Diajukan per tingkat: indeks 0 menunggu BM, 1 menunggu RM, 2 menunggu Owner.
  final List<int> menunggu;

  /// Disetujui penuh tapi inventory belum konfirmasi siap angkut.
  final List<Pesanan> perluDisiapkan;

  /// Diajukan lebih dari [hariMacet] hari, yang tertua dulu.
  final List<Pesanan> macet;

  /// Pesanan disetujui yang pembatalannya menunggu keputusan.
  final List<Pesanan> menungguBatal;

  /// Siap angkut dan belum terkirim (sudah disiapkan inventory, belum sampai ke customer).
  final int siapAngkut;

  /// Omzet terkirim [bulanTren] bulan terakhir, bulan berjalan paling akhir.
  final List<OmzetBulan> tren;

  int get totalMenunggu => menunggu.fold(0, (a, b) => a + b);

  /// Null bila periode pembanding kosong (tidak ada dasar persen).
  double? get perubahanPersen => omzetBulanLaluSepadan == 0
      ? null
      : (omzetBulanIni - omzetBulanLaluSepadan) / omzetBulanLaluSepadan * 100;

  /// Porsi disetujui dari yang sudah diputuskan bulan ini; null bila belum ada keputusan.
  double? get persenDisetujui {
    final putus = disetujuiBulanIni + ditolakBulanIni;
    return putus == 0 ? null : disetujuiBulanIni / putus * 100;
  }

  factory RingkasanPesanan.hitung(Iterable<Pesanan> list, DateTime now) {
    bool bulan(DateTime t, int offset) {
      final b = DateTime(now.year, now.month + offset);
      return t.year == b.year && t.month == b.month;
    }

    var ini = 0.0, lalu = 0.0, masuk = 0.0;
    var kirim = 0, setuju = 0, tolak = 0;
    final menunggu = [0, 0, 0];
    final siapkan = <Pesanan>[];
    final macet = <Pesanan>[];
    final batal = <Pesanan>[];
    var siapAngkut = 0;
    final perBulan = {
      for (var i = 0; i < bulanTren; i++) i: 0.0,
    }; // i = berapa bulan lalu
    for (final p in list) {
      switch (p.status) {
        case PesananStatus.disetujui:
          if (bulan(p.tanggal, 0)) {
            setuju++;
            masuk += p.total;
          }
          if (p.pembatalan != null) batal.add(p);
          final t = p.terkirimAt;
          if (t == null) {
            if (p.siap) {
              siapAngkut++;
            } else {
              siapkan.add(p);
            }
            break;
          }
          for (var i = 0; i < bulanTren; i++) {
            if (bulan(t, -i)) perBulan[i] = perBulan[i]! + p.total;
          }
          if (bulan(t, 0)) {
            ini += p.total;
            kirim++;
          }
          if (bulan(t, -1) && t.day <= now.day) lalu += p.total;
        case PesananStatus.ditolak:
          if (bulan(p.tanggal, 0)) tolak++;
        case PesananStatus.diajukan:
          menunggu[p.tahapSetuju.clamp(0, 2)]++;
          if (now.difference(p.tanggal).inDays > hariMacet) macet.add(p);
        case PesananStatus.draft || PesananStatus.dibatalkan:
          break;
      }
    }
    macet.sort((a, b) => a.tanggal.compareTo(b.tanggal));
    siapkan.sort((a, b) => a.tanggal.compareTo(b.tanggal));
    batal.sort((a, b) => a.pembatalan!.waktu.compareTo(b.pembatalan!.waktu));
    return RingkasanPesanan._(
      omzetBulanIni: ini,
      omzetBulanLaluSepadan: lalu,
      terkirimBulanIni: kirim,
      disetujuiBulanIni: setuju,
      nilaiMasukBulanIni: masuk,
      ditolakBulanIni: tolak,
      menunggu: menunggu,
      perluDisiapkan: siapkan,
      macet: macet,
      menungguBatal: batal,
      siapAngkut: siapAngkut,
      tren: [
        for (var i = bulanTren - 1; i >= 0; i--)
          OmzetBulan(DateTime(now.year, now.month - i), perBulan[i]!),
      ],
    );
  }
}

/// Pesanan dikelompokkan menurut [kunci]; pesanan tanpa kunci masuk ke [lainnya].
Map<String, List<Pesanan>> kelompokkan(
  Iterable<Pesanan> list,
  String? Function(Pesanan) kunci, {
  String lainnya = '',
}) {
  final out = <String, List<Pesanan>>{};
  for (final p in list) {
    (out[kunci(p) ?? lainnya] ??= []).add(p);
  }
  return out;
}
