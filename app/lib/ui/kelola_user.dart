import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import 'komponen.dart';
import 'theme.dart';

String _pesanGagal(Object e) =>
    'Gagal menyimpan: ${e.toString().replaceFirst('Exception: ', '')}';

String? _wajib(String? v) =>
    (v == null || v.trim().isEmpty) ? 'Wajib diisi' : null;

/// Owner, BM, dan supervisor mengelola user sesuai hierarki. Pembatasan
/// sebenarnya ada di RLS dan fungsi `tambah_profil`; layar ini hanya
/// menyembunyikan yang pasti ditolak.
class KelolaUser extends ConsumerWidget {
  const KelolaUser({super.key});

  Future<void> _jalankan(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function() kerja,
  ) async {
    try {
      await kerja();
      ref.invalidate(penggunaProvider);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_pesanGagal(e))));
    }
  }

  Future<void> _form(
    BuildContext context,
    WidgetRef ref,
    Profile saya,
    Pengguna? awal,
  ) async {
    final hasil = await showDialog<_Isian>(
      context: context,
      builder: (_) => _FormUser(saya: saya, awal: awal),
    );
    if (hasil == null || !context.mounted) return;
    final repo = ref.read(repositoryProvider);
    await _jalankan(
      context,
      ref,
      () => awal == null
          ? repo.tambahPengguna(
              email: hasil.email,
              nama: hasil.nama,
              username: hasil.username,
              role: hasil.role,
              cabangId: hasil.role == UserRole.regionalManager
                  ? null
                  : hasil.cabangId,
            )
          : repo.simpanPengguna(
              awal.salin(
                nama: hasil.nama,
                username: hasil.username,
                role: hasil.role,
                aktif: hasil.aktif,
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saya = ref.watch(sessionProvider).value;
    if (saya == null || !saya.role.bisaKelolaUser) {
      return Scaffold(
        appBar: AppBar(title: const Text('Kelola user')),
        body: const StatusKosong(
          judul: 'Tidak ada akses',
          pesan: 'Menu ini untuk owner, BM, dan supervisor.',
        ),
      );
    }
    final data = ref.watch(penggunaProvider);
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kelola user'),
        actions: [
          IconButton(
            tooltip: 'Tambah user',
            icon: const Icon(Icons.add),
            onPressed: () => _form(context, ref, saya, null),
          ),
        ],
      ),
      body: data.when(
        loading: () => const RangkaDaftar(),
        error: (e, _) => StatusError(
          apa: 'daftar user',
          error: e,
          onCoba: () => ref.invalidate(penggunaProvider),
        ),
        data: (rows) => KolomTengah(
          child: ListView(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Text(
                  'Akun login (email dan password) dibuat dulu di Supabase '
                  'Authentication, lalu ditautkan di sini lewat emailnya.',
                  style: t.bodySmall,
                ),
              ),
              for (final u in rows)
                ListTile(
                  title: Text(u.nama, style: t.titleSmall),
                  subtitle: Text(
                    [
                      u.role.label,
                      u.cabangNama ??
                          (u.role == UserRole.regionalManager
                              ? 'Cabang sesuai penugasan'
                              : 'Semua cabang'),
                      if (u.username != null) '@${u.username}',
                    ].join(' · '),
                    style: t.bodySmall,
                  ),
                  trailing: LabelStatus(
                    u.aktif ? 'Aktif' : 'Nonaktif',
                    u.aktif ? warnaBaik : warnaNetral,
                  ),
                  // Diri sendiri dan peran di atasnya tidak bisa diubah dari sini.
                  onTap:
                      u.id != saya.id &&
                          saya.role.peranDikelola.contains(u.role)
                      ? () => _form(context, ref, saya, u)
                      : null,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Isian {
  const _Isian({
    required this.email,
    required this.nama,
    required this.username,
    required this.role,
    required this.cabangId,
    required this.aktif,
  });
  final String email;
  final String nama;
  final String? username;
  final UserRole role;
  final String? cabangId;
  final bool aktif;
}

class _FormUser extends ConsumerStatefulWidget {
  const _FormUser({required this.saya, this.awal});
  final Profile saya;
  final Pengguna? awal;

  @override
  ConsumerState<_FormUser> createState() => _FormUserState();
}

class _FormUserState extends ConsumerState<_FormUser> {
  final _kunci = GlobalKey<FormState>();
  final _email = TextEditingController();
  late final _nama = TextEditingController(text: widget.awal?.nama);
  late final _username = TextEditingController(text: widget.awal?.username);
  late UserRole _role =
      widget.awal?.role ?? widget.saya.role.peranDikelola.last;
  late String? _cabang = widget.awal?.cabangId ?? widget.saya.cabangId;
  late bool _aktif = widget.awal?.aktif ?? true;

  @override
  void dispose() {
    for (final c in [_email, _nama, _username]) {
      c.dispose();
    }
    super.dispose();
  }

  void _simpan() {
    if (!_kunci.currentState!.validate()) return;
    final username = _username.text.trim();
    Navigator.of(context).pop(
      _Isian(
        email: _email.text.trim(),
        nama: _nama.text.trim(),
        username: username.isEmpty ? null : username,
        role: _role,
        cabangId: _cabang,
        aktif: _aktif,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final baru = widget.awal == null;
    final owner = widget.saya.role == UserRole.owner;
    final cabang = ref.watch(cabangProvider).value ?? const <Cabang>[];
    return AlertDialog(
      title: Text(baru ? 'Tambah user' : 'Ubah user'),
      content: SingleChildScrollView(
        child: Form(
          key: _kunci,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (baru) ...[
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email akun (sudah dibuat di Authentication)',
                  ),
                  validator: (v) =>
                      (v ?? '').contains('@') ? null : 'Isi email yang valid',
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _nama,
                decoration: const InputDecoration(labelText: 'Nama'),
                validator: _wajib,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _username,
                decoration: const InputDecoration(
                  labelText: 'Username (untuk login)',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<UserRole>(
                initialValue: _role,
                decoration: const InputDecoration(labelText: 'Peran'),
                items: [
                  for (final r in widget.saya.role.peranDikelola)
                    DropdownMenuItem(value: r, child: Text(r.label)),
                ],
                onChanged: (v) => setState(() => _role = v ?? _role),
              ),
              if (baru && owner && _role != UserRole.regionalManager) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _cabang,
                  decoration: const InputDecoration(labelText: 'Cabang'),
                  items: [
                    if (_role == UserRole.hr)
                      const DropdownMenuItem(
                        value: null,
                        child: Text('Semua cabang (HR pusat)'),
                      ),
                    for (final c in cabang)
                      DropdownMenuItem(value: c.id, child: Text(c.nama)),
                  ],
                  validator: (v) =>
                      v == null && _role != UserRole.hr ? 'Pilih cabang' : null,
                  onChanged: (v) => setState(() => _cabang = v),
                ),
              ],
              if (!baru &&
                  owner &&
                  widget.awal!.role == UserRole.regionalManager) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.account_tree_outlined),
                  label: const Text('Atur cabang yang dikelola'),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => _DialogCabangRm(rm: widget.awal!),
                  ),
                ),
              ],
              if (!baru)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Aktif'),
                  value: _aktif,
                  onChanged: (v) => setState(() => _aktif = v),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(onPressed: _simpan, child: const Text('Simpan')),
      ],
    );
  }
}

/// Owner menentukan cabang (BM) yang dikelola seorang RM; tersimpan saat menekan Simpan.
class _DialogCabangRm extends ConsumerStatefulWidget {
  const _DialogCabangRm({required this.rm});
  final Pengguna rm;

  @override
  ConsumerState<_DialogCabangRm> createState() => _DialogCabangRmState();
}

class _DialogCabangRmState extends ConsumerState<_DialogCabangRm> {
  Set<String>? _dipilih;
  String? _galat;

  @override
  void initState() {
    super.initState();
    ref
        .read(repositoryProvider)
        .cabangRm(widget.rm.id)
        .then((v) => mounted ? setState(() => _dipilih = v.toSet()) : null)
        .catchError((Object e) {
          if (mounted) setState(() => _galat = e.toString());
        });
  }

  Future<void> _simpan() async {
    try {
      await ref
          .read(repositoryProvider)
          .aturCabangRm(widget.rm.id, _dipilih!.toList());
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      setState(() => _galat = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cabang = ref.watch(cabangProvider).value ?? const <Cabang>[];
    return AlertDialog(
      title: Text('Cabang ${widget.rm.nama}'),
      content: SizedBox(
        width: 320,
        child: _dipilih == null
            ? Text(_galat ?? 'Memuat...')
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final c in cabang)
                    CheckboxListTile(
                      value: _dipilih!.contains(c.id),
                      title: Text(c.nama),
                      onChanged: (v) => setState(
                        () => v == true
                            ? _dipilih!.add(c.id)
                            : _dipilih!.remove(c.id),
                      ),
                    ),
                  if (_galat != null) Text(_galat!),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _dipilih == null ? null : _simpan,
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
