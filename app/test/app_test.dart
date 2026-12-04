import 'dart:ui' show Size;

import 'package:material_ui/material_ui.dart' show NavigationBar, NavigationRail;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:utomo_mobile/main.dart';

Future<void> _app(WidgetTester t, {Size size = const Size(1200, 900)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(const ProviderScope(child: UtomoApp()));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('mulai di halaman login (mode demo)', (t) async {
    await _app(t);
    expect(find.text('Masuk'), findsOneWidget);
    expect(find.textContaining('MODE DEMO'), findsOneWidget);
  });

  testWidgets('validasi form login', (t) async {
    await _app(t);
    await t.tap(find.text('Masuk'));
    await t.pumpAndSettle();
    expect(find.text('Username atau email wajib diisi'), findsOneWidget);
    expect(find.text('Password wajib diisi'), findsOneWidget);
  });

  testWidgets('owner melihat 4 menu; sales hanya 2', (t) async {
    await _app(t);
    await t.tap(find.text('Masuk sebagai owner'));
    await t.pumpAndSettle();
    expect(find.descendant(of: find.byType(NavigationRail), matching: find.text('Analisa')), findsOneWidget);
    expect(find.descendant(of: find.byType(NavigationRail), matching: find.text('Sales')), findsOneWidget);

    // keluar lalu masuk sebagai sales
    await t.tap(find.byTooltip('Akun'));
    await t.pumpAndSettle();
    await t.tap(find.text('Keluar'));
    await t.pumpAndSettle();
    await t.tap(find.text('Masuk sebagai sales'));
    await t.pumpAndSettle();
    expect(find.descendant(of: find.byType(NavigationRail), matching: find.text('Customer')), findsOneWidget);
    expect(find.descendant(of: find.byType(NavigationRail), matching: find.text('Analisa')), findsNothing);
    expect(find.descendant(of: find.byType(NavigationRail), matching: find.text('Sales')), findsNothing);
  });

  testWidgets('layar sempit memakai bottom navigation', (t) async {
    await _app(t, size: const Size(400, 800));
    await t.tap(find.text('Masuk sebagai manajemen'));
    await t.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
  });

  testWidgets('dashboard analisa menampilkan prioritas dan tabel kecamatan', (t) async {
    await _app(t);
    await t.tap(find.text('Masuk sebagai owner'));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('Analisa')));
    await t.pumpAndSettle();
    expect(find.text('Prioritas ekspansi'), findsOneWidget);
    expect(find.text('Omzet per kecamatan'), findsOneWidget);
  });

  testWidgets('daftar customer + form validasi nama wajib', (t) async {
    await _app(t);
    await t.tap(find.text('Masuk sebagai admin'));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('Customer')));
    await t.pumpAndSettle();
    expect(find.textContaining('[DUMMY]'), findsWidgets);
    await t.tap(find.text('Customer').last); // FAB "+ Customer"
    await t.pumpAndSettle();
    expect(find.text('Customer baru'), findsOneWidget);
    await t.tap(find.text('Simpan'));
    await t.pumpAndSettle();
    expect(find.text('Nama wajib diisi'), findsOneWidget);
  });
}
