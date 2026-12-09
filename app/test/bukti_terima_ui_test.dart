import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:utomo_mobile/data/demo_repository.dart';
import 'package:utomo_mobile/data/lokasi_aman.dart';
import 'package:utomo_mobile/models/models.dart';
import 'package:utomo_mobile/providers.dart';
import 'package:utomo_mobile/ui/bukti_terima.dart';
import 'package:utomo_mobile/ui/gagal_kirim.dart';
import 'package:utomo_mobile/ui/kelola_page.dart';

PengirimanStop _stop(AturanTerima? a) => PengirimanStop(
  id: 's1',
  pesananId: 'p1',
  urutan: 1,
  status: StopStatus.menunggu,
  customerNama: 'TB Makmur',
  total: 1000,
  aturanTerima: a,
);

Future<void> _pasang(WidgetTester t, Widget w, {DemoRepository? repo}) async {
  t.view.physicalSize = const Size(600, 1400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo ?? DemoRepository()),
      ],
      child: MaterialApp(home: Scaffold(body: w)),
    ),
  );
  await t.pumpAndSettle();
}

bool _aktif(WidgetTester t) =>
    t
        .widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Simpan dan tutup'),
        )
        .onPressed !=
    null;

void main() {
  testWidgets('layar: simpan aktif hanya bila nama dan tanda tangan ada', (
    t,
  ) async {
    await _pasang(t, LembarBuktiTerima(stop: _stop(AturanTerima.bebas)));
    expect(find.text('Tanda tangan layar atau basah'), findsOneWidget);
    expect(_aktif(t), isFalse, reason: 'kanvas kosong dan nama kosong');
    await t.enterText(find.byType(TextField), 'Pak Budi');
    await t.pump();
    expect(_aktif(t), isFalse, reason: 'kanvas masih kosong');
    await t.drag(find.byType(KanvasTandaTangan), const Offset(80, 30));
    await t.pump();
    expect(_aktif(t), isTrue);
    await t.enterText(find.byType(TextField), '  ');
    await t.pump();
    expect(_aktif(t), isFalse, reason: 'nama wajib');
    await t.enterText(find.byType(TextField), 'Pak Budi');
    await t.pump();
    await t.tap(find.text('Ulangi'));
    await t.pump();
    expect(_aktif(t), isFalse, reason: 'diulangi jadi kosong');
  });

  testWidgets('basah dan basah_materai: tanpa pilihan layar, wajib foto', (
    t,
  ) async {
    ambilFotoBukti = () async => Uint8List.fromList(const [1, 2, 3]);
    await _pasang(t, LembarBuktiTerima(stop: _stop(AturanTerima.basahMaterai)));
    expect(find.text('Tanda tangan basah di atas materai'), findsOneWidget);
    expect(find.byType(SegmentedButton<MetodeTtd>), findsNothing);
    expect(find.byType(KanvasTandaTangan), findsNothing);
    expect(_aktif(t), isFalse);
    await t.tap(find.text('Foto lembar'));
    await t.pumpAndSettle();
    expect(_aktif(t), isTrue);
  });

  testWidgets('aturan bebas menawarkan dua metode', (t) async {
    await _pasang(t, LembarBuktiTerima(stop: _stop(AturanTerima.bebas)));
    expect(find.byType(SegmentedButton<MetodeTtd>), findsOneWidget);
    await t.tap(find.text('Foto lembar basah'));
    await t.pumpAndSettle();
    expect(find.byType(KanvasTandaTangan), findsNothing);
  });

  testWidgets('aturan belum terkunci: simpan tidak bisa', (t) async {
    await _pasang(t, LembarBuktiTerima(stop: _stop(null)));
    expect(find.textContaining('belum terkunci'), findsOneWidget);
    expect(_aktif(t), isFalse);
  });

  testWidgets('lokasi tak pernah menjawab: simpan tidak menggantung', (
    t,
  ) async {
    lokasiUji = () => Completer<LokasiAman>().future;
    addTearDown(() => lokasiUji = null);
    await _pasang(t, LembarBuktiTerima(stop: _stop(AturanTerima.bebas)));
    await t.enterText(find.byType(TextField), 'Pak Budi');
    await t.drag(find.byType(KanvasTandaTangan), const Offset(80, 30));
    await t.pump();
    await t.tap(find.widgetWithText(FilledButton, 'Simpan dan tutup'));
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await t.pump(const Duration(seconds: 9));
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await t.pump();
    expect(find.text('Menyimpan...'), findsNothing);
  });

  testWidgets('ekspor PNG: kosong null, berisi PNG', (t) async {
    final g = GoresanTtd();
    expect(await g.ekspor(const Size(100, 50)), isNull);
    g
      ..mulai(const Offset(5, 5))
      ..tambah(const Offset(40, 30));
    final png = await t.runAsync(() => g.ekspor(const Size(100, 50)));
    expect(png!.sublist(1, 4), [0x50, 0x4E, 0x47]);
  });

  testWidgets('dialog kebijakan: kode 0..1 tampil sebagai sakelar', (t) async {
    final repo = DemoRepository(banyakCabang: true);
    await repo.login('owner@demo', 'x');
    await _pasang(t, const DialogKebijakan(), repo: repo);
    final sakelar = find.byType(SwitchListTile);
    expect(sakelar, findsWidgets);
    expect(find.textContaining('Tanda tangan penerima boleh'), findsOneWidget);
    await t.tap(find.byType(SwitchListTile).first);
    await t.pumpAndSettle();
    expect((await repo.kebijakan())['ttd_layar_aktif']!.nilai, 0);
  });

  testWidgets('dialog tanda tangan penerima: pengecualian cabang dan bawaan', (
    t,
  ) async {
    final repo = DemoRepository(banyakCabang: true);
    final cabang = (await repo.login('bm@demo', 'x')).cabangId!;
    await _pasang(t, DialogTtdPenerima(cabangId: cabang), repo: repo);
    expect(find.text('Memakai bawaan 1'), findsOneWidget);
    await t.tap(find.byType(SwitchListTile));
    await t.pumpAndSettle();
    expect(await repo.kebijakanCabang(cabang), {'ttd_layar_aktif': 0});
    expect(find.textContaining('Pengecualian cabang'), findsOneWidget);
    await t.tap(find.text('Pakai bawaan'));
    await t.pumpAndSettle();
    expect(await repo.kebijakanCabang(cabang), isEmpty);
  });
}
