-- Peran gudang dan pengiriman. Nilai baru baru boleh dipakai di migrasi berikutnya.
alter type user_role add value if not exists 'inventory' after 'supervisor';
alter type user_role add value if not exists 'miles' after 'inventory';
