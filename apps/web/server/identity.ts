import { randomBytes, scrypt, timingSafeEqual } from "node:crypto";
import { promisify } from "node:util";
import { z } from "zod";
import { audit, digest, one, Problem, requireThat, store, type DB } from "./db";

const derive = promisify(scrypt);
const dummy = "0".repeat(32) + "." + "0".repeat(128);
export const safeFields = "id,employee_no,name,phone,employee_type,role,active,attendance_enabled,mobile_attendance,account_ready,change_required,locale,theme,created_at,last_login,email,personal_email,department,job_title,bank_account,nationality,national_id,residence_expiry,passport_number,passport_expiry,gender,birth_date,residency_status,marital_status,address_street,address_country,address_city,address_state,address_postal_code,contract_reference,contract_start,contract_end,contract_type,insurance_document_no,insurance_expiry";
export const employeeFields = safeFields + ",contract_file_name";
export const secret = () => randomBytes(32).toString("base64url");
export const passwordInput = z.string().min(10).max(128);
// Spaces anywhere in a phone number are ignored as if they were not typed
// (leading, trailing, between digits, non-breaking or zero-width), so they
// are stripped before the length cap instead of counting toward it. This is
// the single phone entry point for web login, mobile login, password reset
// and employee phone entry; names and other fields are untouched.
export const phoneInput = z.string().max(200)
  .transform(v => v.replace(/[\s\u200B-\u200D\uFEFF]/g,""))
  .pipe(z.string().max(34).transform(v => {
    let phone = v.replace(/[٠-٩]/g,c => String(c.charCodeAt(0)-1632)).replace(/[()-]/g,"").replace(/^00/,"+");
    // Canonicalize the common Saudi formats entered without an E.164 plus sign.
    if (/^9665\d{8}$/.test(phone)) phone = "+" + phone;
    if (/^5\d{8}$/.test(phone)) phone = "+966" + phone;
    if (/^05\d{8}$/.test(phone)) phone = "+966" + phone.slice(1);
    return phone;
  }).pipe(z.string().regex(/^\+[1-9]\d{7,14}$/)));
// Stored numbers may carry spaces, dashes, parentheses, Arabic digits, or a
// different international spelling (00966..., 966..., 05..., 5...). Match on
// digits only: normalize the stored value in SQL and compare against every
// digit spelling of the canonical number.
export const storedPhoneDigits = (column = "phone") =>
  `regexp_replace(translate(${column},'٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹','01234567890123456789'),'[^0-9]','','g')`;
export function phoneDigitVariants(phone: string): string[] {
  const digits = phone.replace(/\D/g, "");
  const variants = new Set([digits, "00" + digits]);
  if (digits.startsWith("9665") && digits.length === 12) {
    variants.add("0" + digits.slice(3));
    variants.add(digits.slice(3));
    variants.add("00966" + digits.slice(3));
  }
  return [...variants];
}
export function phonePassword(phone:string){
  const canonical=phoneInput.parse(phone);
  if(!canonical.startsWith("+9665"))throw new Problem(422,"default_password_requires_saudi_phone");
  return "0"+canonical.slice(4);
}
export async function hashPassword(pass: string) {
  const salt = randomBytes(16).toString("hex");
  return salt + "." + ((await derive(pass,salt,64)) as Buffer).toString("hex");
}
async function matches(pass: string, encoded: string) {
  const [salt,hash] = encoded.split(".");
  return timingSafeEqual((await derive(pass,salt,64)) as Buffer, Buffer.from(hash,"hex"));
}

export interface Auth { id:string; device:string; session:string; role:"employee"|"admin"|"owner"; change_required:boolean; locale:"ar"|"en" }
export const isAdmin = (a: Auth) => a.role !== "employee";
export function admin(a: Auth) { requireThat(isAdmin(a),403,"forbidden"); }
export async function protectTarget(db: DB, a: Auth, id: string) {
  admin(a);
  const u = await one(db,"SELECT id,role,account_ready,mobile_attendance FROM users WHERE id=$1 AND deleted_at IS NULL FOR UPDATE",[id]);
  requireThat(u,404,"not_found");
  requireThat(u.role !== "owner" || a.id === id,403,"owner_protected");
  return u;
}
const cookie = (r: Request, name: string) => r.headers.get("cookie")?.split(";").map(s=>s.trim()).find(s=>s.startsWith(name+"="))?.slice(name.length+1);
export const deviceKey = (r: Request, mobile: boolean) => mobile ? r.headers.get("x-installation") : cookie(r,"ba-device");
const ipOf = (r: Request) => process.env.TRUST_PROXY === "1" ? (r.headers.get("x-real-ip") ?? r.headers.get("x-forwarded-for")?.split(",")[0] ?? "").trim().slice(0,70) : "";
export async function authenticate(tx: DB, req: Request, write = false): Promise<Auth & {expires_at:Date}> {
  const mobile = req.headers.has("authorization");
  const token = mobile ? req.headers.get("authorization")?.match(/^Bearer ([\w-]{43})$/)?.[1] : cookie(req,"ba-session");
  const key = deviceKey(req,mobile);
  requireThat(token && key && key.length===43,401,"login_required");
  const row = await one(tx,`SELECT u.id,u.role,u.change_required,u.locale,d.id AS device,s.id AS session,s.expires_at,
    (d.last_seen IS NULL OR d.last_seen < now()-interval '5 minutes') AS touch_device
    FROM users u JOIN sessions s ON s.user_id=u.id JOIN devices d ON d.id=s.device_id
    WHERE s.token_hash=$1 AND d.key_hash=$2 AND d.unbound_at IS NULL AND s.revoked_at IS NULL
    AND u.active ${write ? "FOR UPDATE OF u,s,d" : ""}`,[digest(token),digest(key)]);
  requireThat(row,401,"login_required");
  const {touch_device, ...auth} = row;
  if (touch_device) await tx.query("UPDATE devices SET last_seen=now() WHERE id=$1 AND (last_seen IS NULL OR last_seen < now()-interval '5 minutes')",[row.device]);
  return auth as Auth & {expires_at:Date};
}
export const loginSchema = z.object({phone:phoneInput,password:z.string().min(1).max(128),label:z.string().trim().max(120).optional(),version:z.string().max(40).optional()});
export async function login(req: Request, input: z.infer<typeof loginSchema>, mobile: boolean) {
  const db = await store();
  const ip = ipOf(req);
  const rateKeys = ["phone:"+digest(input.phone), ...(ip ? ["ip:"+digest(ip)] : [])];
  for (const key of rateKeys) {
    const limit = await one(db,`INSERT INTO login_limits VALUES($1,1,now()) ON CONFLICT(key) DO UPDATE SET
      attempts=CASE WHEN login_limits.since<now()-interval '15 minutes' THEN 1 ELSE login_limits.attempts+1 END,
      since=CASE WHEN login_limits.since<now()-interval '15 minutes' THEN now() ELSE login_limits.since END RETURNING attempts`,[key]);
    requireThat(limit.attempts <= (key.startsWith("ip:") ? 120 : 12),429,"rate_limited");
  }
  // Match the stored number on digits only, so a stored spelling with
  // spaces (or 05.../00966...) still signs in with the canonical number.
  // Exact canonical rows sort first; if duplicate spellings exist, the
  // password decides which account it is.
  const candidates = (await db.query(
    `SELECT id,password_hash,active FROM users WHERE deleted_at IS NULL AND account_ready
     AND ${storedPhoneDigits()} = ANY($1) ORDER BY (phone=$2) DESC LIMIT 5`,
    [phoneDigitVariants(input.phone),input.phone])).rows;
  let user: Record<string, any> | undefined = candidates[0];
  for (const candidate of candidates) {
    const ok = await matches(input.password,candidate.password_hash ?? dummy);
    if (candidate.active && candidate.password_hash && ok) { user = candidate; break; }
    if (candidate === candidates[candidates.length-1]) user = undefined;
  }
  if (!candidates.length) await matches(input.password,dummy);
  if (!user) {
    await audit(db,null,"login_failed",candidates[0]?.id,{ip}); throw new Problem(401,"invalid_login");
  }
  const result = await db.transaction(async tx => {
    const u = await one(tx,"SELECT * FROM users WHERE id=$1 FOR UPDATE",[user.id]);
    requireThat(u.active && u.password_hash === user.password_hash,401,"invalid_login");
    let key = deviceKey(req,mobile);
    const multipleDevices = u.role === "admin" || u.role === "owner" || u.allow_multiple_devices;
    const existing = await one(tx,"SELECT id,key_hash FROM devices WHERE user_id=$1 AND unbound_at IS NULL"+
      (multipleDevices ? " AND key_hash=$2" : ""),multipleDevices ? [u.id,digest(key ?? "")] : [u.id]);
    if (!multipleDevices && existing && (!key || existing.key_hash !== digest(key))) {
      await audit(tx,u.id,"device_blocked",u.id,{ip}); return null;
    }
    if (!key || !/^[\w-]{43}$/.test(key)) key = secret();
    const d = existing ?? await one(tx,`INSERT INTO devices(user_id,key_hash,label,platform,version,last_seen,ip)
      VALUES($1,$2,$3,$4,$5,now(),$6) RETURNING id`,[u.id,digest(key),input.label || req.headers.get("user-agent")?.slice(0,120) || "Client",mobile?"mobile":"web",input.version ?? "",ip]);
    if (!existing) await audit(tx,u.id,"device_enrolled",d.id);
    const token = secret();
    await tx.query("UPDATE sessions SET revoked_at=now() WHERE user_id=$1 AND revoked_at IS NULL"+
      (multipleDevices ? " AND device_id=$2" : ""),multipleDevices ? [u.id,d.id] : [u.id]);
    await tx.query("INSERT INTO sessions(user_id,device_id,token_hash,expires_at) VALUES($1,$2,$3,now()+interval '100 years')",[u.id,d.id,digest(token)]);
    await tx.query("UPDATE devices SET last_seen=now(),ip=$2 WHERE id=$1",[d.id,ip]);
    await tx.query("UPDATE users SET last_login=now() WHERE id=$1",[u.id]);
    await tx.query("DELETE FROM login_limits WHERE key=$1",[rateKeys[0]]);
    await audit(tx,u.id,"login",d.id);
    return {token,installation:key,user:await one(tx,"SELECT "+safeFields+" FROM users WHERE id=$1",[u.id])};
  });
  requireThat(result,403,"device_blocked");
  return result;
}
export async function changePassword(db:DB, a:Auth, old:string, password:string) {
  const u=await one(db,"SELECT password_hash FROM users WHERE id=$1 FOR UPDATE",[a.id]);
  requireThat(await matches(old,u.password_hash),403,"invalid_login");
  const token=secret();
  await db.query("UPDATE users SET password_hash=$2,change_required=false WHERE id=$1",[a.id,await hashPassword(password)]);
  await db.query("UPDATE sessions SET revoked_at=now() WHERE user_id=$1 AND id<>$2 AND revoked_at IS NULL",[a.id,a.session]);
  await db.query("UPDATE sessions SET token_hash=$2 WHERE id=$1",[a.session,digest(token)]);
  await audit(db,a.id,"password_changed",a.id);
  return token;
}
