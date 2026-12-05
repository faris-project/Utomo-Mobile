import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:utomo_mobile/models/ringkasan.dart';
import 'package:utomo_mobile/ui/grafik.dart';

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  Widget bungkus(Widget c, {double lebar = 360}) => MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(width: lebar, child: c),
      ),
    ),
  );

  final tren = [
    for (var i = 0; i < 12; i++) OmzetBulan(DateTime(2026, i + 1), i * 1e6),
  ];

  testWidgets('tren: ketuk satu bulan mengganti angka dan selisihnya', (
    t,
  ) async {
    await t.pumpWidget(bungkus(GrafikTren(tren: tren)));
    expect(find.textContaining('Desember 2026'), findsOneWidget);
    expect(find.text('Rp 11 jt'), findsOneWidget);

    // Batang ke-4 dari 12 adalah April (3 jt), naik dari Maret (2 jt) sebesar 50%.
    final kotak = t.getRect(find.byType(CustomPaint).last);
    await t.tapAt(
      Offset(kotak.left + 44 + (kotak.width - 44) * 3.5 / 12, kotak.center.dy),
    );
    await t.pump();
    expect(find.textContaining('April 2026'), findsOneWidget);
    expect(find.text('Rp 3 jt'), findsOneWidget);
    expect(
      find.textContaining('naik 50% dari bulan sebelumnya'),
      findsOneWidget,
    );
  });

  testWidgets('tren tanpa omzet menyebut penyebabnya', (t) async {
    await t.pumpWidget(
      bungkus(GrafikTren(tren: [for (final o in tren) OmzetBulan(o.bulan, 0)])),
    );
    expect(find.textContaining('Belum ada pesanan terkirim'), findsOneWidget);
  });

  testWidgets('alur: jumlah selalu tertulis dan ketukan memanggil tahapnya', (
    t,
  ) async {
    var dibuka = '';
    await t.pumpWidget(
      bungkus(
        DiagramAlur(
          tahap: [
            TahapAlur(
              label: 'Menunggu',
              jumlah: 4,
              onTap: () => dibuka = 'menunggu',
            ),
            TahapAlur(
              label: 'Siap angkut',
              jumlah: 0,
              onTap: () => dibuka = 'siap',
            ),
          ],
        ),
      ),
    );
    expect(find.text('4'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    await t.tap(find.text('Siap angkut'));
    expect(dibuka, 'siap');
  });
}
