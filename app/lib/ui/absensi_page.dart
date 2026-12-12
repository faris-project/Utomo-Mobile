import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/lokasi_aman.dart';
import '../models/models.dart';
import '../providers.dart';
import 'format.dart';
import 'komponen.dart';
import 'theme.dart';

String _jam(DateTime t) => DateFormat('HH:mm').format(t);

/// Kartu clock in/out di Beranda untuk sales, supervisor, dan BM.
class AbsensiCard extends ConsumerStatefulWidget {
  const AbsensiCard({super.key});

  @override
  ConsumerState<AbsensiCard> createState() => _AbsensiCardState();
}

class _AbsensiCardState extends ConsumerState<AbsensiCard> {
  bool _sibuk = false;

  Future<void> _tekan(Absensi? hariIni) async {
    final profile = ref.read(sessionProvider).value;
    if (profile == null) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sibuk = true);
    try {
      final lokasi = await ambilLokasi();
      final repo = ref.read(repositoryProvider);
      if (hariIni == null) {
        await repo.clockIn(lokasi, profile);
      } else {
        await repo.clockOut(lokasi, profile);
      }
      ref
        ..invalidate(absensiHariIniProvider)
        ..invalidate(riwayatAbsensiProvider);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            hariIni == null ? 'Clock in tercatat.' : 'Clock out tercatat.',
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(absensiHariIniProvider);
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: KartuHidup(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: data.when(
            loading: () => const Text('Memuat absensi…'),
            error: (e, _) => Row(
              children: [
                const Expanded(child: Text('Gagal memuat absensi.')),
                TextButton(
                  onPressed: () => ref.invalidate(absensiHariIniProvider),
                  child: const Text('Coba lagi'),
                ),
              ],
            ),
            data: (a) {
              final selesai = a?.keluar != null;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Absensi hari ini', style: t.titleSmall),
                            Text(
                              a == null
                                  ? 'Belum clock in'
                                  : selesai
                                  ? 'Masuk ${_jam(a.masuk)} · keluar ${_jam(a.keluar!)}'
                                  : 'Bekerja sejak ${_jam(a.masuk)}',
                              style: t.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      if (!selesai)
                        FilledButton(
                          onPressed: _sibuk ? null : () => _tekan(a),
                          child: Text(a == null ? 'Clock in' : 'Clock out'),
                        ),
                    ],
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => const RiwayatKehadiranPage(),
                        ),
                      ),
                      child: const Text('Riwayat'),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Riwayat absensi dan kunjungan. Supervisor dan BM bisa beralih ke tim di bawahnya.
class RiwayatKehadiranPage extends ConsumerStatefulWidget {
  const RiwayatKehadiranPage({super.key});

  @override
  ConsumerState<RiwayatKehadiranPage> createState() => _RiwayatKehadiranState();
}

class _RiwayatKehadiranState extends ConsumerState<RiwayatKehadiranPage> {
  bool _tim = false;

  @override
  Widget build(BuildContext context) {
    final bisaTim = ref.watch(sessionProvider).value?.role.lihatTim ?? false;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Riwayat'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Absensi'),
              Tab(text: 'Kunjungan'),
            ],
          ),
        ),
        body: Column(
          children: [
            if (bisaTim)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Saya')),
                    ButtonSegment(value: true, label: Text('Tim')),
                  ],
                  selected: {_tim},
                  onSelectionChanged: (s) => setState(() => _tim = s.first),
                ),
              ),
            Expanded(
              child: TabBarView(
                children: [
                  _DaftarAbsensi(tim: _tim),
                  _DaftarKunjungan(tim: _tim),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _tinjau(BuildContext context, List<String> tanda) => tanda.isEmpty
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.only(top: 2),
        child: LabelStatus(
          'Perlu ditinjau: ${tanda.map(artiTanda).join(', ')}',
          warnaPerhatian,
        ),
      );

class _DaftarAbsensi extends ConsumerWidget {
  const _DaftarAbsensi({required this.tim});
  final bool tim;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(riwayatAbsensiProvider(tim));
    final t = Theme.of(context).textTheme;
    return data.when(
      loading: () => const RangkaDaftar(),
      error: (e, _) => StatusError(
        apa: 'riwayat absensi',
        error: e,
        onCoba: () => ref.invalidate(riwayatAbsensiProvider),
      ),
      data: (rows) => rows.isEmpty
          ? StatusKosong(
              judul: 'Belum ada absensi',
              pesan: tim
                  ? 'Tim Anda belum clock in.'
                  : 'Clock in dari Beranda.',
            )
          : KolomTengah(
              child: ListView(
                children: [
                  for (final a in rows)
                    ListTile(
                      title: Text(
                        tim
                            ? '${a.nama} · ${tanggalPendek(a.tanggal)}'
                            : tanggalPendek(a.tanggal),
                        style: t.titleSmall,
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Masuk ${_jam(a.masuk)} · ${a.keluar == null ? 'belum keluar' : 'keluar ${_jam(a.keluar!)}'}',
                            style: t.bodySmall,
                          ),
                          _tinjau(context, a.tanda),
                        ],
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

class _DaftarKunjungan extends ConsumerWidget {
  const _DaftarKunjungan({required this.tim});
  final bool tim;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(riwayatKunjunganProvider(tim));
    final t = Theme.of(context).textTheme;
    return data.when(
      loading: () => const RangkaDaftar(),
      error: (e, _) => StatusError(
        apa: 'riwayat kunjungan',
        error: e,
        onCoba: () => ref.invalidate(riwayatKunjunganProvider),
      ),
      data: (rows) => rows.isEmpty
          ? const StatusKosong(
              judul: 'Belum ada kunjungan',
              pesan: 'Check-in dari detail customer.',
            )
          : KolomTengah(
              child: ListView(
                children: [
                  for (final k in rows)
                    ListTile(
                      title: Text(
                        tim
                            ? '${k.salesNama} · ${k.customerNama}'
                            : k.customerNama,
                        style: t.titleSmall,
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${tanggalPendek(k.waktu)} ${_jam(k.waktu)}'
                            '${k.jarakM == null ? '' : ' · ${k.jarakM!.round()} m dari customer'}',
                            style: t.bodySmall,
                          ),
                          _tinjau(context, k.tanda),
                        ],
                      ),
                      trailing: LabelStatus(
                        k.valid ? 'Valid' : 'Tidak valid',
                        k.valid ? warnaBaik : warnaNetral,
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
