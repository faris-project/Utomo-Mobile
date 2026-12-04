#!/usr/bin/env python3
"""Ubah ekspor customer sistem lama (CSV/TSV) menjadi SQL impor untuk tabel customers.

Kolom sistem lama -> kolom kita:
  KODE CUSTOMER -> kode_customer      NAMA CUSTOMER -> nama      ALAMAT CUSTOMER -> alamat
  DESA -> desa    KOTA/KAB -> kota_kab    PROVINSI -> provinsi    KODE SLS -> kode_sls    SLS -> sls
  LATITUDE/LONGITUDE -> lokasi (titik terdaftar)
  GPS - LATITUDE/GPS - LONGITUDE -> lokasi_gps (titik hasil GPS lapangan)
Kecamatan diturunkan otomatis dari koordinat. Kategori dan status memakai nilai bawaan
(--kategori, --status) karena tidak ada di data lama. Impor ulang aman: baris dengan
kode yang sama di cabang yang sama diperbarui.

Pakai:  python3 tools/impor_customer_lama.py data.csv --cabang PBG > impor.sql
Lalu jalankan impor.sql ke database (psql atau `supabase db query --remote --file impor.sql`).
"""
import argparse, csv, sys

KOLOM = {
    "kode_customer": "KODE CUSTOMER", "nama": "NAMA CUSTOMER", "alamat": "ALAMAT CUSTOMER",
    "desa": "DESA", "kota_kab": "KOTA/KAB", "provinsi": "PROVINSI", "kode_sls": "KODE SLS",
    "sls": "SLS", "lat": "LATITUDE", "lng": "LONGITUDE",
    "lat_gps": "GPS - LATITUDE", "lng_gps": "GPS - LONGITUDE",
}


def q(v):
    return "null" if v is None or v == "" else "'" + v.replace("'", "''") + "'"


def titik(lat, lng):
    """Kembalikan ekspresi geography, atau null bila kosong/tidak valid (0,0 dianggap kosong)."""
    try:
        la, lo = float(lat.replace(",", ".")), float(lng.replace(",", "."))
    except (ValueError, AttributeError):
        return "null", None
    if (la, lo) == (0.0, 0.0) or not (-90 <= la <= 90 and -180 <= lo <= 180):
        return "null", f"koordinat tidak valid ({lat}, {lng})"
    return f"st_setsrid(st_makepoint({lo}, {la}), 4326)::geography", None


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("berkas")
    ap.add_argument("--cabang", required=True, help="kode cabang tujuan, mis. PBG")
    ap.add_argument("--kategori", default="toko_bangunan")
    ap.add_argument("--status", default="prospek")
    a = ap.parse_args()

    with open(a.berkas, newline="", encoding="utf-8-sig") as f:
        contoh = f.read(4096)
        f.seek(0)
        delim = "\t" if contoh.count("\t") > contoh.count(",") else ","
        baca = csv.DictReader(f, delimiter=delim)
        baca.fieldnames = [h.strip().upper() for h in baca.fieldnames or []]
        hilang = [v for v in ("KODE CUSTOMER", "NAMA CUSTOMER") if v not in baca.fieldnames]
        if hilang:
            sys.exit(f"Kolom wajib tidak ada: {', '.join(hilang)}")
        out, lewat = [], 0
        for no, r in enumerate(baca, start=2):
            g = lambda k: (r.get(KOLOM[k]) or "").strip()
            if not g("nama") or not g("kode_customer"):
                print(f"-- baris {no} dilewati: kode atau nama kosong", file=sys.stderr)
                lewat += 1
                continue
            lok, e1 = titik(g("lat"), g("lng"))
            gps, e2 = titik(g("lat_gps"), g("lng_gps"))
            for e in (e1, e2):
                if e:
                    print(f"-- baris {no}: {e}", file=sys.stderr)
            out.append(
                "insert into customers (cabang_id, kode_customer, nama, alamat, desa, kota_kab, provinsi,"
                " kode_sls, sls, kategori, status, lokasi, lokasi_gps)\n"
                f"select c.id, {q(g('kode_customer'))}, {q(g('nama'))}, {q(g('alamat'))}, {q(g('desa'))},"
                f" {q(g('kota_kab'))}, {q(g('provinsi'))}, {q(g('kode_sls'))}, {q(g('sls'))},"
                f" '{a.kategori}', '{a.status}', {lok}, {gps}\n"
                f"from cabang c where c.kode = {q(a.cabang)}\n"
                "on conflict (cabang_id, lower(kode_customer)) where kode_customer is not null do update set\n"
                "  nama = excluded.nama, alamat = excluded.alamat, desa = excluded.desa,"
                " kota_kab = excluded.kota_kab, provinsi = excluded.provinsi,\n"
                "  kode_sls = excluded.kode_sls, sls = excluded.sls, lokasi = excluded.lokasi,"
                " lokasi_gps = excluded.lokasi_gps, updated_at = now();"
            )
    print(f"-- {len(out)} customer, {lewat} baris dilewati")
    print("begin;")
    print("\n".join(out))
    print("commit;")


if __name__ == "__main__":
    main()
