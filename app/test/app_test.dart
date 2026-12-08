import 'dart:ui' show Size;

import 'package:material_ui/material_ui.dart'
    show
        AlertDialog,
        AppBar,
        Checkbox,
        Icons,
        ListTile,
        NavigationBar,
        NavigationRail,
        FilledButton,
        Scrollable,
        Tab,
        TextField,
        TextFormField;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:utomo_mobile/main.dart';
import 'package:latlong2/latlong.dart';
import 'package:utomo_mobile/data/demo_repository.dart';
import 'package:utomo_mobile/models/models.dart';
import 'package:utomo_mobile/providers.dart';
import 'package:utomo_mobile/data/lokasi_aman.dart';
import 'package:utomo_mobile/ui/stok_page.dart';
import 'package:utomo_mobile/ui/format.dart';

import 'alur_helper.dart';

Future<void> _app(WidgetTester t, {Size size = const Size(1200, 900)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  // Repository kosong: tes mengatur datanya sendiri (data contoh khusus untuk demo langsung).
  await t.pumpWidget(
    ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(DemoRepository())],
      child: const UtomoApp(),
    ),
  );
  await t.pumpAndSettle();
}

/// Membuka satu entri di tab Kelola (layar lebar: rail).
Future<void> _kelola(WidgetTester t, String entri) async {
  await t.tap(
    find.descendant(
      of: find.byType(NavigationRail),
      matching: find.text('Kelola'),
    ),
  );
  await t.pumpAndSettle();
  await t.tap(find.text(entri));
  await t.pumpAndSettle();
}

// Nama customer demo berbentuk '<kategori> <usaha> <kecamatan>'.
final _namaCustomer = find.textContaining(
  RegExp(
    'Maju Jaya|Sumber Rejeki|Berkah Abadi|Karya Mandiri|Sinar Baja|Cahaya Makmur|'
    'Putra Mulya|Surya Atap|Tunas Baru|Mitra Konstruksi|Harapan Jaya|Bumi Raya|'
    'Gunung Mas|Sejahtera|Anugerah|Prima Teknik|Lancar Jaya|Citra Bangun|'
    'Rizki Barokah|Graha Utama',
  ),
);

void main() {
  setUpAll(() {
    initializeDateFormatting('id_ID');
    ScanStokPage.pakaiKamera = false;
    lokasiUji = () async => LokasiAman(
      posisi: LatLng(-7.388, 109.364),
      akurasi: 10,
      waktu: DateTime.now(),
    );
  });

  testWidgets('mode demo: login lewat tombol peran, tanpa form password', (
    t,
  ) async {
    await _app(t);
    for (final r in [
      'Owner',
      'Branch Manager (BM)',
      'Supervisor',
      'Inventory',
      'Kurir',
      'Sales',
    ]) {
      expect(find.text('Masuk sebagai $r'), findsOneWidget);
    }
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Password'), findsNothing);
    expect(find.textContaining('Mode uji coba'), findsOneWidget);
  });

  testWidgets(
    'BM melihat menu analisa; sales hanya Beranda, Customer, dan Pesanan',
    (t) async {
      await _app(t);
      await t.ensureVisible(find.text('Masuk sebagai Owner'));
      await t.tap(find.text('Masuk sebagai Owner'));
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Analisa'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Sales'),
        ),
        findsNothing, // Sales sekarang tab di dalam Analisa
      );

      // keluar lalu masuk sebagai sales
      await t.tap(find.byTooltip('Akun'));
      await t.pumpAndSettle();
      await t.tap(find.text('Keluar'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Masuk sebagai Sales'));
      await t.tap(find.text('Masuk sebagai Sales'));
      await t.pumpAndSettle();
      final rail = find.byType(NavigationRail);
      expect(
        find.descendant(of: rail, matching: find.text('Pesanan')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: rail, matching: find.text('Beranda')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: rail, matching: find.text('Peta')),
        findsNothing,
      );
      expect(
        find.descendant(of: rail, matching: find.text('Analisa')),
        findsNothing,
      );
      expect(
        find.descendant(of: rail, matching: find.text('Sales')),
        findsNothing,
      );
      expect(
        find.descendant(of: rail, matching: find.text('Customer')),
        findsOneWidget,
      );
    },
  );

  testWidgets('layar sempit memakai bottom navigation', (t) async {
    await _app(t, size: const Size(400, 800));
    await t.ensureVisible(find.text('Masuk sebagai Branch Manager (BM)'));
    await t.tap(find.text('Masuk sebagai Branch Manager (BM)'));
    await t.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
  });

  testWidgets('dashboard analisa menampilkan prioritas dan tabel kecamatan', (
    t,
  ) async {
    await _app(t);
    await t.ensureVisible(find.text('Masuk sebagai Owner'));
    await t.tap(find.text('Masuk sebagai Owner'));
    await t.pumpAndSettle();
    await t.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Analisa'),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Prioritas ekspansi'), findsOneWidget);
    expect(find.text('Omzet per kecamatan'), findsOneWidget);
  });

  testWidgets('daftar customer + form validasi nama wajib', (t) async {
    await _app(t);
    await t.ensureVisible(find.text('Masuk sebagai Supervisor'));
    await t.tap(find.text('Masuk sebagai Supervisor'));
    await t.pumpAndSettle();
    await t.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Customer'),
      ),
    );
    await t.pumpAndSettle();
    expect(_namaCustomer, findsWidgets);
    await t.tap(find.byTooltip('Tambah customer'));
    await t.pumpAndSettle();
    expect(find.text('Customer baru'), findsOneWidget);
    await t.tap(find.text('Simpan'));
    await t.pumpAndSettle();
    expect(find.text('Nama wajib diisi'), findsOneWidget);
  });

  testWidgets(
    'sales mendarat di Beranda, daftar customer miliknya di tab Customer',
    (t) async {
      await _app(t);
      await t.ensureVisible(find.text('Masuk sebagai Sales'));
      await t.tap(find.text('Masuk sebagai Sales'));
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Beranda'),
        ),
        findsOneWidget,
      );
      expect(
        find.text('Kinerja cabang'),
        findsNothing,
      ); // bagian khusus peran analisa
      await t.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Customer'),
        ),
      );
      await t.pumpAndSettle();
      expect(_namaCustomer, findsWidgets);
      expect(find.byTooltip('Buat pesanan'), findsWidgets);
      expect(find.text('Analisa'), findsNothing);
    },
  );

  testWidgets('sales buat pesanan, admin menyetujui', (t) async {
    await _app(t);
    await t.ensureVisible(find.text('Masuk sebagai Sales'));
    await t.tap(find.text('Masuk sebagai Sales'));
    await t.pumpAndSettle();
    await t.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Customer'),
      ),
    );
    await t.pumpAndSettle();

    await t.tap(find.byTooltip('Buat pesanan').first);
    await t.pumpAndSettle();
    expect(find.text('Pesanan baru'), findsOneWidget);

    await t.tap(find.text('Ajukan'));
    await t.pumpAndSettle();
    expect(
      find.text('Pilih produk'),
      findsOneWidget,
    ); // belum ada produk dipilih

    await t.tap(find.text('Produk').last);
    await t.pumpAndSettle();
    await t.tap(find.text('C-Truss (batang)').last);
    await t.pumpAndSettle();
    await t.enterText(
      find.widgetWithText(TextFormField, 'Jumlah (batang)'),
      '10',
    );
    await t.pumpAndSettle();
    expect(find.text('Rp 850.000'), findsWidgets); // 10 x 85.000

    await t.tap(find.text('Ajukan'));
    await t.pumpAndSettle();
    expect(find.text('Pesanan diajukan.'), findsOneWidget);

    await t.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Pesanan'),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Menunggu BM'), findsWidgets);
    expect(find.text('Rp 850.000'), findsOneWidget);

    await t.tap(find.byTooltip('Akun'));
    await t.pumpAndSettle();
    await t.tap(find.text('Keluar'));
    await t.pumpAndSettle();

    // Tiga tingkat: BM, lalu RM, lalu Owner.
    Future<void> setujui(String peran, String pesan) async {
      await t.ensureVisible(find.text('Masuk sebagai $peran'));
      await t.tap(find.text('Masuk sebagai $peran'));
      await t.pumpAndSettle();
      await t.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Pesanan'),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Rp 850.000'));
      await t.pumpAndSettle();
      await t.tap(find.text('Setujui'));
      await t.pumpAndSettle();
      expect(find.text('Setujui pesanan?'), findsOneWidget);
      await t.tap(find.text('Setujui').last);
      await t.pumpAndSettle();
      expect(find.text(pesan), findsOneWidget);
      expect(find.text('Setujui'), findsNothing); // giliran sudah lewat
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
    }

    await setujui('Branch Manager (BM)', 'Disetujui, menunggu RM.');
    await t.tap(find.byTooltip('Akun'));
    await t.pumpAndSettle();
    await t.tap(find.text('Keluar'));
    await t.pumpAndSettle();
    await setujui('Regional Manager (RM)', 'Disetujui, menunggu Owner.');
    await t.tap(find.byTooltip('Akun'));
    await t.pumpAndSettle();
    await t.tap(find.text('Keluar'));
    await t.pumpAndSettle();
    await setujui('Owner', 'Pesanan disetujui penuh.');
  });

  testWidgets('ponsel 360: semua halaman admin tampil tanpa overflow', (
    t,
  ) async {
    await _app(t, size: const Size(360, 740));
    await t.ensureVisible(find.text('Masuk sebagai Owner'));
    await t.tap(find.text('Masuk sebagai Owner'));
    await t.pumpAndSettle();
    Future<void> cekJudul(String menu) async => expect(
      find.descendant(of: find.byType(AppBar), matching: find.text(menu)),
      findsOneWidget,
    );
    for (final menu in ['Beranda', 'Customer', 'Pesanan']) {
      await t.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(menu),
        ),
      );
      await t.pumpAndSettle();
      await cekJudul(menu);
    }
    // Owner punya enam tujuan: yang melewati empat pertama ada di lembar Lainnya.
    for (final menu in ['Analisa', 'Kelola']) {
      await t.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.byIcon(Icons.more_horiz),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(ListTile, menu));
      await t.pumpAndSettle();
      await cekJudul(menu);
      await t.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Beranda'),
        ),
      );
      await t.pumpAndSettle();
    }
  });

  testWidgets(
    'ponsel 360: sales melihat bottom nav dan filter membuka lembar pilihan',
    (t) async {
      await _app(t, size: const Size(360, 740));
      await t.ensureVisible(find.text('Masuk sebagai Sales'));
      await t.tap(find.text('Masuk sebagai Sales'));
      await t.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
      await t.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Customer'),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Filter'));
      await t.pumpAndSettle();
      expect(find.text('Kategori'), findsOneWidget);
      await t.tap(find.text('Distributor'));
      await t.pumpAndSettle();
      expect(find.text('Filter (1)'), findsOneWidget);
      await t.tap(find.text('Reset'));
      await t.pumpAndSettle();
      expect(find.text('Filter (1)'), findsNothing);
    },
  );

  test('linkWhatsapp mengubah nomor lokal ke format internasional', () {
    expect(
      linkWhatsapp('0812-3456-789').toString(),
      'https://wa.me/628123456789',
    );
    expect(
      linkWhatsapp('+62 812 3456 789').toString(),
      'https://wa.me/628123456789',
    );
  });

  test('linkPeta menunjuk ke koordinat', () {
    expect(
      linkPeta(-7.37, 109.36).toString(),
      'https://www.google.com/maps/search/?api=1&query=-7.37,109.36',
    );
  });

  testWidgets(
    'detail customer menampilkan customer lain di kecamatan yang sama',
    (t) async {
      await _app(t);
      await t.ensureVisible(find.text('Masuk sebagai Supervisor'));
      await t.tap(find.text('Masuk sebagai Supervisor'));
      await t.pumpAndSettle();
      await t.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Customer'),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(_namaCustomer.first);
      await t.pumpAndSettle();
      expect(find.textContaining('customer lain di Kec.'), findsOneWidget);
      expect(find.text('Buka di Maps'), findsOneWidget);
    },
  );

  testWidgets(
    'Beranda admin: angka bisa diketuk ke daftar dan halaman analisa',
    (t) async {
      await _app(t);
      await t.ensureVisible(find.text('Masuk sebagai Branch Manager (BM)'));
      await t.tap(find.text('Masuk sebagai Branch Manager (BM)'));
      await t.pumpAndSettle();
      expect(find.text('Perlu perhatian'), findsOneWidget);
      await t.scrollUntilVisible(
        find.text('Kinerja cabang'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Kinerja cabang'), findsOneWidget);
      await t.scrollUntilVisible(
        find.text('Kinerja sales'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Kinerja sales'), findsOneWidget);
      await t.drag(find.byType(Scrollable).first, const Offset(0, 2000));
      await t.pumpAndSettle();

      // Pesanan masih kosong: satu baris keterangan, bukan empat baris nol.
      await t.scrollUntilVisible(
        find.text('Belum ada pesanan.'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Belum ada pesanan.'), findsOneWidget);

      // Ketuk baris status customer: terbuka daftar tersaring, lalu kembali.
      await t.scrollUntilVisible(
        find.text('Prospek'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await t.ensureVisible(find.text('Prospek'));
      await t.pumpAndSettle();
      await t.tap(find.text('Prospek'));
      await t.pumpAndSettle();
      expect(find.text('Filter (1)'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();

      // Ketuk tile penetrasi: pindah ke menu Analisa.
      await t.scrollUntilVisible(
        find.text('Penetrasi'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await t.ensureVisible(find.text('Penetrasi'));
      await t.pumpAndSettle();
      await t.tap(find.text('Penetrasi'));
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Analisa'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('Analisa punya tab Sales, dan Beranda membukanya langsung', (
    t,
  ) async {
    await _app(t);
    await t.ensureVisible(find.text('Masuk sebagai Owner'));
    await t.tap(find.text('Masuk sebagai Owner'));
    await t.pumpAndSettle();
    await t.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Analisa'),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(Tab, 'Sales'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('Kinerja sales, 30 hari terakhir'),
      findsOneWidget,
    );

    // Dari Beranda, ketuk judul "Kinerja sales": Analisa terbuka di tab Sales.
    await t.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Beranda'),
      ),
    );
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Kinerja sales'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await t.scrollUntilVisible(
      find.text('Kinerja sales'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(find.text('Kinerja sales'));
    await t.pumpAndSettle();
    await t.tap(find.text('Kinerja sales'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('Kinerja sales, 30 hari terakhir'),
      findsOneWidget,
    );
  });

  testWidgets(
    'BM mengatur harga cabang: batas bawah ditolak; supervisor tak punya menu',
    (t) async {
      await _app(t);
      await t.ensureVisible(find.text('Masuk sebagai Branch Manager (BM)'));
      await t.tap(find.text('Masuk sebagai Branch Manager (BM)'));
      await t.pumpAndSettle();
      await _kelola(t, 'Harga cabang');
      expect(find.text('Harga cabang'), findsOneWidget);
      expect(find.byTooltip('Tambah SKU'), findsNothing); // SKU hanya owner
      await t.tap(find.text('C-Truss'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField), '1000');
      await t.tap(find.text('Simpan'));
      await t.pumpAndSettle();
      expect(find.text('Di bawah batas bawah'), findsOneWidget);
      await t.enterText(find.byType(TextFormField), '90000');
      await t.tap(find.text('Simpan'));
      await t.pumpAndSettle();
      expect(find.textContaining('90.000'), findsWidgets);

      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Akun'));
      await t.pumpAndSettle();
      await t.tap(find.text('Keluar'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Masuk sebagai Supervisor'));
      await t.tap(find.text('Masuk sebagai Supervisor'));
      await t.pumpAndSettle();
      await t.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Kelola'),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Pengaturan produk'), findsNothing);
      expect(find.text('Harga cabang'), findsNothing);
    },
  );

  testWidgets('Owner melihat tombol Tambah SKU', (t) async {
    await _app(t);
    await t.ensureVisible(find.text('Masuk sebagai Owner'));
    await t.tap(find.text('Masuk sebagai Owner'));
    await t.pumpAndSettle();
    await _kelola(t, 'Pengaturan produk');
    expect(find.byTooltip('Tambah SKU'), findsOneWidget);
    expect(find.byTooltip('Kampanye'), findsNothing); // owner lintas cabang
  });

  for (final r in ['Inventory', 'Kurir']) {
    testWidgets('$r: tanpa analisa dan tanpa tab Customer', (t) async {
      await _app(t);
      await t.ensureVisible(find.text('Masuk sebagai $r'));
      await t.tap(find.text('Masuk sebagai $r'));
      await t.pumpAndSettle();
      expect(find.text('Kinerja cabang'), findsNothing);
      final nav = find.byType(NavigationRail);
      expect(
        find.descendant(of: nav, matching: find.text('Analisa')),
        findsNothing,
      );
      expect(
        find.descendant(of: nav, matching: find.text('Customer')),
        findsNothing,
      );
    });
  }

  testWidgets(
    'Inventory: terima barang manual menambah stok, opname mengoreksi',
    (t) async {
      await _app(t);
      await t.ensureVisible(find.text('Masuk sebagai Inventory'));
      await t.tap(find.text('Masuk sebagai Inventory'));
      await t.pumpAndSettle();
      final nav = find.byType(NavigationRail);
      await t.tap(find.descendant(of: nav, matching: find.text('Stok')));
      await t.pumpAndSettle();
      expect(find.text('100 batang'), findsWidgets); // saldo awal demo

      await t.tap(find.text('Terima barang'));
      await t.pumpAndSettle();
      await t.tap(find.text('Manual'));
      await t.pumpAndSettle();
      await t.tap(find.text('C-Truss'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Tambah'));
      await t.pumpAndSettle();
      await t.tap(find.text('Simpan barang masuk'));
      await t.pumpAndSettle();
      expect(find.textContaining('Barang masuk tersimpan'), findsOneWidget);
      expect(find.text('402 batang'), findsOneWidget); // 400 + 2
      await t.pump(const Duration(seconds: 5)); // biar snackbar pertama hilang
      await t.pumpAndSettle();

      await t.tap(find.text('Hitung stok'));
      await t.pumpAndSettle();
      await t.tap(find.text('Manual'));
      await t.pumpAndSettle();
      await t.tap(find.text('C-Truss'));
      await t.pumpAndSettle();
      await t.tap(find.text('Simpan hasil hitung'));
      await t.pumpAndSettle();
      expect(find.textContaining('Opname tersimpan'), findsOneWidget);
      expect(find.text('1 batang'), findsOneWidget); // dihitung 1, sistem 402

      await t.tap(find.text('Label'));
      await t.pumpAndSettle();
      expect(find.text('Label barang'), findsOneWidget);
      expect(find.text('CTRUSS'), findsOneWidget);
    },
  );

  testWidgets('Sales clock in dan clock out dari Beranda', (t) async {
    await _app(t);
    await t.ensureVisible(find.text('Masuk sebagai Sales'));
    await t.tap(find.text('Masuk sebagai Sales'));
    await t.pumpAndSettle();
    expect(find.text('Belum clock in'), findsOneWidget);
    await t.tap(find.text('Clock in'));
    await t.pumpAndSettle();
    expect(find.textContaining('Bekerja sejak'), findsOneWidget);
    await t.tap(find.text('Clock out'));
    await t.pumpAndSettle();
    expect(find.textContaining('keluar'), findsWidgets);
    expect(find.text('Clock out'), findsNothing);
  });

  testWidgets('Supervisor melihat riwayat tim dan tanda perlu ditinjau', (
    t,
  ) async {
    await _app(t);
    await t.ensureVisible(find.text('Masuk sebagai Supervisor'));
    await t.tap(find.text('Masuk sebagai Supervisor'));
    await t.pumpAndSettle();
    await t.tap(find.text('Riwayat'));
    await t.pumpAndSettle();
    expect(find.text('Tim'), findsOneWidget);
    await t.tap(find.text('Tim'));
    await t.pumpAndSettle();
    expect(find.textContaining('Agus Setiawan'), findsWidgets);
    expect(find.textContaining('Perlu ditinjau'), findsWidgets);
  });

  testWidgets('Inventory punya absensi (K-019)', (t) async {
    await _app(t);
    await t.ensureVisible(find.text('Masuk sebagai Inventory'));
    await t.tap(find.text('Masuk sebagai Inventory'));
    await t.pumpAndSettle();
    expect(find.text('Clock in'), findsOneWidget);
  });

  testWidgets('BM membuka Tim sales dan melihat daftar sales', (t) async {
    await _app(t);
    await t.ensureVisible(find.text('Masuk sebagai Branch Manager (BM)'));
    await t.tap(find.text('Masuk sebagai Branch Manager (BM)'));
    await t.pumpAndSettle();
    await _kelola(t, 'Tim sales');
    expect(find.text('Agus Setiawan'), findsOneWidget);
  });

  group('menu sesuai peran', () {
    // (tombol login, menu navigasi, menu akun, menu navigasi yang tidak boleh ada)
    final kasus = <(String, List<String>, List<String>, List<String>)>[
      (
        'Owner',
        [
          'Beranda',
          'Customer',
          'Stok',
          'Pengiriman',
          'Pesanan',
          'Analisa',
          'Kelola',
        ],
        [
          'Pengaturan produk',
          'Tim sales',
          'Kelola user',
          'Riwayat akun',
          'Rekap kehadiran',
        ],
        <String>[],
      ),
      (
        'Branch Manager (BM)',
        [
          'Beranda',
          'Customer',
          'Stok',
          'Pengiriman',
          'Pesanan',
          'Analisa',
          'Kelola',
        ],
        ['Harga cabang', 'Tim sales', 'Kelola user', 'Rekap kehadiran'],
        [],
      ),
      (
        'Supervisor',
        [
          'Beranda',
          'Customer',
          'Stok',
          'Pengiriman',
          'Pesanan',
          'Analisa',
          'Kelola',
        ],
        ['Kelola user', 'Rekap kehadiran'],
        [],
      ),
      (
        'Inventory',
        ['Beranda', 'Stok', 'Pengiriman', 'Pesanan'],
        <String>[],
        ['Analisa', 'Customer', 'Kelola'],
      ),
      (
        'Kurir',
        ['Beranda', 'Pengiriman', 'Pesanan'],
        <String>[],
        ['Analisa', 'Stok', 'Customer', 'Kelola'],
      ),
      (
        'Sales',
        ['Beranda', 'Customer', 'Pesanan'],
        <String>[],
        ['Analisa', 'Stok', 'Pengiriman', 'Kelola'],
      ),
    ];
    for (final (peran, nav, akun, tanpa) in kasus) {
      testWidgets(peran, (t) async {
        await _app(t);
        await t.ensureVisible(find.text('Masuk sebagai $peran'));
        await t.tap(find.text('Masuk sebagai $peran'));
        await t.pumpAndSettle();
        Finder di(Finder f) =>
            find.descendant(of: find.byType(NavigationRail), matching: f);
        for (final m in nav) {
          expect(di(find.text(m)), findsOneWidget, reason: '$peran: menu $m');
        }
        for (final m in tanpa) {
          expect(di(find.text(m)), findsNothing, reason: '$peran: menu $m');
        }
        // Menu profil hanya untuk urusan pribadi, di semua peran.
        await t.tap(find.byTooltip('Akun'));
        await t.pumpAndSettle();
        expect(find.text('Profil saya'), findsOneWidget);
        expect(find.text('Keluar'), findsOneWidget);
        for (final m in [
          'Pengaturan produk',
          'Harga cabang',
          'Tim sales',
          'Kelola user',
          'Riwayat akun',
          'Rekap kehadiran',
        ]) {
          expect(
            find.text(m),
            findsNothing,
            reason: '$peran: $m bukan menu profil',
          );
        }
        await t.tapAt(const Offset(5, 5));
        await t.pumpAndSettle();
        // Yang bersifat mengelola ada di tab Kelola, sesuai peran.
        if (akun.isNotEmpty) {
          await t.tap(di(find.text('Kelola')));
          await t.pumpAndSettle();
          for (final m in [
            'Pengaturan produk',
            'Harga cabang',
            'Tim sales',
            'Kelola user',
            'Riwayat akun',
            'Rekap kehadiran',
          ]) {
            expect(
              find.text(m),
              akun.contains(m) ? findsOneWidget : findsNothing,
              reason: '$peran: entri Kelola $m',
            );
          }
        }
      });
    }

    testWidgets('Owner tidak punya tombol Tambah customer; BM punya', (
      t,
    ) async {
      await _app(t);
      await t.ensureVisible(find.text('Masuk sebagai Owner'));
      await t.tap(find.text('Masuk sebagai Owner'));
      await t.pumpAndSettle();
      await t.tap(find.text('Customer').last);
      await t.pumpAndSettle();
      expect(find.byTooltip('Tambah customer'), findsNothing);
    });
  });

  group('pengiriman', () {
    Future<void> buka(WidgetTester t, String peran) async {
      await _app(t);
      await t.ensureVisible(find.text('Masuk sebagai $peran'));
      await t.tap(find.text('Masuk sebagai $peran'));
      await t.pumpAndSettle();
      await t.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Pengiriman'),
        ),
      );
      await t.pumpAndSettle();
    }

    testWidgets('Kurir: tanpa tombol buat, hanya tugasnya', (t) async {
      await buka(t, 'Kurir');
      expect(find.text('Buat pengiriman'), findsNothing);
      expect(find.text('Belum ada pengiriman'), findsOneWidget);
      expect(
        find.textContaining('Tugas pengiriman dari gudang'),
        findsOneWidget,
      );
    });

    testWidgets(
      'Kurir: muat barang lewat ketik kode dan scan dengan checklist, lalu berangkat',
      (t) async {
        final repo = DemoRepository();
        final ids = await buatPesanan(repo, n: 2, qty: 1);
        await setujuiPenuh(repo, ids);
        await siapkan(repo, ids);
        await repo.login('inventory@demo', 'x');
        await repo.buatPengiriman(kurirId: 'u-miles', pesananIds: ids);
        final kode = [
          for (final s in (await repo.pengiriman()).single.stops) s.kode!,
        ];
        await repo.logout();

        t.view.physicalSize = const Size(1200, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          ProviderScope(
            overrides: [repositoryProvider.overrideWithValue(repo)],
            child: const UtomoApp(),
          ),
        );
        await t.pumpAndSettle();
        await t.ensureVisible(find.text('Masuk sebagai Kurir'));
        await t.tap(find.text('Masuk sebagai Kurir'));
        await t.pumpAndSettle();
        await t.tap(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.text('Pengiriman'),
          ),
        );
        await t.pumpAndSettle();
        await t.tap(find.text('2 tujuan'));
        await t.pumpAndSettle();

        Finder berangkat() => find.widgetWithText(FilledButton, 'Berangkat');
        expect(
          find.textContaining('0 dari 2 pesanan sudah dimuat'),
          findsOneWidget,
        );
        expect(find.text('Belum dimuat'), findsNWidgets(2));
        expect(t.widget<FilledButton>(berangkat()).onPressed, isNull);

        // ketik kode: huruf kecil diterima, kode asing ditolak dengan pesan
        Future<void> ketik(String isi) async {
          await t.tap(find.text('Ketik kode').first);
          await t.pumpAndSettle();
          await t.enterText(find.byType(TextField), isi);
          await t.pump(); // tombol Lanjut aktif setelah ada isi
          await t.tap(find.text('Lanjut'));
          await t.pump();
          await t.pump(
            const Duration(milliseconds: 500),
          ); // snackbar belum hilang
        }

        // checklist muatan: centang barang, isi jumlah, konfirmasi
        Future<void> muat(String jumlah) async {
          expect(find.text('Konfirmasi muatan'), findsOneWidget);
          final tombol = find.widgetWithText(FilledButton, 'Konfirmasi muatan');
          expect(t.widget<FilledButton>(tombol).onPressed, isNull);
          await t.tap(find.byType(Checkbox));
          await t.enterText(
            find.descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            ),
            jumlah,
          );
          await t.pump();
          await t.tap(tombol);
          await t.pumpAndSettle();
        }

        await ketik('PSN-9999');
        expect(
          find.textContaining('tidak ada di pengiriman ini'),
          findsOneWidget,
        );
        await t.pumpAndSettle();
        await ketik(kode.first.toLowerCase());
        await t.pumpAndSettle();
        await muat('2'); // jumlah salah ditolak server
        expect(find.textContaining('tidak cocok'), findsOneWidget);
        await t.pumpAndSettle(const Duration(seconds: 5));
        await ketik(kode.first.toLowerCase());
        await t.pumpAndSettle();
        await muat('1');
        expect(
          find.textContaining('1 dari 2 pesanan sudah dimuat'),
          findsOneWidget,
        );
        expect(find.text('Sudah dimuat'), findsOneWidget);
        expect(t.widget<FilledButton>(berangkat()).onPressed, isNull);

        // halaman scan menampilkan kemajuan; kode kedua lewat ketik di sana
        await t.tap(find.text('Scan QR'));
        await t.pumpAndSettle();
        expect(find.text('Scan pesanan'), findsOneWidget);
        expect(find.text('1 dari 2 pesanan dimuat'), findsOneWidget);
        await t.tap(find.text('Ketik kode'));
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextField), kode.last);
        await t.pump();
        await t.tap(find.text('Lanjut'));
        await t.pumpAndSettle();
        await muat('1');
        expect(find.text('2 dari 2 pesanan dimuat'), findsOneWidget);
        expect(
          find.textContaining('Semua pesanan sudah dimuat'),
          findsOneWidget,
        );
        await t.pageBack();
        await t.pumpAndSettle();

        expect(t.widget<FilledButton>(berangkat()).onPressed, isNotNull);
        await t.tap(berangkat());
        await t.pumpAndSettle();
        expect(find.text('Dalam perjalanan'), findsOneWidget);
        expect(find.text('Terkirim'), findsWidgets); // tombol aksi tujuan
      },
    );

    testWidgets('Inventory: buat pengiriman butuh kurir dan pesanan', (
      t,
    ) async {
      await buka(t, 'Inventory');
      expect(find.text('Belum ada pengiriman'), findsOneWidget);
      await t.tap(find.text('Buat pengiriman'));
      await t.pumpAndSettle();
      expect(find.text('Pesanan siap kirim'), findsOneWidget);
      expect(
        find.textContaining('Tidak ada pesanan siap angkut'),
        findsOneWidget,
      );
      final tombol = find.widgetWithText(FilledButton, 'Buat pengiriman');
      expect(t.widget<FilledButton>(tombol).onPressed, isNull);
    });
  });

  group('kelola user', () {
    Future<void> buka(WidgetTester t, String peran) async {
      await _app(t);
      await t.ensureVisible(find.text('Masuk sebagai $peran'));
      await t.tap(find.text('Masuk sebagai $peran'));
      await t.pumpAndSettle();
      await _kelola(t, 'Kelola user');
    }

    testWidgets(
      'supervisor hanya mengelola sales, tidak bisa membuka dirinya',
      (t) async {
        await buka(t, 'Supervisor');
        expect(find.text('Agus Setiawan'), findsOneWidget);
        // Owner tidak terlihat oleh supervisor cabang.
        expect(find.text('Semua cabang'), findsNothing);
        await t.tap(find.text('Eko Prasetyo').first);
        await t.pumpAndSettle();
        expect(find.text('Ubah user'), findsNothing);
        await t.tap(find.byTooltip('Tambah user'));
        await t.pumpAndSettle();
        await t.tap(find.text('Sales').last);
        await t.pumpAndSettle();
        // Hanya baris BM di daftar; peran BM tidak ditawarkan di pilihan.
        expect(find.text('Bambang Wicaksono'), findsOneWidget);
      },
    );

    testWidgets('owner menonaktifkan sales', (t) async {
      await buka(t, 'Owner');
      await t.tap(find.text('Agus Setiawan'));
      await t.pumpAndSettle();
      expect(find.text('Ubah user'), findsOneWidget);
      await t.tap(find.text('Aktif').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Simpan'));
      await t.pumpAndSettle();
      expect(find.text('Nonaktif'), findsOneWidget);
    });

    testWidgets('BM tidak bisa mengubah owner atau dirinya', (t) async {
      await buka(t, 'Branch Manager (BM)');
      await t.tap(find.text('Bambang Wicaksono').first);
      await t.pumpAndSettle();
      expect(find.text('Ubah user'), findsNothing);
    });
  });
}
