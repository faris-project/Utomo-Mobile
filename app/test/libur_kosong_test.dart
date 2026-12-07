import 'package:flutter_test/flutter_test.dart';
import 'package:utomo_mobile/models/cuti.dart';
import 'package:utomo_mobile/ui/karyawan_page.dart';

void main() {
  final l2027 = [LiburNasional(DateTime(2027, 1, 1), 'Tahun Baru')];
  test('November sampai Desember mengingatkan tahun depan', () {
    expect(tahunLiburKosong(const [], DateTime(2026, 11, 1)), 2027);
    expect(tahunLiburKosong(l2027, DateTime(2026, 12, 7)), isNull);
  });
  test('sepanjang tahun, tahun berjalan yang kosong diingatkan', () {
    expect(tahunLiburKosong(l2027, DateTime(2027, 3, 1)), isNull);
    expect(tahunLiburKosong(l2027, DateTime(2028, 2, 1)), 2028);
    expect(tahunLiburKosong(const [], DateTime(2026, 10, 31)), 2026);
  });
}
