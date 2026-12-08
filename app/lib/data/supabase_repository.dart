import 'dart:typed_data';

import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:material_ui/material_ui.dart' show TimeOfDay;

import '../models/cuti.dart';
import '../models/karyawan.dart';
import '../models/models.dart';
import 'repository.dart';

/// Implementasi nyata di atas project Supabase perusahaan.
/// Keamanan ada di RLS database; app hanya meneruskan sesi user.
class SupabaseRepository implements Repository {
  SupabaseRepository(this._db);
  final SupabaseClient _db;
  Profile? _profile;

  static String? _isoDate(DateTime? d) => d?.toIso8601String().substring(0, 10);

  /// Tanggal kalender WIB (UTC+7), sama dengan kolom `absensi.tanggal` di server.
  static String tanggalWib([DateTime? saat]) =>
      _isoDate((saat ?? DateTime.now()).toUtc().add(const Duration(hours: 7)))!;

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
    if (row != null && row['aktif'] == false) {
      // Data memang sudah tertutup oleh RLS; di sini sesi juga diakhiri.
      await _db.auth.signOut();
      throw Exception('Akun dinonaktifkan. Hubungi atasan atau HR.');
    }
    return _profile = row == null ? null : profileFromRow(row);
  }

  @override
  Future<Profile?> currentProfile() async {
    final u = _db.auth.currentUser;
    if (u == null) return null;
    try {
      return await _loadProfile(u.id);
    } on Exception {
      return null;
    }
  }

  @override
  Future<Profile> login(String email, String password) async {
    // Kolom login menerima username atau email. Username diterjemahkan di database dan
    // emailnya baru dikembalikan bila sandi benar, jadi email akun tidak bisa diintip.
    var identitas = email.trim();
    if (!identitas.contains('@')) {
      final hasil = await _db.rpc(
        'email_login',
        params: {'p_identitas': identitas, 'p_password': password},
      );
      // Pesan sama untuk username salah, sandi salah, dan akun terkunci sementara.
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
  Future<List<Customer>> customers({
    bool milikSaya = false,
    String? cabangId,
  }) async {
    var q = _db.from('customers_lengkap').select();
    if (cabangId != null) q = q.eq('cabang_id', cabangId);
    if (milikSaya) {
      final uid = _profile?.id ?? _db.auth.currentUser?.id;
      if (uid == null) return const [];
      q = q.eq('sales_id', uid);
    }
    final rows = await q.order('nama').limit(5000);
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
      'kode_customer': c.kodeCustomer,
      'desa': c.desa,
      'kota_kab': c.kotaKab,
      'provinsi': c.provinsi,
      'kode_sls': c.kodeSls,
      'sls': c.sls,
      'kategori': c.kategori.kode,
      'status': c.status.kode,
      'produk': c.produk,
      'potensi_omzet': c.potensiOmzet,
      'sales_id':
          oleh.role == UserRole.branchManager || oleh.role == UserRole.owner
          ? null
          : oleh.id,
      if (c.lokasi != null) 'lokasi': ewkt(c.lokasi!),
    });
  }

  @override
  Future<({double jarakM, bool valid})> checkIn(
    Customer c,
    LokasiAman lokasi,
    Profile oleh,
  ) async {
    final row = await _db
        .from('kunjungan')
        .insert({
          'customer_id': c.id,
          'sales_id': oleh.id,
          'lokasi': ewkt(lokasi.posisi),
          'akurasi': lokasi.akurasi,
          'waktu_perangkat': lokasi.waktu.toUtc().toIso8601String(),
          'mock': lokasi.mock,
        })
        .select('jarak_m, valid')
        .single();
    return (
      jarakM: (row['jarak_m'] as num?)?.toDouble() ?? double.infinity,
      valid: row['valid'] as bool,
    );
  }

  Map<String, dynamic> _paramLokasi(LokasiAman l) => {
    'p_lat': l.posisi.latitude,
    'p_lng': l.posisi.longitude,
    'p_akurasi': l.akurasi,
    'p_waktu_perangkat': l.waktu.toUtc().toIso8601String(),
    'p_mock': l.mock,
  };

  static const _kolomAbsensi =
      'id, user_id, tanggal, masuk_at, keluar_at, masuk_tanda, keluar_tanda, user:profiles(nama)';

  @override
  Future<Absensi?> absensiHariIni() async {
    final me = _db.auth.currentUser?.id;
    if (me == null) return null;
    final rows = await _db
        .from('absensi')
        .select(_kolomAbsensi)
        .eq('user_id', me)
        .eq('tanggal', tanggalWib())
        .order('masuk_at', ascending: false)
        .limit(1);
    return rows.isEmpty ? null : Absensi.fromJson(rows.first);
  }

  @override
  Future<void> clockIn(LokasiAman lokasi, Profile oleh) async {
    await _db.rpc('clock_in', params: _paramLokasi(lokasi));
  }

  @override
  Future<void> clockOut(LokasiAman lokasi, Profile oleh) async {
    await _db.rpc('clock_out', params: _paramLokasi(lokasi));
  }

  @override
  Future<List<AnggotaTim>> semuaTim() async {
    final rows = await _db
        .from('profiles')
        .select('id, nama, role, atasan_id')
        .inFilter('role', ['supervisor', 'sales'])
        .eq('aktif', true)
        .order('nama');
    return [
      for (final r in rows)
        AnggotaTim(
          id: r['id'] as String,
          nama: r['nama'] as String,
          role: UserRole.parse(r['role'] as String),
          atasanId: r['atasan_id'] as String?,
        ),
    ];
  }

  @override
  Future<void> setAtasan(String salesId, String? atasanId) async {
    await _db
        .from('profiles')
        .update({'atasan_id': atasanId})
        .eq('id', salesId);
  }

  @override
  Future<List<AnggotaTim>> tim() async {
    final rows = await _db.rpc('tim_saya');
    return [
      for (final r in rows as List)
        AnggotaTim(
          id: (r as Map)['id'] as String,
          nama: r['nama'] as String,
          role: UserRole.parse(r['role'] as String),
        ),
    ];
  }

  @override
  Future<List<Absensi>> riwayatAbsensi({bool tim = false}) async {
    final me = _db.auth.currentUser?.id;
    final q = _db.from('absensi').select(_kolomAbsensi);
    final rows =
        await (tim ? q.neq('user_id', me ?? '') : q.eq('user_id', me ?? ''))
            .order('masuk_at', ascending: false)
            .limit(200);
    return rows.map<Absensi>(Absensi.fromJson).toList();
  }

  @override
  Future<List<KunjunganRiwayat>> riwayatKunjungan({bool tim = false}) async {
    final me = _db.auth.currentUser?.id ?? '';
    const kolom =
        'id, waktu, jarak_m, valid, tanda, sales:profiles(nama), customer:customers(nama)';
    final ids = tim ? (await this.tim()).map((a) => a.id).toList() : [me];
    if (ids.isEmpty) return const [];
    final rows = await _db
        .from('kunjungan')
        .select(kolom)
        .inFilter('sales_id', ids)
        .order('waktu', ascending: false)
        .limit(100);
    return rows.map<KunjunganRiwayat>(KunjunganRiwayat.fromJson).toList();
  }

  @override
  Future<List<WilayahStat>> analisaWilayah({
    DateTime? dari,
    DateTime? sampai,
    String? cabangId,
  }) async {
    final cabang = cabangId ?? _profile?.cabangId;
    final rows = await _db.rpc(
      'analisa_wilayah',
      params: {
        'p_cabang': ?cabang,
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
    final stat = rows
        .map((r) => SalesStat.fromJson(Map<String, dynamic>.from(r as Map)))
        .toList();
    if (stat.isEmpty) return stat;
    final cabang = {
      for (final r
          in await _db.from('profiles').select('id, cabang_id').inFilter('id', [
            for (final s in stat) s.salesId,
          ]))
        r['id'] as String: r['cabang_id'] as String?,
    };
    return [
      for (final s in stat)
        SalesStat(
          salesId: s.salesId,
          sales: s.sales,
          jumlahCustomer: s.jumlahCustomer,
          kunjunganTotal: s.kunjunganTotal,
          kunjunganValid: s.kunjunganValid,
          customerDikunjungi: s.customerDikunjungi,
          customerBelumDikunjungi: s.customerBelumDikunjungi,
          omzet: s.omzet,
          cabangId: cabang[s.salesId],
        ),
    ];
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
  Future<List<StokItem>> stok(String cabangId) async {
    final katalog = await produk(cabangId: cabangId);
    final rows = await _db.rpc('stok_cabang', params: {'p_cabang': cabangId});
    final per = <String, Map<String, dynamic>>{
      for (final r in rows as List)
        (r as Map<String, dynamic>)['produk_id'] as String: r,
    };
    return [
      for (final p in katalog)
        if (per[p.id] case final r?)
          StokItem(
            produk: p,
            saldo: (r['saldo'] as num).toDouble(),
            dipesan: (r['dipesan'] as num).toDouble(),
          ),
    ];
  }

  @override
  Future<void> catatStok(
    String cabangId,
    Map<String, double> qtyPerProduk, {
    bool koreksi = false,
    String? catatan,
  }) async {
    if (qtyPerProduk.isEmpty) return;
    await _db.from('stok_mutasi').insert([
      for (final e in qtyPerProduk.entries)
        {
          'cabang_id': cabangId,
          'produk_id': e.key,
          'jenis': koreksi ? 'koreksi' : 'masuk',
          'qty': e.value,
          'catatan': catatan,
        },
    ]);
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
  Future<List<Pengguna>> pengguna() async {
    final rows = await _db
        .from('profiles')
        .select('id, nama, username, role, cabang_id, aktif, cabang(nama)')
        .order('nama');
    return rows
        .map<Pengguna>(
          (r) => Pengguna(
            id: r['id'] as String,
            nama: r['nama'] as String,
            username: r['username'] as String?,
            role: UserRole.parse(r['role'] as String),
            cabangId: r['cabang_id'] as String?,
            cabangNama: (r['cabang'] as Map?)?['nama'] as String?,
            aktif: r['aktif'] as bool,
          ),
        )
        .toList();
  }

  @override
  Future<List<String>> cabangRm(String rmId) async {
    final rows = await _db
        .from('rm_cabang')
        .select('cabang_id')
        .eq('rm_id', rmId);
    return [for (final r in rows) r['cabang_id'] as String];
  }

  @override
  Future<void> aturCabangRm(String rmId, List<String> cabangIds) =>
      _db.rpc('atur_cabang_rm', params: {'p_rm': rmId, 'p_cabang': cabangIds});

  @override
  Future<List<Cabang>> cabangAktif() async {
    final rows = await _db
        .from('cabang')
        .select('id, nama, provinsi')
        .eq('aktif', true)
        .order('nama');
    return rows
        .map<Cabang>(
          (r) => Cabang(
            id: r['id'] as String,
            nama: r['nama'] as String,
            provinsi: r['provinsi'] as String?,
          ),
        )
        .toList();
  }

  @override
  Future<void> simpanPengguna(Pengguna p) async {
    final rows = await _db
        .from('profiles')
        .update({
          'nama': p.nama,
          'username': p.username,
          'role': p.role.kode,
          'aktif': p.aktif,
        })
        .eq('id', p.id)
        .select('id');
    // RLS yang menolak tidak melempar error, hanya mengubah 0 baris.
    if (rows.isEmpty) throw Exception('Tidak punya izin mengubah user ini');
  }

  @override
  Future<void> tambahPengguna({
    required String email,
    required String nama,
    String? username,
    required UserRole role,
    String? cabangId,
  }) => _db.rpc(
    'tambah_profil',
    params: {
      'p_email': email,
      'p_nama': nama,
      'p_username': username,
      'p_role': role.kode,
      'p_cabang': cabangId,
    },
  );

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
      'id, kode, cabang_id, customer_id, sales_id, tanggal, status, catatan, total, '
      'tahap_setuju, siap_at, terkirim_at, aturan_terima, customer:customers(nama), sales:profiles!sales_id(nama), '
      'siap_oleh_profil:profiles!siap_oleh(nama), '
      'batal:pesanan_pembatalan(status, alasan, diajukan_oleh, created_at, pengaju:profiles!diajukan_oleh(nama, role)), '
      'items:pesanan_item(id, produk_id, qty, qty_siap, harga, produk:produk(kode, nama, satuan))';

  static const _kolomPengiriman =
      'id, kurir_id, status, catatan, created_at, kurir:profiles!kurir_id(nama), '
      'stops:pengiriman_stop(id, pesanan_id, urutan, status, catatan, diambil_at, selesai_at, '
      'bukti:bukti_terima(*), pesanan(kode, total, aturan_terima, customer:customers(nama, alamat, whatsapp), '
      'items:pesanan_item(id, produk_id, qty, qty_siap, harga, produk:produk(kode, nama, satuan))))';

  @override
  Future<List<Pengiriman>> pengiriman() async {
    final rows = await _db
        .from('pengiriman')
        .select(_kolomPengiriman)
        .order('created_at', ascending: false)
        .limit(100);
    return rows.map<Pengiriman>(Pengiriman.fromJson).toList();
  }

  @override
  Future<List<ReturBarang>> retur() async {
    final rows = await _db
        .from('retur_barang')
        .select(
          'id, pesanan_id, status, catatan, created_at, '
          'pesanan(kode, customer:customers(nama)), '
          'items:retur_item(produk_id, qty, produk:produk(nama, satuan))',
        )
        .order('created_at', ascending: false)
        .limit(100);
    return rows.map<ReturBarang>(ReturBarang.fromJson).toList();
  }

  @override
  Future<void> terimaRetur(
    String returId,
    Map<String, HasilRetur> hasil, {
    String? catatan,
  }) => _db.rpc(
    'terima_retur',
    params: {
      'p_retur': returId,
      'p_items': [
        for (final e in hasil.entries)
          {'produk_id': e.key, 'baik': e.value.baik, 'rusak': e.value.rusak},
      ],
      'p_catatan': catatan,
    },
  );

  @override
  Future<void> buatPengiriman({
    required String kurirId,
    required List<String> pesananIds,
    String? catatan,
  }) => _db.rpc(
    'buat_pengiriman',
    params: {'p_kurir': kurirId, 'p_pesanan': pesananIds, 'p_catatan': catatan},
  );

  @override
  Future<void> ambilPesanan(
    String pengirimanId,
    String kode,
    Map<String, double> muatan,
  ) async {
    try {
      await _db.rpc(
        'ambil_stop',
        params: {
          'p_pengiriman': pengirimanId,
          'p_kode': kode,
          'p_muatan': [
            for (final e in muatan.entries)
              {'produk_id': e.key, 'qty': e.value},
          ],
        },
      );
    } on PostgrestException catch (e) {
      // Pesan server menyebut jumlah yang benar; pengecekan buta tidak boleh bocor.
      if (e.message.startsWith('Muatan ')) {
        throw Exception('Jumlah tidak cocok. Hitung ulang muatan.');
      }
      rethrow;
    }
  }

  @override
  Future<void> berangkatPengiriman(String id) =>
      _db.rpc('berangkat_pengiriman', params: {'p_id': id});

  @override
  Future<void> gantiKurir(String pengirimanId, String kurirId) => _db.rpc(
    'ganti_kurir',
    params: {'p_pengiriman': pengirimanId, 'p_kurir': kurirId},
  );

  @override
  Future<void> batalkanPengiriman(String pengirimanId, String alasan) =>
      _db.rpc(
        'batalkan_pengiriman',
        params: {'p_pengiriman': pengirimanId, 'p_alasan': alasan},
      );

  @override
  Future<void> terimaStop(
    String stopId, {
    required MetodeTtd metode,
    Uint8List? ttdPng,
    Uint8List? foto,
    String? namaPenerima,
    required DateTime waktu,
    double? lat,
    double? lng,
  }) async {
    final pid = await _db
        .from('pengiriman_stop')
        .select('pengiriman_id')
        .eq('id', stopId)
        .single();
    final layar = metode == MetodeTtd.layar;
    final bita = layar ? ttdPng : foto;
    if (bita == null) throw Exception('Bukti terima belum ada');
    // Nama baru tiap percobaan: storage tidak menimpa berkas yang sudah ada.
    final path =
        '${pid['pengiriman_id']}/$stopId/terima-${DateTime.now().millisecondsSinceEpoch}.${layar ? 'png' : 'jpg'}';
    await _db.storage
        .from('bukti-kirim')
        .uploadBinary(
          path,
          bita,
          fileOptions: FileOptions(
            contentType: layar ? 'image/png' : 'image/jpeg',
          ),
        );
    await _db.rpc(
      'terima_stop',
      params: {
        'p_stop': stopId,
        'p_metode': metode.kode,
        'p_nama': namaPenerima,
        'p_ttd': layar ? path : null,
        'p_foto': layar ? null : path,
        'p_waktu': waktu.toUtc().toIso8601String(),
        'p_lat': lat,
        'p_lng': lng,
      },
    );
  }

  @override
  Future<BuktiTerima?> buktiTerima(String stopId) async {
    final r = await _db
        .from('bukti_terima')
        .select()
        .eq('stop_id', stopId)
        .maybeSingle();
    return r == null ? null : BuktiTerima.fromJson(r);
  }

  @override
  Future<Uint8List?> unduhBukti(String path) =>
      _db.storage.from('bukti-kirim').download(path);

  @override
  Future<AturanTerima?> aturanTtd(String pesananId) async {
    final r = await _db.rpc('aturan_ttd', params: {'p_pesanan': pesananId});
    final baris = r as List;
    if (baris.isEmpty) return null;
    final m = Map<String, dynamic>.from(baris.first as Map);
    if (m['materai'] == true) return AturanTerima.basahMaterai;
    return (m['metode'] as List).contains('layar')
        ? AturanTerima.bebas
        : AturanTerima.basah;
  }

  @override
  Future<List<PercobaanKirim>> percobaan(String stopId) async {
    final rows = await _db
        .from('percobaan_kirim')
        .select(
          'id, stop_id, nomor, alasan, dihitung, waktu, foto_path, jarak_m, alasan_gagal(nama)',
        )
        .eq('stop_id', stopId)
        .order('nomor');
    return rows.map<PercobaanKirim>(PercobaanKirim.fromJson).toList();
  }

  @override
  Future<int> catatPercobaan(
    String stopId,
    String alasan,
    Uint8List foto, {
    required double lat,
    required double lng,
  }) async {
    final pid = await _db
        .from('pengiriman_stop')
        .select('pengiriman_id')
        .eq('id', stopId)
        .single();
    final path =
        '${pid['pengiriman_id']}/$stopId/${DateTime.now().millisecondsSinceEpoch}.jpg';
    await _db.storage
        .from('bukti-kirim')
        .uploadBinary(
          path,
          foto,
          fileOptions: const FileOptions(contentType: 'image/jpeg'),
        );
    final n = await _db.rpc(
      'catat_percobaan',
      params: {
        'p_stop': stopId,
        'p_alasan': alasan,
        'p_foto': path,
        'p_lat': lat,
        'p_lng': lng,
      },
    );
    return (n as num).toInt();
  }

  @override
  Future<void> ajukanPulang(String stopId) =>
      _db.rpc('ajukan_pulang', params: {'p_stop': stopId});

  @override
  Future<List<PermintaanPulang>> permintaanPulang() async {
    final rows = await _db
        .from('permintaan_pulang')
        .select(
          'id, stop_id, pesanan_id, status, created_at, batas_at, catatan, '
          'pesanan:pesanan(cabang_id, customer:customers(nama)), kurir:profiles!diajukan_oleh(nama)',
        )
        .order('created_at', ascending: false)
        .limit(100);
    return rows.map<PermintaanPulang>(PermintaanPulang.fromJson).toList();
  }

  @override
  Future<void> putuskanPulang(
    String permintaanId,
    KeputusanPulang keputusan, {
    String? catatan,
  }) => _db.rpc(
    'putuskan_pulang',
    params: {
      'p_permintaan': permintaanId,
      'p_keputusan': keputusan.kode,
      'p_catatan': catatan,
    },
  );

  @override
  Future<int> batasPulangJam(String cabangId) async {
    final r = await _db
        .from('cabang')
        .select('batas_pulang_jam')
        .eq('id', cabangId)
        .single();
    return (r['batas_pulang_jam'] as num).toInt();
  }

  @override
  Future<void> aturBatasPulang(String cabangId, int jam) => _db.rpc(
    'atur_batas_pulang',
    params: {'p_cabang': cabangId, 'p_jam': jam},
  );

  @override
  Future<String?> urlBukti(String fotoPath) =>
      _db.storage.from('bukti-kirim').createSignedUrl(fotoPath, 600);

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
  Future<void> setujuiPesanan(
    String id, {
    required bool setuju,
    String? catatan,
  }) => _db.rpc(
    'setujui_pesanan',
    params: {'p_id': id, 'p_setuju': setuju, 'p_catatan': catatan},
  );

  @override
  Future<void> ajukanPembatalan(String pesananId, String alasan) => _db.rpc(
    'ajukan_pembatalan',
    params: {'p_pesanan': pesananId, 'p_alasan': alasan},
  );

  @override
  Future<void> batalkanPesanan(String id, String alasan) => _db.rpc(
    'batalkan_pesanan',
    params: {'p_pesanan': id, 'p_alasan': alasan},
  );

  @override
  Future<void> aturProvinsiCabang(String cabangId, String? provinsi) async {
    final rows = await _db
        .from('cabang')
        .update({
          'provinsi': provinsi?.trim().isEmpty ?? true
              ? null
              : provinsi!.trim(),
        })
        .eq('id', cabangId)
        .select('id');
    if (rows.isEmpty) throw Exception('Hanya Owner yang mengubah provinsi.');
  }

  @override
  Future<void> putuskanPembatalan(
    String pesananId, {
    required bool setuju,
    String? catatan,
  }) => _db.rpc(
    'putuskan_pembatalan',
    params: {'p_pesanan': pesananId, 'p_setuju': setuju, 'p_catatan': catatan},
  );

  @override
  Future<List<Persetujuan>> riwayatPersetujuan(String pesananId) async {
    final rows = await _db
        .from('pesanan_persetujuan')
        .select('tingkat, hasil, catatan, created_at, oleh:profiles!oleh(nama)')
        .eq('pesanan_id', pesananId)
        .order('created_at');
    return [
      for (final r in rows)
        Persetujuan(
          tingkat: r['tingkat'] as int,
          setuju: r['hasil'] == 'setuju',
          waktu: DateTime.parse(r['created_at'] as String).toLocal(),
          nama: (r['oleh'] as Map?)?['nama'] as String?,
          catatan: r['catatan'] as String?,
        ),
    ];
  }

  @override
  Future<void> siapkanItem(String itemId, String kodeProduk, double qty) =>
      _db.rpc(
        'siapkan_item',
        params: {'p_item': itemId, 'p_kode': kodeProduk, 'p_qty': qty},
      );

  @override
  Future<void> konfirmasiSiap(String pesananId) =>
      _db.rpc('konfirmasi_siap', params: {'p_pesanan': pesananId});

  @override
  Future<void> batalkanSiap(String pesananId, String alasan) => _db.rpc(
    'batalkan_siap',
    params: {'p_pesanan': pesananId, 'p_alasan': alasan},
  );

  @override
  Future<void> hapusPesanan(String id) async {
    final rows = await _db.from('pesanan').delete().eq('id', id).select('id');
    if (rows.isEmpty) {
      throw Exception('Pesanan tidak bisa dihapus. Hanya draft milik sendiri.');
    }
  }

  // ---------------------------------------------------------------- profil karyawan

  static const _kolomKaryawan =
      'id, nama, role, cabang_id, aktif, cabang:cabang(nama), hr:karyawan_hr(*), diri:karyawan_profil(*)';

  @override
  Future<Karyawan> profilSaya() async {
    final id = _db.auth.currentUser?.id;
    if (id == null) throw Exception('Belum masuk');
    final r = await _db
        .from('profiles')
        .select(_kolomKaryawan)
        .eq('id', id)
        .single();
    return Karyawan.fromJson(r);
  }

  @override
  Future<List<Karyawan>> karyawan() async {
    final rows = await _db
        .from('profiles')
        .select(_kolomKaryawan)
        .order('nama')
        .limit(500);
    return rows.map<Karyawan>(Karyawan.fromJson).toList();
  }

  @override
  Future<void> simpanProfilSaya(Map<String, String?> data) =>
      _db.rpc('simpan_profil_saya', params: {'p_data': data});

  @override
  Future<String> unggahFotoProfil(Uint8List foto) async {
    final path =
        '${_db.auth.currentUser!.id}/${DateTime.now().millisecondsSinceEpoch}.jpg';
    await _db.storage
        .from('foto-profil')
        .uploadBinary(
          path,
          foto,
          fileOptions: const FileOptions(contentType: 'image/jpeg'),
        );
    return path;
  }

  @override
  Future<String?> urlFotoProfil(String path) =>
      _db.storage.from('foto-profil').createSignedUrl(path, 600);

  @override
  Future<void> isiDataHr(String profileId, Map<String, String> data) =>
      _db.rpc('isi_data_hr', params: {'p_profile': profileId, 'p_data': data});

  @override
  Future<void> ajukanUbahHr(
    String profileId,
    KolomHr kolom,
    String nilai,
    String alasan,
  ) => _db.rpc(
    'ajukan_ubah_hr',
    params: {
      'p_profile': profileId,
      'p_kolom': kolom.kode,
      'p_nilai': nilai,
      'p_alasan': alasan,
    },
  );

  @override
  Future<List<PermintaanUbahHr>> permintaanUbahHr() async {
    final rows = await _db
        .from('permintaan_ubah_hr')
        .select(
          '*, karyawan:profiles!profile_id(nama), pengaju:profiles!diajukan_oleh(nama)',
        )
        .order('created_at', ascending: false)
        .limit(200);
    return rows.map<PermintaanUbahHr>(PermintaanUbahHr.fromJson).toList();
  }

  @override
  Future<void> putuskanUbahHr(String id, bool setuju, {String? catatan}) =>
      _db.rpc(
        'putuskan_ubah_hr',
        params: {'p_id': id, 'p_setuju': setuju, 'p_catatan': catatan},
      );

  @override
  Future<void> aturAkunAktif(String profileId, bool aktif) => _db.rpc(
    'atur_akun_aktif',
    params: {'p_profile': profileId, 'p_aktif': aktif},
  );

  @override
  Future<Map<String, Kebijakan>> kebijakan() async {
    final rows = await _db
        .from('kebijakan')
        .select('kode, nilai, minimum, maksimum, keterangan, per_cabang');
    return {for (final r in rows) r['kode'] as String: Kebijakan.fromJson(r)};
  }

  @override
  Future<void> aturKebijakan(String kode, int nilai) =>
      _db.rpc('atur_kebijakan', params: {'p_kode': kode, 'p_nilai': nilai});

  @override
  Future<Map<String, int>> kebijakanCabang(String cabangId) async {
    final rows = await _db
        .from('kebijakan_cabang')
        .select('kode, nilai')
        .eq('cabang_id', cabangId);
    return {for (final r in rows) r['kode'] as String: r['nilai'] as int};
  }

  @override
  Future<void> aturKebijakanCabang(String cabangId, String kode, int? nilai) =>
      _db.rpc(
        'atur_kebijakan_cabang',
        params: {'p_cabang': cabangId, 'p_kode': kode, 'p_nilai': nilai},
      );

  @override
  Future<bool> harusGantiSandi() async =>
      (await _db.rpc('harus_ganti_sandi')) as bool;

  @override
  Future<void> gantiSandi(String lama, String baru) async {
    if (baru.length < 12) throw Exception('Sandi baru minimal 12 karakter');
    if (baru == lama) {
      throw Exception('Sandi baru harus berbeda dari yang lama');
    }
    final email = _db.auth.currentUser?.email;
    if (email == null) throw Exception('Sesi berakhir, masuk lagi');
    try {
      await _db.auth.signInWithPassword(email: email, password: lama);
    } on AuthException {
      throw Exception('Sandi lama salah');
    }
    await _db.auth.updateUser(UserAttributes(password: baru));
    await _db.rpc('sandi_sudah_diganti');
  }

  @override
  Future<List<LogAkun>> logAkun() async {
    final rows = await _db
        .from('log_akun')
        .select()
        .order('waktu', ascending: false)
        .limit(100);
    return rows.map<LogAkun>(LogAkun.fromJson).toList();
  }

  @override
  Future<List<AlasanGagal>> alasanGagal() async {
    final rows = await _db.from('alasan_gagal').select().order('urutan');
    return rows.map<AlasanGagal>(AlasanGagal.fromJson).toList();
  }

  @override
  Future<void> aturAlasanGagal(
    String kode,
    String nama,
    bool dihitung,
    bool aktif,
  ) => _db.rpc(
    'atur_alasan_gagal',
    params: {
      'p_kode': kode,
      'p_nama': nama,
      'p_dihitung': dihitung,
      'p_aktif': aktif,
    },
  );

  @override
  Future<List<StatusKerja>> statusKerja() async {
    final rows = await _db.from('daftar_status_kerja').select().order('urutan');
    return rows.map<StatusKerja>(StatusKerja.fromJson).toList();
  }

  @override
  Future<void> aturStatusKerja(String kode, String nama, bool aktif) => _db.rpc(
    'atur_status_kerja',
    params: {'p_kode': kode, 'p_nama': nama, 'p_aktif': aktif},
  );

  @override
  Future<List<JenisPeringatan>> jenisPeringatan() async {
    final rows = await _db.from('jenis_peringatan').select().order('urutan');
    return rows.map<JenisPeringatan>(JenisPeringatan.fromJson).toList();
  }

  @override
  Future<List<SuratPeringatan>> suratPeringatan(String profileId) async {
    final rows = await _db
        .from('surat_peringatan')
        .select(
          '*, jenis_peringatan(nama, berlaku_hari), penerbit:profiles!surat_peringatan_diterbitkan_oleh_fkey(nama)',
        )
        .eq('profile_id', profileId)
        .order('tanggal', ascending: false)
        .order('dibuat_at', ascending: false);
    return rows.map<SuratPeringatan>(SuratPeringatan.fromJson).toList();
  }

  @override
  Future<void> terbitkanPeringatan(
    String profileId,
    String jenis,
    String alasan,
    DateTime tanggal,
  ) => _db.rpc(
    'terbitkan_peringatan',
    params: {
      'p_profile': profileId,
      'p_jenis': jenis,
      'p_alasan': alasan,
      'p_tanggal': tanggal.toIso8601String().substring(0, 10),
    },
  );

  @override
  Future<void> batalkanPeringatan(String id, String alasan) =>
      _db.rpc('batalkan_peringatan', params: {'p_id': id, 'p_alasan': alasan});

  @override
  Future<void> aturJenisPeringatan(
    String kode,
    String nama,
    int berlakuHari,
    bool aktif,
  ) => _db.rpc(
    'atur_jenis_peringatan',
    params: {
      'p_kode': kode,
      'p_nama': nama,
      'p_berlaku_hari': berlakuHari,
      'p_aktif': aktif,
    },
  );

  @override
  Future<List<JenisCuti>> jenisCuti() async {
    final rows = await _db.from('jenis_cuti').select().order('urutan');
    return rows.map<JenisCuti>(JenisCuti.fromJson).toList();
  }

  @override
  Future<List<SaldoCuti>> saldoCuti([String? profileId]) async {
    final rows = await _db.rpc('saldo_cuti', params: {'p_profile': profileId});
    return (rows as List)
        .map((e) => SaldoCuti.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> aturJenisCuti(
    String kode,
    String nama,
    int? jatah,
    int maksMundur,
    bool aktif,
  ) => _db.rpc(
    'atur_jenis_cuti',
    params: {
      'p_kode': kode,
      'p_nama': nama,
      'p_jatah': jatah,
      'p_maks_mundur': maksMundur,
      'p_aktif': aktif,
    },
  );

  @override
  Future<void> aturJatahKaryawan(String profileId, String kode, int? jatah) =>
      _db.rpc(
        'atur_jatah_karyawan',
        params: {'p_profile': profileId, 'p_kode': kode, 'p_jatah': jatah},
      );

  @override
  Future<List<PengajuanCuti>> pengajuanCuti() async {
    final rows = await _db
        .from('pengajuan_cuti')
        .select('*, karyawan:profiles!profile_id(nama)')
        .order('mulai', ascending: false)
        .limit(300);
    return rows.map<PengajuanCuti>(PengajuanCuti.fromJson).toList();
  }

  String _tgl(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Future<void> ajukanCuti(
    String jenis,
    DateTime mulai,
    DateTime selesai,
    String alasan,
  ) => _db.rpc(
    'ajukan_cuti',
    params: {
      'p_jenis': jenis,
      'p_mulai': _tgl(mulai),
      'p_selesai': _tgl(selesai),
      'p_alasan': alasan,
    },
  );

  @override
  Future<void> putuskanCuti(String id, bool setuju, {String? catatan}) =>
      _db.rpc(
        'putuskan_cuti',
        params: {'p_id': id, 'p_setuju': setuju, 'p_catatan': catatan},
      );

  @override
  Future<void> batalkanCuti(String id) =>
      _db.rpc('batalkan_cuti', params: {'p_id': id});

  @override
  Future<List<RekapHadir>> rekapKehadiran(DateTime bulan) async {
    final rows = await _db.rpc(
      'rekap_kehadiran',
      params: {'p_bulan': _tgl(bulan)},
    );
    return (rows as List)
        .map((e) => RekapHadir.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<List<LiburNasional>> liburNasional() async {
    final rows = await _db.from('hari_libur').select().order('tanggal');
    return (rows as List)
        .map(
          (e) => LiburNasional(
            DateTime.parse(e['tanggal'] as String),
            e['nama'] as String,
          ),
        )
        .toList();
  }

  @override
  Future<void> tambahLibur(DateTime tanggal, String nama) => _db.rpc(
    'atur_hari_libur',
    params: {'p_tanggal': _tgl(tanggal), 'p_nama': nama},
  );

  @override
  Future<List<JamKerja>> jamKerja() async {
    final rows = await _db
        .from('cabang')
        .select('id, nama, jam_masuk, toleransi_menit')
        .eq('aktif', true)
        .order('nama');
    return (rows as List).map((r) {
      final p = (r['jam_masuk'] as String).split(':');
      return JamKerja(
        r['id'] as String,
        r['nama'] as String,
        TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])),
        r['toleransi_menit'] as int,
      );
    }).toList();
  }

  @override
  Future<void> aturJamKerja(
    String cabangId,
    TimeOfDay jam,
    int toleransi,
  ) => _db.rpc(
    'atur_jam_kerja',
    params: {
      'p_cabang': cabangId,
      'p_jam_masuk':
          '${jam.hour.toString().padLeft(2, '0')}:${jam.minute.toString().padLeft(2, '0')}',
      'p_toleransi': toleransi,
    },
  );

  @override
  Future<void> hapusLibur(DateTime tanggal) =>
      _db.rpc('hapus_hari_libur', params: {'p_tanggal': _tgl(tanggal)});
}
