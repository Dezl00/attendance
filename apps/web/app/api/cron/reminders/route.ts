import { timingSafeEqual } from "node:crypto";
import { store } from "../../../../server/db";
import { ensureNotificationSchema, sendAttendanceReminders } from "../../../../server/notifications";

export const runtime="nodejs";
export const dynamic="force-dynamic";
export async function POST(request:Request) {
  const expected=process.env.CRON_SECRET,provided=request.headers.get("authorization")?.replace(/^Bearer\s+/i,"")??"";
  if(!expected||provided.length!==expected.length||!timingSafeEqual(Buffer.from(provided),Buffer.from(expected)))return Response.json({error:"unauthorized"},{status:401});
  try{
    const input=await request.json() as {kind?:unknown};
    if(input.kind!=="in"&&input.kind!=="out")return Response.json({error:"invalid_kind"},{status:422});
    await ensureNotificationSchema();
    return Response.json(await sendAttendanceReminders(await store(),input.kind));
  }catch(error){
    console.error("[attendance-reminders]",error instanceof Error?error.name:"Error");
    return Response.json({error:"reminders_unavailable"},{status:503});
  }
}
