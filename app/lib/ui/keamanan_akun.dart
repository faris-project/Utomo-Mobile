import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../providers.dart';

/// Ganti sandi sendiri. [wajib] = sandi awal buatan admin: tak bisa ditutup, hanya ganti atau keluar.
class DialogGantiSandi extends ConsumerStatefulWidget {
  const DialogGantiSandi({super.key, this.wajib = false});
  final bool wajib;

  @override
  ConsumerState<DialogGantiSandi> createState() => _DialogGantiSandiState();
}

class _DialogGantiSandiState extends ConsumerState<DialogGantiSandi> {
  final _lama = TextEditingController();
  final _baru = TextEditingController();
  final _ulang = TextEditingController();
  String? _salah;
  bool _kerja = false;

  @override
  void dispose() {
    _lama.dispose();
    _baru.dispose();
    _ulang.dispose();
    super.dispose();
  }

  Future<void> _simpan() async {
    if (_baru.text.length < 12) {
      setState(() => _salah = 'Sandi baru minimal 12 karakter');
      return;
    }
    if (_baru.text != _ulang.text) {
      setState(() => _salah = 'Pengulangan sandi tidak sama');
      return;
    }
    setState(() {
      _salah = null;
      _kerja = true;
    });
    try {
      await ref.read(repositoryProvider).gantiSandi(_lama.text, _baru.text);
      ref.invalidate(harusGantiSandiProvider);
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Sandi diganti')));
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _kerja = false;
          _salah = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !widget.wajib,
    child: AlertDialog(
      title: Text(widget.wajib ? 'Ganti sandi awal' : 'Ganti sandi'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.wajib)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Sandi ini dibuat admin. Ganti dengan sandi yang hanya Anda ketahui.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            TextField(
              controller: _lama,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Sandi sekarang'),
            ),
            TextField(
              controller: _baru,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Sandi baru (minimal 12 karakter)',
              ),
            ),
            TextField(
              controller: _ulang,
              obscureText: true,
              decoration: InputDecoration(
                labelText: 'Ulangi sandi baru',
                errorText: _salah,
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.wajib)
          TextButton(
            onPressed: _kerja
                ? null
                : () => ref.read(sessionProvider.notifier).logout(),
            child: const Text('Keluar'),
          )
        else
          TextButton(
            onPressed: _kerja ? null : () => Navigator.pop(context),
            child: const Text('Batal'),
          ),
        FilledButton(
          onPressed: _kerja ? null : _simpan,
          child: const Text('Simpan'),
        ),
      ],
    ),
  );
}

/// Jejak perubahan akun: siapa menambah, mengubah peran, cabang, username, status, dan kapan.
class DialogRiwayatAkun extends ConsumerWidget {
  const DialogRiwayatAkun({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(logAkunProvider);
    final fmt = DateFormat('d MMM yyyy HH:mm', 'id_ID');
    return AlertDialog(
      title: const Text('Riwayat akun'),
      content: SizedBox(
        width: 460,
        child: data.when(
          loading: () => const SizedBox(
            height: 80,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Text('Gagal memuat: $e'),
          data: (rows) => rows.isEmpty
              ? const Text('Belum ada perubahan akun yang tercatat.')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final r in rows)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${r.nama}: ${r.ringkas}'),
                        subtitle: Text(
                          '${fmt.format(r.waktu)} · ${r.olehNama ?? 'sistem'}',
                        ),
                      ),
                  ],
                ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Tutup'),
        ),
      ],
    );
  }
}
