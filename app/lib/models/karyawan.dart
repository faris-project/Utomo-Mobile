import 'models.dart';

/// Cara mengisi satu data HR.
enum TipeIsi { teks, tanggal, pilihan, cabang }

/// Data kepegawaian yang dikunci HR. Mengubahnya butuh persetujuan HR lalu Owner.
/// `jabatan` dan `cabang_id` tersimpan di profiles, sisanya di karyawan_hr.
enum KolomHr {
  nomorId('nomor_id', 'Nomor ID karyawan', 'Identitas'),
  namaLengkap('nama_lengkap', 'Nama lengkap', 'Identitas'),
  jenisKelamin(
    'jenis_kelamin',
    'Jenis kelamin',
    'Identitas',
    tipe: TipeIsi.pilihan,
    pilihan: [('L', 'Laki-laki'), ('P', 'Perempuan')],
  ),
  tanggalLahir(
    'tanggal_lahir',
    'Tanggal lahir',
    'Identitas',
    tipe: TipeIsi.tanggal,
  ),
  nikKtp('nik_ktp', 'NIK KTP (16 digit)', 'Identitas'),
  tanggalMasuk(
    'tanggal_masuk',
    'Tanggal masuk',
    'Kepegawaian',
    tipe: TipeIsi.tanggal,
  ),
  statusKerja(
    'status_kerja',
    'Status kerja',
    'Kepegawaian',
    // Pilihan dibaca dari tabel `daftar_status_kerja` (statusKerjaProvider), bukan ditulis di sini.
    tipe: TipeIsi.pilihan,
  ),
  jabatan(
    'jabatan',
    'Jabatan',
    'Kepegawaian',
    tipe: TipeIsi.pilihan,
    diProfiles: true,
  ),
  cabang(
    'cabang_id',
    'Cabang',
    'Kepegawaian',
    tipe: TipeIsi.cabang,
    diProfiles: true,
  ),
  bank('bank', 'Bank', 'Penggajian'),
  rekeningNo('rekening_no', 'Nomor rekening', 'Penggajian'),
  rekeningNama('rekening_nama', 'Nama pemilik rekening', 'Penggajian'),
  npwp('npwp', 'NPWP', 'Penggajian'),
  bpjsKesehatan('bpjs_kesehatan', 'BPJS Kesehatan', 'Penggajian'),
  bpjsKetenagakerjaan(
    'bpjs_ketenagakerjaan',
    'BPJS Ketenagakerjaan',
    'Penggajian',
  );

  const KolomHr(
    this.kode,
    this.label,
    this.kelompok, {
    this.tipe = TipeIsi.teks,
    this.pilihan = const [],
    this.diProfiles = false,
  });
  final String kode;
  final String label;
  final String kelompok;
  final TipeIsi tipe;

  /// Pasangan nilai tersimpan dan teks tampilan. Untuk jabatan diambil dari [UserRole].
  final List<(String, String)> pilihan;

  /// Disimpan di profiles (jabatan, cabang): tidak bisa diisi awal, hanya diubah lewat permintaan.
  final bool diProfiles;

  static KolomHr parse(String kode) =>
      KolomHr.values.firstWhere((k) => k.kode == kode, orElse: () => nomorId);

  static const kelompokUrut = ['Identitas', 'Kepegawaian', 'Penggajian'];

  List<(String, String)> get opsi => this == jabatan
      ? [for (final r in UserRole.values) (r.kode, r.label)]
      : pilihan;

  /// Teks tampilan untuk nilai tersimpan.
  String tampil(String? nilai, {String Function(String id)? namaCabang}) {
    if (nilai == null || nilai.isEmpty) return '';
    if (tipe == TipeIsi.cabang) return namaCabang?.call(nilai) ?? nilai;
    for (final o in opsi) {
      if (o.$1 == nilai) return o.$2;
    }
    return nilai;
  }
}

/// Data diri yang dilengkapi karyawan sendiri tanpa persetujuan.
enum KolomDiri {
  noHp('no_hp', 'Nomor HP'),
  whatsapp('whatsapp', 'WhatsApp'),
  emailPribadi('email_pribadi', 'Email pribadi'),
  alamat('alamat', 'Alamat domisili'),
  daruratNama('darurat_nama', 'Kontak darurat: nama'),
  daruratHubungan('darurat_hubungan', 'Kontak darurat: hubungan'),
  daruratNo('darurat_no', 'Kontak darurat: nomor'),
  pendidikan('pendidikan', 'Pendidikan terakhir'),
  ukuranSeragam('ukuran_seragam', 'Ukuran seragam');

  const KolomDiri(this.kode, this.label);
  final String kode;
  final String label;
}

/// Seorang karyawan dengan data HR dan data dirinya. Nilai kosong tidak ada di peta.
class Karyawan {
  const Karyawan({
    required this.id,
    required this.nama,
    required this.role,
    required this.aktif,
    this.cabangId,
    this.cabangNama,
    this.hr = const {},
    this.diri = const {},
    this.fotoPath,
  });
  final String id;
  final String nama;
  final UserRole role;
  final bool aktif;
  final String? cabangId;
  final String? cabangNama;

  /// Kunci: [KolomHr.kode], tanpa jabatan dan cabang (lihat [nilaiHr]).
  final Map<String, String> hr;
  final Map<String, String> diri;
  final String? fotoPath;

  /// Nilai satu kolom HR, termasuk jabatan dan cabang yang tersimpan di profiles.
  String? nilaiHr(KolomHr k) => switch (k) {
    KolomHr.jabatan => role.kode,
    KolomHr.cabang => cabangId,
    _ => hr[k.kode],
  };

  /// Kolom yang HR bisa isi langsung (belum terisi dan tersimpan di karyawan_hr).
  static final kolomIsian = [
    for (final k in KolomHr.values)
      if (!k.diProfiles) k,
  ];

  int get hrTerisi => kolomIsian.where((k) => hr[k.kode] != null).length;
  int get hrTotal => kolomIsian.length;
  bool get hrLengkap => hrTerisi == hrTotal;

  int get diriTerisi =>
      KolomDiri.values.where((k) => diri[k.kode] != null).length;
  int get diriTotal => KolomDiri.values.length;

  Karyawan salin({
    String? nama,
    bool? aktif,
    UserRole? role,
    String? cabangId,
    String? cabangNama,
    Map<String, String>? hr,
    Map<String, String>? diri,
  }) => Karyawan(
    id: id,
    nama: nama ?? this.nama,
    role: role ?? this.role,
    aktif: aktif ?? this.aktif,
    cabangId: cabangId ?? this.cabangId,
    cabangNama: cabangNama ?? this.cabangNama,
    hr: hr ?? this.hr,
    diri: diri ?? this.diri,
    fotoPath: (diri ?? this.diri)['foto_path'],
  );

  static Map<String, String> _peta(dynamic baris, Set<String> abaikan) {
    final Map<String, dynamic>? m = switch (baris) {
      final Map<String, dynamic> x => x,
      final List l when l.isNotEmpty => l.first as Map<String, dynamic>,
      _ => null,
    };
    return {
      if (m != null)
        for (final e in m.entries)
          if (!abaikan.contains(e.key) &&
              e.value != null &&
              '${e.value}'.isNotEmpty)
            e.key: '${e.value}',
    };
  }

  factory Karyawan.fromJson(Map<String, dynamic> j) {
    const abaikan = {'profile_id', 'updated_at'};
    final diri = _peta(j['diri'], abaikan);
    return Karyawan(
      id: j['id'] as String,
      nama: j['nama'] as String,
      role: UserRole.parse(j['role'] as String),
      aktif: j['aktif'] as bool? ?? true,
      cabangId: j['cabang_id'] as String?,
      cabangNama: (j['cabang'] as Map?)?['nama'] as String?,
      hr: _peta(j['hr'], abaikan),
      diri: diri,
      fotoPath: diri['foto_path'],
    );
  }
}

enum StatusUbahHr {
  menungguHr('menunggu_hr', 'Menunggu HR'),
  menungguOwner('menunggu_owner', 'Menunggu Owner'),
  disetujui('disetujui', 'Disetujui'),
  ditolak('ditolak', 'Ditolak');

  const StatusUbahHr(this.kode, this.label);
  final String kode;
  final String label;

  bool get menunggu => this == menungguHr || this == menungguOwner;

  static StatusUbahHr parse(String v) => StatusUbahHr.values.firstWhere(
    (e) => e.kode == v,
    orElse: () => menungguHr,
  );
}

/// Permintaan mengubah satu data HR: diajukan karyawan atau HR, disetujui HR, lalu Owner.
class PermintaanUbahHr {
  const PermintaanUbahHr({
    required this.id,
    required this.profileId,
    required this.kolom,
    required this.baru,
    required this.alasan,
    required this.status,
    required this.diajukanOleh,
    required this.dibuat,
    this.karyawanNama = '',
    this.pengajuNama = '',
    this.lama,
    this.catatan,
  });
  final String id;
  final String profileId;
  final String karyawanNama;
  final KolomHr kolom;
  final String? lama;
  final String baru;
  final String alasan;
  final StatusUbahHr status;
  final String diajukanOleh;
  final String pengajuNama;
  final String? catatan;
  final DateTime dibuat;

  PermintaanUbahHr salin({StatusUbahHr? status, String? catatan}) =>
      PermintaanUbahHr(
        id: id,
        profileId: profileId,
        kolom: kolom,
        baru: baru,
        alasan: alasan,
        status: status ?? this.status,
        diajukanOleh: diajukanOleh,
        dibuat: dibuat,
        karyawanNama: karyawanNama,
        pengajuNama: pengajuNama,
        lama: lama,
        catatan: catatan ?? this.catatan,
      );

  factory PermintaanUbahHr.fromJson(Map<String, dynamic> j) => PermintaanUbahHr(
    id: j['id'] as String,
    profileId: j['profile_id'] as String,
    kolom: KolomHr.parse(j['kolom'] as String),
    lama: j['nilai_lama'] as String?,
    baru: j['nilai_baru'] as String,
    alasan: j['alasan'] as String,
    status: StatusUbahHr.parse(j['status'] as String),
    diajukanOleh: j['diajukan_oleh'] as String,
    dibuat: DateTime.parse(j['created_at'] as String).toLocal(),
    karyawanNama: (j['karyawan'] as Map?)?['nama'] as String? ?? '',
    pengajuNama: (j['pengaju'] as Map?)?['nama'] as String? ?? '',
    catatan: j['catatan'] as String?,
  );
}

/// Satu baris tabel `jenis_peringatan`.
class JenisPeringatan {
  const JenisPeringatan({
    required this.kode,
    required this.nama,
    required this.berlakuHari,
    this.aktif = true,
  });
  final String kode;
  final String nama;
  final int berlakuHari;
  final bool aktif;

  factory JenisPeringatan.fromJson(Map<String, dynamic> j) => JenisPeringatan(
    kode: j['kode'] as String,
    nama: j['nama'] as String,
    berlakuHari: j['berlaku_hari'] as int,
    aktif: j['aktif'] as bool,
  );
}

/// Surat peringatan. Masih berlaku dihitung dari tanggal dan masa berlaku jenisnya.
class SuratPeringatan {
  const SuratPeringatan({
    required this.id,
    required this.profileId,
    required this.jenis,
    required this.jenisNama,
    required this.berlakuHari,
    required this.tanggal,
    required this.alasan,
    required this.penerbitNama,
    this.dibatalkanAt,
    this.alasanBatal,
  });
  final String id;
  final String profileId;
  final String jenis;
  final String jenisNama;
  final int berlakuHari;
  final DateTime tanggal;
  final String alasan;
  final String penerbitNama;
  final DateTime? dibatalkanAt;
  final String? alasanBatal;

  bool get dibatalkan => dibatalkanAt != null;
  DateTime get berlakuSampai => tanggal.add(Duration(days: berlakuHari));
  bool masihBerlaku(DateTime sekarang) =>
      !dibatalkan && sekarang.isBefore(berlakuSampai);

  factory SuratPeringatan.fromJson(Map<String, dynamic> j) => SuratPeringatan(
    id: j['id'] as String,
    profileId: j['profile_id'] as String,
    jenis: j['jenis'] as String,
    jenisNama: (j['jenis_peringatan'] as Map)['nama'] as String,
    berlakuHari: (j['jenis_peringatan'] as Map)['berlaku_hari'] as int,
    tanggal: DateTime.parse(j['tanggal'] as String),
    alasan: j['alasan'] as String,
    penerbitNama: (j['penerbit'] as Map?)?['nama'] as String? ?? '',
    dibatalkanAt: j['dibatalkan_at'] == null
        ? null
        : DateTime.parse(j['dibatalkan_at'] as String),
    alasanBatal: j['alasan_batal'] as String?,
  );
}
