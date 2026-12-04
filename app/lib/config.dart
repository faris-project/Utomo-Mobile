/// Konfigurasi per perusahaan (1 perusahaan = 1 project Supabase).
/// Diisi saat build:
///   flutter run --dart-define=SUPABASE_URL=https://xxxx.supabase.co \
///               --dart-define=SUPABASE_ANON_KEY=eyJ...
/// Tanpa keduanya, app berjalan dalam mode DEMO dengan data tiruan.
class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const namaPerusahaan = String.fromEnvironment(
    'COMPANY_NAME',
    defaultValue: 'Juragan Atap – Utomodeck',
  );

  /// Selama uji coba, angka ringkasan masih memuat data dummy. Matikan saat data nyata:
  /// --dart-define=DATA_UJI=false
  static const dataUji = bool.fromEnvironment('DATA_UJI', defaultValue: true);

  static bool get useSupabase =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
