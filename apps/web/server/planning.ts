import {z} from "zod";
import {admin,type Auth} from "./identity";
import {audit,one,requireThat,type DB} from "./db";
import {assertOpen,breakFields,daysOff,validBreak} from "./work-rules";
import {dailyFacts} from "./facts";
import {riyadhDay,dateOf} from "../lib/schedule";

const day=z.iso.date(),id=z.uuid();
const change=z.discriminatedUnion("action",[
  z.object({action:z.literal("employment"),user_id:id,hired_on:day.nullable(),left_on:day.nullable()}),
  z.object({action:z.literal("assign"),user_id:id,project_id:id,starts:day,ends:day.nullable(),days_off:daysOff.nullable()}),
  z.object({action:z.literal("holiday"),title:z.string().trim().min(1).max(100),starts:day,ends:day,project_id:id.nullable()}),
  z.object({action:z.literal("site"),project_id:id,break_rules:z.object(breakFields).refine(validBreak).nullable(),days_off:daysOff.nullable()}),
  z.object({action:z.enum(["remove_holiday","remove_assignment","end_assignment"]),id,ends:day.optional()})
]);
export async function planning(db:DB,a:Auth,body?:unknown){
  admin(a);
  if(body===undefined)return {
    assignments:(await db.query("SELECT a.id,a.user_id,a.project_id,a.starts::text,a.ends::text,a.days_off,u.name,p.name project FROM project_assignments a JOIN users u ON u.id=a.user_id JOIN projects p ON p.id=a.project_id ORDER BY starts DESC,u.name")).rows,
    holidays:(await db.query("SELECT h.id,h.starts::text,h.ends::text,h.title,p.name project FROM work_holidays h LEFT JOIN projects p ON p.id=h.project_id ORDER BY starts DESC")).rows,
    sites:(await db.query("SELECT p.id,p.name,s.days_off,s.break_rules FROM projects p JOIN LATERAL (SELECT * FROM site_rules WHERE project_id=p.id ORDER BY since DESC LIMIT 1) s ON true ORDER BY p.name")).rows,
    employees:(await db.query("SELECT id,name,hired_on::text,left_on::text,department,job_title,nationality FROM users WHERE role='employee' AND deleted_at IS NULL ORDER BY name")).rows
  };
  const v=change.parse(body);
  if("starts" in v){
    requireThat(!v.ends||v.ends>=v.starts,422,"invalid_range");
    await assertOpen(db,v.starts,v.ends??"9999-12-31");
  }
  if("user_id" in v)requireThat(await one(db,"SELECT id FROM users WHERE id=$1 AND role='employee' FOR UPDATE",[v.user_id]),404,"not_found");
  if(v.action==="assign"){
    requireThat(!await one(db,"SELECT id FROM project_assignments WHERE user_id=$1 AND starts<=coalesce($3::date,'infinity') AND coalesce(ends,'infinity')>=$2",[v.user_id,v.starts,v.ends]),409,"overlap");
    await db.query("INSERT INTO project_assignments(user_id,project_id,starts,ends,days_off) VALUES($1,$2,$3,$4,$5)",[v.user_id,v.project_id,v.starts,v.ends,v.days_off]);
  }else if(v.action==="employment"){
    requireThat(!v.hired_on||!v.left_on||v.hired_on<=v.left_on,422,"invalid_range");
    const old=await one(db,"SELECT hired_on::text,left_on::text FROM users WHERE id=$1",[v.user_id]);
    await assertOpen(db,old.hired_on??v.hired_on??"0001-01-01",old.left_on??v.left_on??"9999-12-31");
    await db.query("UPDATE users SET hired_on=$2,left_on=$3 WHERE id=$1",[v.user_id,v.hired_on,v.left_on]);
  }else if(v.action==="holiday"){
    await db.query("INSERT INTO work_holidays(title,starts,ends,project_id) VALUES($1,$2,$3,$4)",[v.title,v.starts,v.ends,v.project_id]);
  }else if(v.action==="site"){
    await assertOpen(db,riyadhDay());
    await db.query(`INSERT INTO site_rules(project_id,since,start_time,end_time,days_off,break_rules)
      SELECT id,$2,start_time,end_time,$3,$4 FROM projects WHERE id=$1
      ON CONFLICT(project_id,since) DO UPDATE SET days_off=excluded.days_off,break_rules=excluded.break_rules`,[v.project_id,riyadhDay(),v.days_off,v.break_rules?JSON.stringify(v.break_rules):null]);
  }else{
    const table=v.action==="remove_holiday"?"work_holidays":"project_assignments";
    const old=await one(db,"SELECT starts::text,ends::text FROM "+table+" WHERE id=$1 FOR UPDATE",[v.id]);
    requireThat(old,404,"not_found");
    if(v.action==="end_assignment"){
      requireThat(v.ends&&v.ends>=old.starts&&!old.ends,422,"invalid_range");
      await assertOpen(db,new Date(+dateOf(v.ends)+86400000).toISOString().slice(0,10),"9999-12-31");
      await db.query("UPDATE project_assignments SET ends=$2 WHERE id=$1",[v.id,v.ends]);
    }else{
      await assertOpen(db,old.starts,old.ends??"9999-12-31");
      await db.query("DELETE FROM "+table+" WHERE id=$1",[v.id]);
    }
  }
  await audit(db,a.id,"planning_"+v.action,"user_id" in v?v.user_id:"project_id" in v?v.project_id??undefined:v.id,v);
  return {saved:true};
}

export async function savedReports(db:DB,a:Auth,body?:unknown){
  if(body===undefined)return (await db.query("SELECT id,name,parameters FROM saved_reports WHERE actor=$1 ORDER BY name",[a.id])).rows;
  const v=z.union([z.object({remove:id}),z.object({name:z.string().trim().min(1).max(80),parameters:z.record(z.string().max(40),z.string().max(4000))})]).parse(body);
  if("remove" in v)await db.query("DELETE FROM saved_reports WHERE actor=$1 AND id=$2",[a.id,v.remove]);
  else await db.query("INSERT INTO saved_reports(actor,name,parameters) VALUES($1,$2,$3) ON CONFLICT(actor,name) DO UPDATE SET parameters=excluded.parameters",[a.id,v.name,JSON.stringify(v.parameters)]);
  return {saved:true};
}

const period=z.object({starts:day,ends:day});
export async function payroll(db:DB,a:Auth,params:unknown,body?:unknown){
  admin(a);
  const {starts,ends}=period.parse(body??params);
  requireThat(ends>=starts&&+dateOf(ends)- +dateOf(starts)<=30*86400000,422,"matrix_month");
  if(body)await db.query("LOCK TABLE payroll_periods IN EXCLUSIVE MODE");
  const dates=[starts,ends];
  const current=await one(db,"SELECT id,state,reason,changed_at FROM payroll_periods WHERE starts=$1 AND ends=$2 ORDER BY changed_at DESC LIMIT 1",dates);
  const issues=await one(db,`SELECT
    (SELECT count(*)::int FROM attendance WHERE work_day BETWEEN $1 AND $2 AND out_at IS NULL) missing,
    (SELECT count(*)::int FROM attendance WHERE work_day BETWEEN $1 AND $2 AND auto_closed) automatic,
    (SELECT count(*)::int FROM corrections WHERE work_day BETWEEN $1 AND $2 AND status='review') corrections,
    (SELECT count(*)::int FROM adjustments j JOIN attendance r ON r.id=j.record_id WHERE work_day BETWEEN $1 AND $2 AND status='review' AND NOT superseded) adjustments,
    (SELECT count(*)::int FROM leave_requests WHERE start_day<=$2 AND end_day>=$1 AND status='review') leaves,
    (SELECT count(*)::int FROM events WHERE (client_at AT TIME ZONE 'Asia/Riyadh')::date BETWEEN $1 AND $2 AND status='review') events`,dates);
  const blocked=!!(issues.missing||issues.corrections||issues.adjustments||issues.leaves||issues.events||ends>=riyadhDay());
  if(!body)return {state:current?.state??"open",issues,blocked,history:(await db.query("SELECT starts::text,ends::text,state,reason,changed_at,u.name FROM payroll_periods p JOIN users u ON u.id=p.actor ORDER BY changed_at DESC LIMIT 50")).rows};
  const {action,reason}=z.object({action:z.enum(["review","close","reopen"]),reason:z.string().trim().min(1).max(300)}).parse(body);
  let key=current?.id;
  if(action==="reopen"){
    requireThat(a.role==="owner",403,"forbidden");
    requireThat(current?.state==="closed",409,"invalid_state");
    await db.query("UPDATE payroll_periods SET state='reopened',actor=$2,reason=$3,changed_at=clock_timestamp() WHERE id=$1",[key,a.id,reason]);
  }else{
    requireThat(!await one(db,"SELECT id FROM payroll_periods WHERE state='closed' AND starts<=$2 AND ends>=$1",dates),409,"payroll_closed");
    if(action==="review"){
      requireThat(current?.state!=="review",409,"invalid_state");
      key=(await one(db,"INSERT INTO payroll_periods(starts,ends,state,actor,reason) VALUES($1,$2,'review',$3,$4) RETURNING id",[...dates,a.id,reason])).id;
    }else{
      requireThat(current?.state==="review"&&!blocked,409,"payroll_pending");
      const facts=await dailyFacts(db,starts,ends);
      for(let i=0;i<facts.length;i+=500)await db.query("INSERT INTO payroll_facts SELECT $1,(x->>'day')::date,(x->>'user_id')::uuid,x FROM jsonb_array_elements($2::jsonb) x",[key,JSON.stringify(facts.slice(i,i+500))]);
      await db.query("UPDATE payroll_periods SET state='closed',actor=$2,reason=$3,changed_at=clock_timestamp() WHERE id=$1",[key,a.id,reason]);
    }
  }
  await audit(db,a.id,"payroll_"+action,key,{starts,ends,reason});
  return {saved:true};
}
