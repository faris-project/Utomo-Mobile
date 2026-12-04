import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/models.dart';
import 'repository.dart';

/// Implementasi nyata di atas project Supabase perusahaan.
/// Keamanan ada di RLS database; app hanya meneruskan sesi user.
class SupabaseRepository implements Repository {
  SupabaseRepository(this._db);
  final SupabaseClient _db;
  Profile? _profile;

  static String? _isoDate(DateTime? d) => d?.toIso8601String().substring(0, 10);

  /// Format EWKT yang diterima kolom `geography` lewat PostgREST.
  static String ewkt(LatLng p) => 'SRID=4326;POINT(${p.longitude} ${p.latitude})';

  static Profile profileFromRow(Map<String, dynamic> r) => Profile(
        id: r['id'] as String,
        nama: r['nama'] as String,
        role: UserRole.parse(r['role'] as String),
        cabangId: r['cabang_id'] as String?,
      );

  Future<Profile?> _loadProfile(String uid) async {
    final row = await _db.from('profiles').select().eq('id', uid).maybeSingle();
    return _profile = row == null ? null : profileFromRow(row);
  }

  @override
  Future<Profile?> currentProfile() async {
    final u = _db.auth.currentUser;
    return u == null ? null : _loadProfile(u.id);
  }

  @override
  Future<Profile> login(String email, String password) async {
    // Kolom login menerima username atau email.
    var identitas = email.trim();
    if (!identitas.contains('@')) {
      final hasil = await _db.rpc('email_dari_username', params: {'p_username': identitas});
      // Pesan sama dengan password salah agar username yang tidak ada tidak terbuka.
      if (hasil == null) throw Exception('Invalid login credentials');
      identitas = hasil as String;
    }
    final res = await _db.auth.signInWithPassword(email: identitas, password: password);
    final p = await _loadProfile(res.user!.id);
    if (p == null) {
      await _db.auth.signOut();
      throw Exception('Akun belum punya profil. Hubungi admin.');
    }
    return p;
  }

  @override
  Future<void> logout() async {
    _profile = null;
    await _db.auth.signOut();
  }

  @override
  Future<List<Customer>> customers() async {
    final rows = await _db.from('customers_lengkap').select().order('nama').limit(5000);
    return rows.map<Customer>(Customer.fromJson).toList();
  }

  @override
  Future<void> addCustomer(CustomerBaru c, Profile oleh) async {
    if (oleh.cabangId == null) {
      throw Exception('Owner/manajemen belum punya cabang aktif untuk menambah customer.');
    }
    await _db.from('customers').insert({
      'cabang_id': oleh.cabangId,
      'nama': c.nama,
      'pemilik': c.pemilik,
      'whatsapp': c.whatsapp,
      'alamat': c.alamat,
      'kategori': c.kategori.kode,
      'status': c.status.kode,
      'produk': c.produk,
      'potensi_omzet': c.potensiOmzet,
      'sales_id': oleh.role == UserRole.sales ? oleh.id : null,
      if (c.lokasi != null) 'lokasi': ewkt(c.lokasi!),
    });
  }

  @override
  Future<({double jarakM, bool valid})> checkIn(Customer c, LatLng posisi, Profile oleh) async {
    final row = await _db
        .from('kunjungan')
        .insert({'customer_id': c.id, 'sales_id': oleh.id, 'lokasi': ewkt(posisi)})
        .select('jarak_m, valid')
        .single();
    return (jarakM: (row['jarak_m'] as num?)?.toDouble() ?? double.infinity, valid: row['valid'] as bool);
  }

  @override
  Future<List<WilayahStat>> analisaWilayah({DateTime? dari, DateTime? sampai}) async {
    final rows = await _db.rpc('analisa_wilayah', params: {
      if (_profile?.cabangId != null) 'p_cabang': _profile!.cabangId,
      if (dari != null) 'p_dari': _isoDate(dari),
      if (sampai != null) 'p_sampai': _isoDate(sampai),
    }) as List;
    return rows.map((r) => WilayahStat.fromJson(Map<String, dynamic>.from(r as Map))).toList();
  }

  @override
  Future<List<SalesStat>> monitoringSales({DateTime? dari, DateTime? sampai}) async {
    // Parameter null tidak dikirim, supaya default SQL (30 hari terakhir) berlaku.
    final rows = await _db.rpc('monitoring_sales', params: {
      if (_profile?.cabangId != null) 'p_cabang': _profile!.cabangId,
      if (dari != null) 'p_dari': _isoDate(dari),
      if (sampai != null) 'p_sampai': _isoDate(sampai),
    }) as List;
    return rows.map((r) => SalesStat.fromJson(Map<String, dynamic>.from(r as Map))).toList();
  }
}
