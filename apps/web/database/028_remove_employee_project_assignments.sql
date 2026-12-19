CREATE OR REPLACE FUNCTION work_plan(uid uuid,wd date,site uuid,pid bigint)
RETURNS TABLE(assigned uuid,shift_start text,shift_end text,break_rules jsonb,rest boolean,leave_type text,holiday text,delay_minutes int)
LANGUAGE sql STABLE AS $$
 SELECT NULL::uuid,coalesce(s.start_time,time '06:00')::text,coalesce(s.end_time,time '15:00')::text,
 s.break_rules,
 (h.title IS NOT NULL OR (x.kind IS DISTINCT FROM 'friday_work' AND extract(dow from wd)::int=ANY(coalesce(s.days_off,p.days_off)))),
 coalesce(l.kind,CASE WHEN x.kind='leave' THEN 'manual_leave' END),h.title,p.absence_delay
 FROM policies p
 LEFT JOIN LATERAL (SELECT * FROM site_rules v WHERE v.project_id=site AND v.since<=wd ORDER BY v.since DESC LIMIT 1) s ON true
 LEFT JOIN exceptions x ON x.user_id=uid AND x.work_day=wd
 LEFT JOIN LATERAL (SELECT kind FROM leave_requests WHERE user_id=uid AND status='approved' AND wd BETWEEN start_day AND end_day ORDER BY created_at DESC LIMIT 1) l ON true
 LEFT JOIN LATERAL (SELECT title FROM work_holidays WHERE wd BETWEEN starts AND ends AND (project_id IS NULL OR project_id=site) ORDER BY project_id NULLS LAST,starts LIMIT 1) h ON true
 WHERE p.id=pid
$$;
