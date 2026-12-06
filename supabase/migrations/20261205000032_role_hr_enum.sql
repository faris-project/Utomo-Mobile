-- Peran HR. Nilai enum baru harus di-commit sendiri sebelum dipakai (migrasi 033).
alter type user_role add value if not exists 'hr' after 'manajemen';
