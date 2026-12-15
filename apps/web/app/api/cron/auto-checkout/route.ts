import {ensureNotificationSchema} from "../../../../server/notifications";
import { timingSafeEqual } from "node:crypto";
import { store } from "../../../../server/db";
import { autoCheckout } from "../../../../server/auto-checkout";

export const runtime="nodejs";
export const maxDuration=300;
export const dynamic="force-dynamic";
export async function POST(request:Request) {
  const expected=process.env.CRON_SECRET,provided=request.headers.get("authorization")?.replace(/^Bearer\s+/i,"")??"";
  if(!expected||Buffer.byteLength(provided)!==Buffer.byteLength(expected)||!timingSafeEqual(Buffer.from(provided),Buffer.from(expected)))return Response.json({error:"unauthorized"},{status:401});
  try { await ensureNotificationSchema(); return Response.json(await autoCheckout(await store())); }
  catch(error) { console.error("[attendance-auto-checkout]",error instanceof Error?error.name:"Error");return Response.json({error:"auto_checkout_unavailable"},{status:503}); }
}
