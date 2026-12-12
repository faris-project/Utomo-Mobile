import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../models/models.dart';
import '../providers.dart';
import 'komponen.dart' show KartuHidup, Muncul;
import 'theme.dart';

/// Kata kunci email demo yang dikenali DemoRepository.login untuk tiap peran.
const _akunDemo = {
  UserRole.owner: 'owner',
  UserRole.regionalManager: 'rm',
  UserRole.hr: 'hr',
  UserRole.branchManager: 'bm',
  UserRole.supervisor: 'supervisor',
  UserRole.inventory: 'inventory',
  UserRole.miles: 'miles',
  UserRole.sales: 'sales',
};

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _form = GlobalKey<FormState>();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    await ref.read(sessionProvider.notifier).login(_email.text, _password.text);
  }

  @override
  Widget build(BuildContext context) {
    final sesi = ref.watch(sessionProvider);
    final loading = sesi.isLoading;
    final error = sesi.hasError ? _pesan(sesi.error!) : null;

    // Putih, bukan latar halaman: berkas logo berlatar putih.
    return Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Muncul(
              child: Form(
                key: _form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Image.asset(
                      'assets/logo/logo_lengkap.png',
                      height: 120,
                      semanticLabel: AppConfig.namaPerusahaan,
                      filterQuality: FilterQuality.medium,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Customer, kunjungan, dan pesanan cabang',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    if (AppConfig.useSupabase) ...[
                      const SizedBox(height: 28),
                      TextFormField(
                        controller: _email,
                        autocorrect: false,
                        decoration: const InputDecoration(
                          labelText: 'Username atau email',
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Username atau email wajib diisi'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _password,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Password',
                        ),
                        validator: (v) => (v == null || v.isEmpty)
                            ? 'Password wajib diisi'
                            : null,
                        onFieldSubmitted: (_) => _submit(),
                      ),
                      if (error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          error,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: loading ? null : _submit,
                        child: loading
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Masuk'),
                      ),
                    ],
                    if (!AppConfig.useSupabase) ...[
                      const SizedBox(height: 28),
                      Text(
                        'Mode uji coba: pilih peran untuk masuk. Data tiruan, tidak terhubung ke server.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      for (final r in UserRole.values) ...[
                        _KartuPeran(
                          peran: r,
                          aktif: !loading,
                          onTap: () => ref
                              .read(sessionProvider.notifier)
                              .login('${_akunDemo[r]}@demo', 'demo'),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _pesan(Object e) {
    final s = e.toString();
    if (s.contains('Invalid login')) {
      return 'Username/email atau password salah.';
    }
    return s.replaceFirst('Exception: ', '');
  }
}

const _ikonPeran = {
  UserRole.owner: Icons.workspace_premium_outlined,
  UserRole.regionalManager: Icons.public_outlined,
  UserRole.hr: Icons.badge_outlined,
  UserRole.branchManager: Icons.apartment_outlined,
  UserRole.supervisor: Icons.visibility_outlined,
  UserRole.inventory: Icons.inventory_2_outlined,
  UserRole.miles: Icons.local_shipping_outlined,
  UserRole.sales: Icons.storefront_outlined,
};

/// Satu peran uji: ikon di lingkaran merek muda, nama peran, panah. Seluruh kartu bisa diketuk.
class _KartuPeran extends StatelessWidget {
  const _KartuPeran({
    required this.peran,
    required this.aktif,
    required this.onTap,
  });
  final UserRole peran;
  final bool aktif;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => KartuHidup(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: aktif ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: const BoxDecoration(
                color: merekMuda,
                shape: BoxShape.circle,
              ),
              child: Icon(_ikonPeran[peran], color: merek, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Masuk sebagai ${peran.label}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            const Icon(Icons.chevron_right, color: warnaNetral),
          ],
        ),
      ),
    ),
  );
}
