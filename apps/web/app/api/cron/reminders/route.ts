import { dailyVehicleAlerts } from "../../../../server/vehicles";
import { timingSafeEqual } from "node:crypto";
import { pruneEphemeral, store } from "../../../../server/db";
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
    // Work reminders run only 05:30-06:00, 08:30-09:30, 14:30-15:30 and
    // 16:30-17:30 Riyadh; outside them exit before any database query so
    // the compute can sleep. Vehicle alerts are not gated: an explicit
    // vehicles request always runs, and the daily 19:00 Riyadh vehicle
    // alerts still run on reminder hits during that hour (reminders
    // themselves stay skipped then).
    const remindersOpen=attendanceRemindersOpen();
    const vehicleHour=new Date().getUTCHours()===16;
    if(input.kind!=="vehicles"&&!remindersOpen&&!vehicleHour)return Response.json({skipped:"outside_reminder_hours",windows:"05:30-06:00,08:30-09:30,14:30-15:30,16:30-17:30 Asia/Riyadh"});
    await ensureNotificationSchema();
    const db=await store();
    if(input.kind==="vehicles"||vehicleHour){await dailyVehicleAlerts(db);await pruneEphemeral(db);}
    if(input.kind==="vehicles")return Response.json({vehicles:true});
    if(!remindersOpen)return Response.json({skipped:"outside_reminder_hours",vehicles:true,windows:"05:30-06:00,08:30-09:30,14:30-15:30,16:30-17:30 Asia/Riyadh"});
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
