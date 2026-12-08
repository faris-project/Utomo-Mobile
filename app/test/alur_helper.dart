import 'dart:typed_data';

import 'package:utomo_mobile/data/demo_repository.dart';
import 'package:utomo_mobile/models/models.dart';

/// Sales membuat [n] pesanan berstatus Diajukan; mengembalikan id-nya.
Future<List<String>> buatPesanan(
  DemoRepository repo, {
  int n = 2,
  double qty = 5,
}) async {
  final sales = await repo.login('sales@demo', 'x');
  final ct = (await repo.produk(cabangId: sales.cabangId)).first;
  final cust = (await repo.customers()).take(n).toList();
  for (final c in cust) {
    await repo.simpanPesanan(
      PesananBaru(
        customerId: c.id,
        tanggal: DateTime.now(),
        ajukan: true,
        items: [ItemBaru(produk: ct, qty: qty, harga: ct.harga)],
      ),
      sales,
    );
  }
  return [for (final o in (await repo.pesanan()).reversed) o.id];
}

/// BM, lalu RM, lalu Owner menyetujui semua [ids].
Future<void> setujuiPenuh(DemoRepository repo, List<String> ids) async {
  for (final akun in ['bm@demo', 'rm@demo', 'owner@demo']) {
    await repo.login(akun, 'x');
    for (final id in ids) {
      await repo.setujuiPesanan(id, setuju: true);
    }
  }
}

/// Inventory mencocokkan semua barang lalu konfirmasi siap angkut.
Future<void> siapkan(DemoRepository repo, List<String> ids) async {
  await repo.login('inventory@demo', 'x');
  for (final id in ids) {
    final o = (await repo.pesanan()).firstWhere((x) => x.id == id);
    for (final i in o.items) {
      await repo.siapkanItem(i.id, i.produkKode, i.qty);
    }
    await repo.konfirmasiSiap(id);
  }
}

/// Kurir menutup satu tujuan dengan foto lembar basah (sah untuk semua aturan terima).
Future<void> terimaBasah(DemoRepository repo, String stopId) => repo.terimaStop(
  stopId,
  metode: MetodeTtd.basah,
  foto: Uint8List.fromList(const [1]),
  waktu: DateTime.now(),
);
