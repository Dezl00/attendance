import { timingSafeEqual } from "node:crypto";
import { store } from "../../../../server/db";
import { ensureNotificationSchema, sendAttendanceReminders } from "../../../../server/notifications";

export const runtime="nodejs";
export const maxDuration=300;
export const dynamic="force-dynamic";
export async function POST(request:Request) {
  const expected=process.env.CRON_SECRET,provided=request.headers.get("authorization")?.replace(/^Bearer\s+/i,"")??"";
  if(!expected||Buffer.byteLength(provided)!==Buffer.byteLength(expected)||!timingSafeEqual(Buffer.from(provided),Buffer.from(expected)))return Response.json({error:"unauthorized"},{status:401});
  try{
    const input=await request.json() as {kind?:unknown};
    if(input.kind!=="in"&&input.kind!=="out")return Response.json({error:"invalid_kind"},{status:422});
    await ensureNotificationSchema();
    const result=await sendAttendanceReminders(await store(),input.kind);
    return Response.json(result,{status:result.failed?503:200});
  }catch(error){
    console.error("[attendance-reminders]",error instanceof Error?error.name:"Error");
    return Response.json({error:"reminders_unavailable"},{status:503});
  }
}
