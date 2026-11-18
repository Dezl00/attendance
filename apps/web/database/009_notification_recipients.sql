INSERT INTO notifications(title,body,image_url,created_by,recipient_id,created_at)
SELECT n.title,n.body,n.image_url,n.created_by,u.id,n.created_at
FROM notifications n JOIN users u ON u.created_at<=n.created_at
WHERE n.recipient_id IS NULL AND n.created_by IS NOT NULL;
-- Unscoped legacy rows are retained for audit but never returned to accounts.
