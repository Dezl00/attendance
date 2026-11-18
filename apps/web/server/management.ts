import { z } from "zod";
import { audit, one, requireThat, type DB } from "./db";
import { admin, hashPassword, isAdmin, safeFields, passwordInput, phoneInput, protectTarget, type Auth } from "./identity";
import { currentPolicy, dayInput } from "./attendance";
import { riyadhDay } from "../lib/schedule";

const label=z.string().trim().min(1).max(160);
export const employeeType=z.enum(["worker","supervisor","engineer","administrative"]);
export const person=z.object({name:label,employee_no:label,email:z.union([z.email().max(254),z.literal("")]).optional(),phone:phoneInput,employee_type:employeeType,role:z.enum(["employee","admin"]).default("employee"),active:z.boolean().default(true)});
export const project=z.object({name:label,code:label,region:label,address:z.string().max(300).default(""),description:z.string().max(1000).default(""),
  latitude:z.number().min(-90).max(90),longitude:z.number().min(-180).max(180),radius:z.number().int().min(1).max(100000).default(100),active:z.boolean().default(true)});
export const policy=z.object({late_enabled:z.boolean(),grace_enabled:z.boolean(),grace_minutes:z.number().int().min(0).max(540),max_accuracy:z.number().int().min(1).max(1000),
  overtime:z.enum(["record","automatic","approval"]),warnings:z.boolean(),deductions:z.boolean(),reason:label});
export const exceptionInput=z.object({user_id:z.uuid(),work_day:dayInput,kind:z.enum(["friday_work","leave"]),reason:label});
export const adjustmentInput=z.object({record_id:z.uuid(),kind:z.enum(["deduction","warning","overtime"]),amount:z.number().min(0).max(10000000),reason:label});
export const prefs=z.object({locale:z.enum(["ar","en"]),theme:z.enum(["system","dark","light"])});
export async function savePerson(db:DB,a:Auth,body:unknown,id?:string) {
  admin(a);
  if(!id) {
    const p=person.extend({password:passwordInput}).parse(body);
    const row=await one(db,`INSERT INTO users(name,employee_no,phone,employee_type,role,active,password_hash,email)
      VALUES($1,$2,$3,$4,$5,$6,$7,$8) RETURNING ${safeFields}`,[p.name,p.employee_no,p.phone,p.employee_type,p.role,p.active,await hashPassword(p.password),p.email||null]);
    await audit(db,a.id,"user_created",row.id,{role:p.role});return row;
  }
  const target=await protectTarget(db,a,id);
  const p=person.partial().extend({role:z.enum(["employee","admin"]).optional(),active:z.boolean().optional(),password:passwordInput.optional()}).strict().parse(body);
  requireThat(!(target.role==="owner" && (p.role || p.active===false)),403,"owner_protected");
  const changes:Record<string,unknown>={...p};delete changes.password;
  if(p.password) {changes.password_hash=await hashPassword(p.password);changes.change_required=true;}
  requireThat(Object.keys(changes).length,422,"invalid_fields");
  await db.query("UPDATE users SET "+Object.keys(changes).map((k,i)=>k+"=$"+(i+2)).join(",")+" WHERE id=$1",[id,...Object.values(changes)]);
  if(p.password || p.active===false || (p.role && p.role!==target.role)) await db.query("UPDATE sessions SET revoked_at=now() WHERE user_id=$1 AND revoked_at IS NULL",[id]);
  await audit(db,a.id,"user_updated",id,{fields:Object.keys(p)});return one(db,"SELECT "+safeFields+" FROM users WHERE id=$1",[id]);
}
export async function saveProject(db:DB,a:Auth,body:unknown,id?:string) {
  admin(a);const p=id?project.partial().extend({active:z.boolean().optional(),radius:z.number().int().min(1).max(100000).optional(),address:z.string().max(300).optional(),description:z.string().max(1000).optional()}).strict().parse(body):project.parse(body),keys=Object.keys(p),vals=Object.values(p);
  requireThat(keys.length,422,"invalid_fields");
  const row=id?await one(db,"UPDATE projects SET "+keys.map((k,i)=>k+"=$"+(i+2)).join(",")+",updated_at=now() WHERE id=$1 AND deleted_at IS NULL RETURNING *",[id,...vals]):
    await one(db,"INSERT INTO projects("+keys.join(",")+") VALUES("+keys.map((_,i)=>"$"+(i+1)).join(",")+") RETURNING *",vals);
  requireThat(row,404,"not_found");await audit(db,a.id,id?"project_updated":"project_created",row.id,p);return row;
}
export async function devices(db:DB,a:Auth,user:string) {
  requireThat(user===a.id || isAdmin(a),403,"forbidden");
  const account=await one(db,"SELECT role,allow_multiple_devices FROM users WHERE id=$1 AND deleted_at IS NULL",[user]);
  requireThat(account,404,"not_found");
  return {role:account.role,allow_multiple_devices:account.role!=="employee" || account.allow_multiple_devices,devices:(await db.query("SELECT id,label,platform,version,linked_at,unbound_at,last_seen,ip FROM devices WHERE user_id=$1 ORDER BY linked_at DESC",[user])).rows,
    sessions:(await db.query("SELECT id,device_id,created_at,expires_at,revoked_at,(revoked_at IS NULL AND expires_at>now()) AS active FROM sessions WHERE user_id=$1 ORDER BY created_at DESC LIMIT 120",[user])).rows};
}
export async function dashboard(db:DB,a:Auth) {
  admin(a); const today=riyadhDay(),p=await currentPolicy(db);
  const stats=await one(db,`SELECT (SELECT count(*)::int FROM users WHERE deleted_at IS NULL) employees,(SELECT count(*)::int FROM users WHERE active) active,
    count(*)::int checked_in,count(out_at)::int completed,count(*) FILTER(WHERE out_at IS NULL)::int open,
    count(*) FILTER(WHERE late_minutes>0)::int late,(SELECT count(*)::int FROM events WHERE status='review') pending,(SELECT count(*)::int FROM events) total_events,
    (SELECT count(*)::int FROM users u WHERE active AND NOT EXISTS(SELECT 1 FROM attendance r WHERE r.user_id=u.id AND r.work_day=$1)
      AND NOT EXISTS(SELECT 1 FROM exceptions x WHERE x.user_id=u.id AND x.work_day=$1 AND x.kind='leave')
      AND (extract(dow from $1::date)<>5 OR EXISTS(SELECT 1 FROM exceptions x WHERE x.user_id=u.id AND x.work_day=$1 AND x.kind='friday_work'))
      AND (now() AT TIME ZONE 'Asia/Riyadh')::time >= time '15:00') absent FROM attendance WHERE work_day=$1`,[today]);
  if(!p.late_enabled)delete stats.late;
  return {stats,types:(await db.query("SELECT employee_type,count(*)::int count FROM users WHERE deleted_at IS NULL GROUP BY employee_type")).rows,
    projects:(await db.query("SELECT p.name,count(r.id)::int count FROM projects p LEFT JOIN attendance r ON r.in_project=p.id AND r.work_day=$1 WHERE p.active GROUP BY p.id ORDER BY count DESC,p.name",[today])).rows,
    trend:(await db.query("SELECT d.day::date::text AS day,count(r.id)::int count FROM generate_series($1::date-29,$1::date,interval '1 day') d(day) LEFT JOIN attendance r ON r.work_day=d.day::date GROUP BY d.day ORDER BY d.day",[today])).rows};
}
