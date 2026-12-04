import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../models/models.dart';
import 'komponen.dart';

/// Atur sales berada di bawah supervisor mana. Dasar visibilitas customer, pesanan, dan riwayat tim.
class PenugasanTimPage extends ConsumerWidget {
  const PenugasanTimPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(semuaTimProvider);
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Tim sales')),
      body: data.when(
        loading: () => const RangkaDaftar(),
        error: (e, _) => StatusError(
          apa: 'tim sales',
          error: e,
          onCoba: () => ref.invalidate(semuaTimProvider),
        ),
        data: (rows) {
          final spv = rows.where((r) => r.role == UserRole.supervisor).toList();
          final sales = rows.where((r) => r.role == UserRole.sales).toList();
          if (sales.isEmpty) {
            return const StatusKosong(
              judul: 'Belum ada sales',
              pesan: 'Tambahkan user dengan peran sales lebih dulu.',
            );
          }
          return KolomTengah(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Supervisor hanya melihat customer, pesanan, dan riwayat sales di bawahnya. Sales tanpa supervisor hanya terlihat oleh BM dan owner.',
                  style: t.bodySmall,
                ),
                const SizedBox(height: 8),
                for (final s in sales)
                  ListTile(
                    title: Text(s.nama, style: t.titleSmall),
                    trailing: DropdownButton<String?>(
                      value: spv.any((p) => p.id == s.atasanId)
                          ? s.atasanId
                          : null,
                      hint: const Text('Pilih supervisor'),
                      items: [
                        const DropdownMenuItem(
                          value: null,
                          child: Text('Tanpa supervisor'),
                        ),
                        for (final p in spv)
                          DropdownMenuItem(value: p.id, child: Text(p.nama)),
                      ],
                      onChanged: (v) async {
                        final messenger = ScaffoldMessenger.of(context);
                        try {
                          await ref.read(repositoryProvider).setAtasan(s.id, v);
                          ref.invalidate(semuaTimProvider);
                        } catch (e) {
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                'Gagal menyimpan: ${e.toString().replaceFirst('Exception: ', '')}',
                              ),
                            ),
                          );
                        }
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
