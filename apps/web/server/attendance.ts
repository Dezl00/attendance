import { z } from "zod";
import { audit, digest, one, requireThat, type DB } from "./db";
import { admin, type Auth } from "./identity";
import { riyadhDay } from "../lib/schedule";

export const eventInput=z.object({id:z.uuid(),kind:z.enum(["in","out"]),client_at:z.iso.datetime({offset:true}),
  latitude:z.number().min(-90).max(90),longitude:z.number().min(-180).max(180),accuracy:z.number().positive().max(100000),
  project_id:z.uuid().optional(),offline:z.boolean().default(false)});
export const dayInput=z.iso.date();
type Evidence=z.infer<typeof eventInput>;
export const currentPolicy = (db:DB) => one(db,"SELECT * FROM policies ORDER BY id DESC LIMIT 1");
export function distance(a:number,b:number,c:number,d:number) {
  const rad=Math.PI/180;
  const h=Math.sin((c-a)*rad/2)**2 + Math.cos(a*rad)*Math.cos(c*rad)*Math.sin((d-b)*rad/2)**2;
  return 12742017.6*Math.asin(Math.sqrt(Math.min(1,h)));
}
export function hours(start:Date,end:Date,day:string,startTime="06:00",endTime="15:00") {
  const shiftStart=Date.parse(day+`T${startTime.slice(0,5)}:00+03:00`), shiftEnd=Date.parse(day+`T${endTime.slice(0,5)}:00+03:00`);
  const minutes=(ms:number)=>Math.max(0,Math.floor(ms/60000));
  return {actual:minutes(+end- +start),net:Math.max(0,minutes(Math.min(+end,shiftEnd)-Math.max(+start,shiftStart))-60),
    extra:minutes(+end-Math.max(+start,shiftEnd))};
}
export function lateness(at:Date,day:string,p:Record<string,any>,startTime="06:00") {
  const ms=+at-Date.parse(day+`T${startTime.slice(0,5)}:00+03:00`);
  return p.late_enabled && ms>(p.grace_enabled ? p.grace_minutes : 0)*60000 ? Math.ceil(ms/60000) : 0;
}
export async function recordProblem(db:DB,user:string,kind:string,at:Date) {
  const day=riyadhDay(at);
  const open=await one(db,"SELECT id,in_at,work_day::text FROM attendance WHERE user_id=$1 AND out_at IS NULL",[user]);
  if(kind==="out") return !open ? "no_open_record" : +at < +new Date(open.in_at) ? "invalid_time" : "";
  if(open) return "already_open";
  if(await one(db,"SELECT id FROM attendance WHERE user_id=$1 AND work_day=$2",[user,day])) return "duplicate_day";
  const exception=await one(db,"SELECT kind FROM exceptions WHERE user_id=$1 AND work_day=$2",[user,day]);
  if(exception?.kind==="leave") return "on_leave";
  if(new Date(day+"T12:00:00Z").getUTCDay()===5 && exception?.kind!=="friday_work") return "friday_closed";
  return "";
}
async function applyEvent(db:DB,user:string,id:string,kind:string,at:Date,project:string|null,p:Record<string,any>) {
  const day=riyadhDay(at);
  if(kind==="in") {
    const site=await one(db,"SELECT start_time::text FROM projects WHERE id=$1",[project]);
    const late=lateness(at,day,p,site?.start_time??"06:00");
    const rec=await one(db,"INSERT INTO attendance(user_id,work_day,in_at,in_project,in_event,policy_id,late_minutes) VALUES($1,$2,$3,$4,$5,$6,$7) RETURNING id",[user,day,at,project,id,p.id,late]);
    if(late && p.warnings && (await currentPolicy(db)).late_enabled) await db.query("INSERT INTO adjustments(user_id,record_id,kind,reason,status) VALUES($1,$2,'warning','late_arrival','review')",[user,rec.id]);
  } else {
    const rec=await one(db,"SELECT r.id,r.in_at,r.work_day::text,p.start_time::text,p.end_time::text FROM attendance r LEFT JOIN projects p ON p.id=r.in_project WHERE r.user_id=$1 AND r.out_at IS NULL FOR UPDATE OF r",[user]);
    const h=hours(new Date(rec.in_at),at,rec.work_day,rec.start_time??"06:00",rec.end_time??"15:00");
    await db.query("UPDATE attendance SET out_at=$2,out_project=$3,out_event=$4,actual_minutes=$5,net_minutes=$6,overtime_minutes=$7 WHERE id=$1",[rec.id,at,project,id,h.actual,h.net,p.overtime==="record"?0:h.extra]);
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
  if(e.accuracy>p.max_accuracy) reason="poor_accuracy";
  else if(!nearest&&!canRecordOutsideProject) reason="outside_project";
  else if(e.offline) {
    const device=await one(db,"SELECT linked_at FROM devices WHERE id=$1",[a.device]);
    if(+at > +now+60000 || +at < +new Date(device.linked_at)-60000) reason="invalid_time";
  }
  if(!reason) reason=await recordProblem(db,a.id,e.kind,at);
  const status=reason?"rejected":"approved";
  await db.query(`INSERT INTO events(id,user_id,device_id,session_id,kind,offline,client_at,received_at,latitude,longitude,accuracy,project_id,distance,policy_id,status,reason,evidence_hash)
    VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17)`,
    [e.id,a.id,a.device,a.session,e.kind,e.offline,e.client_at,now,e.latitude,e.longitude,e.accuracy,nearest?.id ?? null,nearest?.meters ?? null,p.id,status,reason,hash]);
  if(status==="approved") await applyEvent(db,a.id,e.id,e.kind,at,nearest?.id??null,p);
  await audit(db,a.id,"attendance_"+status,e.id,{reason});
  return {id:e.id,status,reason,project_id:nearest?.id ?? null,distance:nearest?.meters ?? null};
}
export async function settlePendingOfflineEvents(db:DB) {
  const pending = await db.query("SELECT * FROM events WHERE offline AND status='review' ORDER BY user_id,client_at,received_at,id FOR UPDATE");
  for (const event of pending.rows) {
    await db.query("SELECT id FROM users WHERE id=$1 FOR UPDATE",[event.user_id]);
    const at = new Date(event.client_at);
    const reason = await recordProblem(db,event.user_id,event.kind,at);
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
  admin(a);
  const c=await one(db,"SELECT *,work_day::text AS day FROM corrections WHERE id=$1 FOR UPDATE",[id]);
  requireThat(c?.status==="review",409,"already_reviewed");
  if(approve) {
    await db.query("SELECT id FROM users WHERE id=$1 FOR UPDATE",[c.user_id]);
    const old=await one(db,"SELECT r.*,p.start_time::text project_start,p.end_time::text project_end FROM attendance r LEFT JOIN projects p ON p.id=r.in_project WHERE r.user_id=$1 AND r.work_day=$2 FOR UPDATE OF r",[c.user_id,c.day]);
    const start=c.requested_in??old?.in_at, end=c.requested_out??old?.out_at;
    requireThat(start && riyadhDay(new Date(start))===c.day && (!end || +new Date(end)>=+new Date(start)),422,"invalid_time");
    const overlap=await one(db,`SELECT id FROM attendance WHERE user_id=$1 AND work_day<>$2 AND
      tstzrange(in_at,out_at,'[)') && tstzrange($3::timestamptz,$4::timestamptz,'[)') LIMIT 1`,[c.user_id,c.day,start,end??null]);
    requireThat(!overlap,409,"already_open");
    const p=await one(db,"SELECT * FROM policies WHERE effective_at<=$1 ORDER BY id DESC LIMIT 1",[start]) ?? await currentPolicy(db);
    const h=end ? hours(new Date(start),new Date(end),c.day,old?.project_start??"06:00",old?.project_end??"15:00"):null;
    const rec=await one(db,`INSERT INTO attendance(user_id,work_day,in_at,out_at,policy_id,late_minutes,actual_minutes,net_minutes,overtime_minutes,corrected)
      VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,true) ON CONFLICT(user_id,work_day) DO UPDATE SET in_at=excluded.in_at,out_at=excluded.out_at,
      policy_id=excluded.policy_id,late_minutes=excluded.late_minutes,actual_minutes=excluded.actual_minutes,net_minutes=excluded.net_minutes,
      overtime_minutes=excluded.overtime_minutes,corrected=true RETURNING id`,[c.user_id,c.day,start,end??null,p.id,lateness(new Date(start),c.day,p,old?.project_start??"06:00"),h?.actual??null,h?.net??null,p.overtime==="record"?0:h?.extra??0]);
    await audit(db,a.id,"attendance_corrected",rec.id,{before:old??null,requested_in:c.requested_in,requested_out:c.requested_out,note});
  }
  await db.query("UPDATE corrections SET status=$2,response=$3,reviewer=$4,reviewed_at=now() WHERE id=$1",[id,approve?"approved":"rejected",note,a.id]);
  await audit(db,a.id,"correction_reviewed",id,{approve,note});
  return String(c.user_id);
}
