import { dailyVehicleAlerts } from "../../../../server/vehicles";
import { timingSafeEqual } from "node:crypto";
import { store } from "../../../../server/db";
import { ensureNotificationSchema, sendAttendanceReminders } from "../../../../server/notifications";
import { attendanceRemindersOpen } from "../../../../lib/schedule";

export const runtime="nodejs";
export const maxDuration=300;
export const dynamic="force-dynamic";
export async function POST(request:Request) {
  const expected=process.env.CRON_SECRET,provided=request.headers.get("authorization")?.replace(/^Bearer\s+/i,"")??"";
  if(!expected||Buffer.byteLength(provided)!==Buffer.byteLength(expected)||!timingSafeEqual(Buffer.from(provided),Buffer.from(expected)))return Response.json({error:"unauthorized"},{status:401});
  try{
    const input=await request.json() as {kind?:unknown};
    if(input.kind!=="in"&&input.kind!=="out"&&input.kind!=="all"&&input.kind!=="vehicles")return Response.json({error:"invalid_kind"},{status:422});
    // Work reminders are closed 20:00-05:30 Riyadh: exit before any database
    // query so the compute can sleep. Vehicle alerts are not gated.
    if(input.kind!=="vehicles"&&!attendanceRemindersOpen())return Response.json({skipped:"outside_reminder_hours",window:"05:30-20:00 Asia/Riyadh"});
    await ensureNotificationSchema();
    const db=await store();
    if(input.kind==="vehicles"||new Date().getUTCHours()===16)await db.transaction(tx=>dailyVehicleAlerts(tx));
    if(input.kind==="vehicles")return Response.json({vehicles:true});
    let result,failed=0;
    const failureCount=(delivery:Awaited<ReturnType<typeof sendAttendanceReminders>>)=>"failed" in delivery?delivery.failed??0:0;
    if(input.kind==="all"){
      const checkin=await sendAttendanceReminders(db,"in"),checkout=await sendAttendanceReminders(db,"out");
      result={in:checkin,out:checkout};failed=failureCount(checkin)+failureCount(checkout);
    }else{
      result=await sendAttendanceReminders(db,input.kind);failed=failureCount(result);
    }
    return Response.json(result,{status:failed?503:200});
  }catch(error){
    console.error("[attendance-reminders]",error instanceof Error?error.name:"Error");
    return Response.json({error:"reminders_unavailable"},{status:503});
  }
}
