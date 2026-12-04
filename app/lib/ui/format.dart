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

String persen(double? v) => v == null ? '–' : '${NumberFormat('0.#', 'id_ID').format(v)}%';
