import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/karyawan.dart';
import '../providers.dart';
import 'format.dart';
import 'komponen.dart';
import 'theme.dart';

/// Daftar surat peringatan satu karyawan di halaman detailnya. [bisaKelola] hanya untuk
/// Owner dan HR sesuai cakupan, dan bukan untuk diri sendiri; server tetap memeriksa.
class KartuSuratPeringatan extends ConsumerWidget {
  const KartuSuratPeringatan({
    super.key,
    required this.profileId,
    required this.nama,
    required this.bisaKelola,
    this.sembunyiKosong = false,
  });
  final bool sembunyiKosong;
  final String profileId;
  final String nama;
  final bool bisaKelola;

  Future<void> _jalankan(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function() aksi,
    String berhasil,
  ) async {
    final pesan = ScaffoldMessenger.of(context);
    try {
      await aksi();
      ref.invalidate(suratPeringatanProvider(profileId));
      pesan.showSnackBar(SnackBar(content: Text(berhasil)));
    } catch (e) {
      pesan.showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final data = ref.watch(suratPeringatanProvider(profileId));
    final sekarang = DateTime.now();
    if (sembunyiKosong && (data.value?.isEmpty ?? true)) {
      return const SizedBox.shrink();
    }
    return KartuHidup(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('Surat peringatan', style: t.titleSmall)),
                if (bisaKelola)
                  TextButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Terbitkan'),
                    onPressed: () async {
                      final h = await showDialog<_Isian>(
                        context: context,
                        builder: (_) => _DialogTerbitkan(
                          nama: nama,
                          dimiliki: {
                            for (final s
                                in data.value ?? const <SuratPeringatan>[])
                              if (!s.dibatalkan) s.jenis,
                          },
                        ),
                      );
                      if (h == null || !context.mounted) return;
                      await _jalankan(
                        context,
                        ref,
                        () => ref
                            .read(repositoryProvider)
                            .terbitkanPeringatan(
                              profileId,
                              h.jenis,
                              h.alasan,
                              h.tanggal,
                            ),
                        'Surat peringatan diterbitkan',
                      );
                    },
                  ),
              ],
            ),
            data.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: LinearProgressIndicator(),
              ),
              error: (e, _) => Text('Gagal memuat: $e', style: t.bodySmall),
              data: (rows) {
                if (rows.isEmpty) {
                  return Text(
                    'Belum ada surat peringatan.',
                    style: t.bodyMedium?.copyWith(color: warnaNetral),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final s in rows)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(s.jenisNama, style: t.labelLarge),
                                if (s.dibatalkan)
                                  const LabelStatus('Dibatalkan', warnaNetral)
                                else if (s.masihBerlaku(sekarang))
                                  const LabelStatus('Berlaku', warnaBuruk)
                                else
                                  const LabelStatus('Kedaluwarsa', warnaNetral),
                              ],
                            ),
                            Text(
                              '${tanggalPendek(s.tanggal)} · berlaku sampai ${tanggalPendek(s.berlakuSampai)} · oleh ${s.penerbitNama}',
                              style: t.bodySmall,
                            ),
                            const SizedBox(height: 2),
                            Text(s.alasan, style: t.bodyMedium),
                            if (s.dibatalkan)
                              Text(
                                'Dibatalkan: ${s.alasanBatal ?? ''}',
                                style: t.bodySmall,
                              ),
                            if (bisaKelola && !s.dibatalkan)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton(
                                  onPressed: () async {
                                    final alasan = await showDialog<String>(
                                      context: context,
                                      builder: (_) => const _DialogBatal(),
                                    );
                                    if (alasan == null || !context.mounted) {
                                      return;
                                    }
                                    await _jalankan(
                                      context,
                                      ref,
                                      () => ref
                                          .read(repositoryProvider)
                                          .batalkanPeringatan(s.id, alasan),
                                      'Surat dibatalkan',
                                    );
                                  },
                                  child: const Text('Batalkan surat'),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Isian {
  const _Isian(this.jenis, this.alasan, this.tanggal);
  final String jenis;
  final String alasan;
  final DateTime tanggal;
}

class _DialogTerbitkan extends ConsumerStatefulWidget {
  const _DialogTerbitkan({required this.nama, required this.dimiliki});
  final String nama;

  /// Kode jenis yang sudah pernah diterbitkan (tidak dibatalkan) untuk karyawan ini.
  final Set<String> dimiliki;

  @override
  ConsumerState<_DialogTerbitkan> createState() => _DialogTerbitkanState();
}

class _DialogTerbitkanState extends ConsumerState<_DialogTerbitkan> {
  final _alasan = TextEditingController();
  String? _jenis;
  DateTime _tanggal = DateTime.now();

  @override
  void dispose() {
    _alasan.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final jenis = [
      for (final j
          in ref.watch(jenisPeringatanProvider).value ??
              const <JenisPeringatan>[])
        if (j.aktif) j,
    ];
    final siap = _jenis != null && _alasan.text.trim().length >= 10;
    // Urutan jenis dari tabel; peringatan hanya, tidak memblokir.
    final idx = jenis.indexWhere((j) => j.kode == _jenis);
    final melompat =
        idx > 0 &&
        !jenis.take(idx).any((j) => widget.dimiliki.contains(j.kode));
    return AlertDialog(
      title: Text('Peringatan untuk ${widget.nama}'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _jenis,
              decoration: const InputDecoration(labelText: 'Jenis'),
              items: [
                for (final j in jenis)
                  DropdownMenuItem(
                    value: j.kode,
                    child: Text('${j.nama} (${j.berlakuHari} hari)'),
                  ),
              ],
              onChanged: (v) => setState(() => _jenis = v),
            ),
            if (melompat)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${widget.nama} belum pernah menerima peringatan di bawah jenis ini. '
                  'Tetap bisa diterbitkan.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: warnaBuruk),
                ),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _alasan,
              minLines: 3,
              maxLines: 5,
              maxLength: 500,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Alasan',
                helperText: 'Minimal 10 karakter',
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.event_outlined),
                label: Text('Tanggal ${tanggalPendek(_tanggal)}'),
                onPressed: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _tanggal,
                    firstDate: DateTime.now().subtract(
                      const Duration(days: 90),
                    ),
                    lastDate: DateTime.now(),
                  );
                  if (d != null) setState(() => _tanggal = d);
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: siap
              ? () => Navigator.pop(
                  context,
                  _Isian(_jenis!, _alasan.text.trim(), _tanggal),
                )
              : null,
          child: const Text('Terbitkan'),
        ),
      ],
    );
  }
}

class _DialogBatal extends StatefulWidget {
  const _DialogBatal();

  @override
  State<_DialogBatal> createState() => _DialogBatalState();
}

class _DialogBatalState extends State<_DialogBatal> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Batalkan surat'),
    content: TextField(
      controller: _c,
      autofocus: true,
      maxLength: 300,
      onChanged: (_) => setState(() {}),
      decoration: const InputDecoration(labelText: 'Alasan pembatalan'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Kembali'),
      ),
      FilledButton(
        onPressed: _c.text.trim().length >= 5
            ? () => Navigator.pop(context, _c.text.trim())
            : null,
        child: const Text('Batalkan surat'),
      ),
    ],
  );
}
