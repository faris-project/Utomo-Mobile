import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../models/cuti.dart';
import '../models/models.dart';
import '../providers.dart';
import 'komponen.dart';
import 'theme.dart';

String _tgl(DateTime d) => DateFormat('d MMM yyyy', 'id_ID').format(d);

String _rentang(PengajuanCuti c) => c.mulai == c.selesai
    ? _tgl(c.mulai)
    : '${_tgl(c.mulai)} - ${_tgl(c.selesai)}';

Color _warna(StatusCuti s) => switch (s) {
  StatusCuti.disetujui => warnaBaik,
  StatusCuti.ditolak => warnaBuruk,
  StatusCuti.menunggu => warnaPerhatian,
  StatusCuti.dibatalkan => warnaNetral,
};

Future<void> _jalankan(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function() kerja,
  String berhasil,
) async {
  final pesan = ScaffoldMessenger.of(context);
  try {
    await kerja();
    ref
      ..invalidate(pengajuanCutiProvider)
      ..invalidate(saldoCutiProvider)
      ..invalidate(rekapKehadiranProvider);
    pesan.showSnackBar(SnackBar(content: Text(berhasil)));
  } catch (e) {
    pesan.showSnackBar(
      SnackBar(
        content: Text('Gagal: ${e.toString().replaceFirst('Exception: ', '')}'),
      ),
    );
  }
}

/// Peran yang memutuskan cuti anak buahnya (mirror `private.pemutus_cuti`; yang menjaga database).
bool bisaPutusCuti(UserRole r) =>
    r == UserRole.owner ||
    r == UserRole.branchManager ||
    r == UserRole.supervisor;

enum _Tab { saya, putus, semua }

/// Cuti, sakit, dan izin: ajukan sendiri, putuskan pengajuan bawahan, dan (HR) lihat semuanya.
class CutiPage extends ConsumerStatefulWidget {
  const CutiPage({super.key});

  @override
  ConsumerState<CutiPage> createState() => _CutiPageState();
}

class _CutiPageState extends ConsumerState<CutiPage> {
  _Tab? _tab;

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider).value;
    final semua = ref.watch(pengajuanCutiProvider);
    if (me == null) return const SizedBox.shrink();
    final tabs = [
      if (me.role != UserRole.owner) _Tab.saya,
      if (bisaPutusCuti(me.role)) _Tab.putus,
      if (me.role == UserRole.hr) _Tab.semua,
    ];
    final tab = tabs.contains(_tab) ? _tab! : tabs.first;
    return semua.when(
      loading: () => const RangkaDaftar(),
      error: (e, _) => StatusError(
        apa: 'data cuti',
        error: e,
        onCoba: () => ref.invalidate(pengajuanCutiProvider),
      ),
      data: (rows) {
        final antre = rows
            .where(
              (c) => c.status == StatusCuti.menunggu && c.profileId != me.id,
            )
            .length;
        return KolomTengah(
          lebarMaks: 800,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (tabs.length > 1)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: SegmentedButton<_Tab>(
                    showSelectedIcon: false,
                    segments: [
                      for (final x in tabs)
                        ButtonSegment(
                          value: x,
                          label: Text(switch (x) {
                            _Tab.saya => 'Saya',
                            _Tab.putus =>
                              antre > 0
                                  ? 'Perlu keputusan ($antre)'
                                  : 'Perlu keputusan',
                            _Tab.semua => 'Semua',
                          }),
                        ),
                    ],
                    selected: {tab},
                    onSelectionChanged: (s) => setState(() => _tab = s.first),
                  ),
                ),
              ...switch (tab) {
                _Tab.saya => _saya(context, rows, me),
                _Tab.putus => _putus(context, rows, me),
                _Tab.semua => _semua(context, rows),
              },
            ],
          ),
        );
      },
    );
  }

  List<Widget> _saya(
    BuildContext context,
    List<PengajuanCuti> rows,
    Profile me,
  ) {
    final t = Theme.of(context).textTheme;
    final saldo = ref.watch(saldoCutiProvider).value;
    final milik = rows.where((c) => c.profileId == me.id).toList();
    return [
      KartuHidup(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Sisa cuti tahun ini', style: t.titleSmall),
                  ),
                  FilledButton(onPressed: _form, child: const Text('Ajukan')),
                ],
              ),
              if (saldo == null)
                Text('-', style: t.titleLarge)
              else
                for (final s in saldo)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                s.nama,
                                style: s.kode == 'cuti'
                                    ? t.titleSmall
                                    : t.bodyMedium,
                              ),
                            ),
                            Text(
                              '${s.sisa} / ${s.jatah} hari',
                              style: t.bodyMedium,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        LinearProgressIndicator(
                          value: s.jatah == 0 ? 0 : s.sisa / s.jatah,
                          minHeight: 6,
                          borderRadius: BorderRadius.circular(3),
                          color: warnaBaik,
                          backgroundColor: const Color(0xFFE6E8EA),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ),
      if (milik.isEmpty)
        const StatusKosong(
          judul: 'Belum ada pengajuan',
          pesan: 'Cuti, sakit, dan izin yang Anda ajukan muncul di sini.',
        ),
      for (final c in milik) _Kartu(c, aksi: _batalTombol(c)),
    ];
  }

  Widget? _batalTombol(PengajuanCuti c) {
    final bisa =
        c.status == StatusCuti.menunggu ||
        (c.status == StatusCuti.disetujui && c.mulai.isAfter(DateTime.now()));
    if (!bisa) return null;
    return OutlinedButton(
      onPressed: () => _jalankan(
        context,
        ref,
        () => ref.read(repositoryProvider).batalkanCuti(c.id),
        'Pengajuan dibatalkan',
      ),
      child: const Text('Batalkan'),
    );
  }

  List<Widget> _putus(
    BuildContext context,
    List<PengajuanCuti> rows,
    Profile me,
  ) {
    final orang = rows.where((c) => c.profileId != me.id).toList();
    final menunggu = orang.where((c) => c.status == StatusCuti.menunggu);
    final lain = orang.where((c) => c.status != StatusCuti.menunggu).take(20);
    if (orang.isEmpty) {
      return const [
        StatusKosong(
          judul: 'Tidak ada pengajuan',
          pesan: 'Pengajuan cuti dan izin dari tim Anda muncul di sini.',
        ),
      ];
    }
    return [
      for (final c in menunggu)
        _Kartu(
          c,
          tampilNama: true,
          aksi: Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: () => _putusan(c, true),
                child: const Text('Setujui'),
              ),
              OutlinedButton(
                onPressed: () => _putusan(c, false),
                child: const Text('Tolak'),
              ),
            ],
          ),
        ),
      for (final c in lain) _Kartu(c, tampilNama: true),
    ];
  }

  List<Widget> _semua(BuildContext context, List<PengajuanCuti> rows) => [
    if (rows.isEmpty)
      const StatusKosong(
        judul: 'Belum ada pengajuan',
        pesan: 'Pengajuan karyawan dalam cakupan HR muncul di sini.',
      ),
    for (final c in rows) _Kartu(c, tampilNama: true),
  ];

  Future<void> _putusan(PengajuanCuti c, bool setuju) async {
    String? catatan;
    if (!setuju) {
      catatan = await showDialog<String>(
        context: context,
        builder: (_) => const DialogTeks(
          judul: 'Tolak pengajuan',
          label: 'Alasan penolakan',
          aksi: 'Tolak',
        ),
      );
      if (catatan == null || !mounted) return;
    }
    await _jalankan(
      context,
      ref,
      () => ref
          .read(repositoryProvider)
          .putuskanCuti(c.id, setuju, catatan: catatan),
      setuju ? 'Pengajuan disetujui' : 'Pengajuan ditolak',
    );
  }

  Future<void> _form() async {
    // Daftar jenis dimuat dulu; tanpa ini dialog pertama terbuka dengan pilihan kosong.
    await ref.read(jenisCutiProvider.future);
    if (!mounted) return;
    final hasil = await showDialog<_Isian>(
      context: context,
      builder: (_) => const _FormCuti(),
    );
    if (hasil == null || !mounted) return;
    await _jalankan(
      context,
      ref,
      () => ref
          .read(repositoryProvider)
          .ajukanCuti(hasil.jenis, hasil.mulai, hasil.selesai, hasil.alasan),
      'Pengajuan dikirim',
    );
  }
}

class _Kartu extends ConsumerWidget {
  const _Kartu(this.c, {this.tampilNama = false, this.aksi});
  final PengajuanCuti c;
  final bool tampilNama;
  final Widget? aksi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final jenis =
        ref
            .watch(jenisCutiProvider)
            .value
            ?.where((j) => j.kode == c.jenis)
            .firstOrNull
            ?.nama ??
        c.jenis;
    return KartuHidup(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    tampilNama ? '${c.nama}: $jenis' : jenis,
                    style: t.titleSmall,
                  ),
                ),
                LabelStatus(c.status.label, _warna(c.status)),
              ],
            ),
            const SizedBox(height: 4),
            Text('${_rentang(c)} (${c.hari} hari kerja)', style: t.bodyMedium),
            Text(c.alasan, style: t.bodySmall),
            if (c.catatan != null)
              Text('Catatan: ${c.catatan}', style: t.bodySmall),
            if (aksi != null) ...[const SizedBox(height: 8), aksi!],
          ],
        ),
      ),
    );
  }
}

class _Isian {
  const _Isian(this.jenis, this.mulai, this.selesai, this.alasan);
  final String jenis;
  final DateTime mulai;
  final DateTime selesai;
  final String alasan;
}

class _FormCuti extends ConsumerStatefulWidget {
  const _FormCuti();

  @override
  ConsumerState<_FormCuti> createState() => _FormCutiState();
}

class _FormCutiState extends ConsumerState<_FormCuti> {
  String _jenis = 'cuti';
  List<JenisCuti> get _daftar =>
      (ref.watch(jenisCutiProvider).value ?? const <JenisCuti>[])
          .where((j) => j.aktif)
          .toList();
  int get _mundur =>
      _daftar.where((j) => j.kode == _jenis).firstOrNull?.maksMundur ?? 0;
  DateTime _mulai = DateTime.now().add(const Duration(days: 1));
  DateTime? _selesai;
  final _alasan = TextEditingController();
  String? _salah;

  @override
  void dispose() {
    _alasan.dispose();
    super.dispose();
  }

  Future<void> _pilih(bool awal) async {
    final sekarang = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: awal ? _mulai : (_selesai ?? _mulai),
      firstDate: DateTime(
        sekarang.year,
        sekarang.month,
        sekarang.day,
      ).subtract(Duration(days: _mundur)),
      lastDate: sekarang.add(const Duration(days: 365)),
    );
    if (d == null) return;
    setState(() {
      if (awal) {
        _mulai = d;
        if (_selesai != null && _selesai!.isBefore(d)) _selesai = d;
      } else {
        _selesai = d;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final selesai = _selesai ?? _mulai;
    return AlertDialog(
      title: const Text('Ajukan cuti atau izin'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _jenis,
              decoration: const InputDecoration(labelText: 'Jenis'),
              items: [
                for (final j in _daftar)
                  DropdownMenuItem(value: j.kode, child: Text(j.nama)),
              ],
              onChanged: (v) => setState(() => _jenis = v ?? _jenis),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => _pilih(true),
                  child: Text('Mulai: ${_tgl(_mulai)}'),
                ),
                OutlinedButton(
                  onPressed: () => _pilih(false),
                  child: Text('Selesai: ${_tgl(selesai)}'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${hariKerja(_mulai, selesai)} hari kerja (Senin sampai Sabtu)',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _alasan,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'Alasan',
                errorText: _salah,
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
          onPressed: () {
            if (_alasan.text.trim().isEmpty) {
              setState(() => _salah = 'Isi alasan');
              return;
            }
            Navigator.pop(
              context,
              _Isian(_jenis, _mulai, selesai, _alasan.text.trim()),
            );
          },
          child: const Text('Ajukan'),
        ),
      ],
    );
  }
}

/// Rekap kehadiran per bulan untuk HR, Owner, BM, dan supervisor.
class RekapKehadiranPage extends ConsumerStatefulWidget {
  const RekapKehadiranPage({super.key});

  @override
  ConsumerState<RekapKehadiranPage> createState() => _RekapKehadiranPageState();
}

class _RekapKehadiranPageState extends ConsumerState<RekapKehadiranPage> {
  late DateTime _bulan = DateTime(DateTime.now().year, DateTime.now().month);

  void _geser(int n) =>
      setState(() => _bulan = DateTime(_bulan.year, _bulan.month + n));

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final rekap = ref.watch(rekapKehadiranProvider(_bulan));
    final bulanIni = DateTime(DateTime.now().year, DateTime.now().month);
    return KolomTengah(
      lebarMaks: 1100,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Bulan sebelumnya',
                onPressed: () => _geser(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  DateFormat('MMMM yyyy', 'id_ID').format(_bulan),
                  textAlign: TextAlign.center,
                  style: t.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Bulan berikutnya',
                onPressed: _bulan.isBefore(bulanIni) ? () => _geser(1) : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          rekap.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => StatusError(
              apa: 'rekap kehadiran',
              error: e,
              onCoba: () => ref.invalidate(rekapKehadiranProvider(_bulan)),
            ),
            data: (rows) {
              if (rows.isEmpty) {
                return const StatusKosong(
                  judul: 'Tidak ada data',
                  pesan: 'Belum ada karyawan dalam cakupan Anda.',
                );
              }
              final lebar = MediaQuery.sizeOf(context).width >= 760;
              final me = ref.watch(sessionProvider).value;
              final bisaJatah =
                  me != null &&
                  (me.role == UserRole.owner || me.role == UserRole.hr);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.copy_outlined),
                      label: const Text('Salin sebagai CSV'),
                      onPressed: () async {
                        final pesan = ScaffoldMessenger.of(context);
                        await Clipboard.setData(
                          ClipboardData(
                            text: [
                              RekapHadir.kepalaCsv,
                              ...rows.map((r) => r.barisCsv),
                            ].join('\n'),
                          ),
                        );
                        pesan.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Rekap disalin. Tempel di Excel atau Sheets.',
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (bisaJatah)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        'Ketuk nama karyawan untuk mengatur jatah cutinya.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  if (lebar)
                    _Tabel(
                      rows,
                      onTap: bisaJatah ? (r) => _bukaJatah(context, r) : null,
                    )
                  else
                    ...rows.map(
                      (r) => _KartuRekap(
                        r,
                        onTap: bisaJatah ? (r) => _bukaJatah(context, r) : null,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

void _bukaJatah(BuildContext context, RekapHadir r) => showDialog<void>(
  context: context,
  builder: (_) => _DialogJatah(r.profileId, r.nama),
);

class _Tabel extends StatelessWidget {
  const _Tabel(this.rows, {this.onTap});
  final List<RekapHadir> rows;
  final void Function(RekapHadir)? onTap;

  @override
  Widget build(BuildContext context) {
    return KartuHidup(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columns: const [
            DataColumn(label: Text('Nama')),
            DataColumn(label: Text('Cabang')),
            DataColumn(label: Text('Hari kerja'), numeric: true),
            DataColumn(label: Text('Hadir'), numeric: true),
            DataColumn(label: Text('Cuti'), numeric: true),
            DataColumn(label: Text('Sakit'), numeric: true),
            DataColumn(label: Text('Izin'), numeric: true),
            DataColumn(label: Text('Alpa'), numeric: true),
            DataColumn(label: Text('Terlambat'), numeric: true),
            DataColumn(label: Text('Perlu tinjau'), numeric: true),
          ],
          rows: [
            for (final r in rows)
              DataRow(
                cells: [
                  DataCell(
                    Text('${r.nama} (${r.role.label})'),
                    onTap: onTap == null ? null : () => onTap!(r),
                  ),
                  DataCell(Text(r.cabangNama ?? 'Pusat')),
                  DataCell(Text('${r.hariKerja}')),
                  DataCell(Text('${r.hadir}')),
                  DataCell(Text('${r.cuti}')),
                  DataCell(Text('${r.sakit}')),
                  DataCell(Text('${r.izin}')),
                  DataCell(
                    Text(
                      '${r.alpa}',
                      style: r.alpa > 0
                          ? const TextStyle(color: warnaBuruk)
                          : null,
                    ),
                  ),
                  DataCell(Text('${r.terlambat}')),
                  DataCell(Text('${r.perluTinjau}')),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _KartuRekap extends StatelessWidget {
  const _KartuRekap(this.r, {this.onTap});
  final RekapHadir r;
  final void Function(RekapHadir)? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget angka(String label, int n, {Color? warna}) => SizedBox(
      width: 72,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: t.bodySmall),
          Text('$n', style: t.titleMedium?.copyWith(color: warna)),
        ],
      ),
    );
    return KartuHidup(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap == null ? null : () => onTap!(r),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(r.nama, style: t.titleSmall),
              Text(
                '${r.role.label} · ${r.cabangNama ?? 'Pusat'}',
                style: t.bodySmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                runSpacing: 8,
                children: [
                  angka('Hadir', r.hadir),
                  angka('Cuti', r.cuti),
                  angka('Sakit', r.sakit),
                  angka('Izin', r.izin),
                  angka('Alpa', r.alpa, warna: r.alpa > 0 ? warnaBuruk : null),
                  angka('Telat', r.terlambat),
                  angka('Tinjau', r.perluTinjau),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

bool bisaAturKantor(Profile? me) =>
    me != null &&
    (me.role == UserRole.owner ||
        (me.role == UserRole.hr && me.cabangId == null));

/// Jam masuk dan toleransi tiap cabang; dasar hitung terlambat di rekap.
class DialogJamKerja extends ConsumerWidget {
  const DialogJamKerja({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(jamKerjaProvider);
    Future<void> ubah(JamKerja j) async {
      final pesan = ScaffoldMessenger.of(context);
      final hasil = await showDialog<(TimeOfDay, int)>(
        context: context,
        builder: (_) => _DialogUbahJam(j),
      );
      if (hasil == null) return;
      try {
        await ref
            .read(repositoryProvider)
            .aturJamKerja(j.cabangId, hasil.$1, hasil.$2);
        ref
          ..invalidate(jamKerjaProvider)
          ..invalidate(rekapKehadiranProvider);
      } catch (e) {
        pesan.showSnackBar(
          SnackBar(
            content: Text(
              'Gagal: ${e.toString().replaceFirst('Exception: ', '')}',
            ),
          ),
        );
      }
    }

    return AlertDialog(
      title: const Text('Jam masuk cabang'),
      content: SizedBox(
        width: 420,
        child: data.when(
          loading: () => const SizedBox(
            height: 80,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Text('Gagal memuat: $e'),
          data: (rows) => ListView(
            shrinkWrap: true,
            children: [
              Text(
                'Terlambat bila absen masuk lewat jam masuk ditambah toleransi.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              for (final j in rows)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(j.cabang),
                  subtitle: Text(
                    '${_jam(j.jamMasuk)}, toleransi ${j.toleransi} menit',
                  ),
                  trailing: IconButton(
                    tooltip: 'Ubah jam ${j.cabang}',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => ubah(j),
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

String _jam(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

class _DialogUbahJam extends StatefulWidget {
  const _DialogUbahJam(this.j);
  final JamKerja j;
  @override
  State<_DialogUbahJam> createState() => _DialogUbahJamState();
}

class _DialogUbahJamState extends State<_DialogUbahJam> {
  late TimeOfDay _jamMasuk = widget.j.jamMasuk;
  late final _tol = TextEditingController(text: '${widget.j.toleransi}');
  @override
  void dispose() {
    _tol.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tol = int.tryParse(_tol.text.trim());
    return AlertDialog(
      title: Text(widget.j.cabang),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OutlinedButton.icon(
            icon: const Icon(Icons.schedule_outlined),
            label: Text('Jam masuk ${_jam(_jamMasuk)}'),
            onPressed: () async {
              final t = await showTimePicker(
                context: context,
                initialTime: _jamMasuk,
              );
              if (t != null) setState(() => _jamMasuk = t);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _tol,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Toleransi (menit, 0 sampai 120)',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: tol == null || tol < 0 || tol > 120
              ? null
              : () => Navigator.pop(context, (_jamMasuk, tol)),
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}

String _angkaAtauKosong(int? n) => n == null ? '' : '$n';

/// Daftar jenis cuti; Owner dan HR pusat menambah, mengubah jatah bawaan, dan menonaktifkan.
class DialogJenisCuti extends ConsumerWidget {
  const DialogJenisCuti({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(jenisCutiProvider);
    Future<void> ubah([JenisCuti? j]) async {
      final pesan = ScaffoldMessenger.of(context);
      final h = await showDialog<JenisCuti>(
        context: context,
        builder: (_) => _DialogUbahJenis(j),
      );
      if (h == null) return;
      try {
        await ref
            .read(repositoryProvider)
            .aturJenisCuti(h.kode, h.nama, h.jatah, h.maksMundur, h.aktif);
        ref
          ..invalidate(jenisCutiProvider)
          ..invalidate(saldoCutiProvider);
      } catch (e) {
        pesan.showSnackBar(
          SnackBar(
            content: Text(
              'Gagal: ${e.toString().replaceFirst('Exception: ', '')}',
            ),
          ),
        );
      }
    }

    return AlertDialog(
      title: const Text('Jenis cuti'),
      content: SizedBox(
        width: 460,
        child: data.when(
          loading: () => const SizedBox(
            height: 80,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Text('Gagal memuat: $e'),
          data: (rows) => ListView(
            shrinkWrap: true,
            children: [
              Text(
                'Jatah bawaan berlaku untuk semua karyawan, dalam hari kerja per tahun. '
                'Kosong berarti tanpa jatah. Kebijakan khusus satu karyawan diatur dari rekap kehadiran.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              for (final j in rows)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(j.aktif ? j.nama : '${j.nama} (nonaktif)'),
                  subtitle: Text(
                    '${j.jatah == null ? 'Tanpa jatah' : 'Jatah ${j.jatah} hari'}'
                    ', boleh dicatat mundur ${j.maksMundur} hari',
                  ),
                  trailing: IconButton(
                    tooltip: 'Ubah ${j.nama}',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => ubah(j),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('Tambah'),
          onPressed: ubah,
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Tutup'),
        ),
      ],
    );
  }
}

class _DialogUbahJenis extends StatefulWidget {
  const _DialogUbahJenis(this.j);
  final JenisCuti? j;
  @override
  State<_DialogUbahJenis> createState() => _DialogUbahJenisState();
}

class _DialogUbahJenisState extends State<_DialogUbahJenis> {
  late final _kode = TextEditingController(text: widget.j?.kode ?? '');
  late final _nama = TextEditingController(text: widget.j?.nama ?? '');
  late final _jatah = TextEditingController(
    text: _angkaAtauKosong(widget.j?.jatah),
  );
  late final _mundur = TextEditingController(
    text: '${widget.j?.maksMundur ?? 0}',
  );
  late bool _aktif = widget.j?.aktif ?? true;
  String? _salah;

  @override
  void dispose() {
    _kode.dispose();
    _nama.dispose();
    _jatah.dispose();
    _mundur.dispose();
    super.dispose();
  }

  void _simpan() {
    final jatah = _jatah.text.trim().isEmpty
        ? null
        : int.tryParse(_jatah.text.trim());
    final mundur = int.tryParse(_mundur.text.trim());
    if (_nama.text.trim().isEmpty ||
        _kode.text.trim().isEmpty ||
        mundur == null ||
        (_jatah.text.trim().isNotEmpty && jatah == null)) {
      setState(
        () => _salah = 'Isi kode, nama, jatah, dan batas mundur dengan angka',
      );
      return;
    }
    Navigator.pop(
      context,
      JenisCuti(
        kode: _kode.text.trim(),
        nama: _nama.text.trim(),
        jatah: jatah,
        maksMundur: mundur,
        aktif: _aktif,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.j == null ? 'Jenis cuti baru' : widget.j!.nama),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _kode,
            enabled: widget.j == null,
            decoration: const InputDecoration(
              labelText: 'Kode (huruf kecil, mis. haji)',
            ),
          ),
          TextField(
            controller: _nama,
            decoration: const InputDecoration(labelText: 'Nama'),
          ),
          TextField(
            controller: _jatah,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Jatah bawaan per tahun (hari, kosong = tanpa jatah)',
            ),
          ),
          TextField(
            controller: _mundur,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Boleh dicatat mundur (hari)',
              errorText: _salah,
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Aktif'),
            value: _aktif,
            onChanged: (v) => setState(() => _aktif = v),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      FilledButton(onPressed: _simpan, child: const Text('Simpan')),
    ],
  );
}

/// Jatah per jenis untuk satu karyawan; HR sesuai cakupan dan Owner boleh menyimpang dari bawaan.
class _DialogJatah extends ConsumerStatefulWidget {
  const _DialogJatah(this.profileId, this.nama);
  final String profileId;
  final String nama;
  @override
  ConsumerState<_DialogJatah> createState() => _DialogJatahState();
}

class _DialogJatahState extends ConsumerState<_DialogJatah> {
  late Future<List<SaldoCuti>> _saldo = ref
      .read(repositoryProvider)
      .saldoCuti(widget.profileId);

  Future<void> _ubah(SaldoCuti s) async {
    final pesan = ScaffoldMessenger.of(context);
    final c = TextEditingController(text: '${s.jatah}');
    final hasil = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('${s.nama}: ${widget.nama}'),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Jatah (hari). Kosong = kembali ke bawaan',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, c.text.trim()),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    c.dispose();
    if (hasil == null) return;
    try {
      await ref
          .read(repositoryProvider)
          .aturJatahKaryawan(widget.profileId, s.kode, int.tryParse(hasil));
      setState(
        () => _saldo = ref.read(repositoryProvider).saldoCuti(widget.profileId),
      );
      ref.invalidate(saldoCutiProvider);
    } catch (e) {
      pesan.showSnackBar(
        SnackBar(
          content: Text(
            'Gagal: ${e.toString().replaceFirst('Exception: ', '')}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Jatah cuti ${widget.nama}'),
    content: SizedBox(
      width: 420,
      child: FutureBuilder<List<SaldoCuti>>(
        future: _saldo,
        builder: (context, snap) {
          if (snap.hasError) return Text('Gagal memuat: ${snap.error}');
          final rows = snap.data;
          if (rows == null) {
            return const SizedBox(
              height: 80,
              child: Center(child: CircularProgressIndicator()),
            );
          }
          return ListView(
            shrinkWrap: true,
            children: [
              for (final s in rows)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.nama),
                  subtitle: Text(
                    'Terpakai ${s.terpakai} dari ${s.jatah} hari'
                    '${s.khusus ? ' (kebijakan khusus)' : ''}',
                  ),
                  trailing: IconButton(
                    tooltip: 'Ubah jatah ${s.nama}',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _ubah(s),
                  ),
                ),
            ],
          );
        },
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

/// Daftar libur nasional; Owner dan HR pusat boleh menambah dan menghapus.
class DialogLibur extends ConsumerWidget {
  const DialogLibur({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider).value;
    final bisaUbah =
        me != null &&
        (me.role == UserRole.owner ||
            (me.role == UserRole.hr && me.cabangId == null));
    final libur = ref.watch(liburNasionalProvider);
    Future<void> kerja(Future<void> Function() f) async {
      final pesan = ScaffoldMessenger.of(context);
      try {
        await f();
        ref
          ..invalidate(liburNasionalProvider)
          ..invalidate(rekapKehadiranProvider)
          ..invalidate(saldoCutiProvider);
      } catch (e) {
        pesan.showSnackBar(
          SnackBar(
            content: Text(
              'Gagal: ${e.toString().replaceFirst('Exception: ', '')}',
            ),
          ),
        );
      }
    }

    return AlertDialog(
      title: const Text('Hari libur nasional'),
      content: SizedBox(
        width: 420,
        child: libur.when(
          loading: () => const SizedBox(
            height: 80,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Text('Gagal memuat: $e'),
          data: (rows) => ListView(
            shrinkWrap: true,
            children: [
              Text(
                'Libur tidak dihitung sebagai hari kerja, jatah cuti, atau alpa.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              for (final l in rows)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(l.nama),
                  subtitle: Text(_tgl(l.tanggal)),
                  trailing: bisaUbah
                      ? IconButton(
                          tooltip: 'Hapus ${l.nama}',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => kerja(
                            () => ref
                                .read(repositoryProvider)
                                .hapusLibur(l.tanggal),
                          ),
                        )
                      : null,
                ),
            ],
          ),
        ),
      ),
      actions: [
        if (bisaUbah)
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Tambah'),
            onPressed: () async {
              final tgl = await showDatePicker(
                context: context,
                initialDate: DateTime.now(),
                firstDate: DateTime(2026),
                lastDate: DateTime(2030),
              );
              if (tgl == null || !context.mounted) return;
              final nama = await showDialog<String>(
                context: context,
                builder: (_) => const _DialogNamaLibur(),
              );
              if (nama == null) return;
              await kerja(
                () => ref.read(repositoryProvider).tambahLibur(tgl, nama),
              );
            },
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Tutup'),
        ),
      ],
    );
  }
}

class _DialogNamaLibur extends StatefulWidget {
  const _DialogNamaLibur();
  @override
  State<_DialogNamaLibur> createState() => _DialogNamaLiburState();
}

class _DialogNamaLiburState extends State<_DialogNamaLibur> {
  final _c = TextEditingController();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Nama hari libur'),
    content: TextField(
      controller: _c,
      autofocus: true,
      decoration: const InputDecoration(labelText: 'Nama, mis. Idul Fitri'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _c.text),
        child: const Text('Simpan'),
      ),
    ],
  );
}
