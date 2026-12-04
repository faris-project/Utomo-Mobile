-- Hierarki peran: owner > branch_manager > supervisor > sales.
-- 'admin' berganti nama jadi 'supervisor'. Nilai baru baru boleh dipakai di migrasi berikutnya.
alter type user_role rename value 'admin' to 'supervisor';
alter type user_role add value if not exists 'branch_manager' before 'supervisor';
