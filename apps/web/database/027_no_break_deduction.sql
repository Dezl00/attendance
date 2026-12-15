INSERT INTO policies(
 late_enabled,grace_enabled,grace_minutes,max_accuracy,overtime,warnings,deductions,actor,reason,effective_at,
 ordinary_enabled,sick_enabled,sick_proof,late_mode,break_mode,break_minutes,break_threshold,break_start,break_end,
 payroll_day,week_start,days_off,overtime_min,overtime_step,count_early,absence_delay
)
SELECT late_enabled,grace_enabled,grace_minutes,max_accuracy,overtime,warnings,deductions,NULL,
 'Break deduction disabled by system configuration',clock_timestamp(),
 ordinary_enabled,sick_enabled,sick_proof,late_mode,'none',break_minutes,break_threshold,break_start,break_end,
 payroll_day,week_start,days_off,overtime_min,overtime_step,count_early,absence_delay
FROM policies
ORDER BY id DESC
LIMIT 1;

UPDATE site_rules
SET break_rules=jsonb_set(break_rules,'{break_mode}','"none"'::jsonb,true)
WHERE break_rules IS NOT NULL AND break_rules->>'break_mode' IS DISTINCT FROM 'none';

UPDATE attendance
SET schedule=jsonb_set(
 schedule,
 '{break_rules}',
 jsonb_set(coalesce(schedule->'break_rules','{}'::jsonb),'{break_mode}','"none"'::jsonb,true),
 true
)
WHERE out_at IS NULL AND schedule IS NOT NULL
 AND coalesce(schedule->'break_rules','{}'::jsonb)->>'break_mode' IS DISTINCT FROM 'none';
