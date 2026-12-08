import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import 'format.dart';
import 'komponen.dart';

class _Baris {
  _Baris({this.produkId, String qty = '1', String harga = ''})
    : qty = TextEditingController(text: qty),
      harga = TextEditingController(text: harga);
  String? produkId;
  final TextEditingController qty;
  final TextEditingController harga;

  double get qtyNilai =>
      double.tryParse(qty.text.trim().replaceAll(',', '.')) ?? 0;
  double get hargaNilai =>
      double.tryParse(harga.text.trim().replaceAll(',', '.')) ?? 0;

  void dispose() {
    qty.dispose();
    harga.dispose();
  }
}

String _angka(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// Form pesanan baru, atau ubah pesanan yang masih draft/diajukan ([edit]).
/// [customer] mengunci customer bila form dibuka dari daftar customer.
class PesananForm extends ConsumerStatefulWidget {
  const PesananForm({
    super.key,
    this.customer,
    this.edit,
    this.awal = const [],
  });
  final Customer? customer;
  final Pesanan? edit;

  /// Barang yang sudah terisi saat form baru dibuka (mis. pesan ulang dari daftar belanja).
  /// Harga mengikuti katalog cabang saat ini.
  final List<({String produkId, double qty})> awal;

  @override
  ConsumerState<PesananForm> createState() => _PesananFormState();
}

class _PesananFormState extends ConsumerState<PesananForm> {
  final _form = GlobalKey<FormState>();
  final _catatan = TextEditingController();
  final _baris = <_Baris>[];
  late DateTime _tanggal;
  String? _customerId;
  String? _customerNama;
  bool _simpan = false;

  bool get _ubah => widget.edit != null;
  bool get _sudahDiajukan => widget.edit?.status == PesananStatus.diajukan;

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    _tanggal = e?.tanggal ?? DateTime.now();
    _customerId = e?.customerId ?? widget.customer?.id;
    _customerNama = e?.customerNama ?? widget.customer?.nama;
    _catatan.text = e?.catatan ?? '';
    if (e != null) {
      for (final i in e.items) {
        _baris.add(
          _Baris(
            produkId: i.produkId,
            qty: _angka(i.qty),
            harga: _angka(i.harga),
          ),
        );
      }
    } else if (widget.awal.isNotEmpty) {
      for (final a in widget.awal) {
        _baris.add(_Baris(produkId: a.produkId, qty: _angka(a.qty)));
      }
    } else {
      _baris.add(_Baris());
    }
  }

  @override
  void dispose() {
    _catatan.dispose();
    for (final b in _baris) {
      b.dispose();
    }
    super.dispose();
  }

  /// Harga mengikuti katalog cabang (termasuk kampanye); draft lama ikut harga terkini.
  void _samakanHarga(List<Produk> katalog) {
    for (final b in _baris) {
      final p = katalog.where((p) => p.id == b.produkId).firstOrNull;
      if (p != null && b.hargaNilai != p.harga) b.harga.text = _angka(p.harga);
    }
  }

  double get _total =>
      _baris.fold<double>(0, (a, b) => a + b.qtyNilai * b.hargaNilai);

  Future<void> _pilihTanggal() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _tanggal,
      firstDate: DateTime.now().subtract(const Duration(days: 90)),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );
    if (d != null) setState(() => _tanggal = d);
  }

  ItemBaru _itemBaru(List<Produk> katalog, String? produkId, double qty) {
    final p = katalog.firstWhere(
      (x) => x.id == produkId,
      orElse: () => throw Exception(
        'Ada produk di pesanan yang sudah nonaktif. Hapus barisnya lalu coba lagi.',
      ),
    );
    return ItemBaru(produk: p, qty: qty, harga: p.harga);
  }

  Future<void> _kirim({required bool ajukan}) async {
    if (!_form.currentState!.validate()) return;
    final profile = ref.read(sessionProvider).value;
    final katalog = ref.read(produkProvider).value ?? const <Produk>[];
    if (profile == null || _customerId == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    setState(() => _simpan = true);
    try {
      await ref
          .read(repositoryProvider)
          .simpanPesanan(
            PesananBaru(
              id: widget.edit?.id,
              customerId: _customerId!,
              tanggal: _tanggal,
              catatan: _catatan.text.trim().isEmpty
                  ? null
                  : _catatan.text.trim(),
              ajukan: ajukan,
              items: [
                for (final b in _baris)
                  _itemBaru(katalog, b.produkId, b.qtyNilai),
              ],
            ),
            profile,
          );
      ref.invalidate(pesananProvider);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            ajukan
                ? 'Pesanan diajukan.'
                : _ubah
                ? 'Perubahan tersimpan.'
                : 'Draft tersimpan.',
          ),
        ),
      );
      nav.pop(true);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _simpan = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final katalog = ref.watch(produkProvider);
    final customers = ref.watch(customersProvider).value ?? const <Customer>[];
    final terkunci = widget.customer != null || _ubah;

    return Scaffold(
      appBar: AppBar(title: Text(_ubah ? 'Ubah pesanan' : 'Pesanan baru')),
      body: katalog.when(
        loading: () => const RangkaDaftar(),
        error: (e, _) => StatusError(
          apa: 'daftar produk',
          error: e,
          onCoba: () => ref.invalidate(produkProvider),
        ),
        data: (produk) {
          _samakanHarga(produk);
          return Form(
            key: _form,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    if (terkunci)
                      InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Customer',
                        ),
                        child: Text(_customerNama ?? ''),
                      )
                    else
                      Autocomplete<Customer>(
                        displayStringForOption: (c) => c.nama,
                        optionsBuilder: (v) {
                          final q = v.text.trim().toLowerCase();
                          if (q.isEmpty) {
                            return const Iterable<Customer>.empty();
                          }
                          return customers
                              .where((c) => c.nama.toLowerCase().contains(q))
                              .take(20);
                        },
                        onSelected: (c) => setState(() {
                          _customerId = c.id;
                          _customerNama = c.nama;
                        }),
                        fieldViewBuilder: (context, ctrl, focus, onSubmit) =>
                            TextFormField(
                              controller: ctrl,
                              focusNode: focus,
                              decoration: const InputDecoration(
                                labelText: 'Customer',
                                hintText: 'Ketik nama customer',
                              ),
                              onChanged: (_) => _customerId = null,
                              validator: (_) => _customerId == null
                                  ? 'Pilih customer dari daftar'
                                  : null,
                            ),
                      ),
                    const SizedBox(height: 12),
                    InkWell(
                      onTap: _pilihTanggal,
                      borderRadius: BorderRadius.circular(8),
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Tanggal pesanan',
                          suffixIcon: Icon(Icons.event_outlined),
                        ),
                        child: Text(tanggalPendek(_tanggal)),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Produk',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    for (var i = 0; i < _baris.length; i++)
                      _BarisProduk(
                        key: ObjectKey(_baris[i]),
                        baris: _baris[i],
                        katalog: produk,
                        bisaHapus: _baris.length > 1,
                        onUbah: () => setState(() {}),
                        onHapus: () =>
                            setState(() => _baris.removeAt(i).dispose()),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => setState(() => _baris.add(_Baris())),
                        icon: const Icon(Icons.add),
                        label: const Text('Tambah produk'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _catatan,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Catatan (opsional)',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Total',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    Text(
                      rupiahPenuh(_total),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
              if (_sudahDiajukan)
                FilledButton(
                  onPressed: _simpan ? null : () => _kirim(ajukan: false),
                  child: const Text('Simpan perubahan'),
                )
              else ...[
                OutlinedButton(
                  onPressed: _simpan ? null : () => _kirim(ajukan: false),
                  child: const Text('Simpan draft'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _simpan ? null : () => _kirim(ajukan: true),
                  child: const Text('Ajukan'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BarisProduk extends StatelessWidget {
  const _BarisProduk({
    super.key,
    required this.baris,
    required this.katalog,
    required this.bisaHapus,
    required this.onUbah,
    required this.onHapus,
  });
  final _Baris baris;
  final List<Produk> katalog;
  final bool bisaHapus;
  final VoidCallback onUbah;
  final VoidCallback onHapus;

  @override
  Widget build(BuildContext context) {
    final produk = katalog.where((p) => p.id == baris.produkId).firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: baris.produkId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Produk'),
                  items: [
                    for (final p in katalog)
                      DropdownMenuItem(
                        value: p.id,
                        child: Text('${p.nama} (${p.satuan})'),
                      ),
                  ],
                  validator: (v) => v == null ? 'Pilih produk' : null,
                  onChanged: (v) {
                    baris.produkId = v;
                    final p = katalog.firstWhere((p) => p.id == v);
                    baris.harga.text = _angka(p.harga);
                    onUbah();
                  },
                ),
              ),
              IconButton(
                tooltip: 'Hapus baris',
                onPressed: bisaHapus ? onHapus : null,
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: baris.qty,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText:
                        'Jumlah${produk == null ? '' : ' (${produk.satuan})'}',
                  ),
                  validator: (v) =>
                      (double.tryParse((v ?? '').trim().replaceAll(',', '.')) ??
                              0) >
                          0
                      ? null
                      : 'Isi jumlah',
                  onChanged: (_) => onUbah(),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextFormField(
                  controller: baris.harga,
                  readOnly: true,
                  decoration: InputDecoration(
                    labelText: (produk?.kampanye ?? false)
                        ? 'Harga kampanye'
                        : 'Harga cabang',
                    prefixText: 'Rp ',
                  ),
                  validator: (v) =>
                      double.tryParse((v ?? '').trim().replaceAll(',', '.')) ==
                          null
                      ? 'Isi harga'
                      : null,
                  onChanged: (_) => onUbah(),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Subtotal ${rupiahPenuh(baris.qtyNilai * baris.hargaNilai)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
