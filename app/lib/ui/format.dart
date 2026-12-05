import 'package:intl/intl.dart';

/// Rupiah ringkas: 1.250.000 -> "Rp 1,3 jt", 2,4 miliar -> "Rp 2,4 M".
String rupiah(num v) {
  final a = v.abs();
  final f = NumberFormat.decimalPattern('id_ID');
  String fmt(double x) => NumberFormat('#,##0.#', 'id_ID').format(x);
  if (a >= 1e9) return 'Rp ${fmt(v / 1e9)} M';
  if (a >= 1e6) return 'Rp ${fmt(v / 1e6)} jt';
  if (a >= 1e3) return 'Rp ${fmt(v / 1e3)} rb';
  return 'Rp ${f.format(v)}';
}

/// Penetrasi di atas 100% berarti customer aktif melebihi potensi yang tercatat.
String persenPenetrasi(double? v) =>
    v != null && v > 100 ? '${persen(v)} (melebihi potensi)' : persen(v);

String persen(double? v) =>
    v == null ? '–' : '${NumberFormat('0.#', 'id_ID').format(v)}%';

/// Nominal lengkap untuk pesanan: 1090000 -> "Rp 1.090.000".
String rupiahPenuh(num v) =>
    'Rp ${NumberFormat.decimalPattern('id_ID').format(v)}';

String tanggalPendek(DateTime d) => DateFormat('d MMM y', 'id_ID').format(d);

/// Tautan WhatsApp dari nomor lokal: 0812... atau +62812... menjadi https://wa.me/62812...
Uri linkWhatsapp(String nomor, {String? teks}) {
  var n = nomor.replaceAll(RegExp(r'[^0-9]'), '');
  if (n.startsWith('0')) n = '62${n.substring(1)}';
  final u = Uri.parse('https://wa.me/$n');
  return teks == null ? u : u.replace(queryParameters: {'text': teks});
}

/// Tautan peta ke satu titik; membuka aplikasi peta di ponsel, atau Google Maps di web.
Uri linkPeta(double lat, double lng) =>
    Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng');
