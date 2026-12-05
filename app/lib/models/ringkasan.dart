import 'models.dart';

/// Pesanan diajukan yang belum diputus lebih dari ini dianggap macet.
const hariMacet = 3;

class OmzetBulan {
  const OmzetBulan(this.bulan, this.omzet);
  final DateTime bulan;
  final double omzet;
}

/// Angka pesanan untuk satu cakupan (tim, cabang, atau semua). Murni dari daftar pesanan,
/// jadi bisa dihitung ulang per supervisor, per cabang, atau per sales dengan fungsi yang sama.
class RingkasanPesanan {
  RingkasanPesanan._({
    required this.omzetBulanIni,
    required this.omzetBulanLaluSepadan,
    required this.disetujuiBulanIni,
    required this.ditolakBulanIni,
    required this.menunggu,
    required this.perluDisiapkan,
    required this.macet,
    required this.tren,
  });

  /// Disetujui penuh, tanggal pesanan di bulan berjalan.
  final double omzetBulanIni;

  /// Bulan lalu sampai tanggal yang sama dengan hari ini, supaya adil dibanding bulan berjalan.
  final double omzetBulanLaluSepadan;
  final int disetujuiBulanIni;
  final int ditolakBulanIni;

  /// Pesanan Diajukan per tingkat: indeks 0 menunggu BM, 1 menunggu RM, 2 menunggu Owner.
  final List<int> menunggu;

  /// Disetujui penuh tapi inventory belum konfirmasi siap angkut.
  final List<Pesanan> perluDisiapkan;

  /// Diajukan lebih dari [hariMacet] hari, yang tertua dulu.
  final List<Pesanan> macet;

  /// Omzet disetujui enam bulan terakhir, bulan berjalan paling akhir.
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

    var ini = 0.0, lalu = 0.0, setuju = 0, tolak = 0;
    final menunggu = [0, 0, 0];
    final siapkan = <Pesanan>[];
    final macet = <Pesanan>[];
    final perBulan = {
      for (var i = 0; i < 6; i++) i: 0.0,
    }; // i = berapa bulan lalu
    for (final p in list) {
      switch (p.status) {
        case PesananStatus.disetujui:
          for (var i = 0; i < 6; i++) {
            if (bulan(p.tanggal, -i)) perBulan[i] = perBulan[i]! + p.total;
          }
          if (bulan(p.tanggal, 0)) {
            ini += p.total;
            setuju++;
          }
          if (bulan(p.tanggal, -1) && p.tanggal.day <= now.day) lalu += p.total;
          if (!p.siap) siapkan.add(p);
        case PesananStatus.ditolak:
          if (bulan(p.tanggal, 0)) tolak++;
        case PesananStatus.diajukan:
          menunggu[p.tahapSetuju.clamp(0, 2)]++;
          if (now.difference(p.tanggal).inDays > hariMacet) macet.add(p);
        case PesananStatus.draft:
          break;
      }
    }
    macet.sort((a, b) => a.tanggal.compareTo(b.tanggal));
    siapkan.sort((a, b) => a.tanggal.compareTo(b.tanggal));
    return RingkasanPesanan._(
      omzetBulanIni: ini,
      omzetBulanLaluSepadan: lalu,
      disetujuiBulanIni: setuju,
      ditolakBulanIni: tolak,
      menunggu: menunggu,
      perluDisiapkan: siapkan,
      macet: macet,
      tren: [
        for (var i = 5; i >= 0; i--)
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
