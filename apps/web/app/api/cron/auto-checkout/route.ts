import {ensureNotificationSchema} from "../../../../server/notifications";
import { timingSafeEqual } from "node:crypto";
import { store } from "../../../../server/db";
import { autoCheckout } from "../../../../server/auto-checkout";
import { autoCheckoutOpen } from "../../../../lib/schedule";

export const runtime="nodejs";
export const maxDuration=300;
export const dynamic="force-dynamic";
export async function POST(request:Request) {
  const expected=process.env.CRON_SECRET,provided=request.headers.get("authorization")?.replace(/^Bearer\s+/i,"")??"";
  if(!expected||Buffer.byteLength(provided)!==Buffer.byteLength(expected)||!timingSafeEqual(Buffer.from(provided),Buffer.from(expected)))return Response.json({error:"unauthorized"},{status:401});
  // Auto-checkout runs only 21:00-21:30 and 23:00-23:30 Riyadh; outside that window exit
  // before any database query so the compute can sleep.
  if(!autoCheckoutOpen())return Response.json({skipped:"outside_auto_checkout_hours",window:"21:00-21:30,23:00-23:30 Asia/Riyadh"});
  try { await ensureNotificationSchema(); return Response.json(await autoCheckout(await store())); }
  catch(error) { console.error("[attendance-auto-checkout]",error instanceof Error?error.name:"Error");return Response.json({error:"auto_checkout_unavailable"},{status:503}); }
}
