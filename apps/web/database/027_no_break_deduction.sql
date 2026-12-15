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
SET break_rules=CASE WHEN jsonb_typeof(break_rules)='object'
 THEN jsonb_set(break_rules,'{break_mode}','"none"'::jsonb,true)
 ELSE '{"break_mode":"none"}'::jsonb END
WHERE break_rules IS NOT NULL
 AND (jsonb_typeof(break_rules) IS DISTINCT FROM 'object' OR break_rules->>'break_mode' IS DISTINCT FROM 'none');

UPDATE attendance
SET schedule=jsonb_set(
 schedule,
 '{break_rules}',
 CASE WHEN jsonb_typeof(schedule->'break_rules')='object'
  THEN jsonb_set(schedule->'break_rules','{break_mode}','"none"'::jsonb,true)
  ELSE '{"break_mode":"none"}'::jsonb END,
 true
)
WHERE out_at IS NULL AND jsonb_typeof(schedule)='object'
 AND (jsonb_typeof(schedule->'break_rules') IS DISTINCT FROM 'object'
  OR schedule->'break_rules'->>'break_mode' IS DISTINCT FROM 'none');
