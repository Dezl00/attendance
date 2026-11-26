import { audit, one, type DB } from "./db";
import { hours } from "./attendance";

const autoCheckoutGraceHours = 5;

export async function autoCheckout(db:DB,now=new Date()) {
  return (db as DB & {transaction?:<T>(work:(tx:DB)=>Promise<T>)=>Promise<T>}).transaction
    ? (db as DB & {transaction:<T>(work:(tx:DB)=>Promise<T>)=>Promise<T>}).transaction(tx=>closeDue(tx,now))
    : closeDue(db,now);
}

async function closeDue(db:DB,now:Date) {
  const rows=(await db.query<{id:string;user_id:string;work_day:string;in_at:string;project_id:string;start_time:string;end_time:string}>(
    `SELECT r.id,r.user_id,r.work_day::text,r.in_at,p.id project_id,p.start_time::text,p.end_time::text
     FROM attendance r JOIN projects p ON p.id=r.in_project
     WHERE r.out_at IS NULL AND $1 >= ((r.work_day+p.end_time) AT TIME ZONE 'Asia/Riyadh') + make_interval(hours => $2)
     ORDER BY r.id FOR UPDATE OF r SKIP LOCKED`,[now,autoCheckoutGraceHours])).rows;
  for(const row of rows) {
    const scheduledEnd=new Date(`${row.work_day}T${row.end_time.slice(0,8)}+03:00`);
    const autoCheckoutAfter=new Date(+scheduledEnd+autoCheckoutGraceHours*60*60*1000);
    const end=new Date(Math.max(+scheduledEnd,+new Date(row.in_at)));
    const h=hours(new Date(row.in_at),end,row.work_day,row.start_time,row.end_time);
    const changed=await one(db,`UPDATE attendance SET out_at=$2,out_project=$3,actual_minutes=$4,net_minutes=$5,overtime_minutes=0
      WHERE id=$1 AND out_at IS NULL RETURNING id`,[row.id,end,row.project_id,h.actual,h.net]);
    if(changed) await audit(db,null,"attendance_auto_checked_out",row.id,{project_id:row.project_id,scheduled_end:scheduledEnd.toISOString(),auto_checkout_after:autoCheckoutAfter.toISOString()});
  }
  return {closed:rows.length};
}
