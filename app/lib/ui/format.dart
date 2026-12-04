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

String persen(double? v) =>
    v == null ? '–' : '${NumberFormat('0.#', 'id_ID').format(v)}%';

/// Nominal lengkap untuk pesanan: 1090000 -> "Rp 1.090.000".
String rupiahPenuh(num v) =>
    'Rp ${NumberFormat.decimalPattern('id_ID').format(v)}';

String tanggalPendek(DateTime d) => DateFormat('d MMM y', 'id_ID').format(d);

/// Tautan WhatsApp dari nomor lokal: 0812... atau +62812... menjadi https://wa.me/62812...
Uri linkWhatsapp(String nomor) {
  var n = nomor.replaceAll(RegExp(r'[^0-9]'), '');
  if (n.startsWith('0')) n = '62${n.substring(1)}';
  return Uri.parse('https://wa.me/$n');
}
