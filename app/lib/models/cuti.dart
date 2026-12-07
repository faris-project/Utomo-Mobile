import 'package:material_ui/material_ui.dart' show TimeOfDay;

import 'models.dart';

/// Jatah cuti tahunan; sama dengan angka di fungsi `sisa_cuti` di database.
const jatahCutiTahunan = 12;

enum JenisCuti {
  cuti('cuti', 'Cuti'),
  sakit('sakit', 'Sakit'),
  izin('izin', 'Izin');

  const JenisCuti(this.kode, this.label);
  final String kode;
  final String label;

  static JenisCuti parse(String v) =>
      JenisCuti.values.firstWhere((e) => e.kode == v, orElse: () => izin);
}

enum StatusCuti {
  menunggu('menunggu', 'Menunggu'),
  disetujui('disetujui', 'Disetujui'),
  ditolak('ditolak', 'Ditolak'),
  dibatalkan('dibatalkan', 'Dibatalkan');

  const StatusCuti(this.kode, this.label);
  final String kode;
  final String label;

  static StatusCuti parse(String v) =>
      StatusCuti.values.firstWhere((e) => e.kode == v, orElse: () => menunggu);
}

/// Hari kerja = Senin sampai Sabtu (sama dengan `private.hari_kerja` di database).
int hariKerja(DateTime mulai, DateTime selesai) {
  var n = 0;
  for (
    var d = DateTime(mulai.year, mulai.month, mulai.day);
    !d.isAfter(selesai);
    d = DateTime(d.year, d.month, d.day + 1)
  ) {
    if (d.weekday != DateTime.sunday) n++;
  }
  return n;
}

class PengajuanCuti {
  const PengajuanCuti({
    required this.id,
    required this.profileId,
    required this.nama,
    required this.jenis,
    required this.mulai,
    required this.selesai,
    required this.hari,
    required this.alasan,
    required this.status,
    required this.dibuat,
    this.catatan,
  });
  final String id;
  final String profileId;
  final String nama;
  final JenisCuti jenis;
  final DateTime mulai;
  final DateTime selesai;
  final int hari;
  final String alasan;
  final StatusCuti status;
  final String? catatan;
  final DateTime dibuat;

  PengajuanCuti salin({StatusCuti? status, String? catatan}) => PengajuanCuti(
    id: id,
    profileId: profileId,
    nama: nama,
    jenis: jenis,
    mulai: mulai,
    selesai: selesai,
    hari: hari,
    alasan: alasan,
    status: status ?? this.status,
    dibuat: dibuat,
    catatan: catatan ?? this.catatan,
  );

  factory PengajuanCuti.fromJson(Map<String, dynamic> j) => PengajuanCuti(
    id: j['id'] as String,
    profileId: j['profile_id'] as String,
    nama: (j['karyawan'] as Map?)?['nama'] as String? ?? '',
    jenis: JenisCuti.parse(j['jenis'] as String),
    mulai: DateTime.parse(j['mulai'] as String),
    selesai: DateTime.parse(j['selesai'] as String),
    hari: j['hari'] as int,
    alasan: j['alasan'] as String,
    status: StatusCuti.parse(j['status'] as String),
    catatan: j['catatan'] as String?,
    dibuat: DateTime.parse(j['created_at'] as String).toLocal(),
  );
}

class RekapHadir {
  const RekapHadir({
    required this.profileId,
    required this.nama,
    required this.role,
    required this.hariKerja,
    required this.hadir,
    required this.cuti,
    required this.sakit,
    required this.izin,
    required this.alpa,
    required this.perluTinjau,
    this.terlambat = 0,
    this.cabangNama,
  });
  final String profileId;
  final String nama;
  final UserRole role;
  final String? cabangNama;
  final int hariKerja;
  final int hadir;
  final int cuti;
  final int sakit;
  final int izin;
  final int alpa;
  final int perluTinjau;
  final int terlambat;

  factory RekapHadir.fromJson(Map<String, dynamic> j) => RekapHadir(
    profileId: j['profile_id'] as String,
    nama: j['nama'] as String,
    role: UserRole.parse(j['role'] as String),
    cabangNama: j['cabang_nama'] as String?,
    hariKerja: j['hari_kerja'] as int,
    hadir: j['hadir'] as int,
    cuti: j['cuti'] as int,
    sakit: j['sakit'] as int,
    izin: j['izin'] as int,
    alpa: j['alpa'] as int,
    perluTinjau: j['perlu_tinjau'] as int,
    terlambat: j['terlambat'] as int,
  );

  static const kepalaCsv =
      'Nama,Jabatan,Cabang,Hari kerja,Hadir,Cuti,Sakit,Izin,Alpa,Terlambat,Perlu tinjau';

  String get barisCsv => [
    nama,
    role.label,
    cabangNama ?? '',
    hariKerja,
    hadir,
    cuti,
    sakit,
    izin,
    alpa,
    terlambat,
    perluTinjau,
  ].map((e) => '"${e.toString().replaceAll('"', '""')}"').join(',');
}

/// Jam masuk dan toleransi keterlambatan satu cabang.
class JamKerja {
  const JamKerja(this.cabangId, this.cabang, this.jamMasuk, this.toleransi);
  final String cabangId;
  final String cabang;
  final TimeOfDay jamMasuk;
  final int toleransi;
}

class LiburNasional {
  const LiburNasional(this.tanggal, this.nama);
  final DateTime tanggal;
  final String nama;
}
