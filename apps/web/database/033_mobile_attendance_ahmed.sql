UPDATE users SET mobile_attendance=true
WHERE role='employee' AND deleted_at IS NULL AND name LIKE '%احمد سيد ابراهيم الشوبكي%';
UPDATE users SET mobile_attendance=false
WHERE role='employee' AND deleted_at IS NULL AND name LIKE '%محمد جابر%';
