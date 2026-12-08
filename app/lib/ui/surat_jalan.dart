import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/models.dart';

String _angka(double v) =>
    v == v.roundToDouble() ? '${v.round()}' : v.toString();

/// Surat jalan A4 siap cetak. QR memakai [isiLabelPesanan], jadi bisa dipindai dengan
/// pemindai pesanan yang sudah ada. Kotak tanda tangan penerima adalah bukti terima
/// customer (tanda tangan basah); kurir baru boleh menutup pesanan setelah lembar ini
/// kembali bertanda tangan.
///
/// [materai] menyiapkan petak seukuran meterai di kotak Penerima (inventory yang
/// menempelkannya); diisi dari aturan nilai transaksi cabang. [tandaTangan] (PNG) dan
/// [waktuTtd] mengisi kotak Penerima untuk tanda tangan layar; tanpa itu kotak dibiarkan
/// kosong untuk tanda tangan basah.
Future<List<int>> suratJalanPdf({
  required Pesanan pesanan,
  required String cabangNama,
  String? alamatKirim,
  String? kurirNama,
  String? inventoryNama,
  DateTime? tanggalCetak,
  bool materai = false,
  List<int>? tandaTangan,
  String? namaPenerima,
  DateTime? waktuTtd,
}) async {
  final kode = pesanan.kode ?? pesanan.id;
  final cetak = tanggalCetak ?? DateTime.now();
  final tgl = DateFormat('d MMMM y', 'id_ID');
  // Kirim = jumlah yang dikonfirmasi inventory; bila belum dicocokkan, sama dengan pesan.
  final baris = [
    for (final (i, it) in pesanan.items.indexed)
      [
        '${i + 1}',
        it.produkKode,
        it.produkNama,
        _angka(it.qty),
        _angka(it.qtySiap ?? it.qty),
        it.satuan,
        (it.qtySiap ?? it.qty) < it.qty
            ? 'Kurang ${_angka(it.qty - (it.qtySiap ?? it.qty))}'
            : '',
      ],
  ];

  pw.Widget kolom(String judul, String isi) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 6),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          judul.toUpperCase(),
          style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700),
        ),
        pw.Text(
          isi.isEmpty ? '-' : isi,
          style: const pw.TextStyle(fontSize: 10),
        ),
      ],
    ),
  );

  pw.Widget petakMaterai() => pw.Container(
    width: 85, // sekitar 3 x 2 cm, seukuran meterai
    height: 57,
    alignment: pw.Alignment.center,
    decoration: pw.BoxDecoration(
      border: pw.Border.all(
        width: 0.8,
        style: pw.BorderStyle.dashed,
        color: PdfColors.grey700,
      ),
    ),
    child: pw.Text(
      'MATERAI\nRp10.000',
      textAlign: pw.TextAlign.center,
      style: pw.TextStyle(
        fontSize: 8,
        color: PdfColors.grey700,
        fontWeight: pw.FontWeight.bold,
      ),
    ),
  );

  pw.Widget tanda(
    String peran, {
    String? nama,
    String? waktu,
    pw.Widget? isi,
    int lebar = 1,
  }) => pw.Expanded(
    flex: lebar,
    child: pw.Container(
      height: 150,
      margin: const pw.EdgeInsets.symmetric(horizontal: 3),
      padding: const pw.EdgeInsets.all(6),
      decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.8)),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            peran,
            style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
          ),
          pw.Spacer(),
          ?isi,
          pw.Divider(thickness: 0.5, height: 4),
          pw.Text(
            'Nama: ${nama ?? ''}',
            style: const pw.TextStyle(fontSize: 8),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'Tanggal/jam: ${waktu ?? ''}',
            style: const pw.TextStyle(fontSize: 8),
          ),
        ],
      ),
    ),
  );

  final doc = pw.Document(title: 'Surat Jalan $kode');
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      // Halaman lanjutan memuat nomor dan customer, supaya lembar tanda tangan yang jatuh
      // sendirian di halaman terakhir tetap bisa dikenali.
      header: (c) => c.pageNumber == 1
          ? pw.SizedBox()
          : pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 8),
              child: pw.Text(
                'Surat Jalan $kode - ${pesanan.customerNama}',
                style: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
      footer: (c) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'Halaman ${c.pageNumber} dari ${c.pagesCount}',
          style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700),
        ),
      ),
      build: (_) => [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'SURAT JALAN',
                    style: pw.TextStyle(
                      fontSize: 22,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(cabangNama, style: const pw.TextStyle(fontSize: 11)),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    'No. pesanan: $kode',
                    style: pw.TextStyle(
                      fontSize: 12,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            pw.Column(
              children: [
                pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: isiLabelPesanan(kode),
                  width: 86,
                  height: 86,
                ),
                pw.Text(kode, style: const pw.TextStyle(fontSize: 8)),
              ],
            ),
          ],
        ),
        pw.Divider(thickness: 1),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  kolom('Kepada (customer)', pesanan.customerNama),
                  kolom('Alamat kirim', alamatKirim ?? ''),
                ],
              ),
            ),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  kolom('Tanggal pesanan', tgl.format(pesanan.tanggal)),
                  kolom('Sales yang melayani', pesanan.salesNama ?? ''),
                  kolom('Kurir', kurirNama ?? ''),
                ],
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 6),
        pw.TableHelper.fromTextArray(
          headers: [
            'No',
            'Kode',
            'Nama barang',
            'Pesan',
            'Kirim',
            'Satuan',
            'Keterangan',
          ],
          data: baris,
          headerStyle: pw.TextStyle(
            fontSize: 9,
            fontWeight: pw.FontWeight.bold,
          ),
          cellStyle: const pw.TextStyle(fontSize: 9),
          headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
          border: pw.TableBorder.all(width: 0.5),
          cellPadding: const pw.EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 5,
          ),
          columnWidths: {
            0: const pw.FixedColumnWidth(24),
            1: const pw.FixedColumnWidth(60),
            2: const pw.FlexColumnWidth(),
            3: const pw.FixedColumnWidth(38),
            4: const pw.FixedColumnWidth(38),
            5: const pw.FixedColumnWidth(42),
            6: const pw.FixedColumnWidth(70),
          },
          cellAlignments: {
            0: pw.Alignment.center,
            3: pw.Alignment.centerRight,
            4: pw.Alignment.centerRight,
          },
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          'Jumlah jenis barang: ${pesanan.items.length}',
          style: const pw.TextStyle(fontSize: 8),
        ),
        if ((pesanan.catatan ?? '').isNotEmpty) ...[
          pw.SizedBox(height: 8),
          kolom('Catatan', pesanan.catatan!),
        ],
        pw.SizedBox(height: 14),
        // Satu baris Table tidak dipecah MultiPage: pernyataan dan tanda tangan selalu satu halaman.
        pw.Table(
          columnWidths: {0: const pw.FlexColumnWidth()},
          children: [
            pw.TableRow(
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'Barang di atas sudah diperiksa dan diterima dalam keadaan baik dan jumlah sesuai. '
                      'Lembar ini bertanda tangan penerima adalah syarat kurir menutup pesanan.'
                      '${materai ? ' Tanda tangan dibubuhkan di atas meterai yang ditempel Inventory.' : ''}',
                      style: const pw.TextStyle(fontSize: 8),
                    ),
                    pw.SizedBox(height: 8),
                    pw.Row(
                      children: [
                        tanda('Disiapkan (Inventory)', nama: inventoryNama),
                        tanda('Pengirim (Kurir)', nama: kurirNama),
                        tanda(
                          tandaTangan == null
                              ? 'Penerima (Customer)\nTanda tangan basah dan stempel'
                              : 'Penerima (Customer)\nTanda tangan elektronik',
                          nama: namaPenerima,
                          waktu: waktuTtd == null
                              ? null
                              : DateFormat(
                                  'd MMM y HH:mm',
                                  'id_ID',
                                ).format(waktuTtd),
                          isi: pw.Row(
                            crossAxisAlignment: pw.CrossAxisAlignment.end,
                            children: [
                              if (materai) petakMaterai(),
                              if (tandaTangan != null)
                                pw.Expanded(
                                  child: pw.Center(
                                    child: pw.Image(
                                      pw.MemoryImage(
                                        Uint8List.fromList(tandaTangan),
                                      ),
                                      height: 70,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          lebar: 2,
                        ),
                      ],
                    ),
                    pw.SizedBox(height: 10),
                    pw.Text(
                      'Dicetak ${tgl.format(cetak)}. Pindai QR dengan pemindai pesanan di aplikasi.',
                      style: const pw.TextStyle(
                        fontSize: 7,
                        color: PdfColors.grey700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    ),
  );
  return doc.save();
}
