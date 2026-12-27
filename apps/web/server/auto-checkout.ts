import {assertOpen} from "./work-rules";
import { audit, one, type DB } from "./db";
import { hours } from "./attendance";

const autoCheckoutGraceHours = 5;

export async function autoCheckout(db:DB,now=new Date()) {
  return (db as DB & {transaction?:<T>(work:(tx:DB)=>Promise<T>)=>Promise<T>}).transaction
    ? (db as DB & {transaction:<T>(work:(tx:DB)=>Promise<T>)=>Promise<T>}).transaction(tx=>closeDue(tx,now))
    : closeDue(db,now);
}

async function closeDue(db:DB,now:Date) {
  // A malformed schedule time in one row must not poison the batch:
  // the cast is regex-guarded, and each row closes under its own
  // savepoint so one bad record (or a payroll-closed day) is skipped
  // and logged instead of rolling back every other auto-checkout.
  const rows=(await db.query<{id:string;user_id:string;work_day:string;in_at:string;project_id:string;start_time:string;end_time:string;rules:Record<string,any>}>(
    `SELECT r.id,r.user_id,r.work_day::text,r.in_at,r.in_project project_id,
      CASE WHEN r.schedule->>'shift_start' ~ '^([01][0-9]|2[0-3]):[0-5][0-9]' THEN r.schedule->>'shift_start' ELSE coalesce(p.start_time::text,'06:00:00') END start_time,
      CASE WHEN r.schedule->>'shift_end' ~ '^([01][0-9]|2[0-3]):[0-5][0-9]' THEN r.schedule->>'shift_end' ELSE coalesce(p.end_time::text,'15:00:00') END end_time,
      to_jsonb(pol)||coalesce(r.schedule->'break_rules','{}'::jsonb) rules
     FROM attendance r LEFT JOIN projects p ON p.id=r.in_project JOIN policies pol ON pol.id=r.policy_id
     WHERE r.out_at IS NULL AND $1 >= ((r.work_day+coalesce(
       CASE WHEN r.schedule->>'shift_end' ~ '^([01][0-9]|2[0-3]):[0-5][0-9]' THEN (r.schedule->>'shift_end')::time END,
       p.end_time,time '15:00')) AT TIME ZONE 'Asia/Riyadh') + make_interval(hours => $2)
     ORDER BY r.id LIMIT 500 FOR UPDATE OF r SKIP LOCKED`,[now,autoCheckoutGraceHours])).rows;
  let closed=0,skipped=0;
  for(const row of rows) {
    await db.query("SAVEPOINT auto_checkout_row");
    try {
      await assertOpen(db,row.work_day);
      const scheduledEnd=new Date(`${row.work_day}T${row.end_time.slice(0,8)}+03:00`);
      const autoCheckoutAfter=new Date(+scheduledEnd+autoCheckoutGraceHours*60*60*1000);
      const end=new Date(Math.max(+scheduledEnd,+new Date(row.in_at)));
      const h=hours(new Date(row.in_at),end,row.work_day,row.start_time,row.end_time,row.rules);
      const changed=await one(db,`UPDATE attendance SET auto_closed=true,out_at=$2,out_project=$3,actual_minutes=$4,net_minutes=$5,overtime_minutes=0
        WHERE id=$1 AND out_at IS NULL RETURNING id`,[row.id,end,row.project_id,h.actual,h.net]);
      if(changed) {
        await audit(db,null,"attendance_auto_checked_out",row.id,{project_id:row.project_id,scheduled_end:scheduledEnd.toISOString(),auto_checkout_after:autoCheckoutAfter.toISOString()});
        closed++;
      }
      await db.query("RELEASE SAVEPOINT auto_checkout_row");
    } catch(error) {
      await db.query("ROLLBACK TO SAVEPOINT auto_checkout_row").catch(()=>undefined);
      await db.query("RELEASE SAVEPOINT auto_checkout_row").catch(()=>undefined);
      skipped++;
      console.error("[auto-checkout] skipped row",row.id,error instanceof Error?error.message:"failed");
    }
  }
  return {closed,skipped};
}
