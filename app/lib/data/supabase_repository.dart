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
  static String ewkt(LatLng p) =>
      'SRID=4326;POINT(${p.longitude} ${p.latitude})';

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
      final hasil = await _db.rpc(
        'email_dari_username',
        params: {'p_username': identitas},
      );
      // Pesan sama dengan password salah agar username yang tidak ada tidak terbuka.
      if (hasil == null) throw Exception('Invalid login credentials');
      identitas = hasil as String;
    }
    final res = await _db.auth.signInWithPassword(
      email: identitas,
      password: password,
    );
    final p = await _loadProfile(res.user!.id);
    if (p == null) {
      await _db.auth.signOut();
      throw Exception('Akun belum punya profil. Hubungi supervisor atau BM.');
    }
    return p;
  }

  @override
  Future<void> logout() async {
    _profile = null;
    await _db.auth.signOut();
  }

  @override
  Future<List<Customer>> customers({bool milikSaya = false}) async {
    var q = _db.from('customers_lengkap').select();
    if (milikSaya) {
      final uid = _profile?.id ?? _db.auth.currentUser?.id;
      if (uid == null) return const [];
      q = q.eq('sales_id', uid);
    }
    final rows = await q.order('nama').limit(5000);
    return rows.map<Customer>(Customer.fromJson).toList();
  }

  @override
  Future<List<Customer>> customersDiArea(
    LatLng baratDaya,
    LatLng timurLaut, {
    bool milikSaya = false,
  }) async {
    var q = _db
        .from('customers_lengkap')
        .select()
        .gte('lat', baratDaya.latitude)
        .lte('lat', timurLaut.latitude)
        .gte('lng', baratDaya.longitude)
        .lte('lng', timurLaut.longitude);
    if (milikSaya) {
      final uid = _profile?.id ?? _db.auth.currentUser?.id;
      if (uid == null) return const [];
      q = q.eq('sales_id', uid);
    }
    final rows = await q.limit(5000);
    return rows.map<Customer>(Customer.fromJson).toList();
  }

  @override
  Future<void> addCustomer(CustomerBaru c, Profile oleh) async {
    if (oleh.cabangId == null) {
      throw Exception(
        'Owner belum punya cabang aktif untuk menambah customer.',
      );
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
  Future<({double jarakM, bool valid})> checkIn(
    Customer c,
    LatLng posisi,
    Profile oleh,
  ) async {
    final row = await _db
        .from('kunjungan')
        .insert({
          'customer_id': c.id,
          'sales_id': oleh.id,
          'lokasi': ewkt(posisi),
        })
        .select('jarak_m, valid')
        .single();
    return (
      jarakM: (row['jarak_m'] as num?)?.toDouble() ?? double.infinity,
      valid: row['valid'] as bool,
    );
  }

  @override
  Future<List<WilayahStat>> analisaWilayah({
    DateTime? dari,
    DateTime? sampai,
  }) async {
    final rows = await _db.rpc(
      'analisa_wilayah',
      params: {
        if (_profile?.cabangId != null) 'p_cabang': _profile!.cabangId,
        if (dari != null) 'p_dari': _isoDate(dari),
        if (sampai != null) 'p_sampai': _isoDate(sampai),
      },
    ) as List;
    return rows
        .map((r) => WilayahStat.fromJson(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  @override
  Future<List<SalesStat>> monitoringSales({
    DateTime? dari,
    DateTime? sampai,
  }) async {
    // Parameter null tidak dikirim, supaya default SQL (30 hari terakhir) berlaku.
    final rows = await _db.rpc(
      'monitoring_sales',
      params: {
        if (_profile?.cabangId != null) 'p_cabang': _profile!.cabangId,
        if (dari != null) 'p_dari': _isoDate(dari),
        if (sampai != null) 'p_sampai': _isoDate(sampai),
      },
    ) as List;
    return rows
        .map((r) => SalesStat.fromJson(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  @override
  Future<List<Produk>> produk({bool semua = false, String? cabangId}) async {
    final rows = await _db.rpc(
      'katalog_cabang',
      params: {'p_cabang': cabangId},
    );
    final list = (rows as List)
        .map<Produk>((r) => Produk.fromJson(r as Map<String, dynamic>))
        .toList();
    return semua ? list : list.where((p) => p.aktif).toList();
  }

  @override
  Future<void> simpanProduk(Produk p) async {
    final data = {
      'kode': p.kode,
      'nama': p.nama,
      'satuan': p.satuan,
      'harga_default': p.hargaDefault,
      'harga_minimum': p.hargaMinimum,
      'aktif': p.aktif,
    };
    if (p.id.isEmpty) {
      await _db.from('produk').insert(data);
    } else {
      await _db.from('produk').update(data).eq('id', p.id);
    }
  }

  @override
  Future<void> simpanHargaCabang(
    String produkId,
    String cabangId,
    double harga,
  ) async {
    await _db.from('harga_cabang').upsert({
      'produk_id': produkId,
      'cabang_id': cabangId,
      'harga': harga,
    });
  }

  @override
  Future<List<Kampanye>> kampanye(String cabangId) async {
    final rows = await _db
        .from('kampanye')
        .select(
          'id, produk_id, nama, harga, mulai, selesai, aktif, produk:produk(nama)',
        )
        .eq('cabang_id', cabangId)
        .order('mulai', ascending: false);
    return rows.map<Kampanye>(Kampanye.fromJson).toList();
  }

  @override
  Future<void> simpanKampanye(Kampanye k, String cabangId) async {
    String tgl(DateTime d) => d.toIso8601String().substring(0, 10);
    final data = {
      'cabang_id': cabangId,
      'produk_id': k.produkId,
      'nama': k.nama,
      'harga': k.harga,
      'mulai': tgl(k.mulai),
      'selesai': tgl(k.selesai),
      'aktif': k.aktif,
    };
    if (k.id.isEmpty) {
      await _db.from('kampanye').insert(data);
    } else {
      await _db.from('kampanye').update(data).eq('id', k.id);
    }
  }

  static const _kolomPesanan =
      'id, customer_id, sales_id, tanggal, status, catatan, total, '
      'customer:customers(nama), sales:profiles(nama), '
      'items:pesanan_item(produk_id, qty, harga, produk:produk(nama, satuan))';

  @override
  Future<List<Pesanan>> pesanan() async {
    final rows = await _db
        .from('pesanan')
        .select(_kolomPesanan)
        .order('tanggal', ascending: false)
        .order('created_at', ascending: false)
        .limit(300);
    return rows.map<Pesanan>(Pesanan.fromJson).toList();
  }

  @override
  Future<void> simpanPesanan(PesananBaru p, Profile oleh) async {
    await _db.rpc(
      'simpan_pesanan',
      params: {
        'p_id': p.id,
        'p_customer': p.customerId,
        'p_tanggal': _isoDate(p.tanggal),
        'p_catatan': p.catatan,
        'p_ajukan': p.ajukan,
        'p_items': [
          for (final i in p.items)
            {'produk_id': i.produk.id, 'qty': i.qty, 'harga': i.harga},
        ],
      },
    );
  }

  @override
  Future<void> ubahStatusPesanan(String id, PesananStatus status) async {
    final rows = await _db
        .from('pesanan')
        .update({'status': status.kode})
        .eq('id', id)
        .select('id');
    if (rows.isEmpty) {
      throw Exception('Status pesanan tidak bisa diubah oleh akun ini.');
    }
  }

  @override
  Future<void> hapusPesanan(String id) async {
    final rows = await _db.from('pesanan').delete().eq('id', id).select('id');
    if (rows.isEmpty) {
      throw Exception('Pesanan tidak bisa dihapus. Hanya draft milik sendiri.');
    }
  }
}
