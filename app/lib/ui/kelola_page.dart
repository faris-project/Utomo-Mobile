import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import 'cuti_page.dart';
import 'gagal_kirim.dart';
import 'karyawan_page.dart';
import 'keamanan_akun.dart';
import 'kelola_user.dart';
import 'komponen.dart';
import 'pengaturan_produk.dart';
import 'penugasan_tim.dart';
import 'referensi.dart';
import 'theme.dart';

class _Entri {
  const _Entri(this.ikon, this.judul, this.keterangan, this.buka);
  final IconData ikon;
  final String judul;
  final String keterangan;
  final void Function(BuildContext, WidgetRef) buka;
}

class _Grup {
  const _Grup(this.judul, this.entri);
  final String judul;
  final List<_Entri> entri;
}

void _halaman(BuildContext context, String judul, Widget isi) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(judul)),
          body: isi,
        ),
      ),
    );

void _dialog(BuildContext context, Widget d) =>
    showDialog<void>(context: context, builder: (_) => d);

/// Pengaturan dan pekerjaan admin per konteks. Menu profil hanya untuk urusan pribadi; yang
/// bersifat mengelola orang, produk, atau aturan ada di sini (Owner, BM, Supervisor) atau
/// di tab Kebijakan (HR).
List<_Grup> _grupKelola(Profile me) {
  final r = me.role;
  final grup = <_Grup>[
    if (r.bisaAtur)
      _Grup('Produk dan harga', [
        _Entri(
          Icons.sell_outlined,
          r.bisaAturSku ? 'Pengaturan produk' : 'Harga cabang',
          r.bisaAturSku
              ? 'SKU, harga dasar, harga cabang, kampanye'
              : 'Harga dan kampanye cabang Anda',
          (c, _) => Navigator.of(c).push<void>(
            MaterialPageRoute(builder: (_) => const PengaturanProduk()),
          ),
        ),
      ]),
    if (r.bisaAtur || r.bisaKelolaUser || r == UserRole.owner)
      _Grup('Tim dan akun', [
        if (r.bisaAtur)
          _Entri(
            Icons.groups_outlined,
            'Tim sales',
            'Penugasan sales ke supervisor',
            (c, _) => Navigator.of(c).push<void>(
              MaterialPageRoute(builder: (_) => const PenugasanTimPage()),
            ),
          ),
        if (r.bisaKelolaUser)
          _Entri(
            Icons.manage_accounts_outlined,
            'Kelola user',
            'Tambah akun, peran, dan status aktif',
            (c, _) => Navigator.of(
              c,
            ).push<void>(MaterialPageRoute(builder: (_) => const KelolaUser())),
          ),
        if (r == UserRole.owner)
          _Entri(
            Icons.history,
            'Riwayat akun',
            'Siapa mengubah akun apa, dan kapan',
            (c, _) => _dialog(c, const DialogRiwayatAkun()),
          ),
      ]),
    if (bisaPutusCuti(r) || r == UserRole.owner)
      _Grup('Karyawan dan kehadiran', [
        if (bisaPutusCuti(r))
          _Entri(
            Icons.fact_check_outlined,
            'Rekap kehadiran',
            'Hadir, terlambat, dan alpa tim Anda',
            (c, _) =>
                _halaman(c, 'Rekap kehadiran', const RekapKehadiranPage()),
          ),
        if (r == UserRole.owner)
          _Entri(
            Icons.badge_outlined,
            'Data karyawan',
            'Daftar, data HR, dan surat peringatan',
            (c, _) => _halaman(c, 'Data karyawan', const KaryawanPage()),
          ),
        if (r == UserRole.owner)
          _Entri(
            Icons.policy_outlined,
            'Kebijakan HR',
            'Jenis cuti, jam masuk, hari libur, status kerja',
            (c, _) => _halaman(c, 'Kebijakan HR', const KebijakanHrPage()),
          ),
      ]),
    if (r == UserRole.owner ||
        (r == UserRole.branchManager && me.cabangId != null))
      _Grup('Logistik', [
        if (r == UserRole.branchManager && me.cabangId != null)
          _Entri(
            Icons.timer_outlined,
            'Batas jawab pulang',
            'Berapa jam sales menjawab pengajuan pulang',
            (c, ref) => aturBatasPulangDialog(c, ref, me.cabangId!),
          ),
        _Entri(
          Icons.draw_outlined,
          'Tanda tangan penerima',
          'Tanda tangan layar dan batas nilai yang wajib materai',
          (c, _) => _dialog(
            c,
            DialogTtdPenerima(
              cabangId: r == UserRole.branchManager ? me.cabangId : null,
            ),
          ),
        ),
        if (r == UserRole.owner)
          _Entri(
            Icons.report_gmailerrorred_outlined,
            'Alasan gagal kirim',
            'Daftar alasan dan apakah dihitung sebagai percobaan',
            (c, _) => _dialog(c, const DialogAlasanGagal()),
          ),
        if (r == UserRole.owner)
          _Entri(
            Icons.tune_outlined,
            'Kebijakan angka',
            'Batas yang dipakai fungsi, misalnya hari customer terlihat kurir',
            (c, _) => _dialog(c, const DialogKebijakan()),
          ),
      ]),
    if (r == UserRole.owner)
      _Grup('Cabang', [
        _Entri(
          Icons.map_outlined,
          'Provinsi kantor',
          'Dipakai untuk mengelompokkan perbandingan per area',
          (c, _) => _dialog(c, const DialogProvinsiCabang()),
        ),
      ]),
  ];
  return [
    for (final g in grup)
      if (g.entri.isNotEmpty) g,
  ];
}

/// Peran yang punya tab Kelola: yang punya minimal satu entri.
bool punyaKelola(Profile me) =>
    me.role != UserRole.hr && _grupKelola(me).isNotEmpty;

class KelolaPage extends ConsumerWidget {
  const KelolaPage({super.key, required this.profile});
  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      _DaftarGrup(grup: _grupKelola(profile));
}

/// Tab Kebijakan untuk HR (dan tile Kebijakan HR milik Owner): aturan HR yang berlaku,
/// dikelompokkan per konteks.
class KebijakanHrPage extends ConsumerWidget {
  const KebijakanHrPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider).value;
    final pusat =
        me != null &&
        (me.role == UserRole.owner ||
            (me.role == UserRole.hr && me.cabangId == null));
    return _DaftarGrup(
      grup: [
        _Grup('Cuti dan kehadiran', [
          if (pusat)
            _Entri(
              Icons.category_outlined,
              'Jenis cuti dan jatah',
              'Jatah per jenis, batas mundur, aktif atau tidak',
              (c, _) => _dialog(c, const DialogJenisCuti()),
            ),
          if (pusat)
            _Entri(
              Icons.schedule_outlined,
              'Jam masuk cabang',
              'Jam masuk dan toleransi terlambat per cabang',
              (c, _) => _dialog(c, const DialogJamKerja()),
            ),
          _Entri(
            Icons.event_busy_outlined,
            'Hari libur nasional',
            'Tidak dihitung sebagai hari kerja atau alpa',
            (c, _) => _dialog(c, const DialogLibur()),
          ),
        ]),
        _Grup('Karyawan', [
          if (pusat)
            _Entri(
              Icons.work_outline,
              'Status kerja',
              'Tetap, kontrak, percobaan, dan lainnya',
              (c, _) => _dialog(c, const DialogStatusKerja()),
            ),
          if (pusat)
            _Entri(
              Icons.gavel_outlined,
              'Jenis surat peringatan',
              'SP1 sampai SP3 dan masa berlakunya',
              (c, _) => _dialog(c, const DialogJenisPeringatan()),
            ),
        ]),
        _Grup('Akun', [
          _Entri(
            Icons.history,
            'Riwayat akun',
            'Siapa mengubah akun apa, dan kapan',
            (c, _) => _dialog(c, const DialogRiwayatAkun()),
          ),
        ]),
      ].where((g) => g.entri.isNotEmpty).toList(),
    );
  }
}

class _DaftarGrup extends ConsumerWidget {
  const _DaftarGrup({required this.grup});
  final List<_Grup> grup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    return KolomTengah(
      lebarMaks: 900,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final g in grup) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
              child: Text(g.judul, style: t.titleMedium),
            ),
            LayoutBuilder(
              builder: (context, c) {
                final lebar = c.maxWidth >= 560;
                final tile = lebar ? (c.maxWidth - 12) / 2 : c.maxWidth;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final e in g.entri)
                      SizedBox(
                        width: tile,
                        child: KartuHidup(
                          margin: EdgeInsets.zero,
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => e.buka(context, ref),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: merekMuda,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(e.ikon, color: merek),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(e.judul, style: t.titleSmall),
                                        const SizedBox(height: 2),
                                        Text(e.keterangan, style: t.bodySmall),
                                      ],
                                    ),
                                  ),
                                  const Icon(
                                    Icons.chevron_right,
                                    color: warnaNetral,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

/// Kebijakan angka yang dipakai fungsi database; hanya Owner yang mengubah.
class DialogKebijakan extends ConsumerWidget {
  const DialogKebijakan({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(kebijakanProvider);
    Future<void> simpan(Kebijakan k, int baru) async {
      try {
        await ref.read(repositoryProvider).aturKebijakan(k.kode, baru);
        ref.invalidate(kebijakanProvider);
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(e.toString().replaceFirst('Exception: ', '')),
            ),
          );
        }
      }
    }

    Future<void> ubah(Kebijakan k) async {
      final c = TextEditingController(text: '${k.nilai}');
      final baru = await showDialog<int>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(k.keterangan ?? k.kode),
          content: TextField(
            controller: c,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Nilai',
              helperText: k.minimum != null && k.maksimum != null
                  ? 'Antara ${k.minimum} dan ${k.maksimum}'
                  : null,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, int.tryParse(c.text)),
              child: const Text('Simpan'),
            ),
          ],
        ),
      );
      c.dispose();
      if (baru == null || !context.mounted) return;
      try {
        if ((k.minimum != null && baru < k.minimum!) ||
            (k.maksimum != null && baru > k.maksimum!)) {
          throw Exception('Nilai harus antara ${k.minimum} dan ${k.maksimum}');
        }
        await ref.read(repositoryProvider).aturKebijakan(k.kode, baru);
        ref.invalidate(kebijakanProvider);
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(e.toString().replaceFirst('Exception: ', '')),
            ),
          );
        }
      }
    }

    return AlertDialog(
      title: const Text('Kebijakan angka'),
      content: SizedBox(
        width: 420,
        child: data.when(
          loading: () => const SizedBox(
            height: 80,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Text('Gagal memuat: $e'),
          data: (m) => ListView(
            shrinkWrap: true,
            children: [
              for (final k in m.values)
                if (k.minimum == 0 && k.maksimum == 1)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(k.keterangan ?? k.kode),
                    value: k.nilai == 1,
                    onChanged: (v) => simpan(k, v ? 1 : 0),
                  )
                else
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(k.keterangan ?? k.kode),
                    trailing: Text(
                      '${k.nilai}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    onTap: () => ubah(k),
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

/// Tanda tangan layar dan batas materai per cabang. BM mengatur cabangnya; Owner
/// memilih kantor ([cabangId] kosong). Nilai bawaan tampil di samping pengecualian.
class DialogTtdPenerima extends ConsumerStatefulWidget {
  const DialogTtdPenerima({super.key, this.cabangId});
  final String? cabangId;

  @override
  ConsumerState<DialogTtdPenerima> createState() => _DialogTtdPenerimaState();
}

class _DialogTtdPenerimaState extends ConsumerState<DialogTtdPenerima> {
  static const _kodeLayar = 'ttd_layar_aktif';
  static const _kodeBatas = 'batas_materai_rupiah';
  String? _pilih;
  final _batas = TextEditingController();
  String? _terisiUntuk;
  String? _galat;

  @override
  void dispose() {
    _batas.dispose();
    super.dispose();
  }

  Future<void> _atur(String cabang, String kode, int? nilai) async {
    try {
      await ref
          .read(repositoryProvider)
          .aturKebijakanCabang(cabang, kode, nilai);
      ref.invalidate(kebijakanCabangProvider(cabang));
      _terisiUntuk = null;
      if (mounted) setState(() => _galat = null);
    } catch (e) {
      if (mounted) {
        setState(() => _galat = e.toString().replaceFirst('Exception: ', ''));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final daftar = ref.watch(cabangProvider).value ?? const <Cabang>[];
    final cabang = widget.cabangId ?? _pilih ?? daftar.firstOrNull?.id;
    final bawaan = ref.watch(kebijakanProvider).value;
    final khusus = cabang == null
        ? null
        : ref.watch(kebijakanCabangProvider(cabang)).value;
    final bLayar = bawaan?[_kodeLayar];
    final bBatas = bawaan?[_kodeBatas];
    Widget isi;
    if (cabang == null || bawaan == null || khusus == null) {
      isi = const SizedBox(
        height: 80,
        child: Center(child: CircularProgressIndicator()),
      );
    } else {
      final layar = khusus[_kodeLayar] ?? bLayar?.nilai ?? 0;
      final batas = khusus[_kodeBatas] ?? bBatas?.nilai ?? 0;
      if (_terisiUntuk != cabang) {
        _terisiUntuk = cabang;
        _batas.text = '$batas';
      }
      Widget status(String kode, Kebijakan? b) => Row(
        children: [
          Expanded(
            child: Text(
              khusus.containsKey(kode)
                  ? 'Pengecualian cabang (bawaan ${b?.nilai ?? '-'})'
                  : 'Memakai bawaan ${b?.nilai ?? '-'}',
              style: t.bodySmall,
            ),
          ),
          if (khusus.containsKey(kode))
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
              onPressed: () => _atur(cabang, kode, null),
              child: const Text('Pakai bawaan'),
            ),
        ],
      );
      isi = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Tanda tangan di layar diizinkan'),
            value: layar == 1,
            onChanged: (v) => _atur(cabang, _kodeLayar, v ? 1 : 0),
          ),
          status(_kodeLayar, bLayar),
          const SizedBox(height: 12),
          TextField(
            controller: _batas,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Batas nilai wajib materai (Rp)',
              helperText: 'Di atas batas ini penerima tanda tangan basah',
              suffixIcon: IconButton(
                tooltip: 'Simpan batas',
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                onPressed: () {
                  final n = int.tryParse(_batas.text.trim());
                  if (n == null) {
                    setState(() => _galat = 'Isi angka rupiah');
                    return;
                  }
                  _atur(cabang, _kodeBatas, n);
                },
                icon: const Icon(Icons.check),
              ),
            ),
          ),
          status(_kodeBatas, bBatas),
          if (_galat != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _galat!,
                style: t.bodyMedium?.copyWith(color: warnaBuruk),
              ),
            ),
        ],
      );
    }
    return AlertDialog(
      title: const Text('Tanda tangan penerima'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.cabangId == null && daftar.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  initialValue: cabang,
                  decoration: const InputDecoration(labelText: 'Kantor'),
                  items: [
                    for (final c in daftar)
                      DropdownMenuItem(value: c.id, child: Text(c.nama)),
                  ],
                  onChanged: (v) => setState(() {
                    _pilih = v;
                    _galat = null;
                  }),
                ),
                const SizedBox(height: 12),
              ],
              isi,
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

/// Owner mengisi provinsi tiap kantor. Tidak ada daftar baku, jadi nilai provinsi kantor
/// lain ditawarkan sebagai saran supaya ejaannya seragam.
class DialogProvinsiCabang extends ConsumerWidget {
  const DialogProvinsiCabang({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(cabangProvider);

    Future<void> ubah(Cabang c, List<String> saran) async {
      final ctl = TextEditingController(text: c.provinsi ?? '');
      final baru = await showDialog<String>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text('Provinsi ${c.nama}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ctl,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Provinsi',
                  helperText: 'Kosongkan untuk menghapus',
                ),
              ),
              if (saran.isNotEmpty)
                Wrap(
                  spacing: 8,
                  children: [
                    for (final s in saran)
                      ActionChip(label: Text(s), onPressed: () => ctl.text = s),
                  ],
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, ctl.text.trim()),
              child: const Text('Simpan'),
            ),
          ],
        ),
      );
      ctl.dispose();
      if (baru == null || !context.mounted) return;
      try {
        await ref.read(repositoryProvider).aturProvinsiCabang(c.id, baru);
        ref.invalidate(cabangProvider);
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(e.toString().replaceFirst('Exception: ', '')),
            ),
          );
        }
      }
    }

    return AlertDialog(
      title: const Text('Provinsi kantor'),
      content: SizedBox(
        width: 420,
        child: data.when(
          loading: () => const SizedBox(
            height: 80,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Text('Gagal memuat: $e'),
          data: (rows) {
            final saran = {
              for (final c in rows)
                if (c.provinsi != null) c.provinsi!,
            }.toList();
            return ListView(
              shrinkWrap: true,
              children: [
                for (final c in rows)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(c.nama),
                    subtitle: Text(c.provinsi ?? 'Belum diisi'),
                    onTap: () => ubah(c, saran),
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
}
