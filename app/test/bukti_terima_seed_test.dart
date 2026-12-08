import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:utomo_mobile/data/demo_repository.dart';
import 'package:utomo_mobile/models/models.dart';
import 'package:utomo_mobile/ui/surat_jalan.dart';

void main() {
  test(
    'data contoh punya bukti terima layar dan basah, PDF bukti layar terbentuk',
    () async {
      await initializeDateFormatting('id_ID');
      final repo = DemoRepository();
      await repo.isiContoh();
      await repo.login('inventory@demo', 'x');
      final stops = [for (final g in await repo.pengiriman()) ...g.stops]
          .where((s) => s.bukti != null)
          .toList();
      final layar = stops.where((s) => s.bukti!.metode == MetodeTtd.layar);
      final basah = stops.where((s) => s.bukti!.metode == MetodeTtd.basah);
      expect(layar, isNotEmpty);
      expect(basah, isNotEmpty);
      expect(basah.first.aturanTerima!.materai, isTrue);

      final b = layar.first.bukti!;
      final png = await repo.unduhBukti(b.ttdPath!);
      expect(png, isNotNull);
      final o = (await repo.pesanan()).firstWhere(
        (x) => x.id == layar.first.pesananId,
      );
      final pdf = await suratJalanPdf(
        pesanan: o,
        cabangNama: 'Cabang',
        tandaTangan: png,
        namaPenerima: b.namaPenerima,
        waktuTtd: b.waktu,
      );
      expect(pdf.length, greaterThan(1000));
    },
  );
}
