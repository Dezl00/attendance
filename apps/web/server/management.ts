import {dailyFacts} from "./facts";
import { workFields, validBreak } from "./work-rules";
import { z } from "zod";
import { audit, one, requireThat, type DB } from "./db";
import { ADMIN_SCOPES, hashPassword, hasScope, ownerOnly, requireScope, safeFields, employeeFields, passwordInput, phoneInput, phonePassword, protectTarget, type Auth } from "./identity";
import { dayInput } from "./attendance";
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
export const policy=z.object({...workFields,late_enabled:z.boolean(),grace_enabled:z.boolean(),grace_minutes:z.number().int().min(0).max(540),max_accuracy:z.number().int().min(1).max(1000),
  overtime:z.enum(["record","automatic","approval"]),warnings:z.boolean(),deductions:z.boolean(),reason:label}).refine(validBreak);
export const exceptionInput=z.object({user_id:z.uuid(),work_day:dayInput,kind:z.enum(["friday_work","leave"]),reason:label});
export const adjustmentInput=z.object({record_id:z.uuid(),kind:z.enum(["deduction","warning","overtime"]),amount:z.number().min(0).max(10000000),reason:label});
export const adminPermissionsInput=z.array(z.enum(ADMIN_SCOPES)).max(ADMIN_SCOPES.length);
export const prefs=z.object({locale:z.enum(["ar","en"]),theme:z.enum(["system","dark","light"])});
export async function savePerson(db:DB,a:Auth,body:unknown,id?:string,mobile=false) {
  requireScope(a,"people");
  if(!id) {
    const p=person.extend({password:passwordInput.optional(),admin_permissions:adminPermissionsInput.optional()}).parse(body);
    // Only the owner creates administrators or decides their scopes, so a
    // partial admin can never mint a fuller admin (privilege escalation).
    if(p.role==="admin")ownerOnly(a);
    requireThat(p.role==="employee"||!!p.password,422,"invalid_fields");
    requireThat(p.role==="employee"||!p.mobile_attendance,422,"invalid_fields");
    const fields=Object.keys(p).filter(k=>!['password','admin_permissions','name','role','active','phone','employee_type'].includes(k));
    const values=fields.map(k=>{const value=p[k as keyof typeof p];return value===""?null:value;});
    const employeeNo=await one(db,"SELECT lpad(nextval('internal_employee_number_seq')::text,8,'0') AS value");
    const extraFields=fields.length?`,${fields.join(',')}`:"",extraValues=fields.length?`,${fields.map((_,i)=>`$${i+8}`).join(',')}`:"";
    const initialPassword=p.password??phonePassword(p.phone);
    const row=await one(db,`INSERT INTO users(name,employee_no,phone,employee_type,role,active,account_ready,password_hash,change_required${extraFields})
      VALUES($1,$2,$3,$4,$5,$6,true,$7,false${extraValues}) RETURNING ${safeFields}`,[p.name,employeeNo.value,p.phone,p.employee_type,p.role,p.active,await hashPassword(initialPassword),...values]);
    if(p.role==="admin")await db.query("INSERT INTO admin_permissions(user_id,scopes) VALUES($1,$2) ON CONFLICT(user_id) DO UPDATE SET scopes=excluded.scopes,updated_at=now()",
      [row.id,[...new Set(p.admin_permissions??ADMIN_SCOPES)]]);
    await audit(db,a.id,"user_created",row.id,{role:p.role});return {...row,admin_permissions:p.role==="admin"?[...new Set(p.admin_permissions??ADMIN_SCOPES)]:[]};
  }
  const target=await protectTarget(db,a,id);
  const p=person.partial().extend({role:z.enum(["employee","admin"]).optional(),active:z.boolean().optional(),password:passwordInput.optional(),admin_permissions:adminPermissionsInput.optional()}).strict().parse(body);
  // A partial admin manages employees only: touching another admin, any
  // role change, scope change, or an admin password reset is owner-only.
  if(target.role!=="employee"&&a.id!==id)ownerOnly(a);
  if(p.role&&p.role!==target.role)ownerOnly(a);
  if(p.admin_permissions!==undefined)ownerOnly(a);
  if(p.password&&target.role!=="employee"&&a.id!==id)ownerOnly(a);
  requireThat((p.role??target.role)==="employee"||p.mobile_attendance!==true,422,"invalid_fields");
  requireThat(!(target.role==="owner" && (p.role || p.active===false)),403,"owner_protected");
  requireThat(target.account_ready || !p.role || p.role==="employee",403,"phone_required");
  const changes:Record<string,unknown>=Object.fromEntries(Object.entries(p).filter(([key])=>key!=="password"&&key!=="admin_permissions").map(([key,value])=>[key,value===""?null:value]));
  // Old mobile builds edited from the (now trimmed) employees list,
  // so their editor submits every HR field empty. A mobile PATCH
  // that would blank three or more stored HR fields at once is that
  // wipe pattern, not an intentional clear: preserve those fields
  // and apply the rest. Web (detail-loaded) edits are unaffected,
  // and clearing one or two fields from mobile still works.
  if(mobile){
    const hrFields=["personal_email","department","job_title","bank_account","nationality","national_id","residence_expiry","passport_number","passport_expiry","gender","birth_date","residency_status","marital_status","address_street","address_country","address_city","address_state","address_postal_code","contract_reference","contract_start","contract_end","contract_type","insurance_document_no","insurance_expiry"];
    const blanked=hrFields.filter(key=>changes[key]===null);
    if(blanked.length>=3){
      const current=await one(db,"SELECT "+hrFields.join(",")+" FROM users WHERE id=$1",[id]);
      for(const key of blanked)if(current?.[key])delete changes[key];
    }
  }
  if(p.role==="admin")changes.mobile_attendance=false;
  if(p.phone) requireThat(target.role==="employee",403,"phone_immutable");
  if(p.phone && !target.account_ready){
    changes.account_ready=true;changes.active=true;changes.password_hash=await hashPassword(p.password??phonePassword(p.phone));changes.change_required=false;
  }else if(p.active===true&&!target.account_ready)requireThat(false,422,"phone_required");
  if(p.password&&!target.account_ready&&!p.phone)requireThat(false,422,"phone_required");
  if(p.password) {changes.password_hash=await hashPassword(p.password);changes.change_required=false;}
  requireThat(Object.keys(changes).length||p.admin_permissions!==undefined,422,"invalid_fields");
  if(Object.keys(changes).length)await db.query("UPDATE users SET "+Object.keys(changes).map((k,i)=>k+"=$"+(i+2)).join(",")+" WHERE id=$1",[id,...Object.values(changes)]);
  if(p.password || p.active===false || (p.role && p.role!==target.role)) await db.query("UPDATE sessions SET revoked_at=now() WHERE user_id=$1 AND revoked_at IS NULL",[id]);
  const finalRole=p.role??target.role;
  if(finalRole==="admin"&&(p.admin_permissions!==undefined||target.role!=="admin"))
    await db.query("INSERT INTO admin_permissions(user_id,scopes) VALUES($1,$2) ON CONFLICT(user_id) DO UPDATE SET scopes=excluded.scopes,updated_at=now()",
      [id,[...new Set(p.admin_permissions??ADMIN_SCOPES)]]);
  if(finalRole!=="admin")await db.query("DELETE FROM admin_permissions WHERE user_id=$1",[id]);
  await audit(db,a.id,"user_updated",id,{fields:Object.keys(p)});
  const row=await one(db,"SELECT "+safeFields+" FROM users WHERE id=$1",[id]);
  row.admin_permissions=finalRole==="owner"?[...ADMIN_SCOPES]:finalRole==="admin"
    ?((await one(db,"SELECT scopes FROM admin_permissions WHERE user_id=$1",[id]))?.scopes??[]):[];
  return row;
}
export async function saveProject(db:DB,a:Auth,body:unknown,id?:string) {
  requireScope(a,"projects");const p=id?projectUpdate.parse(body):project.parse(body),keys=Object.keys(p),vals=Object.values(p);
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
  requireThat(user===a.id || hasScope(a,"people"),403,"forbidden");
  const account=await one(db,"SELECT role,allow_multiple_devices FROM users WHERE id=$1 AND deleted_at IS NULL",[user]);
  requireThat(account,404,"not_found");
  return {role:account.role,allow_multiple_devices:account.role!=="employee" || account.allow_multiple_devices,devices:(await db.query("SELECT id,label,platform,version,linked_at,unbound_at,last_seen,ip FROM devices WHERE user_id=$1 ORDER BY linked_at DESC LIMIT 100",[user])).rows,
    sessions:(await db.query("SELECT id,device_id,created_at,revoked_at,(revoked_at IS NULL) AS active FROM sessions WHERE user_id=$1 ORDER BY created_at DESC LIMIT 100",[user])).rows};
}
export async function dashboard(db:DB,a:Auth,overview=false) {
  requireScope(a,"dashboard"); const today=riyadhDay();
  const stats=await one(db,`SELECT (SELECT count(*)::int FROM users WHERE deleted_at IS NULL AND role='employee' AND attendance_enabled) employees,
    (SELECT count(*)::int FROM users WHERE deleted_at IS NULL AND role='employee' AND attendance_enabled AND active) active,
    count(*)::int checked_in,count(out_at)::int completed,count(*) FILTER(WHERE out_at IS NULL)::int open,
    count(*) FILTER(WHERE late_minutes>0)::int late,(SELECT count(*)::int FROM corrections c JOIN users eu ON eu.id=c.user_id WHERE c.status='review' AND eu.role='employee' AND eu.attendance_enabled AND eu.active) pending,
    ${overview?"":"(SELECT count(*)::int FROM events e JOIN users eu ON eu.id=e.user_id WHERE eu.role='employee' AND eu.attendance_enabled AND eu.active) total_events,"}
    0 absent
    FROM attendance r JOIN users u ON u.id=r.user_id WHERE r.work_day=$1 AND u.role='employee' AND u.attendance_enabled AND u.active`,[today]);
  stats.absent=(await dailyFacts(db,today,today)).filter(r=>r.status==="absent").length;
  return {stats,types:(await db.query("SELECT employee_type,count(*)::int count FROM users WHERE deleted_at IS NULL AND role='employee' AND attendance_enabled GROUP BY employee_type")).rows,
    projects:(await db.query("SELECT p.name,count(r.id)::int count FROM projects p LEFT JOIN attendance r ON r.in_project=p.id AND r.work_day=$1 AND EXISTS(SELECT 1 FROM users u WHERE u.id=r.user_id AND u.role='employee' AND u.attendance_enabled AND u.active) WHERE p.active GROUP BY p.id ORDER BY count DESC,p.name",[today])).rows,
    trend:(await db.query("SELECT d.day::date::text AS day,count(r.id)::int count FROM generate_series($1::date-29,$1::date,interval '1 day') d(day) LEFT JOIN attendance r ON r.work_day=d.day::date AND EXISTS(SELECT 1 FROM users u WHERE u.id=r.user_id AND u.role='employee' AND u.attendance_enabled AND u.active) GROUP BY d.day ORDER BY d.day",[today])).rows};
}
