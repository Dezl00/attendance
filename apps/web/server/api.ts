import {periodRange} from "../lib/periods";
import {planning,payroll,savedReports} from "./planning";
import {assertOpen,planFor} from "./work-rules";
import { vehicleApi } from "./vehicles";
import { attachmentBytes, serveAttachment, scheduleAttachmentCleanup, storeAttachment, MAX_ATTACHMENT_DATA_CHARS, MAX_CONTRACT_DATA_CHARS } from "./attachments";
import { z } from "zod";
import { digest, audit, likePattern, one, Problem, requireThat, store, type DB } from "./db";
import { ADMIN_SCOPES, secret, admin, authenticate, changePassword, hasScope, login, loginSchema, passwordInput, protectTarget, requireScope, safeFields, sessionFields, employeeFields, SESSION_TTL_DAYS, sessionTtlSeconds, type Auth } from "./identity";
import { hours, currentPolicy, correctionInput, eventInput, reviewCorrection, submitEvent } from "./attendance";
import { adjustmentInput, dashboard, devices, exceptionInput, policy, prefs, savePerson, saveProject } from "./management";
import { reportFilter, reporting } from "./reports";
import { contractOverview } from "./contracts";
import { homeOverview } from "./home";
import { complaintsPage,correctionsPage,leavesPage } from "./request-pages";
import { riyadhDay } from "../lib/schedule";
import { ensureNotificationSchema, registerPushToken, removePushToken, sendAnnouncement, sendAdminNotification, sendUserNotification, pushRegistration, pushIdentifier } from "./notifications";
import { beyondBot } from "./beyond-bot";
import { confirmPasswordReset, OTP_SENDING_PAUSED_MESSAGE, requestPasswordReset, resetConfirmSchema, resetRequestSchema, resetVerifySchema, verifyPasswordReset } from "./password-reset";
import openapiSpec from "./openapi.json";

const json=(v:unknown,status=200)=>Response.json(v,{status,headers:{"Cache-Control":"no-store","X-Content-Type-Options":"nosniff"}});
const persistentSessionAge=2_147_000_000;
// Per-process secret marking the bot's internal operation fetches
// (see the employees list). Generated at boot, never sent to any
// client, so an external caller cannot claim the internal view.
const botInternalToken=secret();
function sessionCookie(res:Response,req:Request,name:string,val:string,age:number) {
  const secure=new URL(process.env.PUBLIC_ORIGIN??req.url).protocol==="https:" || (process.env.NODE_ENV==="production" && !process.env.LOCAL_DATABASE_DIR);
  res.headers.append("Set-Cookie",name+"="+val+"; Path=/; HttpOnly; SameSite=Strict; Max-Age="+age+(secure?"; Secure":""));
}
const review=z.object({approve:z.boolean(),reason:z.string().trim().min(1).max(800)});
// Authenticated write rate limit (phase 7): login/OTP/bot already had
// limits, ordinary writes had none, so a stolen session or a runaway
// client could hammer every mutation. One atomic upsert per
// actor/bucket/hour on the pool, before the write transaction, so
// failed writes count too. Limits are far above human use; punch
// sync (offline queue draining) gets the widest bucket. A metering
// failure never blocks work (the table ships in migration 048).
const WRITE_LIMITS:Record<string,number>={"notifications/send":20,"employees/bulk":60,"attendance/events":1200};
async function assertWriteRate(db:DB,actor:string,path:string){
  const bucket=WRITE_LIMITS[path]!=null?path:path.split("/")[0];
  const limit=WRITE_LIMITS[path]??300;
  try{
    const row=await one(db,`INSERT INTO write_rate_limits(actor,bucket,window_start,n)
      VALUES($1,$2,date_trunc('hour',now()),1)
      ON CONFLICT (actor,bucket,window_start)
      DO UPDATE SET n=write_rate_limits.n+1 RETURNING n`,[actor,bucket]);
    requireThat(Number(row?.n??0)<=limit,429,"rate_limited");
  }catch(error){
    if(error instanceof Problem)throw error;
    console.error("[write-rate]",error instanceof Error?error.message:"failed");
  }
}
// A reviewer never reviews their own request. The owner is exempt:
// he is the sole approver in this company, and blocking him would
// deadlock approvals he created for employees. Non-owner admins
// cannot approve their own leave/correction/complaint/adjustment.
const assertNotSelfReview=(a:Auth,requester:unknown)=>
  requireThat(a.role==="owner"||String(requester)!==a.id,403,"self_review_forbidden");
const idCheck=(s:string|undefined)=>z.uuid().parse(s);
const listing=(u:URL)=>{const page=z.coerce.number().int().min(1).max(100000).parse(u.searchParams.get("page")??1);return (page-1)*80;};
async function profile(db: DB, a: Auth, req: Request) {
  const encoded=req.headers.get("x-device-model");
  if(encoded && encoded.length<=1080 && req.headers.has("authorization")){
    let label="";
    try{label=decodeURIComponent(encoded).trim();}catch{/* Ignore invalid optional metadata. */}
    if(label && label.length<=120 && !/[\u0000-\u001f\u007f]/.test(label))
      await db.query("UPDATE devices SET label=$2 WHERE id=$1 AND platform='mobile' AND label IS DISTINCT FROM $2",[a.device,label]);
  }
  const row=await one(db,"SELECT "+sessionFields+", EXISTS(SELECT 1 FROM vehicles WHERE assignee=$1 AND archived_at IS NULL) AS has_vehicles FROM users WHERE id=$1",[a.id]);
  if(row)row.admin_permissions=a.permissions??[];
  return row;
}

async function today(db: DB, a: Auth) {
  const rec=await one(db,`SELECT r.id,r.work_day::text,r.in_at,r.out_at,pi.name in_project,po.name out_project,r.schedule,r.policy_id,r.in_project site,r.net_minutes,
    CASE WHEN (SELECT late_enabled FROM policies WHERE id=r.policy_id) THEN r.late_minutes ELSE NULL END late_minutes
    FROM attendance r LEFT JOIN projects pi ON pi.id=r.in_project LEFT JOIN projects po ON po.id=r.out_project
    WHERE r.user_id=$1 AND (r.work_day=$2 OR r.out_at IS NULL) ORDER BY (r.out_at IS NULL) DESC,r.work_day DESC LIMIT 1`,[a.id,riyadhDay()]);
  const day=riyadhDay(),current=await currentPolicy(db);
  const pol=rec?await one(db,"SELECT * FROM policies WHERE id=$1",[rec.policy_id]):current;
  const plan=rec?.schedule??await planFor(db,a.id,day,rec?.site??null,pol);
  const off=plan.rest||plan.leave_type;
  const startTime=plan.shift_start,endTime=plan.shift_end;
  if(rec){rec.start_time=startTime;rec.end_time=endTime;delete rec.schedule;}
  return {break_mode:plan.break_rules?.break_mode??pol.break_mode,break_minutes:plan.break_rules?.break_minutes??pol.break_minutes,break_start:plan.break_rules?.break_start??pol.break_start,break_end:plan.break_rules?.break_end??pol.break_end,week_start:current.week_start,shift_start:startTime,shift_end:endTime,rest:!!off,scheduled_minutes:off?0:hours(new Date(day+`T${startTime.slice(0,5)}:00+03:00`),new Date(day+`T${endTime.slice(0,5)}:00+03:00`),day,startTime,endTime,{...pol,...plan.break_rules}).net,record:rec??null,day,max_accuracy:current.max_accuracy};
}

async function history(db: DB, a: Auth, url: URL) {
  const target=url.searchParams.get("employee")??a.id;
  if(target!==a.id)requireScope(a,"reports");
  const result=await db.query(`SELECT r.id,r.work_day::text,r.in_at,r.out_at,r.net_minutes,r.actual_minutes,r.overtime_minutes,r.corrected,
    CASE WHEN (SELECT late_enabled FROM policies WHERE id=r.policy_id) THEN r.late_minutes ELSE NULL END late_minutes,
    pi.name in_project,po.name out_project FROM attendance r LEFT JOIN projects pi ON pi.id=r.in_project LEFT JOIN projects po ON po.id=r.out_project
      WHERE user_id=$1 AND ($3::date IS NULL OR work_day>=$3::date) AND ($4::date IS NULL OR work_day<=$4::date)
      ORDER BY work_day DESC LIMIT 80 OFFSET $2`,[idCheck(target),listing(url),
        url.searchParams.has("from")?z.iso.date().parse(url.searchParams.get("from")):null,
        url.searchParams.has("to")?z.iso.date().parse(url.searchParams.get("to")):null]);
  return result.rows;
}

async function projects(db: DB, all: boolean) {
  return (await db.query("SELECT * FROM projects WHERE deleted_at IS NULL "+(all?"":"AND active")+" ORDER BY name,id LIMIT 500")).rows;
}

export interface PreparedUploads { attachment?: string|null; contract?: string|null; files?: (string|null)[] }
// Uploads are third-party calls, so they happen BEFORE the write
// transaction opens. Asset ids are content-addressed, so an upload
// whose write later rolls back is a harmless orphan and a retry
// reuses the same asset instead of duplicating it.
export async function prepareUploads(parts:string[],body:any,actor:Auth):Promise<PreparedUploads> {
  const owner=actor.id;
  const route=parts.join("/");
  const up=async(data:unknown,mime:unknown,group:string,cap=MAX_ATTACHMENT_DATA_CHARS,mimes=["application/pdf","image/jpeg","image/png","image/webp"])=>
    typeof data==="string"&&data.length<=cap&&typeof mime==="string"
      &&mimes.includes(mime)
      &&data.startsWith(`data:${mime};base64,`)
      ? storeAttachment(data,mime,group,owner) : undefined;
  // Coarse authorization first: an actor who cannot use the route
  // must not be able to park orphan uploads in Cloudinary. The
  // transaction still runs every exact check.
  if(route==="leaves")return actor.role==="employee"?{attachment:await up(body?.attachment_data,body?.attachment_type,"leaves")}:{};
  if(route==="complaints")return {attachment:await up(body?.attachment_data,body?.attachment_type,"complaints")};
  if(route==="vehicles"||(parts[0]==="vehicles"&&parts[2]==="edit"))
    return hasScope(actor,"vehicles")?{contract:await up(body?.contract?.data,body?.contract?.mime,"vehicles/contracts")}:{};
  if(parts[0]==="employees"&&parts[2]==="contract")
    return hasScope(actor,"people")?{contract:await up(body?.file_data,body?.file_type,"employees/contracts",MAX_CONTRACT_DATA_CHARS,["application/pdf","application/msword","application/vnd.openxmlformats-officedocument.wordprocessingml.document"])}:{};
  if(parts[0]==="vehicles"&&parts[2]==="events"&&Array.isArray(body?.files))
    return {files:await Promise.all(body.files.slice(0,4).map((f:any)=>up(f?.data,f?.mime,"vehicles/"+String(body?.kind??"event"))))};
  return {};
}
const hasUpload=(parts:string[],body:any)=>{
  const route=parts.join("/");
  return (route==="leaves"||route==="complaints")&&typeof body?.attachment_data==="string"
    || (route==="vehicles"||(parts[0]==="vehicles"&&parts[2]==="edit"))&&typeof body?.contract?.data==="string"
    || parts[0]==="employees"&&parts[2]==="contract"&&typeof body?.file_data==="string"
    || parts[0]==="vehicles"&&parts[2]==="events"&&Array.isArray(body?.files)&&body.files.length>0;
};


async function ramadanSettings(db:DB){
  try{
    const row=await one(db,"SELECT ramadan_icon,ramadan_splash FROM app_settings WHERE id=1",[]);
    return {ramadan_icon:row?.ramadan_icon===true,ramadan_splash:row?.ramadan_splash===true};
  }catch{return {ramadan_icon:false,ramadan_splash:false};}
}
async function appVersion(db:DB){
  return {
    min_android_build: Number(process.env.MIN_ANDROID_BUILD ?? 54) || 0,
    min_ios_build: Number(process.env.MIN_IOS_BUILD ?? 0) || 0,
    android_store_url: process.env.ANDROID_STORE_URL ?? "https://play.google.com/store/apps/details?id=com.beyondtrack.attendance",
    ios_store_url: process.env.IOS_STORE_URL ?? "https://apps.apple.com/app/id0000000000",
    ...(await ramadanSettings(db)),
  };
}

async function data(db:DB,a:Auth,req:Request,parts:string[],body:any,prepared:PreparedUploads={}):Promise<Response> {
  const [section,id,action]=parts,route=parts.join("/"),url=new URL(req.url),get=req.method==="GET",post=req.method==="POST",patch=req.method==="PATCH",del=req.method==="DELETE";
  const ok=(v:unknown={ok:true})=>json(v);
  if(route==="app/version" && get) {
    return ok(await appVersion(db));
  }
  if(route==="app/ramadan-settings" && patch) {
    // Owner only: these flags change every user's icon and splash.
    requireThat(a.role==="owner",403,"owner_only");
    const v=z.object({ramadan_icon:z.boolean().optional(),ramadan_splash:z.boolean().optional()}).parse(body);
    // The proposed row must satisfy NOT NULL before ON CONFLICT is
    // considered, so an omitted flag (null) has to insert as false;
    // the DO UPDATE COALESCE still preserves the stored value.
    await db.query(`INSERT INTO app_settings(id,ramadan_icon,ramadan_splash)
      VALUES(1,COALESCE($1,false),COALESCE($2,false))
      ON CONFLICT (id) DO UPDATE SET
        ramadan_icon=COALESCE($1,app_settings.ramadan_icon),
        ramadan_splash=COALESCE($2,app_settings.ramadan_splash)`,
      [v.ramadan_icon??null,v.ramadan_splash??null]);
    await audit(db,a.id,"ramadan_settings",JSON.stringify(v));
    return ok(await ramadanSettings(db));
  }
  if(route==="openapi" && get) {
    // The full API specification is admin-only; the public
    // /openapi.json is a stub pointing here.
    admin(a);
    return ok(openapiSpec);
  }
  if(route==="me" && get) {
    return ok(await profile(db,a,req));
  }
  // The full own record (bank/identity/passport/address/birth) is
  // fetched only when the account-details screen opens, never as
  // part of the session profile that polls and caches carry.
  if(route==="me/details" && get) {
    const row=await one(db,"SELECT "+safeFields+" FROM users WHERE id=$1",[a.id]);
    if(row)row.admin_permissions=a.permissions??[];
    return ok(row);
  }
  if(route==="me/profile" && patch){
    throw new Problem(403,"profile_read_only");
  }
  if(route==="auth/logout" && post) {
    await db.query("UPDATE sessions SET revoked_at=now() WHERE id=$1",[a.session]);await audit(db,a.id,"logout",a.session);
    const res=ok();sessionCookie(res,req,"ba-session","",0);return res;
  }
  if(route==="me/password" && post) {
    const v=z.object({old:z.string().max(128),password:passwordInput}).parse(body);
    const token=await changePassword(db,a,v.old,v.password);
    const mobile=req.headers.has("authorization"),res=ok(mobile?{token}:{ok:true});
    if(!mobile)sessionCookie(res,req,"ba-session",token,sessionTtlSeconds);return res;
  }
  requireThat(!a.change_required,403,"change_password");
  if(section==="vehicles")return vehicleApi(db,a,req,parts,body,prepared);
  if(route==="session/overview" && get) {
    const historyUrl = new URL(req.url);
    historyUrl.search = "";
    return ok({
      me: await profile(db,a,req),
      "attendance/today": await today(db,a),
      projects: await projects(db,false),
      "attendance/history": await history(db,a,historyUrl),
    });
  }
  if(route==="me/quick-login" && del){
    await db.query("UPDATE devices SET quick_hash=NULL,quick_password_version=NULL WHERE id=$1",[a.device]);
    return ok();
  }
  if(route==="me/quick-login" && post){
    requireThat(req.headers.has("authorization"),403,"forbidden");
    const credential=secret();
    const device=await one(db,"UPDATE devices d SET quick_hash=$2,quick_password_version=md5(u.password_hash) FROM users u WHERE d.id=$1 AND d.user_id=u.id AND u.id=$3 AND d.unbound_at IS NULL RETURNING d.id",[a.device,digest(credential),a.id]);
    requireThat(device,401,"login_required");
    return ok({credential});
  }
  if(route==="preferences" && patch) {
    const v=prefs.parse(body);await db.query("UPDATE users SET locale=$2,theme=$3 WHERE id=$1",[a.id,v.locale,v.theme]);return ok(v);
  }
  if(route==="me/devices" && get)return ok(await devices(db,a,a.id));
  if(route==="dashboard" && get){const view=url.searchParams.get("view");return ok(view==="home"?await homeOverview(db,a):await dashboard(db,a,view==="overview"));}
  if(route==="contracts" && get){
    requireScope(a,"people");
    const page=z.coerce.number().int().min(1).max(100000).parse(url.searchParams.get("page")??1);
    const status=url.searchParams.get("status")??"";
    requireThat(!status||["active","soon","expired","pending","missing"].includes(status),422,"invalid_fields");
    return ok(await contractOverview(db,{query:(url.searchParams.get("q")??"").slice(0,140),profession:(url.searchParams.get("profession")??"").slice(0,200),status,offset:(page-1)*80}));
  }
  if(route==="notifications/audience" && get){
    requireScope(a,"notifications");return ok((await db.query("SELECT u.id,u.name,u.employee_no,u.phone,u.job_title,u.nationality,EXISTS(SELECT 1 FROM attendance r WHERE r.user_id=u.id AND r.work_day=$1) AS attended FROM users u WHERE u.role='employee' AND u.active AND u.deleted_at IS NULL ORDER BY u.name,u.id LIMIT 2000",[riyadhDay()])).rows);
  }
  if(route==="notifications/sent" && get){
    requireScope(a,"notifications");
    return ok((await db.query(`SELECT id,title,body,image_url,audience,recipient_count,accepted_people,device_count,sent_devices,failed_devices,removed_devices,legacy,created_at
      FROM notification_announcements WHERE created_by IS NOT NULL ORDER BY created_at DESC,id DESC LIMIT 80 OFFSET $1`,[listing(url)])).rows);
  }
  if(route==="notifications" && get) {
    const preview=url.searchParams.get("inbox")==="1"&&url.searchParams.get("view")==="preview";
    const rows=(await db.query("SELECT id,title,body,image_url,created_at,read_at,destination FROM notifications WHERE recipient_id=$1 ORDER BY created_at DESC,id DESC LIMIT $3 OFFSET $2",[a.id,listing(url),preview?5:80])).rows;
    if(url.searchParams.get("inbox")!=="1")return ok(rows);
    const {unread}=await one(db,"SELECT count(*)::int AS unread FROM notifications WHERE recipient_id=$1 AND read_at IS NULL",[a.id]);
    return ok({rows,unread});
  }
  if(section==="notifications" && patch && (id==="read-all" || action==="read")){
    if(id==="read-all")await db.query("UPDATE notifications SET read_at=now() WHERE recipient_id=$1 AND read_at IS NULL",[a.id]);
    else await db.query("UPDATE notifications SET read_at=now() WHERE recipient_id=$1 AND id=$2 AND read_at IS NULL",[a.id,idCheck(id)]);
    return ok();
  }
  if(section==="notifications" && id && !action && del){
    await db.query("DELETE FROM notifications WHERE recipient_id=$1 AND id=$2",[a.id,idCheck(id)]);
    return ok();
  }
  if(route==="leave-rules"&&get)return ok(await one(db,"SELECT ordinary_enabled,sick_enabled,sick_proof FROM policies ORDER BY id DESC LIMIT 1"));
  if(route==="leaves" && get && url.searchParams.get("view")==="page"){requireScope(a,"reviews");return ok(await leavesPage(db,url));}
  if(route==="leaves" && get){const all=hasScope(a,"reviews")&&url.searchParams.get("all")==="1";return ok((await db.query(`SELECT l.id,l.user_id,u.name,l.kind,l.start_day::text,l.end_day::text,l.reason,l.attachment_name,l.attachment_type,l.status,l.response,l.created_at,l.reviewed_at FROM leave_requests l JOIN users u ON u.id=l.user_id ${all?"":"WHERE l.user_id=$1"} ORDER BY l.created_at DESC LIMIT 80 OFFSET ${all?"$1":"$2"}`,all?[listing(url)]:[a.id,listing(url)])).rows);}
  if((section==="leaves" || section==="complaints") && id && get && (!action || action==="file")){
    if(section==="leaves"&&!action)requireScope(a,"reviews");
    const table=section==="leaves"?"leave_requests":"complaints";
    const fields=section==="leaves"
      ? "l.id,l.user_id,u.name,l.kind,l.start_day::text,l.end_day::text,l.reason,l.status,l.response,l.created_at,l.reviewed_at"
      : "l.id,l.user_id,u.name,l.subject,l.message,l.status,l.response,l.created_at,l.reviewed_at";
    const file=await one(db,`SELECT ${fields},l.attachment_name,l.attachment_type,l.attachment_data FROM ${table} l JOIN users u ON u.id=l.user_id WHERE l.id=$1 AND (l.user_id=$2 OR $3)`,[idCheck(id),a.id,hasScope(a,"reviews")]);
    requireThat(file,404,"not_found");
    if(!file.attachment_data && !action)return ok(file);
    if(action)return serveAttachment(file.attachment_data,file.attachment_type,file.attachment_name,req);
    const {bytes,mime:detected}=await attachmentBytes(file.attachment_data,file.attachment_type);
    return ok({...file,attachment_type:detected,attachment_data:`data:${detected};base64,${bytes.toString("base64")}`});
  }
  if(route==="leaves"&&post){requireThat(a.role==="employee",403,"forbidden");const v=z.object({kind:z.enum(["ordinary","sick"]),start_day:z.iso.date(),end_day:z.iso.date(),reason:z.string().trim().min(1).max(800),attachment_name:z.string().max(180).optional(),attachment_type:z.enum(["application/pdf","image/jpeg","image/png"]).optional(),attachment_data:z.string().max(MAX_ATTACHMENT_DATA_CHARS).optional()}).parse(body);requireThat(v.end_day>=v.start_day,422,"invalid_fields");
    // Bounded leave: at most 180 days, starting at most a year out,
    // and never overlapping an approved or still-pending request
    // (duplicates used to pile up and double-count at approval).
    const leaveDays=(Date.parse(v.end_day)-Date.parse(v.start_day))/86400000+1;
    requireThat(leaveDays<=180,422,"leave_too_long");
    requireThat(Date.parse(v.start_day)-Date.parse(riyadhDay())<=366*86400000,422,"invalid_fields");
    await db.query("SELECT id FROM users WHERE id=$1 FOR UPDATE",[a.id]);
    requireThat(!await one(db,"SELECT id FROM leave_requests WHERE user_id=$1 AND status IN ('approved','review') AND start_day<=$3 AND end_day>=$2",[a.id,v.start_day,v.end_day]),409,"overlap");
    await assertOpen(db,v.start_day,v.end_day);const rules=await currentPolicy(db);requireThat(rules[v.kind+"_enabled"],409,"policy_disabled");requireThat(v.kind!=="sick"||!rules.sick_proof||!!v.attachment_data&&!!v.attachment_type,422,"invalid_fields");requireThat(!v.attachment_data||v.attachment_data.startsWith("data:"),422,"invalid_fields");requireThat(!v.attachment_data||v.attachment_data.length<=MAX_ATTACHMENT_DATA_CHARS,422,"invalid_fields");const row=await one(db,"INSERT INTO leave_requests(user_id,kind,start_day,end_day,reason,attachment_name,attachment_type,attachment_data,proof_required) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9) RETURNING id",[a.id,v.kind,v.start_day,v.end_day,v.reason,v.attachment_name??null,v.attachment_type??null,prepared.attachment!==undefined?prepared.attachment:await storeAttachment(v.attachment_data,v.attachment_type,"leaves",a.id),rules.sick_proof]);try{await sendAdminNotification(db,{destination:"leaves",title:"طلب إجازة جديد",body:"يوجد طلب إجازة بانتظار المراجعة."});}catch(error){console.error("[leave-notification]",error instanceof Error?error.message:"send_failed");}await audit(db,a.id,"leave_requested",row.id,{kind:v.kind,start_day:v.start_day,end_day:v.end_day});return ok(row);}
  if(section==="leaves"&&action==="review"&&post){requireScope(a,"reviews");const v=z.object({approve:z.boolean(),response:z.string().trim().min(1).max(800)}).parse(body);const leave=await one(db,"SELECT user_id,status,start_day::text,end_day::text FROM leave_requests WHERE id=$1 FOR UPDATE",[idCheck(id)]);requireThat(leave,404,"not_found");requireThat(leave.status==="review",409,"already_reviewed");assertNotSelfReview(a,leave.user_id);await assertOpen(db,leave.start_day,leave.end_day);
    if(v.approve){
      await db.query("SELECT id FROM users WHERE id=$1 FOR UPDATE",[leave.user_id]);
      requireThat(!await one(db,"SELECT id FROM leave_requests WHERE user_id=$1 AND status='approved' AND start_day<=$3 AND end_day>=$2",[leave.user_id,leave.start_day,leave.end_day]),409,"overlap");
    }
    await db.query("UPDATE leave_requests SET status=$2,response=$3,reviewer=$4,reviewed_at=now() WHERE id=$1",[id,v.approve?"approved":"rejected",v.response,a.id]);try{await sendUserNotification(db,String(leave.user_id),{destination:"leaves",title:v.approve?"تمت الموافقة على الإجازة":"تم رفض طلب الإجازة",body:v.response});}catch(error){console.error("[leave-notification]",error instanceof Error?error.message:"send_failed");}await audit(db,a.id,"leave_reviewed",id,v);return ok();}
  if(route==="complaints"&&get&&url.searchParams.get("view")==="page"){requireScope(a,"reviews");return ok(await complaintsPage(db,url));}
  if(route==="complaints"&&get){
    const all=hasScope(a,"reviews")&&url.searchParams.get("all")==="1";
    return ok((await db.query(`SELECT c.id,c.user_id,u.name,c.subject,c.message,c.attachment_name,c.attachment_type,c.status,c.response,c.created_at,c.reviewed_at
      FROM complaints c JOIN users u ON u.id=c.user_id ${all?"":"WHERE c.user_id=$1"}
      ORDER BY c.created_at DESC LIMIT 80 OFFSET ${all?"$1":"$2"}`,all?[listing(url)]:[a.id,listing(url)])).rows);
  }
  if(route==="complaints"&&post){
    const v=z.object({subject:z.string().trim().min(1).max(120),message:z.string().trim().min(1).max(2000),
      attachment_name:z.string().max(180).optional(),attachment_type:z.enum(["image/jpeg","image/png","image/webp"]).optional(),attachment_data:z.string().max(MAX_ATTACHMENT_DATA_CHARS).optional()}).parse(body);
    requireThat((!v.attachment_data&&!v.attachment_name&&!v.attachment_type)||!!v.attachment_data&&!!v.attachment_name&&!!v.attachment_type,422,"invalid_fields");
    requireThat(!v.attachment_data||v.attachment_data.startsWith(`data:${v.attachment_type};base64,`),422,"invalid_fields");
    const row=await one(db,"INSERT INTO complaints(user_id,subject,message,attachment_name,attachment_type,attachment_data) VALUES($1,$2,$3,$4,$5,$6) RETURNING id",
      [a.id,v.subject,v.message,v.attachment_name??null,v.attachment_type??null,prepared.attachment!==undefined?prepared.attachment:await storeAttachment(v.attachment_data,v.attachment_type,"complaints",a.id)]);
    try{await sendAdminNotification(db,{destination:"complaints",title:"شكوى جديدة",body:v.subject});}catch(error){console.error("[complaint-notification]",error instanceof Error?error.message:"send_failed");}
    await audit(db,a.id,"complaint_requested",row.id,{subject:v.subject});return ok(row);
  }
  if(section==="complaints"&&action==="review"&&post){
    requireScope(a,"reviews");const v=z.object({resolve:z.boolean(),response:z.string().trim().min(1).max(1000)}).parse(body);
    const complaint=await one(db,"SELECT user_id,status FROM complaints WHERE id=$1 FOR UPDATE",[idCheck(id)]);
    requireThat(complaint,404,"not_found");requireThat(complaint.status==="review",409,"already_reviewed");assertNotSelfReview(a,complaint.user_id);
    await db.query("UPDATE complaints SET status=$2,response=$3,reviewer=$4,reviewed_at=now() WHERE id=$1",[id,v.resolve?"resolved":"rejected",v.response,a.id]);
    try{await sendUserNotification(db,String(complaint.user_id),{destination:"complaints",title:v.resolve?"تمت معالجة الشكوى":"تم إغلاق الشكوى",body:v.response});}catch(error){console.error("[complaint-notification]",error instanceof Error?error.message:"send_failed");}
    await audit(db,a.id,"complaint_reviewed",id,v);return ok();
  }
  if(route==="salaries"&&get){
    const all=hasScope(a,"salaries")&&url.searchParams.get("all")==="1",employee=all?url.searchParams.get("employee"):null;
    const conditions=all?(employee?"WHERE s.user_id=$1":""):"WHERE s.user_id=$1";
    const values=all?(employee?[idCheck(employee),listing(url)]:[listing(url)]):[a.id,listing(url)];
    const offset=all&&!employee?"$1":"$2";
    return ok((await db.query(`SELECT s.id,s.user_id,u.name,s.period::text,s.period_end::text,s.amount::text,s.currency,s.note,s.created_at,s.updated_at
      FROM salary_records s JOIN users u ON u.id=s.user_id ${conditions}
      ORDER BY s.period DESC,s.created_at DESC LIMIT 80 OFFSET ${offset}`,values)).rows);
  }
  if(route==="salaries"&&post){
    requireScope(a,"salaries");const v=z.object({user_id:z.uuid(),period:z.union([z.iso.date(),z.string().regex(/^\d{4}-(0[1-9]|1[0-2])$/)]),amount:z.string().regex(/^\d{1,10}(\.\d{1,2})?$/),note:z.string().trim().max(500).default("")}).parse(body);
    requireThat(await one(db,"SELECT id FROM users WHERE id=$1 AND role='employee'",[v.user_id]),404,"not_found");
    const p=await currentPolicy(db),selected=v.period.length===7?(()=>{const [year,month]=v.period.split("-").map(Number);return new Date(Date.UTC(year,month-1,Math.min(p.payroll_day,new Date(Date.UTC(year,month,0)).getUTCDate()))).toISOString().slice(0,10);})():v.period;
    const [starts,ends]=periodRange("cycle",selected,p.payroll_day,p.week_start);
    requireThat(starts===selected,422,"invalid_payroll_start");await assertOpen(db,starts,ends);
    const row=await one(db,`INSERT INTO salary_records(user_id,period,period_end,amount,note,created_by)
      VALUES($1,$2::date,$3::date,$4,$5,$6)
      ON CONFLICT(user_id,period) DO UPDATE SET period_end=excluded.period_end,amount=excluded.amount,note=excluded.note,updated_at=now()
      RETURNING id`,[v.user_id,starts,ends,v.amount,v.note,a.id]);
    try{await sendUserNotification(db,v.user_id,{destination:"salaries",title:"تحديث سجل الراتب",body:"أصبح سجل راتبك الشهري متاحًا للعرض."});}catch(error){console.error("[salary-notification]",error instanceof Error?error.message:"send_failed");}
    await audit(db,a.id,"salary_recorded",row.id,{user_id:v.user_id,period:starts,period_end:ends});return ok(row);
  }
  if(route==="push/token"&&post){
    const v=pushRegistration.parse(body);
    await registerPushToken(db,a.id,v.token,v.platform);return ok();
  }
  if(route==="push/token"&&del){
    const v=z.object({token:pushIdentifier}).parse(body);await removePushToken(db,a.id,v.token);return ok();
  }
  if(route==="notifications/send"&&post){
    requireScope(a,"notifications");
    const v=z.object({audience:z.enum(["all","selected"]).optional(),recipientIds:z.array(z.uuid()).min(1).max(500).optional(),title:z.string().trim().min(1).max(120),body:z.string().trim().min(1).max(1000),imageUrl:z.union([z.url().max(2048),z.literal("")]).optional().refine(value=>!value||value.startsWith("https://"))}).parse(body);
    const audience=v.audience??(v.recipientIds?"selected":"all");
    requireThat(audience==="all"?!v.recipientIds:!!v.recipientIds,422,"invalid_fields");
    return ok(await sendAnnouncement(db,a.id,{title:v.title,body:v.body,imageUrl:v.imageUrl||null},v.recipientIds,audience));
  }
  if(section==="projects" && !action) {
    if(get && !id) {
      const all=hasScope(a,"projects") && url.searchParams.get("all")==="1";
      return ok(await projects(db,all));
    }
    if(get && id){
      const project=await one(db,"SELECT * FROM projects WHERE id=$1 AND deleted_at IS NULL AND (active OR $2)",[idCheck(id),hasScope(a,"projects")]);
      requireThat(project,404,"not_found");return ok(project);
    }
    if(id && del){requireScope(a,"projects");const removed=await one(db,"UPDATE projects SET deleted_at=now(),active=false WHERE id=$1 AND deleted_at IS NULL RETURNING id",[idCheck(id)]);requireThat(removed,404,"not_found");await audit(db,a.id,"project_deleted",id);return ok();}
    if((post&&!id)||(patch&&id)) return ok(await saveProject(db,a,body,id?idCheck(id):undefined));
  }
  if(section==="employees") {
    requireScope(a,"people");
    if(route==="employees/bulk" && post) {
      const input=z.object({action:z.enum(["disable","enable","revoke","delete","alternate_device"]),ids:z.array(z.uuid()).min(1).max(2000)}).parse(body);
      const unique=[...new Set(input.ids)];
      const work=async(tx:DB)=>{
        const targets=(await tx.query<{id:string;role:string}>(`SELECT id,role FROM users WHERE id=ANY($1::uuid[]) AND deleted_at IS NULL FOR UPDATE`,[unique])).rows;
        requireThat(targets.length===unique.length,404,"not_found");
        const protectedAction=["delete","disable","alternate_device"].includes(input.action);
        const isProtected=(row:{id:string;role:string})=>row.role==="owner"&&row.id!==a.id
          ||(row.role==="admin"&&a.role!=="owner")
          ||(protectedAction&&row.id===a.id);
        const protectedCount=targets.filter(isProtected).length;
        const ids=targets.filter(row=>!isProtected(row)).map(row=>row.id);
        requireThat(ids.length>0,403,"owner_protected");
        if(input.action==="disable")await tx.query("UPDATE users SET active=false WHERE id=ANY($1::uuid[])",[ids]);
        if(input.action==="enable")await tx.query("UPDATE users SET active=true WHERE id=ANY($1::uuid[]) AND account_ready",[ids]);
        if(input.action==="revoke")await tx.query("UPDATE sessions SET revoked_at=now() WHERE user_id=ANY($1::uuid[]) AND revoked_at IS NULL",[ids]);
        if(input.action==="alternate_device"){
          await tx.query("UPDATE sessions SET revoked_at=now() WHERE user_id=ANY($1::uuid[]) AND revoked_at IS NULL",[ids]);
          await tx.query("UPDATE devices SET unbound_at=COALESCE(unbound_at,now()),quick_hash=NULL,quick_password_version=NULL WHERE user_id=ANY($1::uuid[])",[ids]);
          await tx.query("UPDATE users SET allow_multiple_devices=false WHERE id=ANY($1::uuid[])",[ids]);
        }
        if(input.action==="delete"){
          const contracts=(await tx.query<{contract_file_data:string|null}>("SELECT contract_file_data FROM users WHERE id=ANY($1::uuid[]) AND contract_file_data IS NOT NULL",[ids])).rows;
          await tx.query("UPDATE users SET deleted_at=now(),active=false,contract_file_name=NULL,contract_file_type=NULL,contract_file_data=NULL WHERE id=ANY($1::uuid[])",[ids]);
          for(const row of contracts)scheduleAttachmentCleanup(tx,row.contract_file_data);
          await tx.query("UPDATE sessions SET revoked_at=now() WHERE user_id=ANY($1::uuid[]) AND revoked_at IS NULL",[ids]);
          await tx.query("UPDATE devices SET unbound_at=now(),quick_hash=NULL WHERE user_id=ANY($1::uuid[]) AND unbound_at IS NULL",[ids]);
        }
        for(const id of ids)await audit(tx,a.id,"users_bulk_"+input.action,id);
        return {updated:ids.length,skipped:protectedCount};
      };
      const transaction=(db as DB & {transaction?:<T>(work:(tx:DB)=>Promise<T>)=>Promise<T>}).transaction;
      return ok(transaction?await transaction(work):await work(db));
    }
    if(!id && get) {
      const view=url.searchParams.get("view");
      // Header search index: one small query per admin session,
      // filtered on the client per keystroke. Only the card
      // fields, employees only, no joins or subqueries.
      if(view==="header-search")return ok((await db.query(
        "SELECT id,name,phone,national_id,residence_expiry,contract_end,job_title,department,employee_type,email,active FROM users WHERE role='employee' AND deleted_at IS NULL ORDER BY name,id LIMIT 2000")).rows);
      const search=(url.searchParams.get("q")??"").slice(0,140),type=url.searchParams.get("type")||"",active=url.searchParams.get("active")||"",role=url.searchParams.get("role")||"",withoutLogin=url.searchParams.get("without_login")==="true";
      const sessions="(SELECT count(*)::int FROM sessions s WHERE s.user_id=users.id AND s.revoked_at IS NULL) active_sessions";
      const list="id,employee_no,name,role,phone,national_id,employee_type,active,attendance_enabled,mobile_attendance,account_ready,department,job_title,(SELECT scopes FROM admin_permissions WHERE user_id=users.id) AS admin_permissions";
      // A list of up to 80 people never carries bank/identity/
      // passport/address/birth fields: the single-record endpoint
      // (people scope) is where an admin edits one employee. The
      // one exception is the bot's internal fetch (process-secret
      // header, unguessable and never exposed), whose deterministic
      // filters read every field and whose sensitive gate strips
      // them before anything reaches the model or the admin.
      const botInternal=req.headers.get("x-beyond-bot-internal")===botInternalToken;
      const fields=view==="options"?"id,name,role":view==="list"||view==="page"?list:
        view==="devices"?list+","+sessions:botInternal
          ?employeeFields+",allow_multiple_devices,(SELECT scopes FROM admin_permissions WHERE user_id=users.id) AS admin_permissions,"+sessions
          :list+",allow_multiple_devices";
      if(view==="device-page"){
        const device=url.searchParams.get("device")||"";
        const cond="deleted_at IS NULL AND (name ILIKE $1 ESCAPE '\\' OR phone ILIKE $1 ESCAPE '\\')";
        const signed="EXISTS(SELECT 1 FROM sessions s WHERE s.user_id=users.id AND s.revoked_at IS NULL)";
        const linked="EXISTS(SELECT 1 FROM devices d WHERE d.user_id=users.id AND d.unbound_at IS NULL)";
        const filter=device==="signed"?signed:device==="linked"?linked:device==="none"?"NOT "+linked:"TRUE";
        const rows=(await db.query(`SELECT id,name,role,active,account_ready,${sessions},
          (SELECT label FROM devices d WHERE d.user_id=users.id ORDER BY d.last_seen DESC NULLS LAST,d.linked_at DESC LIMIT 1) device_label,
          (SELECT platform FROM devices d WHERE d.user_id=users.id ORDER BY d.last_seen DESC NULLS LAST,d.linked_at DESC LIMIT 1) device_platform,
          (SELECT unbound_at FROM devices d WHERE d.user_id=users.id ORDER BY d.last_seen DESC NULLS LAST,d.linked_at DESC LIMIT 1) device_unbound_at,
          (SELECT last_seen FROM devices d WHERE d.user_id=users.id ORDER BY d.last_seen DESC NULLS LAST,d.linked_at DESC LIMIT 1) device_last_seen
          FROM users WHERE ${cond} AND ${filter} ORDER BY name,id LIMIT 31 OFFSET $2`,[likePattern(search),(Math.max(1,Number(url.searchParams.get("page"))||1)-1)*30])).rows;
        const counts=await one(db,`SELECT count(*)::int AS all,
          count(*) FILTER(WHERE ${signed})::int AS signed,
          count(*) FILTER(WHERE ${linked})::int AS linked,
          count(*) FILTER(WHERE NOT ${linked})::int AS none
          FROM users WHERE ${cond}`,[likePattern(search)]);
        return ok({rows:rows.slice(0,30),counts,more:rows.length>30});
      }
      const tracked=url.searchParams.get("tracked")==="true";
      const rows=(await db.query(`SELECT ${fields}
        FROM users WHERE deleted_at IS NULL AND (name ILIKE $1 ESCAPE '\\' OR phone ILIKE $1 ESCAPE '\\')
        AND ($2='' OR employee_type=$2) AND ($3='' OR active::text=$3) AND ($4='' OR role=$4 OR ($4='admin' AND role='owner'))
        AND (NOT $5::boolean OR account_ready=false) AND (NOT $7::boolean OR attendance_enabled)
        ORDER BY name,id LIMIT 81 OFFSET $6`,[likePattern(search),type,active,role,withoutLogin,listing(url),tracked])).rows;
      if(view!=="page")return ok(rows.slice(0,80));
      // The admin table also shows how many people each tab holds.
      const counts=await one(db,`SELECT count(*)::int AS all,count(*) FILTER(WHERE active)::int AS active,
        count(*) FILTER(WHERE NOT active)::int AS inactive,count(*) FILTER(WHERE NOT account_ready)::int AS nologin
        FROM users WHERE deleted_at IS NULL AND (name ILIKE $1 ESCAPE '\\' OR phone ILIKE $1 ESCAPE '\\')
        AND ($2='' OR employee_type=$2) AND ($3='' OR role=$3 OR ($3='admin' AND role='owner')) AND (NOT $4::boolean OR attendance_enabled)`,
        [likePattern(search),type,role,tracked]);
      return ok({rows:rows.slice(0,80),counts,more:rows.length>80});
    }
    if(id && !action && del){
      const target=await protectTarget(db,a,idCheck(id));requireThat(target.role!=="owner" && id!==a.id && (target.role==="employee"||a.role==="owner"),403,"forbidden");
      const contract=(await one(db,"SELECT contract_file_data FROM users WHERE id=$1",[id]))?.contract_file_data;
      await db.query("UPDATE users SET deleted_at=now(),active=false,contract_file_name=NULL,contract_file_type=NULL,contract_file_data=NULL WHERE id=$1",[id]);
      await db.query("UPDATE sessions SET revoked_at=now() WHERE user_id=$1 AND revoked_at IS NULL",[id]);
      await db.query("UPDATE devices SET unbound_at=now(),quick_hash=NULL WHERE user_id=$1 AND unbound_at IS NULL",[id]);
      scheduleAttachmentCleanup(db,contract);
      await audit(db,a.id,"user_deleted",id);return ok();
    }
    if(id && action==="devices" && patch){
      const target=await protectTarget(db,a,idCheck(id));requireThat(target.role==="employee",403,"forbidden");
      const {allow}=z.object({allow:z.boolean()}).parse(body);
      if(!allow){
        const keep=await one(db,"SELECT id FROM devices WHERE user_id=$1 AND unbound_at IS NULL ORDER BY last_seen DESC NULLS LAST,linked_at DESC,id LIMIT 1",[id]);
        if(keep){
          await db.query("UPDATE sessions SET revoked_at=now() WHERE user_id=$1 AND device_id<>$2 AND revoked_at IS NULL",[id,keep.id]);
          await db.query("UPDATE devices SET unbound_at=now(),quick_hash=NULL WHERE user_id=$1 AND id<>$2 AND unbound_at IS NULL",[id,keep.id]);
        }
      }
      await db.query("UPDATE users SET allow_multiple_devices=$2 WHERE id=$1",[id,allow]);
      await audit(db,a.id,"device_policy_changed",id,{allow});return ok();
    }
    if((post&&!id)||(patch&&id&&!action)) return ok(await savePerson(db,a,body,id?idCheck(id):undefined,req.headers.has("authorization")));
    if(id && action==="contract" && post){
      const target=await protectTarget(db,a,idCheck(id));
      requireThat(target.role==="employee",404,"not_found");
      const v=z.object({file_name:z.string().trim().min(1).max(180),file_type:z.enum(["application/pdf","application/msword","application/vnd.openxmlformats-officedocument.wordprocessingml.document"]),file_data:z.string().min(1).max(MAX_CONTRACT_DATA_CHARS)}).strict().parse(body);
      requireThat(v.file_data.startsWith(`data:${v.file_type};base64,`),422,"invalid_fields");
      // The file itself lives in Cloudinary like every other
      // attachment; the column keeps only the cloud: reference
      // (legacy rows still hold a data: URL and keep working).
      const stored=prepared.contract!==undefined?prepared.contract:await storeAttachment(v.file_data,v.file_type,"employees/contracts",a.id);
      const previous=(await one(db,"SELECT contract_file_data FROM users WHERE id=$1",[id]))?.contract_file_data;
      await db.query("UPDATE users SET contract_file_name=$2,contract_file_type=$3,contract_file_data=$4 WHERE id=$1",[id,v.file_name,v.file_type,stored]);
      if(previous&&previous!==stored)scheduleAttachmentCleanup(db,previous);
      await audit(db,a.id,"employee_contract_uploaded",id,{file_name:v.file_name});return ok({file_name:v.file_name});
    }
    if(id && action==="contract" && get){
      await protectTarget(db,a,idCheck(id));
      const file=await one(db,"SELECT contract_file_name file_name,contract_file_type file_type,contract_file_data stored FROM users WHERE id=$1 AND deleted_at IS NULL",[id]);
      requireThat(file?.stored,404,"not_found");
      const {bytes,mime:detected}=await attachmentBytes(file.stored,file.file_type);
      return ok({file_name:file.file_name,file_type:detected,file_data:`data:${detected};base64,${bytes.toString("base64")}`});
    }
    if(id && !action && get){const u=await one(db,"SELECT "+employeeFields+",allow_multiple_devices,(SELECT scopes FROM admin_permissions WHERE user_id=users.id) AS admin_permissions FROM users WHERE id=$1 AND deleted_at IS NULL",[idCheck(id)]);requireThat(u,404,"not_found");return ok(u);}
    if(action==="devices" && get)return ok(await devices(db,a,idCheck(id)));
    if(["revoke","unbind"].includes(action) && post) {
      await protectTarget(db,a,idCheck(id));
      await db.query("UPDATE sessions SET revoked_at=now() WHERE user_id=$1 AND revoked_at IS NULL",[id]);
      await db.query("UPDATE devices SET quick_hash=NULL,quick_password_version=NULL WHERE user_id=$1",[id]);
      if(action==="unbind")await db.query("UPDATE devices SET unbound_at=now() WHERE user_id=$1 AND unbound_at IS NULL",[id]);
      await audit(db,a.id,"device_"+action,id);return ok();
    }
  }
  if(route==="attendance/week"&&get){
    const p=await currentPolicy(db),day=riyadhDay();
    return ok((await db.query(`SELECT d::date::text AS day,w.shift_start,w.shift_end,w.rest,w.leave_type,w.holiday
      FROM generate_series($1::date-((extract(dow from $1::date)::int+7-$2::int)%7),$1::date+6-((extract(dow from $1::date)::int+7-$2::int)%7),interval '1 day') d
      CROSS JOIN LATERAL work_plan($3,d::date,null,$4) w ORDER BY d`,[day,p.week_start,a.id,p.id])).rows);
  }
  if(route==="attendance/today" && get) {
    return ok(await today(db,a));
  }
  if(route==="attendance/events" && post) {
    requireThat(!body?.user_id || body.user_id===a.id,403,"forbidden");
    requireThat(!body?.device_id || body.device_id===a.device,403,"device_blocked");
    return ok(await submitEvent(db,a,eventInput.parse(body)));
  }
  if(route==="attendance/history" && get) {
    return ok(await history(db,a,url));
  }
  if(section==="events" && id && !action && get) {
    const event=await one(db,`SELECT e.id,e.user_id,u.name,e.kind,e.status,e.reason,e.client_at,e.received_at,e.offline,e.accuracy,p.name project,e.distance,e.review_note
      FROM events e JOIN users u ON u.id=e.user_id LEFT JOIN projects p ON p.id=e.project_id
      WHERE e.id=$1 AND (e.user_id=$2 OR $3)`,[idCheck(id),a.id,hasScope(a,"reviews")]);
    requireThat(event,404,"not_found");return ok(event);
  }
  if(route==="events" && get) {
    const all=url.searchParams.get("review")==="1";if(all)requireScope(a,"reviews");
    return ok((await db.query(`SELECT e.id,u.name,e.kind,e.status,e.reason,e.client_at,e.received_at,e.offline,e.accuracy,p.name project,e.distance,
      e.review_note FROM events e JOIN users u ON u.id=e.user_id LEFT JOIN projects p ON p.id=e.project_id
      WHERE ${all?"e.status='review'":"u.id=$1"} ORDER BY e.received_at DESC LIMIT 80 OFFSET ${all?"$1":"$2"}`,all?[listing(url)]:[a.id,listing(url)])).rows);
  }
  if(route==="corrections" && post) {
    const c=correctionInput.parse(body);
    // Corrections repair the past: no future work day, no future
    // punch times (5-minute clock skew), and a check-out at most
    // 24 hours after check-in instead of spanning days.
    requireThat(c.work_day<=riyadhDay(),422,"invalid_time");
    for(const t of [c.requested_in,c.requested_out])
      if(t)requireThat(+new Date(t)<=Date.now()+5*60000,422,"invalid_time");
    if(c.requested_in&&c.requested_out)
      requireThat(+new Date(c.requested_out)-+new Date(c.requested_in)<=24*3600000,422,"invalid_time");
    await assertOpen(db,c.work_day); const target=body.user_id?idCheck(body.user_id):a.id;if(target!==a.id)requireScope(a,"reviews");
    const row=await one(db,"INSERT INTO corrections(user_id,work_day,requested_in,requested_out,reason) VALUES($1,$2,$3,$4,$5) RETURNING id,status",[target,c.work_day,c.requested_in??null,c.requested_out??null,c.reason]);
    try{await sendAdminNotification(db,{destination:"corrections",title:"طلب تصحيح جديد",body:`يوجد طلب تصحيح حضور ليوم ${c.work_day} بانتظار المراجعة.`});}
    catch(error){console.error("[correction-notification]",error instanceof Error?error.message:"send_failed");}
    await audit(db,a.id,"correction_requested",row.id);return ok(row);
  }
  if(route==="corrections" && get && url.searchParams.get("view")==="page"){
    requireScope(a,"reviews");return ok(await correctionsPage(db,url));
  }
  if(route==="corrections" && get) {
    const all=hasScope(a,"reviews")&&url.searchParams.get("all")==="1";
    return ok((await db.query(`SELECT c.id,c.user_id,u.name,c.work_day::text,c.requested_in,c.requested_out,c.reason,c.status,c.response FROM corrections c
      JOIN users u ON u.id=c.user_id ${all?"":"WHERE u.id=$1"} ORDER BY c.created_at DESC LIMIT 80 OFFSET ${all?"$1":"$2"}`,all?[listing(url)]:[a.id,listing(url)])).rows);
  }
  if(section==="corrections" && id && !action && get){
    const row=await one(db,`SELECT c.id,c.user_id,u.name,c.work_day::text,c.requested_in,c.requested_out,c.reason,c.status,c.response,c.created_at
      FROM corrections c JOIN users u ON u.id=c.user_id WHERE c.id=$1 AND (c.user_id=$2 OR $3)`,[idCheck(id),a.id,hasScope(a,"reviews")]);
    requireThat(row,404,"not_found");return ok(row);
  }
  if(section==="corrections" && action==="review" && post){
    const r=review.parse(body);
    const recipient=await reviewCorrection(db,a,idCheck(id),r.approve,r.reason);
    try{await sendUserNotification(db,recipient,{destination:"corrections",title:r.approve?"تمت الموافقة على طلب التصحيح":"تم رفض طلب التصحيح",body:r.reason});}
    catch(error){console.error("[correction-notification]",error instanceof Error?error.message:"send_failed");}
    return ok();
  }
  if(route==="planning"&&get&&url.searchParams.get("view")==="filters"){
    requireScope(a,"planning");
    return ok({
      sites:(await db.query("SELECT p.id,p.name FROM projects p WHERE EXISTS(SELECT 1 FROM site_rules WHERE project_id=p.id) ORDER BY p.name LIMIT 500")).rows,
      employees:(await db.query("SELECT id,name,department,job_title,nationality FROM users WHERE role='employee' AND deleted_at IS NULL ORDER BY name LIMIT 2000")).rows
    });
  }
  if(route==="planning"&&(get||post))return ok(await planning(db,a,get?undefined:body));
  if(route==="payroll"&&(get||post))return ok(await payroll(db,a,Object.fromEntries(url.searchParams),get?undefined:body));
  if(route==="saved-reports"&&(get||post))return ok(await savedReports(db,a,get?undefined:body));
  if(route==="policy") {
    requireScope(a,"policy");if(get)return ok(await currentPolicy(db));
    if(patch){await db.query("LOCK TABLE policies IN EXCLUSIVE MODE");
      const previous=await currentPolicy(db),p=policy.parse({...previous,...body,reason:body.reason}),keys=Object.keys(p),row=await one(db,"INSERT INTO policies("+keys.join(",")+",actor) VALUES("+keys.map((_,i)=>"$"+(i+1)).join(",")+",$"+(keys.length+1)+") RETURNING *",[...Object.values(p),a.id]);
      await audit(db,a.id,"policy_changed",String(row.id),{previous,current:row});return ok(row);}
  }
  if(route==="policy/history" && get){requireScope(a,"policy");return ok((await db.query("SELECT * FROM policies ORDER BY id DESC LIMIT 80 OFFSET $1",[listing(url)])).rows);}
  if(route==="exceptions") {
    requireScope(a,"policy");
    if(get)return ok((await db.query("SELECT x.*,u.name FROM exceptions x JOIN users u ON u.id=x.user_id ORDER BY work_day DESC LIMIT 80 OFFSET $1",[listing(url)])).rows);
    if(post){const x=exceptionInput.parse(body);await assertOpen(db,x.work_day);
      await db.query("INSERT INTO exceptions(user_id,work_day,kind,reason,actor) VALUES($1,$2,$3,$4,$5) ON CONFLICT(user_id,work_day) DO UPDATE SET kind=excluded.kind,reason=excluded.reason,actor=excluded.actor",[x.user_id,x.work_day,x.kind,x.reason,a.id]);await audit(db,a.id,"exception_set",x.user_id,x);return ok();}
  }
  if(section==="adjustments") {
    const p=await currentPolicy(db);
    if(!id && get)return ok((await db.query(`SELECT j.*,u.name FROM adjustments j JOIN users u ON u.id=j.user_id WHERE NOT j.superseded AND
      ($1::boolean OR j.user_id=$2) ORDER BY j.created_at DESC LIMIT 80 OFFSET $3`,[hasScope(a,"reviews"),a.id,listing(url)])).rows);
    requireScope(a,"reviews");
    if(!id && post){const j=adjustmentInput.parse(body);requireThat(j.kind==="overtime"?p.overtime!=="record":p.late_enabled && (j.kind==="warning"?p.warnings:p.deductions),409,"policy_disabled");
      const rec=await one(db,"SELECT user_id,work_day::text FROM attendance WHERE id=$1",[j.record_id]);requireThat(rec,404,"not_found");
      await assertOpen(db,rec.work_day);
      if(j.kind==="overtime"){
        const available=await one(db,"SELECT overtime_minutes FROM attendance WHERE id=$1 FOR UPDATE",[j.record_id]);
        const booked=await one(db,"SELECT coalesce(sum(amount),0) minutes FROM adjustments WHERE record_id=$1 AND kind='overtime' AND status<>'rejected' AND NOT superseded",[j.record_id]);
        requireThat(Number.isInteger(j.amount)&&j.amount>0&&Number(booked.minutes)+j.amount<=available.overtime_minutes,422,"invalid_fields");
      }
      const saved=await one(db,"INSERT INTO adjustments(user_id,record_id,kind,amount,reason,status,actor) VALUES($1,$2,$3,$4,$5,'review',$6) RETURNING id",[rec.user_id,j.record_id,j.kind,j.amount,j.reason,a.id]);
      await audit(db,a.id,"adjustment_requested",saved.id,j);return ok(saved);}
    if(action==="review"&&post){const r=review.parse(body);const j=await one(db,"SELECT j.kind,j.status,j.actor,r.work_day::text,pol.late_enabled,pol.overtime,pol.warnings,pol.deductions FROM adjustments j JOIN attendance r ON r.id=j.record_id JOIN policies pol ON pol.id=r.policy_id WHERE j.id=$1 AND NOT j.superseded FOR UPDATE OF j",[idCheck(id)]);
      requireThat(j?.status==="review",409,"already_reviewed");assertNotSelfReview(a,j.actor);requireThat(!r.approve || (j.kind==="overtime"?j.overtime!=="record":j.late_enabled && (j.kind==="warning"?j.warnings:j.deductions)),409,"policy_disabled");
      await assertOpen(db,j.work_day);await db.query("UPDATE adjustments SET status=$2,reviewer=$3 WHERE id=$1",[id,r.approve?"approved":"rejected",a.id]);await audit(db,a.id,"adjustment_reviewed",id,r);return ok();}
  }
  if(route==="audit" && get){requireScope(a,"audit");return ok((await db.query("SELECT a.id,a.action,a.subject,a.detail,a.created_at,u.name FROM audit a LEFT JOIN users u ON u.id=a.actor WHERE ($1='' OR a.subject=$1 OR a.actor::text=$1) ORDER BY a.id DESC LIMIT 80 OFFSET $2",[url.searchParams.get("employee")??"",listing(url)])).rows);}
  if(route==="reports" && get) {
    const f=reportFilter(url.searchParams),doc=await reporting(db,a,f);
    if(f.format==="json")return ok(doc);
    const {renderReportFile}=await import("./report-files");const bytes=await renderReportFile(doc,f.format);
    await audit(db,a.id,"report_export",f.type,{format:f.format,from:f.from,to:f.to});
    return new Response(new Uint8Array(bytes),{headers:{"Cache-Control":"no-store","Content-Type":f.format==="pdf"?"application/pdf":"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
      "Content-Disposition":'attachment; filename="Beyond-Attendance-'+f.type+"-"+f.from+"."+f.format+'"'}});
  }
  throw new Problem(404,"not_found");
}

export async function dispatch(req:Request,parts:string[]) {
  try {
    requireThat(parts.length<=4,404,"not_found");
    const read=req.method==="GET";
    let body:unknown={};
    if(!read) {
      const origin=req.headers.get("origin");
      if(origin) {
        const configured=new URL(process.env.PUBLIC_ORIGIN??req.url).origin;
        // Local/LAN previews may be opened through a machine IP while PUBLIC_ORIGIN
        // remains loopback. Production still accepts only its configured origin.
        const requestOrigin=new URL(req.url).origin;
        const host=req.headers.get("x-forwarded-host") ?? req.headers.get("host");
        const protocol=req.headers.get("x-forwarded-proto") ?? new URL(req.url).protocol.replace(":","");
        const browserOrigin=host ? protocol+"://"+host : requestOrigin;
        requireThat(origin===configured || (!!process.env.LOCAL_DATABASE_DIR && origin===browserOrigin),403,"origin_denied");
      }
      const emptyQuickSetup=parts.join("/")==="me/quick-login" &&
        ["POST","DELETE"].includes(req.method) && !req.headers.has("content-type") && req.headers.has("authorization");
      if(emptyQuickSetup){
        requireThat((await req.text()).length===0,415,"json_required");
      }else{
        requireThat(req.headers.get("content-type")?.split(";")[0]==="application/json",415,"json_required");
        const raw=await req.text();requireThat(raw.length<=6_300_000,413,"invalid_fields");
        try {body=JSON.parse(raw);} catch {throw new Problem(400,"invalid_fields");}
      }
    }
    const path=parts.join("/");
    if(req.method==="POST" && path==="backup/run"){
      const {runBackup}=await import("./backup");
      return json(await runBackup(req));
    }
    // Public: the force-update gate must answer before login too, or a
    // logged-out old build could never be told to update.
    if(req.method==="GET" && path==="app/version"){
      return json(await appVersion(await store()));
    }
    // Migrations run before every other route (cached after the first
    // call in a process), so authenticate never queries a table a
    // pending migration has not created yet.
    await ensureNotificationSchema();
    if(req.method==="POST" && path==="beyond-bot"){
      const auth=await authenticate(await store(),req,false);
      admin(auth);
      const execute=async(method:string,operationPath:string,query:Record<string,string>,operationBody:Record<string,unknown>,idempotencyKey?:string)=>{
        const url=new URL(`/api/v1/${operationPath}`,req.url);
        for(const [key,value] of Object.entries(query))url.searchParams.set(key,value);
        const headers=new Headers(req.headers);
        headers.set("x-beyond-bot-internal",botInternalToken);
        const synthetic=new Request(url,{method,headers});
        if(method==="GET"){
          const pool=await store();
          return data(pool,await authenticate(pool,synthetic,false),synthetic,operationPath.split("/"),operationBody);
        }
        const prepared=await prepareUploads(operationPath.split("/"),operationBody,auth);
        return (await store()).transaction(async db=>{
          const actor=await authenticate(db,synthetic,method!=="GET");
          // Bot write idempotency, applied for real: the claim row and
          // the write commit in ONE transaction. A retry with the same
          // per-operation key returns the stored response and never
          // repeats the write (no duplicate employee/notification).
          if(idempotencyKey&&method!=="GET"){
            await db.query("SELECT pg_advisory_xact_lock(hashtext($1))",
              [actor.id+":"+idempotencyKey]);
            const prior=await one(db,
              "SELECT status,response FROM beyond_bot_op_idempotency WHERE actor=$1 AND key=$2",
              [actor.id,idempotencyKey]);
            if(prior)return json(prior.response,Number(prior.status)||200);
            const response=await data(db,actor,synthetic,operationPath.split("/"),operationBody,prepared);
            const text=await response.clone().text();
            let parsed:unknown=null;
            try{parsed=text?JSON.parse(text):null;}catch{parsed=null;}
            if(response.ok&&parsed&&typeof parsed==="object"){
              await db.query(
                "INSERT INTO beyond_bot_op_idempotency(actor,key,status,response) VALUES($1,$2,$3,$4::jsonb) ON CONFLICT (actor,key) DO NOTHING",
                [actor.id,idempotencyKey,response.status,JSON.stringify(parsed)]);
            }
            return new Response(text,{status:response.status,headers:response.headers});
          }
          return data(db,actor,synthetic,operationPath.split("/"),operationBody,prepared);
        });
      };
      return json(await beyondBot(auth,body,execute));
    }
    if(req.method==="POST" && path==="auth/quick"){
      const {credential}=z.object({credential:z.string().length(43)}).parse(body);
      return await (await store()).transaction(async db=>{
        const row=await one(db,"SELECT u.id,u.role,u.allow_multiple_devices,d.id AS device FROM users u JOIN devices d ON d.user_id=u.id WHERE u.active AND d.unbound_at IS NULL AND d.quick_hash=$1 AND d.key_hash=$2 AND md5(u.password_hash)=d.quick_password_version FOR UPDATE OF u,d",[digest(credential),digest(req.headers.get("x-installation")??"")]);
        requireThat(row,401,"invalid_login"); const token=secret();
        await db.query("UPDATE sessions SET revoked_at=now() WHERE user_id=$1 AND (device_id=$2 OR $3::boolean) AND revoked_at IS NULL",[row.id,row.device,row.role==="employee"&&!row.allow_multiple_devices]);
        await db.query("INSERT INTO sessions(user_id,device_id,token_hash,expires_at) VALUES($1,$2,$3,now()+($4||' days')::interval)",[row.id,row.device,digest(token),String(SESSION_TTL_DAYS)]);
        await audit(db,row.id,"login",row.device);
        const user=await one(db,"SELECT "+sessionFields+" FROM users WHERE id=$1",[row.id]);
        user.admin_permissions=row.role==="owner"?[...ADMIN_SCOPES]
          :row.role==="admin"?((await one(db,"SELECT scopes FROM admin_permissions WHERE user_id=$1",[row.id]))?.scopes??[])
            .filter((x:string)=>(ADMIN_SCOPES as readonly string[]).includes(x)):[];
        return json({token,installation:req.headers.get("x-installation"),user});
      });
    }
    if(req.method==="POST" && path.startsWith("auth/password-reset/")){
      // App only: web browsers/scanners cannot request recovery codes.
      if(!["ios","android"].includes(req.headers.get("x-app-platform")??""))throw new Problem(403,"app_only");
      if(path==="auth/password-reset/request")return json(await requestPasswordReset(req,resetRequestSchema.parse(body)));
      if(path==="auth/password-reset/verify")return json(await verifyPasswordReset(req,resetVerifySchema.parse(body)));
      if(path==="auth/password-reset/confirm")return json(await confirmPasswordReset(req,resetConfirmSchema.parse(body)));
      throw new Problem(404,"not_found");
    }
    if(req.method==="POST" && (path==="auth/login" || path==="auth/mobile")) {
      const mobile=path==="auth/mobile",l=await login(req,loginSchema.parse(body),mobile);
      const res=json(mobile?l:{user:l.user});if(!mobile){sessionCookie(res,req,"ba-session",l.token,sessionTtlSeconds);sessionCookie(res,req,"ba-device",l.installation,persistentSessionAge);}return res;
    }
    for(let attempt=0;;attempt++){
      try{
        const pool=await store();
        // Reads never open a transaction or take the user row lock:
        // a slow report or attachment download cannot starve the
        // pool or block the same user's writes. The announcement
        // route also runs on the pool; it opens its own short insert
        // transaction and delivers FCM after it commits.
        let response:Response;
        if(read){
          response=await data(pool,await authenticate(pool,req,false),req,parts,body);
        }else if(path==="notifications/send"){
          const actor=await authenticate(pool,req,false);
          await assertWriteRate(pool,actor.id,path);
          response=await data(pool,actor,req,parts,body);
        }else{
          await assertWriteRate(pool,(await authenticate(pool,req,false)).id,path);
          // Cloudinary upload first, transaction second.
          const prepared=hasUpload(parts,body)
            ? await prepareUploads(parts,body,await authenticate(pool,req,false)) : {};
          response=await pool.transaction(async db=>data(db,await authenticate(db,req,true),req,parts,body,prepared));
        }
        if(response.ok&&path!=="auth/logout"&&!req.headers.has("authorization")){
          const token=req.headers.get("cookie")?.split(";").map(value=>value.trim()).find(value=>value.startsWith("ba-session="))?.slice("ba-session=".length);
          const installation=req.headers.get("cookie")?.split(";").map(value=>value.trim()).find(value=>value.startsWith("ba-device="))?.slice("ba-device=".length);
          if(token)sessionCookie(response,req,"ba-session",token,sessionTtlSeconds);
          if(installation)sessionCookie(response,req,"ba-device",installation,persistentSessionAge);
        }
        return response;
      }
      catch(error){
        const code=(error as {code?:string}).code;
        if(path!=="me/quick-login"||attempt>=2||!["40P01","40001"].includes(code??""))throw error;
        await new Promise(resolve=>setTimeout(resolve,100*(attempt+1)));
      }
    }
  } catch(err) {
    if(err instanceof Problem)return json({error:err.code,...(err.code==="otp_sending_paused"?{message:OTP_SENDING_PAUSED_MESSAGE}:{})},err.status);
    if(err instanceof z.ZodError)return json({error:"invalid_fields",fields:err.issues.map(i=>i.path.join("."))},422);
    const code=(err as {code?:string}).code;
    if(code==="23505")return json({error:"duplicate"},409);
    if(code==="23503" || code==="23514")return json({error:"invalid_fields"},422);
    console.error("[attendance-api]",err instanceof Error?err.name:"Error",code??"unexpected");
    if(process.env.LOCAL_DATABASE_DIR)console.error((err as Error).message);
    return json({error:"service_unavailable"},503);
  }
}
