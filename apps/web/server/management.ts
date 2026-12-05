import { z } from "zod";
import { audit, one, requireThat, type DB } from "./db";
import { admin, hashPassword, isAdmin, safeFields, employeeFields, passwordInput, phoneInput, phonePassword, protectTarget, type Auth } from "./identity";
import { currentPolicy, dayInput } from "./attendance";
import { riyadhDay } from "../lib/schedule";

const label=z.string().trim().min(1).max(160);
const optionalText=z.string().trim().max(500).or(z.literal(""));
const optionalEmail=z.union([z.email().max(254),z.literal("")]);
const optionalDate=optionalText;
export const employeeType=z.enum(["worker","supervisor","engineer","administrative"]);
export const person=z.object({name:label,email:optionalEmail.optional(),personal_email:optionalEmail.optional(),department:optionalText.optional(),job_title:optionalText.optional(),phone:phoneInput,employee_type:employeeType,role:z.enum(["employee","admin"]).default("employee"),active:z.boolean().default(true),attendance_enabled:z.boolean().default(true),mobile_attendance:z.boolean().default(false),
  bank_account:optionalText.optional(),nationality:optionalText.optional(),national_id:optionalText.optional(),residence_expiry:optionalDate.optional(),passport_number:optionalText.optional(),passport_expiry:optionalDate.optional(),gender:optionalText.optional(),birth_date:optionalDate.optional(),residency_status:optionalText.optional(),marital_status:optionalText.optional(),address_street:optionalText.optional(),address_country:optionalText.optional(),address_city:optionalText.optional(),address_state:optionalText.optional(),address_postal_code:optionalText.optional(),contract_reference:optionalText.optional(),contract_start:optionalDate.optional(),contract_end:optionalDate.optional(),contract_type:optionalText.optional(),insurance_document_no:optionalText.optional(),insurance_expiry:optionalDate.optional()});
const projectFields=z.object({name:label,code:label,region:label,address:z.string().max(300).default(""),description:z.string().max(1000).default(""),
  latitude:z.number().min(-90).max(90),longitude:z.number().min(-180).max(180),radius:z.number().int().min(1).max(100000).default(100),
  start_time:z.string().regex(/^([01]\d|2[0-3]):[0-5]\d(?::[0-5]\d)?$/).default("06:00"),end_time:z.string().regex(/^([01]\d|2[0-3]):[0-5]\d(?::[0-5]\d)?$/).default("15:00"),active:z.boolean().default(true)});
export const project=projectFields.refine(v=>v.start_time.slice(0,5)<v.end_time.slice(0,5),{path:["end_time"],message:"invalid_shift"});
const projectUpdate=projectFields.partial().extend({
  address:z.string().max(300).optional(),description:z.string().max(1000).optional(),radius:z.number().int().min(1).max(100000).optional(),
  start_time:z.string().regex(/^([01]\d|2[0-3]):[0-5]\d(?::[0-5]\d)?$/).optional(),end_time:z.string().regex(/^([01]\d|2[0-3]):[0-5]\d(?::[0-5]\d)?$/).optional(),active:z.boolean().optional(),
}).strict();
export const policy=z.object({late_enabled:z.boolean(),grace_enabled:z.boolean(),grace_minutes:z.number().int().min(0).max(540),max_accuracy:z.number().int().min(1).max(1000),
  overtime:z.enum(["record","automatic","approval"]),warnings:z.boolean(),deductions:z.boolean(),reason:label});
export const exceptionInput=z.object({user_id:z.uuid(),work_day:dayInput,kind:z.enum(["friday_work","leave"]),reason:label});
export const adjustmentInput=z.object({record_id:z.uuid(),kind:z.enum(["deduction","warning","overtime"]),amount:z.number().min(0).max(10000000),reason:label});
export const prefs=z.object({locale:z.enum(["ar","en"]),theme:z.enum(["system","dark","light"])});
export async function savePerson(db:DB,a:Auth,body:unknown,id?:string) {
  admin(a);
  if(!id) {
    const p=person.extend({password:passwordInput.optional()}).parse(body);
    requireThat(p.role==="employee"||!!p.password,422,"invalid_fields");
    requireThat(p.role==="employee"||!p.mobile_attendance,422,"invalid_fields");
    const fields=Object.keys(p).filter(k=>!['password','name','role','active','phone','employee_type'].includes(k));
    const values=fields.map(k=>{const value=p[k as keyof typeof p];return value===""?null:value;});
    const employeeNo=await one(db,"SELECT lpad(nextval('internal_employee_number_seq')::text,8,'0') AS value");
    const extraFields=fields.length?`,${fields.join(',')}`:"",extraValues=fields.length?`,${fields.map((_,i)=>`$${i+8}`).join(',')}`:"";
    const initialPassword=p.password??phonePassword(p.phone);
    const row=await one(db,`INSERT INTO users(name,employee_no,phone,employee_type,role,active,account_ready,password_hash,change_required${extraFields})
      VALUES($1,$2,$3,$4,$5,$6,true,$7,false${extraValues}) RETURNING ${safeFields}`,[p.name,employeeNo.value,p.phone,p.employee_type,p.role,p.active,await hashPassword(initialPassword),...values]);
    await audit(db,a.id,"user_created",row.id,{role:p.role});return row;
  }
  const target=await protectTarget(db,a,id);
  const p=person.partial().extend({role:z.enum(["employee","admin"]).optional(),active:z.boolean().optional(),password:passwordInput.optional()}).strict().parse(body);
  requireThat((p.role??target.role)==="employee"||p.mobile_attendance!==true,422,"invalid_fields");
  requireThat(!(target.role==="owner" && (p.role || p.active===false)),403,"owner_protected");
  requireThat(target.account_ready || !p.role || p.role==="employee",403,"phone_required");
  const changes:Record<string,unknown>=Object.fromEntries(Object.entries(p).filter(([key])=>key!=="password").map(([key,value])=>[key,value===""?null:value]));
  if(p.role==="admin")changes.mobile_attendance=false;
  if(p.phone) requireThat(target.role==="employee",403,"phone_immutable");
  if(p.phone && !target.account_ready){
    changes.account_ready=true;changes.active=true;changes.password_hash=await hashPassword(p.password??phonePassword(p.phone));changes.change_required=false;
  }else if(p.active===true&&!target.account_ready)requireThat(false,422,"phone_required");
  if(p.password&&!target.account_ready&&!p.phone)requireThat(false,422,"phone_required");
  if(p.password) {changes.password_hash=await hashPassword(p.password);changes.change_required=false;}
  requireThat(Object.keys(changes).length,422,"invalid_fields");
  await db.query("UPDATE users SET "+Object.keys(changes).map((k,i)=>k+"=$"+(i+2)).join(",")+" WHERE id=$1",[id,...Object.values(changes)]);
  if(p.password || p.active===false || (p.role && p.role!==target.role)) await db.query("UPDATE sessions SET revoked_at=now() WHERE user_id=$1 AND revoked_at IS NULL",[id]);
  await audit(db,a.id,"user_updated",id,{fields:Object.keys(p)});return one(db,"SELECT "+safeFields+" FROM users WHERE id=$1",[id]);
}
export async function saveProject(db:DB,a:Auth,body:unknown,id?:string) {
  admin(a);const p=id?projectUpdate.parse(body):project.parse(body),keys=Object.keys(p),vals=Object.values(p);
  requireThat(keys.length,422,"invalid_fields");
  if(id && (p.start_time || p.end_time)) {
    const current=await one(db,"SELECT start_time::text,end_time::text FROM projects WHERE id=$1 AND deleted_at IS NULL",[id]);
    requireThat(current,404,"not_found");
    requireThat((p.start_time??current.start_time).slice(0,5)<(p.end_time??current.end_time).slice(0,5),422,"invalid_fields");
  }
  const row=id?await one(db,"UPDATE projects SET "+keys.map((k,i)=>k+"=$"+(i+2)).join(",")+",updated_at=now() WHERE id=$1 AND deleted_at IS NULL RETURNING *",[id,...vals]):
    await one(db,"INSERT INTO projects("+keys.join(",")+") VALUES("+keys.map((_,i)=>"$"+(i+1)).join(",")+") RETURNING *",vals);
  requireThat(row,404,"not_found");await audit(db,a.id,id?"project_updated":"project_created",row.id,p);return row;
}
export async function devices(db:DB,a:Auth,user:string) {
  requireThat(user===a.id || isAdmin(a),403,"forbidden");
  const account=await one(db,"SELECT role,allow_multiple_devices FROM users WHERE id=$1 AND deleted_at IS NULL",[user]);
  requireThat(account,404,"not_found");
  return {role:account.role,allow_multiple_devices:account.role!=="employee" || account.allow_multiple_devices,devices:(await db.query("SELECT id,label,platform,version,linked_at,unbound_at,last_seen,ip FROM devices WHERE user_id=$1 ORDER BY linked_at DESC",[user])).rows,
    sessions:(await db.query("SELECT id,device_id,created_at,revoked_at,(revoked_at IS NULL) AS active FROM sessions WHERE user_id=$1 ORDER BY created_at DESC",[user])).rows};
}
export async function dashboard(db:DB,a:Auth) {
  admin(a); const today=riyadhDay(),p=await currentPolicy(db);
  const stats=await one(db,`SELECT (SELECT count(*)::int FROM users WHERE deleted_at IS NULL AND role='employee' AND attendance_enabled) employees,
    (SELECT count(*)::int FROM users WHERE deleted_at IS NULL AND role='employee' AND attendance_enabled AND active) active,
    count(*)::int checked_in,count(out_at)::int completed,count(*) FILTER(WHERE out_at IS NULL)::int open,
    count(*) FILTER(WHERE late_minutes>0)::int late,(SELECT count(*)::int FROM corrections c JOIN users eu ON eu.id=c.user_id WHERE c.status='review' AND eu.role='employee' AND eu.attendance_enabled AND eu.active) pending,
    (SELECT count(*)::int FROM events e JOIN users eu ON eu.id=e.user_id WHERE eu.role='employee' AND eu.attendance_enabled AND eu.active) total_events,
    (SELECT count(*)::int FROM users u WHERE u.role='employee' AND u.attendance_enabled AND u.active AND NOT EXISTS(SELECT 1 FROM attendance r WHERE r.user_id=u.id AND r.work_day=$1)
      AND NOT EXISTS(SELECT 1 FROM exceptions x WHERE x.user_id=u.id AND x.work_day=$1 AND x.kind='leave')
      AND (extract(dow from $1::date)<>5 OR EXISTS(SELECT 1 FROM exceptions x WHERE x.user_id=u.id AND x.work_day=$1 AND x.kind='friday_work'))
      AND (now() AT TIME ZONE 'Asia/Riyadh')::time >= time '15:00') absent
    FROM attendance r JOIN users u ON u.id=r.user_id WHERE r.work_day=$1 AND u.role='employee' AND u.attendance_enabled AND u.active`,[today]);
  if(!p.late_enabled)delete stats.late;
  return {stats,types:(await db.query("SELECT employee_type,count(*)::int count FROM users WHERE deleted_at IS NULL AND role='employee' AND attendance_enabled GROUP BY employee_type")).rows,
    projects:(await db.query("SELECT p.name,count(r.id)::int count FROM projects p LEFT JOIN attendance r ON r.in_project=p.id AND r.work_day=$1 AND EXISTS(SELECT 1 FROM users u WHERE u.id=r.user_id AND u.role='employee' AND u.attendance_enabled AND u.active) WHERE p.active GROUP BY p.id ORDER BY count DESC,p.name",[today])).rows,
    trend:(await db.query("SELECT d.day::date::text AS day,count(r.id)::int count FROM generate_series($1::date-29,$1::date,interval '1 day') d(day) LEFT JOIN attendance r ON r.work_day=d.day::date AND EXISTS(SELECT 1 FROM users u WHERE u.id=r.user_id AND u.role='employee' AND u.attendance_enabled AND u.active) GROUP BY d.day ORDER BY d.day",[today])).rows};
}
