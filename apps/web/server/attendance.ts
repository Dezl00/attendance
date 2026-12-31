import { assertOpen,hours,lateness,planFor,stamp } from "./work-rules";
export {hours,lateness};
import { z } from "zod";
import { audit, digest, one, requireThat, store, type DB } from "./db";
import { requireScope, type Auth } from "./identity";
import { riyadhDay } from "../lib/schedule";
import { placeName } from "./geocode";

export const eventInput=z.object({id:z.uuid(),kind:z.enum(["in","out"]),client_at:z.iso.datetime({offset:true}),
  latitude:z.number().min(-90).max(90),longitude:z.number().min(-180).max(180),accuracy:z.number().positive().max(100000),
  project_id:z.uuid().optional(),offline:z.boolean().default(false),
  // Honest clients report the platform mock flag (Android
  // Location.isMock / iOS simulated location) and refuse locally;
  // the server rejects a reported mock too. A modified client can
  // omit it, so this is one layer, not proof of a real fix.
  mocked:z.boolean().optional()});
// Offline evidence is only as trustworthy as the device clock and
// GPS that produced it, so its age is bounded: a punch may be
// delivered at most 72 hours after it was taken (a weekend without
// coverage still syncs), and at most 5 minutes "in the future"
// (device clock skew). Older or further-future evidence is rejected
// as offline_expired / invalid_time instead of rewriting history
// without limit; the correction-request flow is the path for a
// genuinely late punch.
export const OFFLINE_MAX_AGE_MS = 72*60*60_000;
export const OFFLINE_FUTURE_SKEW_MS = 5*60_000;
export function offlineTimeProblem(clientAt:Date,now:Date):string {
  if(+clientAt > +now+OFFLINE_FUTURE_SKEW_MS) return "invalid_time";
  if(+now-+clientAt > OFFLINE_MAX_AGE_MS) return "offline_expired";
  return "";
}
export const dayInput=z.iso.date();
type Evidence=z.infer<typeof eventInput>;
export const currentPolicy = (db:DB) => one(db,"SELECT * FROM policies ORDER BY id DESC LIMIT 1");
export function distance(a:number,b:number,c:number,d:number) {
  const rad=Math.PI/180;
  const h=Math.sin((c-a)*rad/2)**2 + Math.cos(a*rad)*Math.cos(c*rad)*Math.sin((d-b)*rad/2)**2;
  return 12742017.6*Math.asin(Math.sqrt(Math.min(1,h)));
}
export async function recordProblem(db:DB,user:string,kind:string,at:Date,site:string|null=null,policy?:Record<string,any>) {
  const day=riyadhDay(at);
  const open=await one(db,"SELECT id,in_at,work_day::text FROM attendance WHERE user_id=$1 AND out_at IS NULL",[user]);
  await assertOpen(db,kind==="out"&&open?open.work_day:day);
  if(kind==="out") {
    if(!open) return "no_open_record";
    const checkInAt=+new Date(open.in_at), checkOutAt=+at;
    return checkOutAt<checkInAt+15*60_000 ? "invalid_time" : "";
  }
  if(open) return "already_open";
  if(await one(db,"SELECT id FROM attendance WHERE user_id=$1 AND work_day=$2",[user,day])) return "duplicate_day";
  const plan=await planFor(db,user,day,site,policy??await currentPolicy(db));
  // Check-in closes 3 hours after shift start; past that the day
  // counts as absent (see dailyFacts) and the button stays shut.
  if(+at>stamp(day,plan.shift_start)+3*3600000)return "checkin_closed";
  if(plan.leave_type)return "on_leave";
  if(plan.rest)return "friday_closed";
  if(await one(db,"SELECT id FROM users WHERE id=$1 AND (hired_on>$2 OR left_on<$2)",[user,day]))return "invalid_time";
  return "";
}
async function applyEvent(db:DB,user:string,id:string,kind:string,at:Date,project:string|null,p:Record<string,any>) {
  const day=riyadhDay(at);
  if(kind==="in") {
    const schedule=await planFor(db,user,day,project,p);
    const late=lateness(at,day,p,schedule.shift_start);
    const rec=await one(db,"INSERT INTO attendance(user_id,work_day,in_at,in_project,in_event,policy_id,late_minutes,schedule) VALUES($1,$2,$3,$4,$5,$6,$7,$8) RETURNING id",[user,day,at,project,id,p.id,late,JSON.stringify(schedule)]);
    if(late && p.warnings) await db.query("INSERT INTO adjustments(user_id,record_id,kind,reason,status) VALUES($1,$2,'warning','late_arrival','review')",[user,rec.id]);
  } else {
    const rec=await one(db,"SELECT r.id,r.in_at,r.work_day::text,r.schedule,r.in_project,r.policy_id FROM attendance r WHERE r.user_id=$1 AND r.out_at IS NULL FOR UPDATE OF r",[user]);
    p=await one(db,"SELECT * FROM policies WHERE id=$1",[rec.policy_id]);
    const plan=rec.schedule??await planFor(db,user,rec.work_day,rec.in_project,p);
    const h=hours(new Date(rec.in_at),at,rec.work_day,plan.shift_start,plan.shift_end,{...p,...plan.break_rules});
    await db.query("UPDATE attendance SET out_at=$2,out_project=$3,out_event=$4,actual_minutes=$5,net_minutes=$6,overtime_minutes=$7 WHERE id=$1",[rec.id,at,project,id,h.actual,h.net,h.extra]);
    if(h.extra && p.overtime!=="record") await db.query("INSERT INTO adjustments(user_id,record_id,kind,reason,status,amount) VALUES($1,$2,'overtime','after_shift',$3,$4)",[user,rec.id,p.overtime==="automatic"?"approved":"review",h.extra]);
  }
}
export async function submitEvent(db:DB,a:Auth,e:Evidence) {
  const hash=digest(JSON.stringify([a.id,e.kind,new Date(e.client_at).toISOString(),e.latitude,e.longitude,e.accuracy,...(e.project_id?[e.project_id]:[])]));
  // The API locks the authenticated user before writes. Retries for a user serialize here.
  const existing=await one(db,"SELECT id,user_id,evidence_hash,status,reason,project_id,distance FROM events WHERE id=$1",[e.id]);
  if(existing) {
    requireThat(existing.user_id===a.id && existing.evidence_hash===hash,409,"event_conflict");
    return {id:e.id,status:existing.status,reason:existing.reason,project_id:existing.project_id,distance:existing.distance};
  }
  const user=await one(db,"SELECT role,attendance_enabled,mobile_attendance FROM users WHERE id=$1 AND deleted_at IS NULL",[a.id]);
  const openRecord=user?.role==="employee" && !user.attendance_enabled && e.kind==="out"
    ? await one(db,"SELECT id FROM attendance WHERE user_id=$1 AND out_at IS NULL",[a.id])
    : null;
  const canCloseExisting=!!openRecord;
  requireThat(user && (user.role!=="employee" || user.attendance_enabled || canCloseExisting),403,"attendance_disabled");
  const mobileDevice=user?.role==="employee"&&user.mobile_attendance===true
    ? await one(db,"SELECT platform FROM devices WHERE id=$1",[a.device])
    : null;
  const canRecordOutsideProject=user?.role==="employee"&&user.mobile_attendance===true&&mobileDevice?.platform==="mobile";
  const now=new Date(), at=e.offline?new Date(e.client_at):now;
  const p=e.offline ? await one(db,"SELECT * FROM policies WHERE effective_at <= $1 ORDER BY id DESC LIMIT 1",[at]) ?? await currentPolicy(db) : await currentPolicy(db);
  const projects=(await db.query<{id:string;name:string;latitude:number;longitude:number;radius:number;start_time:string;end_time:string}>("SELECT id,name,latitude,longitude,radius,start_time::text,end_time::text FROM projects WHERE active ORDER BY id")).rows;
  const nearest=projects.filter(pr=>!e.project_id||pr.id===e.project_id).map(pr=>({...pr,meters:distance(e.latitude,e.longitude,pr.latitude,pr.longitude)}))
    .filter(pr=>pr.meters<=pr.radius).sort((x,y)=>x.meters-y.meters)[0];
  let reason="";
  if(e.mocked) reason="mock_location";
  else if(e.latitude===0&&e.longitude===0) reason="invalid_location";
  else if(e.accuracy>p.max_accuracy) reason="poor_accuracy";
  else if(!nearest&&!canRecordOutsideProject) reason="outside_project";
  else if(e.offline) {
    reason=offlineTimeProblem(at,now);
    if(!reason) {
      const device=await one(db,"SELECT linked_at FROM devices WHERE id=$1",[a.device]);
      if(+at < +new Date(device.linked_at)-OFFLINE_FUTURE_SKEW_MS) reason="invalid_time";
    }
  }
  if(!reason) reason=await recordProblem(db,a.id,e.kind,at,nearest?.id??null,p);
  const status=reason?"rejected":"approved";
  await db.query(`INSERT INTO events(id,user_id,device_id,session_id,kind,offline,client_at,received_at,latitude,longitude,accuracy,project_id,distance,policy_id,status,reason,evidence_hash,place_name)
    VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18)`,
    [e.id,a.id,a.device,a.session,e.kind,e.offline,e.client_at,now,e.latitude,e.longitude,e.accuracy,nearest?.id ?? null,nearest?.meters ?? null,p.id,status,reason,hash,null]);
  if(!nearest){
    // Reverse geocoding is a third-party call: it runs after commit
    // and only fills the display name, so it never holds the
    // transaction or delays the punch result.
    const fillPlace=async()=>{
      const name=await placeName(e.latitude,e.longitude).catch(()=>null);
      if(name)await (await store()).query("UPDATE events SET place_name=$2 WHERE id=$1 AND place_name IS NULL",[e.id,name]);
    };
    if(db.defer)db.defer(fillPlace);else await fillPlace();
  }
  if(status==="approved") await applyEvent(db,a.id,e.id,e.kind,at,nearest?.id??null,p);
  await audit(db,a.id,"attendance_"+status,e.id,{reason,offline:e.offline,...(e.mocked?{mocked:true}:{})});
  return {id:e.id,status,reason,project_id:nearest?.id ?? null,distance:nearest?.meters ?? null};
}
export async function settlePendingOfflineEvents(db:DB) {
  const pending = await db.query("SELECT * FROM events WHERE offline AND status='review' ORDER BY user_id,client_at,received_at,id FOR UPDATE");
  for (const event of pending.rows) {
    await db.query("SELECT id FROM users WHERE id=$1 FOR UPDATE",[event.user_id]);
    const at = new Date(event.client_at);
    const reason = offlineTimeProblem(at,new Date(event.received_at ?? Date.now()))
      || await recordProblem(db,event.user_id,event.kind,at,event.project_id,{id:event.policy_id});
    const status = reason ? "rejected" : "approved";
    if (!reason) {
      const policy = await one(db,"SELECT * FROM policies WHERE id=$1",[event.policy_id]);
      await applyEvent(db,event.user_id,event.id,event.kind,at,event.project_id,policy);
    }
    await db.query("UPDATE events SET status=$2,reason=$3 WHERE id=$1",[event.id,status,reason]);
    await audit(db,null,"attendance_"+status,event.id,{reason});
  }
}
export const correctionInput=z.object({work_day:dayInput,requested_in:z.iso.datetime({offset:true}).nullable().optional(),
  requested_out:z.iso.datetime({offset:true}).nullable().optional(),reason:z.string().trim().min(1).max(800)})
  .refine(v=>!!(v.requested_in || v.requested_out));
export async function reviewCorrection(db:DB,a:Auth,id:string,approve:boolean,note:string) {
  requireScope(a,"reviews");
  const c=await one(db,"SELECT *,work_day::text AS day FROM corrections WHERE id=$1 FOR UPDATE",[id]);
  requireThat(c?.status==="review",409,"already_reviewed");
  // Same self-review rule as leaves/complaints (owner exempt as sole
  // approver), enforced here so the bot path cannot bypass it.
  requireThat(a.role==="owner"||String(c.user_id)!==a.id,403,"self_review_forbidden");
  await assertOpen(db,c.day);
  if(approve) {
    await db.query("SELECT id FROM users WHERE id=$1 FOR UPDATE",[c.user_id]);
    const old=await one(db,"SELECT r.*,p.start_time::text project_start,p.end_time::text project_end FROM attendance r LEFT JOIN projects p ON p.id=r.in_project WHERE r.user_id=$1 AND r.work_day=$2 FOR UPDATE OF r",[c.user_id,c.day]);
    const start=c.requested_in??old?.in_at, end=c.requested_out??old?.out_at;
    requireThat(start && riyadhDay(new Date(start))===c.day && (!end || +new Date(end)>=+new Date(start)),422,"invalid_time");
    // A corrected check-out may cross midnight (night shift) but
    // never spans days, and neither punch may be in the future.
    if(end)requireThat(+new Date(end)-+new Date(start)<=24*3600000,422,"invalid_time");
    requireThat(+new Date(start)<=Date.now()+5*60000&&(!end||+new Date(end)<=Date.now()+5*60000),422,"invalid_time");
    const overlap=await one(db,`SELECT id FROM attendance WHERE user_id=$1 AND work_day<>$2 AND
      tstzrange(in_at,out_at,'[)') && tstzrange($3::timestamptz,$4::timestamptz,'[)') LIMIT 1`,[c.user_id,c.day,start,end??null]);
    requireThat(!overlap,409,"already_open");
    const p=old?await one(db,"SELECT * FROM policies WHERE id=$1",[old.policy_id]):
      await one(db,"SELECT * FROM policies WHERE effective_at<=$1 ORDER BY id DESC LIMIT 1",[start]) ?? await one(db,"SELECT * FROM policies ORDER BY id LIMIT 1");
    const plan=old?.schedule??await planFor(db,c.user_id,c.day,old?.in_project??null,p);
    const h=end ? hours(new Date(start),new Date(end),c.day,plan.shift_start,plan.shift_end,{...p,...plan.break_rules}):null;
    const auto=!!old?.auto_closed&&!c.requested_out;
    const extra=auto?0:h?.extra??0;
    const rec=await one(db,`INSERT INTO attendance(user_id,work_day,in_at,out_at,policy_id,late_minutes,actual_minutes,net_minutes,overtime_minutes,corrected,schedule,auto_closed)
      VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,true,$10,$11) ON CONFLICT(user_id,work_day) DO UPDATE SET in_at=excluded.in_at,out_at=excluded.out_at,
      policy_id=excluded.policy_id,late_minutes=excluded.late_minutes,actual_minutes=excluded.actual_minutes,net_minutes=excluded.net_minutes,
      overtime_minutes=excluded.overtime_minutes,corrected=true,schedule=excluded.schedule,auto_closed=excluded.auto_closed RETURNING id`,[c.user_id,c.day,start,end??null,p.id,lateness(new Date(start),c.day,p,plan.shift_start),h?.actual??null,h?.net??null,extra,JSON.stringify(plan),auto]);
    await db.query("UPDATE corrections SET before_in=$2,before_out=$3,after_in=$4,after_out=$5 WHERE id=$1",[id,old?.in_at??null,old?.out_at??null,start,end??null]);
    if(extra!==old?.overtime_minutes){
      await db.query("UPDATE adjustments SET superseded=true WHERE record_id=$1 AND kind='overtime'",[rec.id]);
      if(extra && p.overtime!=="record")await db.query("INSERT INTO adjustments(user_id,record_id,kind,reason,status,amount) VALUES($1,$2,'overtime','after_shift',$3,$4)",[c.user_id,rec.id,p.overtime==="automatic"?"approved":"review",extra]);
    }
    await audit(db,a.id,"attendance_corrected",rec.id,{before:old??null,requested_in:c.requested_in,requested_out:c.requested_out,note});
  }
  await db.query("UPDATE corrections SET status=$2,response=$3,reviewer=$4,reviewed_at=now() WHERE id=$1",[id,approve?"approved":"rejected",note,a.id]);
  await audit(db,a.id,"correction_reviewed",id,{approve,note});
  return String(c.user_id);
}
