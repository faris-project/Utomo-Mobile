-- Status baru untuk pesanan yang dibatalkan setelah disetujui penuh. Nilai enum baru tidak bisa
-- dipakai dalam transaksi yang sama, jadi dipisah dari migrasi 028 yang memakainya.
alter type pesanan_status add value if not exists 'dibatalkan';
