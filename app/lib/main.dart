import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'providers.dart';
import 'ui/home_shell.dart';
import 'ui/login_page.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('id_ID');
  if (AppConfig.useSupabase) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseAnonKey,
    );
  }
  runApp(const ProviderScope(child: UtomoApp()));
}

class UtomoApp extends ConsumerWidget {
  const UtomoApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sesi = ref.watch(sessionProvider);
    return MaterialApp(
      title: AppConfig.namaPerusahaan,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      // Mouse di PC tidak menggeser daftar horizontal (chip saringan) tanpa ini.
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        dragDevices: {...PointerDeviceKind.values},
      ),
      home: sesi.when(
        loading: () =>
            const Scaffold(body: Center(child: CircularProgressIndicator())),
        // Error saat login ditampilkan di LoginPage.
        error: (_, _) => const LoginPage(),
        data: (p) => p == null ? const LoginPage() : HomeShell(profile: p),
      ),
    );
  }
}
