import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../models/models.dart';
import '../providers.dart';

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

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Image.asset(
                    'assets/logo/logo_lengkap.png',
                    height: 150,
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
                      decoration: const InputDecoration(labelText: 'Password'),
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
                              child: CircularProgressIndicator(strokeWidth: 2),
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
                      OutlinedButton(
                        onPressed: loading
                            ? null
                            : () => ref
                                  .read(sessionProvider.notifier)
                                  .login('${_akunDemo[r]}@demo', 'demo'),
                        child: Text('Masuk sebagai ${r.label}'),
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
