import test from "node:test";
import assert from "node:assert/strict";
import ExcelJS from "exceljs";
import {periodRange} from "../lib/periods";
import {one,migrate,store} from "../server/db";
import {hours,lateness,assertOpen} from "../server/work-rules";
import {dailyFacts} from "../server/facts";
import {payroll,planning,savedReports} from "../server/planning";
import {reporting,reportFilter} from "../server/reports";
import {renderReportFile} from "../server/report-files";
import type {Auth} from "../server/identity";

test("cycles clamp short months without gaps, including leap years",()=>{
  assert.deepEqual(periodRange("cycle","2026-01-10",26),["2025-12-26","2026-01-25"]);
  assert.deepEqual(periodRange("cycle","2024-02-29",31),["2024-02-29","2024-03-30"]);
  assert.deepEqual(periodRange("previous_cycle","2024-02-29",31),["2024-01-31","2024-02-28"]);
  assert.deepEqual(periodRange("previous_week","2024-02-29",1,1),["2024-02-19","2024-02-25"]);
});
test("delay, short shifts, windows, and rounded overtime",()=>{
  const day="2025-02-02",at=(time:string)=>new Date(day+"T"+time+":00+03:00");
  assert.equal(lateness(at("06:17"),day,{late_enabled:true,grace_enabled:true,grace_minutes:15,late_mode:"excess"}),2);
  const calc=(a:string,b:string,p:Record<string,unknown>)=>hours(at(a),at(b),day,"06:00","15:00",p);
  assert.equal(calc("06:00","08:00",{break_threshold:240}).net,120);
  assert.equal(calc("06:00","12:15",{break_mode:"window",break_start:"12:00",break_end:"13:00"}).net,360);
  assert.deepEqual(calc("05:46","15:17",{break_mode:"none",count_early:true,overtime_step:15}),{actual:571,net:540,extra:30});
  assert.equal(calc("06:00","15:14",{overtime_min:15}).extra,0);
});
test("site-based schedules, reports and audited payroll snapshots",async t=>{
  delete process.env.DATABASE_URL;process.env.LOCAL_DATABASE_DIR="memory://";
  await migrate();const db=await store();t.after(()=>db.close());
  const users=(await db.query(`INSERT INTO users(employee_no,name,phone,role,password_hash,employee_type,created_at)
    SELECT n::text,'User '||n,'+96653000000'||n,CASE WHEN n=1 THEN 'owner' ELSE 'employee' END,'test','worker','2025-01-01'
    FROM generate_series(1,4) n RETURNING id`)).rows;
  const a:Auth={role:"owner",id:users[0].id,device:"",session:"",change_required:false,locale:"en"};
  const user_id=users[1].id;
  await db.query("UPDATE users SET hired_on='2025-02-04',left_on='2025-02-04' WHERE id=$1",[users[3].id]);
  const sites=(await db.query("INSERT INTO projects(name,code,region,latitude,longitude,start_time) VALUES('A','A','North',0,0,'07:00'),('B','B','South',0,0,'09:00') RETURNING id")).rows;
  const project_id=sites[0].id,starts="2025-02-02",ends="2025-02-05";
  const assignment={action:"assign",user_id,project_id,starts,ends,days_off:[]};
  const plan=(body:unknown)=>db.transaction(tx=>planning(tx,a,body));
  // Migration 028 removed pre-assignment. A site is resolved from the actual punch.
  await assert.rejects(plan(assignment),/discriminator/);
  await plan({action:"holiday",starts:ends,ends,title:"Public holiday",project_id:null});
  await db.query("INSERT INTO leave_requests(user_id,kind,reason,start_day,end_day,status,proof_required) VALUES($1,'sick','test',$2,$2,'approved',false)",[user_id,starts]);
  await db.query("INSERT INTO work_holidays(title,starts,ends,project_id) VALUES('Public holiday','2025-02-07','2025-02-07',$1)",[project_id]);
  await db.query("INSERT INTO exceptions(user_id,work_day,kind,reason,actor) VALUES($1,'2025-02-07','friday_work','approved',$2)",[user_id,users[0].id]);
  const pol=await one(db,"SELECT id FROM policies ORDER BY id LIMIT 1");
  await db.query(`INSERT INTO attendance(user_id,work_day,in_at,out_at,policy_id,in_project,out_project,late_minutes,net_minutes,actual_minutes,schedule)
    SELECT $1,'2025-02-03','2025-02-03T07:21:00+03:00','2025-02-03T14:55:00+03:00',$2,$3,$4,21,394,454,to_jsonb(w) FROM work_plan($1,'2025-02-03',$3,$2) w`,[user_id,pol.id,project_id,sites[1].id]);
  await db.query("INSERT INTO policies(late_enabled) VALUES(false)");
  const facts=await dailyFacts(db,starts,ends);
  assert.equal(facts.length,9);assert.ok(!facts.some(r=>r.user_id===a.id));
  const days=facts.filter(r=>r.user_id===user_id).sort((a,b)=>a.day.localeCompare(b.day));
  assert.deepEqual(days.map(d=>d.status),["leave","late","absent","off"]);
  assert.deepEqual([days[1].raw,days[1].charged,days[1].early],[21,21,5]);
  const report=(opts:Record<string,string>)=>db.transaction(tx=>reporting(tx,a,reportFilter(new URLSearchParams({from:starts,to:ends,...opts}))));
  assert.ok(days.every(d=>d.assigned===null));
  const site=await report({type:"monthly",project:project_id});
  assert.equal(site.total,1);assert.equal(site.stats.required,1);assert.equal(site.stats.rate,100);
  const monthly=await report({type:"monthly",employee:user_id});
  assert.equal(monthly.total,1);assert.equal(monthly.stats.required,2);assert.equal(monthly.stats.rate,50);
  assert.equal((await report({type:"attendance",in_project:project_id,out_project:sites[1].id})).total,1);
  assert.equal((await report({type:"monthly",size:"1",page:"2"})).rows.length,1);
  const book=await report({type:"monthly",format:"xlsx",layout:"bundle"});
  const excel=new ExcelJS.Workbook();await excel.xlsx.load(Uint8Array.from(await renderReportFile(book,"xlsx")).buffer);
  assert.equal(excel.worksheets.length,8);
  await savedReports(db,a,{name:"mine",parameters:{type:"monthly"}});
  assert.deepEqual(await savedReports(db,{...a,id:user_id}),[]);
  const change=(action:string,actor=a)=>db.transaction(tx=>payroll(tx,actor,{}, {action,starts,ends,reason:"Test payroll"}));
  await change("review");
  await db.query("INSERT INTO corrections(user_id,work_day,reason,requested_in) VALUES($1,$2,'test',now())",[user_id,starts]);
  await assert.rejects(change("close"),/payroll_pending/);
  await db.query("UPDATE corrections SET status='rejected'");
  await change("close");
  await assert.rejects(db.transaction(tx=>assertOpen(tx,starts)),/payroll_closed/);
  await db.query("UPDATE users SET name='Renamed' WHERE id=$1",[user_id]);
  assert.deepEqual((await report({type:"monthly",project:project_id})).rows,site.rows);
  assert.deepEqual((await report({type:"monthly",employee:user_id})).rows,monthly.rows);
  await assert.rejects(change("reopen",{...a,role:"admin"}),/forbidden/);
  await change("reopen");
  assert.equal((await report({type:"monthly",project:project_id})).rows[0][0],"Renamed");
  assert.equal((await one(db,"SELECT count(*)::int n FROM payroll_facts")).n,9);
});
