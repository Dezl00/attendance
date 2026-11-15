import { createSign } from "node:crypto";
import { audit, migrate, type DB } from "./db";

type ServiceAccount={project_id:string;client_email:string;private_key:string;token_uri?:string};
type PushMessage={title:string;body:string;imageUrl?:string|null};
let oauth:{value:string;expires:number}|undefined;
let schema:Promise<void>|undefined;
export function ensureNotificationSchema(){
  return schema??=migrate().catch(error=>{schema=undefined;throw error;});
}

function serviceAccount():ServiceAccount {
  const raw=process.env.FIREBASE_SERVICE_ACCOUNT_JSON;
  if(!raw)throw new Error("FIREBASE_SERVICE_ACCOUNT_JSON is not configured");
  const value=JSON.parse(raw) as ServiceAccount;
  if(!value.project_id||!value.client_email||!value.private_key)throw new Error("Firebase service account is incomplete");
  return value;
}
const b64url=(value:string|Buffer)=>Buffer.from(value).toString("base64url");
async function accessToken(account:ServiceAccount) {
  if(oauth&&oauth.expires>Date.now()+60000)return oauth.value;
  const now=Math.floor(Date.now()/1000),header=b64url(JSON.stringify({alg:"RS256",typ:"JWT"}));
  const claim=b64url(JSON.stringify({iss:account.client_email,scope:"https://www.googleapis.com/auth/firebase.messaging",aud:account.token_uri??"https://oauth2.googleapis.com/token",iat:now,exp:now+3600}));
  const unsigned=header+"."+claim,signature=createSign("RSA-SHA256").update(unsigned).end().sign(account.private_key.replaceAll("\\n","\n")).toString("base64url");
  const response=await fetch(account.token_uri??"https://oauth2.googleapis.com/token",{method:"POST",headers:{"Content-Type":"application/x-www-form-urlencoded"},body:new URLSearchParams({grant_type:"urn:ietf:params:oauth:grant-type:jwt-bearer",assertion:unsigned+"."+signature})});
  if(!response.ok)throw new Error("Firebase OAuth request failed: "+response.status);
  const token=await response.json() as {access_token:string;expires_in:number};
  oauth={value:token.access_token,expires:Date.now()+token.expires_in*1000};return token.access_token;
}
async function send(token:string,message:PushMessage) {
  const account=serviceAccount(),bearer=await accessToken(account);
  const notification={title:message.title,body:message.body,...(message.imageUrl?{image:message.imageUrl}:{})};
  const response=await fetch(`https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`,{
    method:"POST",headers:{Authorization:"Bearer "+bearer,"Content-Type":"application/json"},
    body:JSON.stringify({message:{token,notification,android:{priority:"HIGH",notification:{channelId:"attendance_alerts",...(message.imageUrl?{imageUrl:message.imageUrl}:{})}},webpush:{headers:{Urgency:"high"},notification:{icon:"/pwa-192.png",...(message.imageUrl?{image:message.imageUrl}:{})},fcmOptions:{link:process.env.PUBLIC_ORIGIN??"https://be-gro.vercel.app"}}}}),
  });
  if(response.ok)return true;
  const detail=await response.text();
  if(/UNREGISTERED|registration-token-not-registered|InvalidRegistration/i.test(detail))return false;
  throw new Error("Firebase send failed: "+response.status);
}
async function sendToTokens(db:DB,tokens:string[],message:PushMessage) {
  let sent=0,removed=0,sendError:unknown;
  for(let i=0;i<tokens.length;i+=10){
    const results=await Promise.allSettled(tokens.slice(i,i+10).map(token=>send(token,message)));
    for(let j=0;j<results.length;j++){
      const result=results[j];
      if(result.status==="fulfilled"&&result.value)sent++;
      else if(result.status==="fulfilled"){removed++;await db.query("DELETE FROM push_tokens WHERE token=$1",[tokens[i+j]]);}
      else sendError??=result.reason;
    }
  }
  if(sendError)throw sendError;
  return {sent,removed};
}
export async function registerPushToken(db:DB,userId:string,token:string,platform:"android"|"web") {
  await db.query(`INSERT INTO push_tokens(user_id,token,platform) VALUES($1,$2,$3)
    ON CONFLICT(token) DO UPDATE SET user_id=excluded.user_id,platform=excluded.platform,updated_at=now()`,[userId,token,platform]);
}
export async function removePushToken(db:DB,userId:string,token:string) {
  await db.query("DELETE FROM push_tokens WHERE user_id=$1 AND token=$2",[userId,token]);
}
export async function sendAnnouncement(db:DB,actor:string,input:PushMessage) {
  const row=(await db.query("INSERT INTO notifications(title,body,image_url,created_by) VALUES($1,$2,$3,$4) RETURNING id",[input.title,input.body,input.imageUrl||null,actor])).rows[0];
  const tokens=(await db.query("SELECT token FROM push_tokens WHERE user_id IN (SELECT id FROM users WHERE active) ORDER BY user_id")).rows.map(r=>String(r.token));
  const result=await sendToTokens(db,tokens,input);
  await audit(db,actor,"notification_sent",row.id,{sent:result.sent,removed:result.removed});
  return {id:row.id,recipients:result.sent};
}
export async function sendAttendanceReminders(db:DB,kind:"in"|"out") {
  const now=new Date(),riyadh=new Date(now.getTime()+3*60*60*1000),day=riyadh.toISOString().slice(0,10);
  const minute=riyadh.getUTCHours()*60+riyadh.getUTCMinutes(),target=kind==="in"?6*60+10:15*60+5;
  // The free scheduled runner triggers twice daily. Allow a short recovery window for delayed invocations.
  if(minute<target||minute>target+60)return {sent:0,skipped:"outside_window"};
  const query=kind==="in"?`SELECT u.id,pt.token FROM users u JOIN push_tokens pt ON pt.user_id=u.id
    WHERE u.active AND NOT EXISTS(SELECT 1 FROM attendance a WHERE a.user_id=u.id AND a.work_day=$1)
    AND NOT EXISTS(SELECT 1 FROM exceptions e WHERE e.user_id=u.id AND e.work_day=$1 AND e.kind='leave')
    AND (EXTRACT(DOW FROM $1::date)<>5 OR EXISTS(SELECT 1 FROM exceptions e WHERE e.user_id=u.id AND e.work_day=$1 AND e.kind='friday_work'))
    ORDER BY u.id`: `SELECT u.id,pt.token FROM users u JOIN push_tokens pt ON pt.user_id=u.id
    WHERE u.active AND NOT EXISTS(SELECT 1 FROM attendance a WHERE a.user_id=u.id AND a.work_day=$1 AND a.out_at IS NOT NULL)
    AND NOT EXISTS(SELECT 1 FROM exceptions e WHERE e.user_id=u.id AND e.work_day=$1 AND e.kind='leave')
    AND (EXTRACT(DOW FROM $1::date)<>5 OR EXISTS(SELECT 1 FROM exceptions e WHERE e.user_id=u.id AND e.work_day=$1 AND e.kind='friday_work'))
    ORDER BY u.id`;
  const users=(await db.query(query,[day])).rows;
  let sent=0;
  for(const row of users){
    const claim=await db.query(`INSERT INTO attendance_reminders(user_id,work_day,kind) VALUES($1,$2,$3)
      ON CONFLICT DO NOTHING RETURNING user_id`,[row.id,day,kind]);
    if(!claim.rows.length)continue;
    try{
      const title=kind==="in"?"تذكير بتسجيل الحضور":"تذكير بتسجيل الانصراف";
      const body=kind==="in"?"لم يُسجّل حضورك بعد. افتح Beyond Attendance وسجّل حضورك.":"لم يُسجّل انصرافك بعد. افتح Beyond Attendance وسجّل انصرافك.";
      const delivered=await send(String(row.token),{title,body});
      if(delivered){await db.query("UPDATE attendance_reminders SET sent_at=now() WHERE user_id=$1 AND work_day=$2 AND kind=$3",[row.id,day,kind]);sent++;}
      else await db.query("DELETE FROM push_tokens WHERE token=$1",[row.token]);
    }catch(error){
      await db.query("DELETE FROM attendance_reminders WHERE user_id=$1 AND work_day=$2 AND kind=$3",[row.id,day,kind]);
      throw error;
    }
  }
  return {sent};
}
