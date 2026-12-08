import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:image/image.dart' as img_lib;
import 'package:intl/date_symbol_data_local.dart';
import 'package:utomo_mobile/models/models.dart';
import 'package:utomo_mobile/ui/surat_jalan.dart';

void main() {
  test('surat jalan menghasilkan PDF', () async {
    await initializeDateFormatting('id_ID');
    final p = Pesanan(
      id: 'x',
      customerId: 'c',
      customerNama: 'TB Sumber Makmur',
      salesId: 's',
      tanggal: DateTime(2026, 12, 8),
      status: PesananStatus.disetujui,
      total: 0,
      kode: 'PSN-2612-0042',
      salesNama: 'Budi Santoso',
      catatan: 'Kirim sebelum jam 15.00. Hubungi toko saat tiba.',
      items: const [
        PesananItem(
          produkId: '1',
          produkKode: 'SKU-001',
          produkNama: 'Semen Tiga Roda 40 kg',
          satuan: 'sak',
          qty: 100,
          harga: 0,
          qtySiap: 100,
        ),
        PesananItem(
          produkId: '2',
          produkKode: 'SKU-014',
          produkNama: 'Cat Tembok Interior Putih 25 kg',
          satuan: 'pail',
          qty: 12,
          harga: 0,
          qtySiap: 12,
        ),
        PesananItem(
          produkId: '3',
          produkKode: 'SKU-027',
          produkNama: 'Lem Keramik Instan',
          satuan: 'sak',
          qty: 30,
          harga: 0,
          qtySiap: 28,
        ),
      ],
    );
    final n = int.tryParse(Platform.environment['SURAT_ITEMS'] ?? '');
    final p2 = n == null
        ? p
        : Pesanan(
            id: p.id,
            customerId: p.customerId,
            customerNama: p.customerNama,
            salesId: p.salesId,
            tanggal: p.tanggal,
            status: p.status,
            total: 0,
            kode: p.kode,
            salesNama: p.salesNama,
            catatan: p.catatan,
            items: [
              for (var i = 0; i < n; i++)
                PesananItem(
                  produkId: '$i',
                  produkKode: 'SKU-${i + 1}',
                  produkNama: 'Barang contoh nomor ${i + 1}',
                  satuan: 'pcs',
                  qty: 10,
                  harga: 0,
                ),
            ],
          );
    final bytes = await suratJalanPdf(
      pesanan: p2,
      cabangNama: 'Utomo Deck Cabang Semarang',
      alamatKirim: 'Jl. Raya Ungaran No. 12, Ungaran Barat, Kab. Semarang',
      kurirNama: 'Slamet Riyadi',
      inventoryNama: 'Dewi Lestari',
      materai: Platform.environment['SURAT_MATERAI'] == '1',
      tandaTangan: Platform.environment['SURAT_TTD'] == '1' ? _ttd() : null,
      namaPenerima: Platform.environment['SURAT_TTD'] == '1'
          ? 'Haji Anwar'
          : null,
      waktuTtd: Platform.environment['SURAT_TTD'] == '1'
          ? DateTime(2026, 12, 9, 10, 42)
          : null,
    );
    final f = File(Platform.environment['SURAT_OUT'] ?? '/tmp/surat.pdf');
    await f.writeAsBytes(bytes);
    expect(bytes.length, greaterThan(1000));
  });
}

/// Coretan palsu sebagai pengganti tanda tangan layar.
List<int> _ttd() {
  final img = img_lib.Image(width: 300, height: 120, numChannels: 4);
  for (var x = 10; x < 290; x++) {
    final y = (60 + 40 * math.sin(x / 18) * math.cos(x / 55)).round();
    img_lib.drawCircle(
      img,
      x: x,
      y: y,
      radius: 2,
      color: img_lib.ColorRgba8(10, 20, 90, 255),
    );
  }
  return img_lib.encodePng(img);
}
