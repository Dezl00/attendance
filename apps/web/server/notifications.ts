import { createSign } from "node:crypto";
import { z } from "zod";
import { audit, migrate, one, Problem, type DB } from "./db";
import { contractDate, contractDayDifference, contractExpiryWindow } from "./contracts";
import { riyadhDay } from "../lib/schedule";

const fidPattern=/^[cdef][\w-]{21}$/;
export const pushIdentifier=z.union([z.string().regex(fidPattern),z.string().min(40).max(4096)]);
export const pushRegistration=z.discriminatedUnion("platform",[
  z.object({platform:z.literal("android"),token:pushIdentifier}),
  z.object({platform:z.literal("ios"),token:pushIdentifier}),
  z.object({platform:z.literal("web"),token:z.string().min(40).max(4096)}),
]);

type ServiceAccount={project_id:string;client_email:string;private_key:string;token_uri?:string};
type PushMessage={title:string;body:string;imageUrl?:string|null;destination?:"leaves"|"complaints"|"corrections"|"salaries"|"attendance"|"contracts"|"vehicles";recipient?:string;notificationId?:string};
type PushTarget={token:string;platform:"android"|"ios"|"web";recipient?:string;notificationId?:string};
let oauth:{value:string;expires:number}|undefined;
let schema:Promise<void>|undefined;
export function ensureNotificationSchema(){
  return schema??=migrate().catch(error=>{schema=undefined;throw error;});
}

function serviceAccount():ServiceAccount {
  const raw=process.env.FIREBASE_SERVICE_ACCOUNT_JSON;
  if(!raw)throw new Problem(503,"push_not_configured");
  let value:ServiceAccount;
  try{value=JSON.parse(raw) as ServiceAccount;}catch{throw new Problem(503,"push_not_configured");}
  if(!value.project_id||!value.client_email||!value.private_key)throw new Problem(503,"push_not_configured");
  return value;
}
const b64url=(value:string|Buffer)=>Buffer.from(value).toString("base64url");
async function accessToken(account:ServiceAccount) {
  if(oauth&&oauth.expires>Date.now()+60000)return oauth.value;
  const now=Math.floor(Date.now()/1000),header=b64url(JSON.stringify({alg:"RS256",typ:"JWT"}));
  const claim=b64url(JSON.stringify({iss:account.client_email,scope:"https://www.googleapis.com/auth/firebase.messaging",aud:account.token_uri??"https://oauth2.googleapis.com/token",iat:now,exp:now+3600}));
  const unsigned=header+"."+claim,signature=createSign("RSA-SHA256").update(unsigned).end().sign(account.private_key.replaceAll("\\n","\n")).toString("base64url");
  const response=await fetch(account.token_uri??"https://oauth2.googleapis.com/token",{method:"POST",headers:{"Content-Type":"application/x-www-form-urlencoded"},body:new URLSearchParams({grant_type:"urn:ietf:params:oauth:grant-type:jwt-bearer",assertion:unsigned+"."+signature}),signal:AbortSignal.timeout(15000)});
  if(!response.ok)throw new Error("Firebase OAuth request failed: "+response.status);
  const token=await response.json() as {access_token:string;expires_in:number};
  oauth={value:token.access_token,expires:Date.now()+token.expires_in*1000};return token.access_token;
}
async function send(target:PushTarget,message:PushMessage) {
  const account=serviceAccount(),bearer=await accessToken(account);
  const notification={title:message.title,body:message.body,...(message.imageUrl?{image:message.imageUrl}:{})};
  const response=await fetch(`https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`,{
    method:"POST",headers:{Authorization:"Bearer "+bearer,"Content-Type":"application/json"},
    body:JSON.stringify({message:{...(fidPattern.test(target.token)?{fid:target.token}:{token:target.token}),notification,data:{destination:message.destination??"notifications",...(message.recipient?{recipient:message.recipient}:{}),...(message.notificationId?{notification_id:message.notificationId}:{})},apns:{payload:{aps:{sound:"notification.wav"}}},android:{priority:"HIGH",notification:{channel_id:"attendance_alerts_v2",sound:"notification",...(message.imageUrl?{image:message.imageUrl}:{})}},webpush:{headers:{Urgency:"high"},notification:{icon:"/pwa-192.png",...(message.imageUrl?{image:message.imageUrl}:{})},fcm_options:{link:new URL(message.destination==="vehicles"?"/vehicles":"/",process.env.PUBLIC_ORIGIN??"https://be-gro.vercel.app").href}}}}),
    signal:AbortSignal.timeout(15000),
  });
  if(response.ok)return true;
  const detail=await response.text();
  if(/UNREGISTERED|registration-token-not-registered|InvalidRegistration/i.test(detail))return false;
  throw new Error("Firebase send failed: "+response.status);
}
async function sendToTargets(db:DB,targets:PushTarget[],message:PushMessage) {
  const people=new Set<string>();
  let sent=0,removed=0,failed=0;
  for(let i=0;i<targets.length;i+=10){
    const results=await Promise.allSettled(targets.slice(i,i+10).map(target=>send(target,{...message,recipient:target.recipient??message.recipient,notificationId:target.notificationId??message.notificationId})));
    for(let j=0;j<results.length;j++){
      const result=results[j];
      if(result.status==="fulfilled"&&result.value){sent++;const id=targets[i+j].recipient;if(id)people.add(id);}
      else if(result.status==="fulfilled"){removed++;await db.query("DELETE FROM push_tokens WHERE token=$1",[targets[i+j].token]);}
      else {failed++;console.error("[push-send]",result.reason instanceof Error?result.reason.message:"send_failed");}
    }
  }
  return {sent,removed,failed,people:people.size};
}
export async function sendUserNotification(db:DB,userId:string,input:PushMessage) {
  const row=(await db.query("INSERT INTO notifications(title,body,image_url,created_by,recipient_id,destination) VALUES($1,$2,$3,NULL,$4,$5) RETURNING id",[input.title,input.body,input.imageUrl||null,userId,input.destination??null])).rows[0];
  const targets=(await db.query("SELECT token,platform FROM push_tokens WHERE user_id=$1",[userId])).rows.map(r=>({token:String(r.token),platform:r.platform as PushTarget["platform"]}));
  if(targets.length)await sendToTargets(db,targets,{...input,recipient:userId,notificationId:String(row.id)});
  return row.id;
}
export async function sendAdminNotification(db:DB,input:PushMessage) {
  const admins=(await db.query("SELECT id FROM users WHERE active AND role IN ('admin','owner')")).rows;
  for(const admin of admins)await sendUserNotification(db,String(admin.id),input);
}
export async function sendContractExpiryAlerts(db:DB,now=new Date()) {
  const today=riyadhDay(now);
  const employees=(await db.query<{id:string;name:string;contract_start:string|null;contract_end:string|null}>(
    "SELECT id,name,contract_start,contract_end FROM users WHERE role='employee' AND deleted_at IS NULL AND contract_end IS NOT NULL"
  )).rows;
  const due=employees.flatMap(employee=>{
    const start=contractDate(employee.contract_start),end=contractDate(employee.contract_end);
    if(!end||(start&&start>today))return [];
    const days=contractDayDifference(end,today);
    return days>=0&&days<=contractExpiryWindow?[{...employee,end,days}]:[];
  });
  if(!due.length)return {eligible:0,notifications:0,failed:0};
  const admins=(await db.query<{id:string;locale:string}>("SELECT id,locale FROM users WHERE active AND role IN ('admin','owner') ORDER BY id")).rows;
  let notifications=0,failed=0;
  for(const employee of due)for(const recipient of admins){
    const claim=await db.query("INSERT INTO contract_expiry_alerts(user_id,contract_end,admin_id) VALUES($1,$2::date,$3) ON CONFLICT(user_id,contract_end,admin_id) DO UPDATE SET claimed_at=now() WHERE contract_expiry_alerts.sent_at IS NULL AND contract_expiry_alerts.claimed_at<now()-interval '5 minutes' RETURNING admin_id",[employee.id,employee.end,recipient.id]);
    if(!claim.rows.length)continue;
    try{
      const arabic=recipient.locale!=="en";
      await sendUserNotification(db,String(recipient.id),{
        destination:"contracts",
        title:arabic?"اقتراب انتهاء عقد":"Contract expiring soon",
        body:arabic?`عقد ${employee.name} ينتهي خلال ${employee.days} يومًا (${employee.end}).`:`${employee.name}'s contract ends in ${employee.days} days (${employee.end}).`,
      });
      await db.query("UPDATE contract_expiry_alerts SET sent_at=now() WHERE user_id=$1 AND contract_end=$2::date AND admin_id=$3",[employee.id,employee.end,recipient.id]);
      notifications++;
    }catch(error){
      failed++;
      console.error("[contract-expiry-notification]",error instanceof Error?error.message:"send_failed");
    }
  }
  return {eligible:due.length,notifications,failed};
}
export async function registerPushToken(db:DB,userId:string,token:string,platform:"android"|"ios"|"web") {
  await db.query(`INSERT INTO push_tokens(user_id,token,platform) VALUES($1,$2,$3)
    ON CONFLICT(token) DO UPDATE SET user_id=excluded.user_id,platform=excluded.platform,updated_at=now()`,[userId,token,platform]);
}
export async function removePushToken(db:DB,userId:string,token:string) {
  await db.query("DELETE FROM push_tokens WHERE user_id=$1 AND token=$2",[userId,token]);
}
export async function sendAnnouncement(db:DB,actor:string,input:PushMessage,recipientIds?:string[],audience:"all"|"selected"=recipientIds?"selected":"all") {
  serviceAccount();
  const recipients=(await db.query("SELECT id FROM users WHERE active AND ($1::uuid[] IS NULL OR id=ANY($1::uuid[]))",[recipientIds??null])).rows;
  if(!recipients.length)throw new Problem(422,"no_recipients");
  const targets=(await db.query("SELECT pt.user_id,pt.token,pt.platform FROM push_tokens pt JOIN users u ON u.id=pt.user_id WHERE u.active AND ($1::uuid[] IS NULL OR u.id=ANY($1::uuid[])) ORDER BY pt.user_id",[recipientIds??null])).rows.map(r=>({token:String(r.token),platform:r.platform as PushTarget["platform"],recipient:String(r.user_id)}));
  const campaign=await one(db,`INSERT INTO notification_announcements(created_by,title,body,image_url,audience,recipient_count,device_count)
    VALUES($1,$2,$3,$4,$5,$6,$7) RETURNING id`,[actor,input.title,input.body,input.imageUrl||null,audience,recipients.length,targets.length]);
  const entries=new Map<string,string>();
  for(const recipient of recipients){const inserted=(await db.query("INSERT INTO notifications(title,body,image_url,created_by,recipient_id,campaign_id) VALUES($1,$2,$3,$4,$5,$6) RETURNING id",[input.title,input.body,input.imageUrl||null,actor,recipient.id,campaign.id])).rows[0];entries.set(String(recipient.id),String(inserted.id));}
  const campaignTargets=targets.map(target=>({...target,notificationId:entries.get(String(target.recipient))}));
  const result=await sendToTargets(db,campaignTargets,input);
  await db.query("UPDATE notification_announcements SET sent_devices=$2,failed_devices=$3,removed_devices=$4,accepted_people=$5 WHERE id=$1",[campaign.id,result.sent,result.failed,result.removed,result.people]);
  await audit(db,actor,"notification_sent",campaign.id,{...result,recipient_count:recipients.length,device_count:targets.length,audience});
  return {id:campaign.id,recipients:result.sent,failed:result.failed,removed:result.removed,recipientCount:recipients.length,deviceCount:targets.length};
}
export async function sendAttendanceReminders(db:DB,kind:"in"|"out",now=new Date()) {
  const riyadh=new Date(now.getTime()+3*60*60*1000),day=riyadh.toISOString().slice(0,10);
  const minute=riyadh.getUTCHours()*60+riyadh.getUTCMinutes();
  const schedules=(await db.query<{id:string;start_time:string;end_time:string;active:boolean}>("SELECT id,start_time::text,end_time::text,active FROM projects")).rows;
  const minuteOf=(value:string)=>{const [hour,part]=value.slice(0,5).split(":").map(Number);return hour*60+part;};
  const due=schedules.filter(project=>kind==="in"
    ? project.active&&minute>=minuteOf(project.start_time)+10&&minute<=minuteOf(project.start_time)+70
    : minute>=minuteOf(project.end_time)-10&&minute<=minuteOf(project.end_time));
  if(!due.length)return {sent:0,skipped:"outside_window"};
  serviceAccount();
  const query=kind==="in"?`SELECT u.id,pt.token,pt.platform FROM users u JOIN push_tokens pt ON pt.user_id=u.id
    LEFT JOIN attendance previous ON u.id=previous.user_id AND previous.work_day=$1::date-1
    LEFT JOIN project_assignments pa ON pa.user_id=u.id AND $1::date BETWEEN pa.starts AND coalesce(pa.ends,'infinity'::date)
    WHERE coalesce(pa.project_id,previous.in_project)=ANY($2::uuid[]) AND u.active AND u.attendance_enabled
    AND (u.hired_on IS NULL OR u.hired_on<=$1) AND (u.left_on IS NULL OR u.left_on>=$1)
    AND NOT EXISTS(SELECT 1 FROM attendance a WHERE a.user_id=u.id AND a.work_day=$1)
    AND EXISTS(SELECT FROM work_plan(u.id,$1,coalesce(pa.project_id,previous.in_project),(SELECT max(id) FROM policies)) WHERE NOT rest AND leave_type IS NULL)
    ORDER BY u.id`: `SELECT u.id,pt.token,pt.platform FROM attendance a JOIN users u ON u.id=a.user_id JOIN push_tokens pt ON pt.user_id=u.id
    WHERE a.work_day=$1 AND a.out_at IS NULL AND a.in_project=ANY($2::uuid[]) AND u.active
    AND EXISTS(SELECT FROM work_plan(u.id,$1,a.in_project,(SELECT max(id) FROM policies)) WHERE NOT rest AND leave_type IS NULL)
    ORDER BY u.id`;
  const users=(await db.query(query,[day,due.map(project=>project.id)])).rows;
  let sent=0,failed=0,removed=0;
  for(const row of users){
    const values=[row.id,day,kind,row.token];
    const claim=await db.query(`INSERT INTO attendance_reminder_deliveries(user_id,work_day,kind,token) VALUES($1,$2,$3,$4)
      ON CONFLICT(user_id,work_day,kind,token) DO UPDATE SET claimed_at=now()
      WHERE attendance_reminder_deliveries.sent_at IS NULL
      AND attendance_reminder_deliveries.claimed_at<now()-interval '5 minutes'
      RETURNING user_id`,values);
    if(!claim.rows.length)continue;
    try{
      const title=kind==="in"?"تذكير بتسجيل الحضور":"تذكير بتسجيل الانصراف";
      const body=kind==="in"?"لم يُسجّل حضورك بعد. افتح Beyond Attendance وسجّل حضورك.":"لم يُسجّل انصرافك بعد. افتح Beyond Attendance وسجّل انصرافك.";
      const entry=await db.query("INSERT INTO notifications(title,body,created_by,recipient_id,destination) VALUES($1,$2,NULL,$3,'attendance') RETURNING id",[title,body,row.id]);
      const delivered=await send({token:String(row.token),platform:row.platform},{title,body,destination:"attendance",recipient:String(row.id),notificationId:String(entry.rows[0].id)});
      if(delivered){
        await db.query("UPDATE attendance_reminder_deliveries SET sent_at=now() WHERE user_id=$1 AND work_day=$2 AND kind=$3 AND token=$4",values);
        sent++;
      }else{
        await db.query("DELETE FROM push_tokens WHERE token=$1",[row.token]);removed++;
        await db.query("DELETE FROM attendance_reminder_deliveries WHERE user_id=$1 AND work_day=$2 AND kind=$3 AND token=$4",values);
      }
    }catch(error){
      await db.query("DELETE FROM attendance_reminder_deliveries WHERE user_id=$1 AND work_day=$2 AND kind=$3 AND token=$4",values);
      failed++;console.error("[push-reminder]",error instanceof Error?error.message:"send_failed");
    }
  }
  return {sent,failed,removed,eligible:users.length};
}
