CREATE TABLE notification_announcements (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 created_by uuid NOT NULL REFERENCES users,
 title text NOT NULL CHECK(length(title) BETWEEN 1 AND 120),
 body text NOT NULL CHECK(length(body) BETWEEN 1 AND 1000),
 image_url text,
 audience text NOT NULL CHECK(audience IN ('all','selected','legacy')),
 recipient_count integer NOT NULL DEFAULT 0 CHECK(recipient_count>=0),
 device_count integer NOT NULL DEFAULT 0 CHECK(device_count>=0),
 sent_devices integer NOT NULL DEFAULT 0 CHECK(sent_devices>=0),
 failed_devices integer NOT NULL DEFAULT 0 CHECK(failed_devices>=0),
 removed_devices integer NOT NULL DEFAULT 0 CHECK(removed_devices>=0),
 legacy boolean NOT NULL DEFAULT false,
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX notification_announcements_created ON notification_announcements(created_at DESC,id DESC);

ALTER TABLE notifications ADD COLUMN campaign_id uuid REFERENCES notification_announcements ON DELETE SET NULL;

CREATE TEMP TABLE notification_legacy_campaign_map ON COMMIT DROP AS
 SELECT (array_agg(id ORDER BY created_at,id))[1] id,created_by,title,body,image_url,
        date_trunc('minute',created_at) sent_minute,count(*)::integer recipient_count,min(created_at) created_at
 FROM notifications WHERE created_by IS NOT NULL
 GROUP BY created_by,title,body,image_url,date_trunc('minute',created_at);
INSERT INTO notification_announcements(id,created_by,title,body,image_url,audience,recipient_count,legacy,created_at)
 SELECT id,created_by,title,body,image_url,'legacy',recipient_count,true,created_at
 FROM notification_legacy_campaign_map;
UPDATE notifications n SET campaign_id=m.id
 FROM notification_legacy_campaign_map m
 WHERE n.created_by=m.created_by AND n.title=m.title AND n.body=m.body
   AND n.image_url IS NOT DISTINCT FROM m.image_url
   AND date_trunc('minute',n.created_at)=m.sent_minute;
CREATE INDEX notifications_campaign ON notifications(campaign_id);
