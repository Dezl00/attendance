import { timingSafeEqual } from "node:crypto";
import { store } from "../../../../server/db";
import { ensureNotificationSchema, sendContractExpiryAlerts } from "../../../../server/notifications";

export const runtime="nodejs";
export const maxDuration=300;
export const dynamic="force-dynamic";

export async function POST(request:Request) {
  const expected=process.env.CRON_SECRET,provided=request.headers.get("authorization")?.replace(/^Bearer\s+/i,"")??"";
  if(!expected||Buffer.byteLength(provided)!==Buffer.byteLength(expected)||!timingSafeEqual(Buffer.from(provided),Buffer.from(expected)))return Response.json({error:"unauthorized"},{status:401});
  try{
    await ensureNotificationSchema();
    return Response.json(await sendContractExpiryAlerts(await store()));
  }catch(error){
    console.error("[contract-expiry-alerts]",error instanceof Error?error.name:"Error");
    return Response.json({error:"contract_expiry_alerts_unavailable"},{status:503});
  }
}
