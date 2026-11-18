ALTER TABLE notifications ADD COLUMN read_at timestamptz, ADD COLUMN destination text;
UPDATE notifications SET destination = CASE
  WHEN title IN ('طلب إجازة جديد','تمت الموافقة على الإجازة','تم رفض طلب الإجازة') THEN 'leaves'
  WHEN title IN ('شكوى جديدة','تمت معالجة الشكوى','تم إغلاق الشكوى') THEN 'complaints'
  WHEN title IN ('طلب تصحيح جديد','تمت الموافقة على طلب التصحيح','تم رفض طلب التصحيح') THEN 'corrections'
  WHEN title='تحديث سجل الراتب' THEN 'salaries'
  WHEN title IN ('تذكير بتسجيل الحضور','تذكير بتسجيل الانصراف') THEN 'attendance'
END WHERE created_by IS NULL;
CREATE INDEX notifications_unread_recipient ON notifications(recipient_id) WHERE read_at IS NULL;
