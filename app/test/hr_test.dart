import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart'
    show Scrollable, TextField, TimeOfDay;
import 'package:utomo_mobile/data/demo_repository.dart';
import 'package:utomo_mobile/main.dart';
import 'package:utomo_mobile/models/cuti.dart';
import 'package:utomo_mobile/models/karyawan.dart';
import 'package:utomo_mobile/providers.dart';

Future<void> _masuk(WidgetTester t, String peran, Size size) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(DemoRepository(contoh: true)),
      ],
      child: const UtomoApp(),
    ),
  );
  await t.pumpAndSettle();
  await t.ensureVisible(find.text('Masuk sebagai $peran'));
  await t.tap(find.text('Masuk sebagai $peran'));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));
  mainCuti();

  test(
    'perubahan data HR: karyawan, HR, lalu Owner; data baru berlaku di akhir',
    () async {
      final repo = DemoRepository(contoh: true);
      final sales = await repo.login('sales@demo', 'x');
      await repo.ajukanUbahHr(
        sales.id,
        KolomHr.namaLengkap,
        'Nama Baru',
        'Menikah',
      );
      expect(
        () => repo.ajukanUbahHr(sales.id, KolomHr.namaLengkap, 'Lain', 'x'),
        throwsException,
        reason: 'satu permintaan berjalan per kolom',
      );
      final id = (await repo.permintaanUbahHr()).single.id;
      expect(
        () => repo.putuskanUbahHr(id, true),
        throwsException,
        reason: 'pengaju tidak memutuskan sendiri',
      );
      await repo.login('owner@demo', 'x');
      expect(
        () => repo.putuskanUbahHr(id, true),
        throwsException,
        reason: 'Owner tidak melompati HR',
      );
      await repo.login('hr@demo', 'x');
      expect(
        () => repo.putuskanUbahHr(id, false),
        throwsException,
        reason: 'tolak wajib beralasan',
      );
      await repo.putuskanUbahHr(id, true);
      expect(
        (await repo.karyawan())
            .firstWhere((k) => k.id == sales.id)
            .hr['nama_lengkap'],
        isNull,
        reason: 'belum berlaku sebelum Owner',
      );
      expect(
        () => repo.putuskanUbahHr(id, true),
        throwsException,
        reason: 'HR tidak memutuskan tahap Owner',
      );
      await repo.login('owner@demo', 'x');
      await repo.putuskanUbahHr(id, true);
      final k = (await repo.karyawan()).firstWhere((k) => k.id == sales.id);
      expect(k.hr['nama_lengkap'], 'Nama Baru');
      expect(k.nama, 'Nama Baru');
    },
  );

  test(
    'HR mengisi data kosong sekali; sales tak bisa melihat data karyawan',
    () async {
      final repo = DemoRepository(contoh: true);
      await repo.login('sales@demo', 'x');
      expect(repo.karyawan(), throwsException);
      expect(
        () => repo.isiDataHr('u-miles', {'nomor_id': 'X'}),
        throwsException,
        reason: 'sales tak boleh mengisi data HR',
      );
      await repo.login('hr@demo', 'x');
      await repo.isiDataHr('u-miles', {
        'nomor_id': 'EMP-010',
        'nik_ktp': '3303123456789012',
      });
      expect(
        () => repo.isiDataHr('u-miles', {'nomor_id': 'EMP-011'}),
        throwsException,
        reason: 'sudah terisi',
      );
      expect(
        () => repo.isiDataHr('u-miles2', {'nomor_id': 'EMP-010'}),
        throwsException,
        reason: 'nomor ID unik',
      );
      expect(
        () => repo.isiDataHr('u-miles2', {'nik_ktp': '123'}),
        throwsException,
        reason: 'NIK 16 digit',
      );
    },
  );

  test(
    'HR cabang: hanya cabangnya; jabatan dan cabang lewat HR pusat',
    () async {
      final repo = DemoRepository();
      await repo.login('hrcabang@demo', 'x');
      final lihat = await repo.karyawan();
      expect(lihat.map((k) => k.id), isNot(contains('u-owner')));
      expect(lihat.map((k) => k.id), isNot(contains('u-hr')));
      expect(lihat.map((k) => k.id), contains('u-miles'));
      await repo.isiDataHr('u-miles', {'nomor_id': 'EMP-201'});
      await repo.ajukanUbahHr('u-miles', KolomHr.bank, 'BNI', 'Pindah bank');
      expect(
        (await repo.permintaanUbahHr()).single.status,
        StatusUbahHr.menungguOwner,
      );
      expect(
        () => repo.ajukanUbahHr('u-miles', KolomHr.jabatan, 'sales', 'x'),
        throwsException,
      );
      expect(() => repo.aturAkunAktif('u-hr', false), throwsException);
      expect(() => repo.aturAkunAktif('u-owner', false), throwsException);
      await repo.aturAkunAktif('u-miles', false);

      await repo.login('hr@demo', 'x');
      expect((await repo.karyawan()).map((k) => k.id), contains('u-owner'));
      await repo.aturAkunAktif('u-hr-cabang', false);
    },
  );

  testWidgets('HR hanya punya menu Beranda dan Karyawan', (t) async {
    await _masuk(t, 'HR', const Size(1200, 900));
    expect(find.text('Karyawan'), findsWidgets);
    expect(find.text('Customer'), findsNothing);
    expect(find.text('Pesanan'), findsNothing);
    expect(find.text('Stok'), findsNothing);
    await t.tap(find.text('Karyawan').last);
    await t.pumpAndSettle();
    expect(find.textContaining('Karyawan aktif'), findsOneWidget);
    await t.tap(find.text('Branch Manager (BM)').first);
    await t.pumpAndSettle();
    expect(find.text('EMP-002'), findsOneWidget);
    expect(find.text('Belum diisi'), findsWidgets);
    expect(find.text('Ajukan perubahan'), findsWidgets);
    expect(find.text('Isi'), findsWidgets);
  });

  testWidgets('Sales melengkapi data diri dan mengajukan perubahan data HR', (
    t,
  ) async {
    await _masuk(t, 'Sales', const Size(480, 900));
    await t.tap(find.byTooltip('Akun'));
    await t.pumpAndSettle();
    await t.tap(find.text('Profil saya'));
    await t.pumpAndSettle();
    expect(find.text('Data kepegawaian'), findsOneWidget);
    expect(find.textContaining('persetujuan HR dan Owner'), findsOneWidget);

    await t.ensureVisible(find.text('Ajukan isi').first);
    await t.tap(find.text('Ajukan isi').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Ajukan'));
    await t.pumpAndSettle();
    expect(
      find.text('Isi nomor id karyawan'),
      findsOneWidget,
      reason: 'nilai wajib',
    );
    await t.enterText(
      find.widgetWithText(TextField, 'Nomor ID karyawan'),
      'EMP-050',
    );
    await t.enterText(
      find.widgetWithText(TextField, 'Alasan perubahan'),
      'Belum tercatat',
    );
    await t.tap(find.text('Ajukan'));
    await t.pumpAndSettle();
    expect(find.text('Permintaan dikirim ke HR'), findsOneWidget);
    expect(find.textContaining('Menunggu HR'), findsWidgets);

    await t.scrollUntilVisible(
      find.widgetWithText(TextField, 'Nomor HP'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await t.enterText(find.widgetWithText(TextField, 'Nomor HP'), '081234');
    await t.scrollUntilVisible(
      find.text('Simpan data diri'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await t.tap(find.text('Simpan data diri'));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 5)); // snackbar sebelumnya habis dulu
    await t.pumpAndSettle();
    expect(find.text('Data diri disimpan'), findsOneWidget);
  });

  for (final lebar in [320.0, 768.0]) {
    testWidgets('Profil saya tanpa overflow di ${lebar.toInt()} px', (t) async {
      await _masuk(t, 'Owner', Size(lebar, 800));
      await t.tap(find.byTooltip('Akun'));
      await t.pumpAndSettle();
      await t.tap(find.text('Profil saya'));
      await t.pumpAndSettle();
      expect(find.text('Profil saya'), findsWidgets);
      expect(t.takeException(), isNull);
    });
  }
}

void mainCuti() {
  group('cuti dan rekap', () {
    test('alur ajukan, putuskan, batal, dan sisa', () async {
      final repo = DemoRepository();
      await repo.login('sales@demo', 'x');
      final besok = DateTime.now().add(const Duration(days: 1));
      final lusa = besok.add(const Duration(days: 2));
      final hari = hariKerja(besok, lusa);
      await repo.ajukanCuti('cuti', besok, lusa, 'Keluarga');
      expect((await repo.saldoCuti()).first.sisa, 12 - hari);
      expect(
        () => repo.ajukanCuti('izin', besok, besok, 'x'),
        throwsException,
        reason: 'bertabrakan',
      );
      final id = (await repo.pengajuanCuti()).single.id;
      expect(() => repo.putuskanCuti(id, true), throwsException);
      await repo.login('hr@demo', 'x');
      expect(() => repo.putuskanCuti(id, true), throwsException);
      await repo.login('bm@demo', 'x');
      expect(() => repo.putuskanCuti(id, false), throwsException);
      await repo.putuskanCuti(id, true);
      expect(
        (await repo.rekapKehadiran(DateTime.now())).any((r) => r.cuti > 0),
        isTrue,
      );
      await repo.login('sales@demo', 'x');
      await repo.batalkanCuti(id);
      expect((await repo.saldoCuti()).first.sisa, 12);
      await repo.login('owner@demo', 'x');
      expect(() => repo.ajukanCuti('cuti', besok, besok, 'x'), throwsException);
    });
  });

  testWidgets('Sales mengajukan cuti dari menu akun', (t) async {
    await _masuk(t, 'Sales', const Size(480, 900));
    await t.tap(find.byTooltip('Akun'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cuti dan izin'));
    await t.pumpAndSettle();
    expect(find.textContaining('dari 12 hari'), findsOneWidget);
    await t.tap(find.text('Ajukan'));
    await t.pumpAndSettle();
    await t.tap(find.text('Ajukan').last);
    await t.pumpAndSettle();
    expect(find.text('Isi alasan'), findsOneWidget);
    await t.enterText(
      find.widgetWithText(TextField, 'Alasan'),
      'Urusan keluarga',
    );
    await t.tap(find.text('Ajukan').last);
    await t.pumpAndSettle();
    expect(find.text('Pengajuan dikirim'), findsOneWidget);
    expect(find.text('Menunggu'), findsOneWidget);
  });

  for (final lebar in [320.0, 1200.0]) {
    testWidgets('HR membuka Kehadiran dan Cuti di ${lebar.toInt()} px', (
      t,
    ) async {
      await _masuk(t, 'HR', Size(lebar, 800));
      await t.tap(find.text('Kehadiran').last);
      await t.pumpAndSettle();
      expect(find.text('Salin sebagai CSV'), findsOneWidget);
      await t.tap(find.text('Cuti').last);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }

  test('libur nasional: hanya Owner atau HR pusat yang mengubah', () async {
    final repo = DemoRepository(contoh: true);
    await repo.login('sales@demo', 'x');
    expect(
      () => repo.tambahLibur(DateTime(2026, 12, 31), 'X'),
      throwsException,
    );
    await repo.login('hr@demo', 'x');
    await repo.tambahLibur(DateTime(2026, 12, 31), 'Cuti bersama');
    expect(
      (await repo.liburNasional()).any((l) => l.nama == 'Cuti bersama'),
      isTrue,
    );
    await repo.hapusLibur(DateTime(2026, 12, 31));
    expect(() => repo.hapusLibur(DateTime(2026, 12, 31)), throwsException);
    expect(
      () => repo.tambahLibur(DateTime(2026, 8, 17), 'Ganda'),
      throwsException,
    );
  });

  test('jam masuk cabang: hanya Owner atau HR pusat yang mengubah', () async {
    final repo = DemoRepository(contoh: true);
    await repo.login('sales@demo', 'x');
    expect(
      () => repo.aturJamKerja('c', const TimeOfDay(hour: 9, minute: 0), 10),
      throwsException,
    );
    await repo.login('hr@demo', 'x');
    await repo.aturJamKerja('c', const TimeOfDay(hour: 9, minute: 0), 10);
    final j = (await repo.jamKerja()).first;
    expect((j.jamMasuk.hour, j.toleransi), (9, 10));
    expect(
      () => repo.aturJamKerja('c', const TimeOfDay(hour: 9, minute: 0), 500),
      throwsException,
    );
  });

  test('jenis cuti: jatah per jenis, jatah khusus, dan hak HR', () async {
    final repo = DemoRepository(contoh: true);
    final besok = DateTime.now().add(const Duration(days: 1));
    await repo.login('sales@demo', 'x');
    final saya = await repo.saldoCuti();
    expect(saya.map((s) => s.kode), ['cuti', 'melahirkan', 'menikah', 'duka']);
    expect(
      () => repo.aturJenisCuti('haji', 'Cuti haji', 20, 0, true),
      throwsException,
    );
    expect(
      () => repo.ajukanCuti('liburan', besok, besok, 'x'),
      throwsException,
    );
    final id = (await repo.profilSaya()).id;
    expect(() => repo.aturJatahKaryawan(id, 'menikah', 9), throwsException);

    await repo.login('hr@demo', 'x');
    await repo.aturJenisCuti('haji', 'Cuti haji', 20, 0, true);
    expect((await repo.jenisCuti()).any((j) => j.kode == 'haji'), isTrue);
    await repo.aturJatahKaryawan(id, 'menikah', 9);
    await repo.login('sales@demo', 'x');
    expect(
      (await repo.saldoCuti()).firstWhere((s) => s.kode == 'menikah').jatah,
      9,
    );
    await repo.login('hr@demo', 'x');
    await repo.aturJenisCuti('haji', 'Cuti haji', 20, 0, false);
    await repo.login('sales@demo', 'x');
    expect(
      () => repo.ajukanCuti('haji', besok, besok, 'x'),
      throwsException,
      reason: 'jenis nonaktif',
    );
    final lusa = besok.add(const Duration(days: 2));
    await repo.ajukanCuti('menikah', besok, lusa, 'Menikah');
    expect(
      (await repo.saldoCuti()).firstWhere((s) => s.kode == 'menikah').sisa,
      9 - hariKerja(besok, lusa),
    );
  });

  test(
    'alasan gagal kirim dan status kerja: tabel referensi dan hak mengatur',
    () async {
      final repo = DemoRepository(contoh: true);
      await repo.login('sales@demo', 'x');
      expect(
        (await repo.alasanGagal()).where((a) => !a.dihitung).map((a) => a.kode),
        ['kendala_internal'],
      );
      expect(
        () => repo.aturAlasanGagal('jalan_banjir', 'Jalan banjir', false, true),
        throwsException,
      );
      expect(
        () => repo.aturStatusKerja('honorer', 'Honorer', true),
        throwsException,
      );

      await repo.login('hr@demo', 'x');
      expect(
        () => repo.aturAlasanGagal('jalan_banjir', 'Jalan banjir', false, true),
        throwsException,
        reason: 'alasan gagal kirim hanya Owner',
      );
      await repo.aturStatusKerja('honorer', 'Honorer', true);
      expect(
        (await repo.statusKerja()).any((s) => s.kode == 'honorer'),
        isTrue,
      );
      await repo.aturStatusKerja('honorer', 'Honorer', false);
      expect(
        (await repo.statusKerja()).firstWhere((s) => s.kode == 'honorer').aktif,
        isFalse,
      );

      await repo.login('owner@demo', 'x');
      await repo.aturAlasanGagal('jalan_banjir', 'Jalan banjir', false, true);
      expect(
        (await repo.alasanGagal()).any((a) => a.kode == 'jalan_banjir'),
        isTrue,
      );
      expect(
        () => repo.aturAlasanGagal('Ada Spasi', 'X', true, true),
        throwsException,
      );
    },
  );

  test('keamanan akun: ganti sandi dan riwayat akun', () async {
    final repo = DemoRepository(contoh: true);
    await repo.login('owner@demo', 'x');
    expect(await repo.harusGantiSandi(), isFalse);
    expect(() => repo.gantiSandi('', 'sandi-baru-12345'), throwsException);
    expect(() => repo.gantiSandi('lama', 'pendek'), throwsException);
    expect(
      () => repo.gantiSandi('sama-sama-12345', 'sama-sama-12345'),
      throwsException,
    );
    await repo.gantiSandi('lama', 'sandi-baru-12345');

    final u = (await repo.pengguna()).firstWhere(
      (p) => p.aktif && p.role.kode == 'sales',
    );
    await repo.simpanPengguna(u.salin(aktif: false));
    final log = await repo.logAkun();
    expect(log.first.aksi, 'ubah');
    expect(log.first.ringkas, contains('aktif'));
    await repo.login('sales@demo', 'x');
    expect(await repo.logAkun(), isEmpty, reason: 'sales tak melihat riwayat');
  });
}
