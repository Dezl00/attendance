import test from "node:test";
import assert from "node:assert/strict";
import { randomBytes,randomUUID,generateKeyPairSync } from "node:crypto";
import { dispatch } from "../server/api";
import { audit,migrate,one,store } from "../server/db";
import { hashPassword, loginSchema, phoneInput } from "../server/identity";
import { distance,hours,lateness,recordProblem,settlePendingOfflineEvents } from "../server/attendance";
import { attendanceRemindersOpen,autoCheckoutOpen,riyadhDay } from "../lib/schedule";
import { sendAttendanceReminders } from "../server/notifications";
import { autoCheckout } from "../server/auto-checkout";

test("spaces in the login phone number are ignored as if not typed",()=>{
  const canonical="+966590000001";
  for(const raw of ["+966590000001"," +966 590 000 001 ","+ 9 6 6 5 9 0 0 0 0 0 0 1",
    "\t+966\u00A0590\u200B000\u202F001\n","0590 000 001"," 5 9 0 0 0 0 0 0 1 ",
    "00966 590 000 001"," ".repeat(60)+"+966590000001"+" ".repeat(60)])
    assert.equal(phoneInput.parse(raw),canonical,JSON.stringify(raw));
  assert.equal(loginSchema.parse({phone:" +966 590 000 001 ",password:"x"}).phone,canonical);
  // Other numbers and invalid input stay invalid; spaces never invent digits.
  assert.equal(phoneInput.parse("+20 100 123 4567"),"+201001234567");
  assert.throws(()=>phoneInput.parse("   "));
  assert.throws(()=>phoneInput.parse("+966 590 000 00a"));
});

test("Riyadh schedule, geofence, grace and overtime remain independent",()=>{
  const day="2026-11-11",at=(time:string)=>new Date(day+"T"+time+":00+03:00");
  for(const [s,e,net] of [["06:00","15:00",480],["06:10","15:00",470],["06:30","15:00",450],["06:00","14:30",450]] as const)
    assert.equal(hours(at(s),at(e),day).net,net);
  assert.deepEqual(hours(at("05:30"),at("16:00"),day),{actual:630,net:480,extra:60});
  const policy={late_enabled:true,grace_enabled:true,grace_minutes:15};
  assert.equal(lateness(at("06:15"),day,policy),0);assert.equal(lateness(at("06:16"),day,policy),16);
  assert.equal(lateness(at("06:10"),day,{...policy,grace_enabled:false}),10);assert.equal(lateness(at("06:30"),day,{...policy,late_enabled:false}),0);
  assert.ok(Math.abs(distance(0,0,0,1)-111195)<2);assert.equal(riyadhDay(new Date("2026-11-11T22:15:00Z")),"2026-11-12");
  // Reminder gate (Riyadh, start inclusive, end exclusive):
  // 05:30-06:00, 08:30-09:30, 14:30-15:30, 16:30-17:30 only.
  for(const [time,open] of [["05:29",false],["05:30",true],["05:59",true],["06:00",false],
    ["08:29",false],["08:30",true],["09:29",true],["09:30",false],
    ["14:29",false],["14:30",true],["15:29",true],["15:30",false],
    ["16:29",false],["16:30",true],["17:29",true],["17:30",false],
    ["00:00",false],["12:00",false],["19:00",false],["23:59",false]] as const)
    assert.equal(attendanceRemindersOpen(at(time)),open,"reminders "+time);
  // Auto-checkout gate: 21:00-21:30 and 23:00-23:30 Riyadh only
  // (the 15:00 and 17:00 shift ends plus the 6-hour grace).
  for(const [time,open] of [["20:59",false],["21:00",true],["21:29",true],["21:30",false],
    ["22:59",false],["23:00",true],["23:29",true],["23:30",false],
    ["00:00",false],["05:30",false],["12:00",false],["15:00",false],["17:00",false]] as const)
    assert.equal(autoCheckoutOpen(at(time)),open,"auto-checkout "+time);
});

test("one database serves native and browser workflows with audited decisions",async t=>{
  delete process.env.DATABASE_URL;process.env.LOCAL_DATABASE_DIR="memory://";
  await migrate();await migrate();
  const db=await store();t.after(()=>db.close());
  const password=randomBytes(24).toString("hex"),ownerPhone="+966590000001",staffPhone="+966590000002";
  const owner=await one(db,"INSERT INTO users(employee_no,name,phone,employee_type,role,password_hash,change_required) VALUES('O','QA Owner',$1,'administrative','owner',$2,false) RETURNING id",[ownerPhone,await hashPassword(password)]);
  const request=async(path:string,method="GET",payload?:any,headers:Record<string,string>={})=>{
    const req=new Request("http://localhost/api/v1/"+path,{method,headers:{"content-type":"application/json",...headers},body:method==="GET"?undefined:JSON.stringify(payload??{})});
    const res=await dispatch(req,path.split("?")[0].split("/"));const data=await res.json();return {status:res.status,data,headers:res.headers};
  };
  const expect=async(p:ReturnType<typeof request>,status=200)=>{const r=await p;assert.equal(r.status,status,JSON.stringify(r.data));return r.data;};
  const web=await request("auth/login","POST",{phone:" +966 590 000 001 ",password});assert.equal(web.status,200);
  const cookies=web.headers.getSetCookie().map(v=>v.split(";")[0]).join("; "),browser={cookie:cookies};
  const ownerNative=await expect(request("auth/mobile","POST",{phone:ownerPhone,password}));
  const ownerMobile={authorization:"Bearer "+ownerNative.token,"x-installation":ownerNative.installation};
  assert.equal((await expect(request("me","GET",undefined,browser))).id,owner.id);
  assert.equal((await expect(request("me","GET",undefined,ownerMobile))).id,owner.id);
  const overview = await expect(request("session/overview","GET",undefined,ownerMobile));
  for (const path of ["me","attendance/today","projects","attendance/history"]) {
    assert.deepEqual(overview[path],await expect(request(path,"GET",undefined,ownerMobile)));
  }
  await expect(request("session/overview"),401);
  await t.test("weekly schedule and exception reports return usable dates",async()=>{
    const week=await expect(request("attendance/week","GET",undefined,browser));
    assert.equal(week.length,7);
    assert.ok(week.some((row:any)=>row.day===riyadhDay()));
    for(const type of ["corrections","anomalies"]){
      const report=await expect(request("reports?type="+type,"GET",undefined,browser));
      assert.deepEqual(report.rows,[]);
    }
  });
  const ownerAgain=await expect(request("auth/mobile","POST",{phone:ownerPhone,password},ownerMobile));
  await expect(request("me","GET",undefined,ownerMobile),401);
  ownerMobile.authorization="Bearer "+ownerAgain.token;
  assert.equal(ownerAgain.installation,ownerNative.installation);
  await expect(request("me","GET",undefined,{...ownerMobile,"x-device-model":encodeURIComponent("Samsung SM-S921B")}));
  const inventory=await expect(request("me/devices","GET",undefined,browser));
  assert.equal(inventory.devices.length,2);
  const handset=inventory.devices.find((device:any)=>device.label==="Samsung SM-S921B");
  assert.ok(handset && inventory.sessions.some((session:any)=>session.active && session.device_id===handset.id));
  await expect(request("auth/logout","POST",{},ownerMobile));
  await expect(request("me","GET",undefined,ownerMobile),401);
  await expect(request("me","GET",undefined,browser));
  const lanRequest=new Request("http://192.168.100.10/api/v1/projects",{method:"POST",headers:{"content-type":"application/json",origin:"http://192.168.100.10",...browser},body:JSON.stringify({name:"LAN",region:"R",code:"LAN",latitude:25,longitude:45})});
  assert.equal((await dispatch(lanRequest,["projects"])).status,200);
  const alice=await expect(request("employees","POST",{employee_no:"E-01",name:"مريم",employee_type:"engineer",phone:"966590000002",password,department:"الاتصالات",job_title:"مهندسة",nationality:"مصرية",contract_reference:"C-1"},browser));
  assert.equal(alice.change_required,false);assert.ok(("employee_no" in alice));
  const adminEmployees=await expect(request("employees","GET",undefined,browser));
  assert.ok(("employee_no" in adminEmployees[0]));
  await t.test("web projections preserve API defaults and omit unused personal data",async()=>{
    const get=(path:string)=>expect(request(path,"GET",undefined,browser));
    const list=await get("employees?role=employee&view=list");
    const row=list.find((person:any)=>person.id===alice.id);
    assert.equal(row.name,alice.name);
    assert.ok(!("bank_account" in row)&&!("active_sessions" in row));
    // Phase 4: even the default list carries no sensitive fields;
    // one record at a time (people scope) still returns them.
    assert.ok(!("bank_account" in adminEmployees[0])&&"national_id" in adminEmployees[0]); // residence number column in web employees list
    assert.ok("bank_account" in (await get("employees/"+alice.id)));
    assert.ok("active_sessions" in (await get("employees?view=devices"))[0]);
    assert.deepEqual(Object.keys((await get("employees?view=options"))[0]).sort(),["id","name","role"]);
    // Header search index: compact card fields only, employees only.
    const headerIndex=await get("employees?view=header-search");
    assert.deepEqual(Object.keys(headerIndex.find((person:any)=>person.id===alice.id)).sort(),
      ["active","contract_end","department","email","employee_type","id","job_title","name","national_id","phone","residence_expiry"]);
    assert.ok(headerIndex.every((person:any)=>!("role" in person)&&!("bank_account" in person)));
    const full=await get("dashboard"),overview=await get("dashboard?view=overview");
    assert.ok("total_events" in full.stats);
    delete full.stats.total_events;
    assert.deepEqual(overview,full);
    const home=await get("dashboard?view=home");
    assert.equal(home.days.length,30);
    assert.equal(home.stats.checked_in,overview.stats.checked_in);
    const current=home.days[29];
    assert.equal(current.on_time+current.late,home.stats.checked_in);
    assert.equal(home.projects.reduce((n:number,p:any)=>n+p.on_time+p.late,0),home.stats.checked_in);
    assert.ok(home.requests&&home.contracts&&home.vehicles&&Array.isArray(home.urgent));
    const queue=await get("corrections?all=1&view=page&status=all&q=");
    assert.equal(queue.rows.length,Math.min(30,queue.counts.review+queue.counts.approved+queue.counts.rejected));
    const leaveQueue=await get("leaves?all=1&view=page&status=all&q=");
    assert.equal(leaveQueue.rows.length,Math.min(30,leaveQueue.counts.review+leaveQueue.counts.approved+leaveQueue.counts.rejected));
    const filters=await get("planning?view=filters");
    assert.deepEqual(Object.keys(filters).sort(),["employees","sites"]);
    assert.equal(filters.employees.find((u:any)=>u.id===alice.id).department,alice.department);
  });
  const waitingId=randomUUID();
  await db.query("INSERT INTO users(id,employee_no,name,phone,employee_type,role,active,account_ready,password_hash,change_required) VALUES($1,'00000009','No Phone',NULL,'worker','employee',false,false,$2,false)",[waitingId,await hashPassword(randomBytes(24).toString("hex"))]);
  const waiting=await expect(request(`employees/${waitingId}`,"GET",undefined,browser));
  assert.equal(waiting.account_ready,false);assert.equal(waiting.phone,null);assert.ok(("employee_no" in waiting));
  await expect(request(`employees/${waitingId}`,"PATCH",{active:true},browser),422);
  const provisioned=await expect(request(`employees/${waitingId}`,"PATCH",{phone:"0590000009"},browser));
  assert.equal(provisioned.account_ready,true);assert.equal(provisioned.active,true);assert.equal(provisioned.change_required,false);
  const provisionedLogin=await expect(request("auth/mobile","POST",{phone:"0590000009",password:"0590000009"}));
  await expect(request(`employees/${waitingId}`,"PATCH",{active:false},browser));
  await expect(request("auth/mobile","POST",{phone:"0590000009",password:"0590000009"}),401);
  await expect(request(`employees/${waitingId}`,"PATCH",{active:true},browser));
  await expect(request("auth/mobile","POST",{phone:"0590000009",password:"0590000009"}, {"x-installation":provisionedLogin.installation}));
  await expect(request("employees","POST",{employee_no:"E-02",name:"X",employee_type:"worker",phone:"0590000002",password},browser),409);
  const bad=await expect(request("auth/mobile","POST",{phone:staffPhone,password:"incorrect"}),401);assert.equal(bad.error,"invalid_login");
  const native=await expect(request("auth/mobile","POST",{phone:"0590 000 002",password}));
  const mobile={"authorization":"Bearer "+native.token,"x-installation":native.installation};
  await expect(request("projects","GET",undefined,mobile));
  const changed=await expect(request("me/password","POST",{old:password,password:password+"b"},mobile));mobile.authorization="Bearer "+changed.token;
  const legacySetup=await dispatch(new Request("http://localhost/api/v1/me/quick-login",{method:"POST",headers:mobile}),["me","quick-login"]);
  assert.equal(legacySetup.status,200);
  const credential=await expect(request("me/quick-login","POST",{},mobile));
  await expect(request("auth/quick","POST",credential),401);
  const quick=await expect(request("auth/quick","POST",credential,{"x-installation":mobile["x-installation"]}));
  mobile.authorization="Bearer "+quick.token;
  await expect(request("me/quick-login","DELETE",{},mobile));
  await expect(request("auth/quick","POST",credential,{"x-installation":mobile["x-installation"]}),401);
  await expect(request("me/profile","PATCH",{name:"مريم",email:"employee@example.com",phone:"+966590099999"},mobile),403);
  await expect(request("me/profile","PATCH",{name:"مريم",email:"employee@example.com"},mobile),403);
  await expect(request(`employees/${alice.id}`,"PATCH",{phone:"+966590099999"},browser));
  await expect(request(`employees/${alice.id}`,"PATCH",{phone:staffPhone},browser));
  const updated=await expect(request(`employees/${alice.id}`,"PATCH",{email:"employee@example.com",department:"الإنشاءات"},browser));
  assert.equal(updated.phone,staffPhone);assert.equal(updated.email,"employee@example.com");assert.equal(updated.department,"الإنشاءات");assert.equal(updated.nationality,"مصرية");
  const employeeProfile=await expect(request("me","GET",undefined,mobile));
  assert.equal(employeeProfile.job_title,"مهندسة");assert.ok(!("national_id" in employeeProfile));assert.ok(!("bank_account" in employeeProfile));assert.ok(("employee_no" in employeeProfile));assert.ok(!("contract_file_name" in employeeProfile));
  const ownDetails=await expect(request("me/details","GET",undefined,mobile));
  assert.ok("national_id" in ownDetails&&"bank_account" in ownDetails);
  const contract={file_name:"contract.pdf",file_type:"application/pdf",file_data:"data:application/pdf;base64,JVBERi0xLjQ="};
  await expect(request(`employees/${alice.id}/contract`,"POST",contract,mobile),403);
  await expect(request(`employees/${alice.id}/contract`,"POST",contract,browser));
  assert.equal((await expect(request(`employees/${alice.id}`,"GET",undefined,browser))).contract_file_name,"contract.pdf");
  assert.equal((await expect(request(`employees/${alice.id}/contract`,"GET",undefined,browser))).file_name,"contract.pdf");
  const compactReport=await expect(request("reports?type=monthly&layout=mobile","GET",undefined,mobile));
  assert.ok(!compactReport.columns.includes("رقم الموظف"));
  assert.ok(!compactReport.columns.includes("صافي الدقائق"));
  assert.ok(!compactReport.columns.includes("الدقائق الفعلية"));
  assert.ok(compactReport.columns.includes("ساعات إضافية"));
  const complaint=await expect(request("complaints","POST",{subject:"Work issue",message:"Please review this issue."},mobile));
  assert.equal((await expect(request("complaints","GET",undefined,mobile)))[0].id,complaint.id);
  assert.equal((await expect(request("complaints?all=1","GET",undefined,browser)))[0].id,complaint.id);
  await expect(request("complaints/"+complaint.id+"/review","POST",{resolve:true,response:"Resolved."},mobile),403);
  await expect(request("complaints/"+complaint.id+"/review","POST",{resolve:true,response:"Resolved."},browser));
  assert.equal((await expect(request("complaints","GET",undefined,mobile)))[0].status,"resolved");
  await expect(request("salaries","POST",{user_id:alice.id,period:"2026-11",amount:"1000.00",note:"November"},mobile),403);
  await expect(request("salaries","POST",{user_id:alice.id,period:"2026-11",amount:"1000.00",note:"November"},browser));
  assert.equal((await expect(request("salaries","GET",undefined,mobile)))[0].amount,"1000.00");
  await expect(request("salaries","POST",{user_id:alice.id,period:"2026-11",amount:"1200.00",note:"Corrected"},browser));
  assert.equal((await expect(request("salaries?all=1","GET",undefined,browser))).length,1);
  assert.equal((await expect(request("salaries","GET",undefined,mobile)))[0].amount,"1200.00");
  await expect(request("auth/mobile","POST",{phone:staffPhone,password:password+"b"}),403);
  await expect(request("employees","GET",undefined,mobile),403);
  // Check-in closes 3 hours after shift start, so North's shift
  // starts an hour before the Riyadh wall-clock time this test
  // runs at; a fixed 06:00 start would reject the live punch
  // below as checkin_closed after 09:00. North is restored to
  // 06:00-15:00 below for the fixed-time reminder fixtures.
  const riyadhNow=new Date(Date.now()+3*60*60*1000);
  const startMinute=Math.max(0,riyadhNow.getUTCHours()*60+riyadhNow.getUTCMinutes()-60);
  const clock=(minute:number)=>String(Math.floor(minute/60)).padStart(2,"0")+":"+String(minute%60).padStart(2,"0");
  const A=await expect(request("projects","POST",{name:"North",region:"R",code:"N",latitude:24.7,longitude:46.7,start_time:clock(startMinute),end_time:clock(Math.min(startMinute+9*60,23*60+59))},browser));
  const B=await expect(request("projects","POST",{name:"South",region:"R",code:"S",latitude:24.8,longitude:46.8},browser));
  const editable=await expect(request("projects","POST",{name:"Archive",region:"R",code:"QA-archive",address:"Sample address",latitude:24.7,longitude:46.7,radius:360},browser));
  const toggled=await expect(request("projects/"+editable.id,"PATCH",{active:false},browser));
  assert.equal(toggled.radius,360);assert.equal(toggled.address,"Sample address");
  await expect(request("projects/"+editable.id,"DELETE",{},browser));
  assert.ok(!(await expect(request("projects?all=1","GET",undefined,browser))).some((p:any)=>p.id===editable.id));
  await expect(request("projects/"+editable.id,"PATCH",{active:true},browser),404);
  const day=riyadhDay();
  if(new Date(day+"T12:00:00Z").getUTCDay()===5)await expect(request("exceptions","POST",{user_id:alice.id,work_day:day,kind:"friday_work",reason:"approved shift"},browser));
  await expect(request("planning","POST",{action:"assign",user_id:alice.id,project_id:B.id,starts:day,ends:day,days_off:[]},browser),422);
  await expect(request("planning","GET",undefined,mobile),403);
  // South keeps the canonical 06:00 start: check-in is still open
  // exactly 3 hours after it and closed one minute later.
  assert.equal(await db.transaction(tx=>recordProblem(tx,alice.id,"in",new Date(day+"T09:00:00+03:00"),B.id)),"");
  assert.equal(await db.transaction(tx=>recordProblem(tx,alice.id,"in",new Date(day+"T09:01:00+03:00"),B.id)),"checkin_closed");
  const event=(kind:string,p=A)=>({id:randomUUID(),kind,latitude:p.latitude,longitude:p.longitude,accuracy:5,client_at:new Date().toISOString()});
  const send=(body:any)=>expect(request("attendance/events","POST",body,mobile));
  assert.equal((await send(event("out"))).reason,"no_open_record");
  assert.equal((await send({...event("in"),accuracy:90})).reason,"poor_accuracy");
  assert.equal((await send({...event("in"),latitude:0})).reason,"outside_project");
  const e=event("in");const double=await Promise.all([send(e),send(e)]);assert.ok(double.every(r=>r.status==="approved"));
  assert.equal((await send(event("in"))).reason,"already_open");
  await expect(request("attendance/events","POST",{...e,latitude:1},mobile),409);
  await expect(request("attendance/events","POST",{...e,user_id:owner.id},mobile),403);
  assert.equal((await send(event("out",B))).reason,"invalid_time");
  // Simulate a shift that has already passed the minimum 15-minute checkout delay.
  await db.query("UPDATE attendance SET in_at=in_at-interval '16 minutes' WHERE in_event=$1",[e.id]);
  await t.test("legacy offline checkout is settled once during upgrade", async () => {
    await db.transaction(async tx => {
      await tx.query("SAVEPOINT legacy_fixture");
      await tx.query("ALTER TABLE events DROP CONSTRAINT offline_events_settled");
      const legacyId=randomUUID();
      await tx.query(`INSERT INTO events(id,user_id,device_id,session_id,kind,offline,client_at,latitude,longitude,accuracy,project_id,policy_id,status,evidence_hash)
        SELECT $1,user_id,device_id,session_id,'out',true,now(),latitude,longitude,accuracy,project_id,policy_id,'review',evidence_hash FROM events WHERE id=$2`,[legacyId,e.id]);
      await settlePendingOfflineEvents(tx);
      await settlePendingOfflineEvents(tx);
      assert.equal((await one(tx,"SELECT status FROM events WHERE id=$1",[legacyId])).status,"approved");
      assert.equal((await one(tx,"SELECT out_event FROM attendance WHERE in_event=$1",[e.id])).out_event,legacyId);
      await tx.query("ROLLBACK TO SAVEPOINT legacy_fixture");
    });
  });
  const exit=event("out",B);assert.equal((await send({...exit,offline:true})).status,"approved");
  assert.ok((await expect(request("attendance/today","GET",undefined,mobile))).record.out_at);
  const row=(await expect(request("attendance/history","GET",undefined,mobile)))[0];
  assert.equal(row.in_project,"North");assert.equal(row.out_project,"South");
  assert.equal((await send(event("in"))).reason,"duplicate_day");
  assert.equal((await send({...exit,offline:true})).status,"approved");
  const snapshot=await one(db,"SELECT schedule,raw_late_minutes FROM attendance WHERE user_id=$1 AND work_day=$2",[alice.id,day]);
  assert.equal(snapshot.schedule.assigned,null);
  assert.equal(snapshot.schedule.shift_start.slice(0,5),A.start_time.slice(0,5));
  const report=await expect(request("reports?from="+day+"&employee="+alice.id,"GET",undefined,browser));assert.equal(report.total,1);
  await expect(request("reports?employee="+owner.id,"GET",undefined,mobile),403);
  await expect(request("reports?format=xlsx","GET",undefined,mobile),403);
  // Restore North's canonical shift for the fixed-time fixtures below.
  await expect(request("projects/"+A.id,"PATCH",{start_time:"06:00",end_time:"15:00"},browser));
  let pol=await expect(request("policy","GET",undefined,browser));
  const policyCount=(await expect(request("policy/history","GET",undefined,browser))).length;
  for(const late_enabled of [false,true]) await expect(request("policy","PATCH",{...pol,late_enabled,reason:"QA policy transition"},browser));
  assert.equal((await expect(request("policy/history","GET",undefined,browser))).length,policyCount+2);
  const customized=await expect(request("policy","PATCH",{payroll_day:26,break_threshold:180,late_mode:"excess",days_off:[4,5],sick_proof:false,reason:"Test policy fields"},browser));
  assert.equal(customized.payroll_day,26);assert.deepEqual(customized.days_off,[4,5]);
  await expect(request("salaries","POST",{user_id:alice.id,period:"2026-11-26",amount:"5000",note:"Payroll-cycle test"},browser));
  assert.equal((await one(db,"SELECT period_end::text FROM salary_records WHERE user_id=$1 AND period=$2",[alice.id,"2026-11-26"])).period_end,"2026-12-25");
  const proof=await expect(request("leaves","POST",{kind:"sick",start_day:"2027-05-10",end_day:"2027-05-11",reason:"Optional proof"},mobile));
  assert.equal((await one(db,"SELECT proof_required FROM leave_requests WHERE id=$1",[proof.id])).proof_required,false);
  await expect(request("policy","PATCH",{...pol,reason:"Restore proof requirement"},browser));
  const corr=await expect(request("corrections","POST",{work_day:day,requested_out:new Date(Date.now()+60000).toISOString(),reason:"Verified end time"},mobile));
  await expect(request("corrections/"+corr.id+"/review","POST",{approve:true,reason:"Time confirmed"},browser));
  assert.equal((await expect(request("attendance/history","GET",undefined,mobile)))[0].corrected,true);
  await expect(request("employees/"+alice.id+"/unbind","POST",{},browser));
  await expect(request("me","GET",undefined,mobile),401);
  const replacement=await expect(request("auth/mobile","POST",{phone:staffPhone,password:password+"b"}));assert.notEqual(replacement.installation,native.installation);
  const newDevice={authorization:"Bearer "+replacement.token,"x-installation":replacement.installation};
  assert.equal((await expect(request("attendance/history","GET",undefined,newDevice))).length,1);
  await t.test("vehicle assignment, thresholds, reminders, files and access after transfer",async()=>{
    const vehicles=await import("../server/vehicles");
    const car=await expect(request("vehicles","POST",{make:"QA",model:"2026",vin:"QA-CAR",plate:"QA 101",km:1000,oil_km:1000,oil_interval:5000,insurer:"QA",insurance_end:"2099-01-01",assignee:alice.id},browser));
    const path="vehicles/"+car.id;
    assert.equal((await expect(request("session/overview","GET",undefined,newDevice))).me.has_vehicles,true);
    const file={name:"meter.png",mime:"image/png",data:"data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2LsAAAAASUVORK5CYII="};
    const reading={id:randomUUID(),kind:"reading",km:5800,files:[file]};
    await expect(request(path+"/events","POST",reading,newDevice));
    await expect(request(path+"/events","POST",reading,newDevice));
    assert.equal((await expect(request(path,"GET",undefined,newDevice))).state,"near");
    assert.equal((await expect(request(path+"/events","GET",undefined,newDevice))).length,1);
    await expect(request(path+"/events","POST",{...reading,id:randomUUID(),km:5799},newDevice),422);
    await expect(request(path+"/events","POST",{...reading,id:randomUUID(),km:6000},newDevice));
    assert.equal((await expect(request(path,"GET",undefined,newDevice))).state,"late");
    await db.query("UPDATE vehicles SET reading_due=$2 WHERE id=$1",[car.id,riyadhDay()]);
    await db.transaction(tx=>vehicles.dailyVehicleAlerts(tx));await db.transaction(tx=>vehicles.dailyVehicleAlerts(tx));
    assert.equal((await one(db,"SELECT count(*)::int n FROM vehicle_alerts WHERE vehicle=$1 AND reason='reading'",[car.id])).n,1);
    await expect(request(path+"/events","POST",{...reading,id:randomUUID(),km:16001},newDevice),422);
    await expect(request(path+"/mileage","POST",{km:5900},newDevice),403);
    await expect(request(path+"/mileage","POST",{km:5900,oil_km:1000},browser));
    assert.equal((await expect(request(path,"GET",undefined,newDevice))).km,5900);
    await expect(request(path+"/events","POST",{id:randomUUID(),kind:"oil",km:6000,date:riyadhDay(),oil_type:"5W30",cost:200,files:[file]},browser));
    assert.equal((await expect(request(path,"GET",undefined,newDevice))).state,"ok");
    assert.ok((await expect(request(path,"GET",undefined,newDevice))).reading_due>riyadhDay());
    await expect(request(path+"/assignment","POST",{assignee:owner.id},browser));
    assert.equal((await expect(request("me","GET",undefined,newDevice))).has_vehicles,false);
    await expect(request(path+"/events","GET",undefined,newDevice),404);
    assert.equal((await expect(request("vehicles","GET",undefined,newDevice))).rows.length,0);
    await expect(request(path+"/events","POST",{...reading,id:randomUUID()},newDevice),404);
    const spare=await expect(request("vehicles","POST",{make:"QA",model:"2025",vin:"QA-SPARE",plate:"QA 202",km:10,oil_km:10,oil_interval:5000,insurer:"QA",insurance_end:"2099-01-01",assignee:alice.id},browser));
    const sparePath="vehicles/"+spare.id;
    await expect(request(sparePath+"/edit","POST",{make:"QA2",model:"2026",plate:"QA 303",vin:"QA-SPARE-2"},newDevice),403);
    await expect(request(sparePath+"/edit","POST",{make:"QA2",model:"2026",plate:"QA 303",vin:"QA-SPARE-2"},browser));
    assert.equal((await expect(request(sparePath,"GET",undefined,browser))).plate,"QA 303");
    await expect(request(sparePath+"/archive","POST",{archived:true},browser));
    assert.equal((await expect(request("me","GET",undefined,newDevice))).has_vehicles,false);
    await expect(request(sparePath,"GET",undefined,newDevice),404);
    assert.equal((await expect(request("vehicles?archived=archived","GET",undefined,browser))).rows.some((r:any)=>r.id===spare.id),true);
    assert.equal((await expect(request("vehicles","GET",undefined,browser))).rows.some((r:any)=>r.id===spare.id),false);
    await expect(request(sparePath+"/events","POST",{...reading,id:randomUUID(),km:20},browser),422);
    await expect(request(sparePath+"/archive","POST",{archived:false},browser));
    assert.equal((await expect(request("me","GET",undefined,newDevice))).has_vehicles,true);
    await expect(request(sparePath+"/delete","POST",{confirm_plate:"WRONG"},browser),422);
    await expect(request(sparePath+"/delete","POST",{confirm_plate:"qa 303"},browser));
    await expect(request(sparePath,"GET",undefined,browser),404);
  });
  const devices=await expect(request("employees/"+alice.id+"/devices","GET",undefined,browser));
  assert.equal(devices.sessions.filter((s:any)=>s.active).length,1);assert.equal(devices.devices.length,2);
  await expect(request("employees/"+owner.id,"PATCH",{active:false},browser),403);
  await expect(request("projects","POST",{},{...browser,origin:"https://elsewhere.invalid"}),403);
  assert.ok((await expect(request("audit","GET",undefined,browser))).some((e:any)=>e.action==="device_blocked"));
  await t.test("administrators keep concurrent clients; demotion restores employee restrictions",async()=>{
    const phone="+966590000003";
    const manager=await expect(request("employees","POST",{employee_no:"A-01",name:"QA Admin",employee_type:"administrative",role:"admin",phone,password},browser));
    const first=await expect(request("auth/mobile","POST",{phone,password}));
    const firstHeaders={authorization:"Bearer "+first.token,"x-installation":first.installation};
    const reset=await expect(request("me/password","POST",{old:password,password:password+"a"},firstHeaders));
    firstHeaders.authorization="Bearer "+reset.token;
    const otherClients=await Promise.all([request("auth/login","POST",{phone,password:password+"a"}),request("auth/mobile","POST",{phone,password:password+"a"})]);
    for(const client of otherClients)assert.equal(client.status,200);
    const secondHeaders={cookie:otherClients[0].headers.getSetCookie().map(v=>v.split(";")[0]).join("; ")};
    const thirdHeaders={authorization:"Bearer "+otherClients[1].data.token,"x-installation":otherClients[1].data.installation};
    for(const headers of [firstHeaders,secondHeaders,thirdHeaders])assert.equal((await expect(request("me","GET",undefined,headers))).id,manager.id);
    const state=await expect(request(`employees/${manager.id}/devices`,"GET",undefined,browser));
    assert.equal(state.devices.filter((d:any)=>!d.unbound_at).length,3);
    assert.equal(state.sessions.filter((s:any)=>s.active).length,3);
    const rotated=await expect(request("me/password","POST",{old:password+"a",password:password+"b"},firstHeaders));
    firstHeaders.authorization="Bearer "+rotated.token;
    await expect(request("me","GET",undefined,firstHeaders));
    await expect(request("me","GET",undefined,secondHeaders),401);
    await expect(request("me","GET",undefined,thirdHeaders),401);
    await expect(request(`employees/${manager.id}`,"PATCH",{role:"employee"},browser));
    await expect(request("me","GET",undefined,firstHeaders),401);
    assert.equal((await one(db,"SELECT count(*)::int count FROM devices WHERE user_id=$1 AND unbound_at IS NULL",[manager.id])).count,0);
    const employee=await expect(request("auth/mobile","POST",{phone,password:password+"b"}));
    assert.equal((await request("auth/login","POST",{phone,password:password+"b"})).data.error,"device_blocked");
    await assert.rejects(db.query("INSERT INTO devices(user_id,key_hash,label,platform) VALUES($1,$2,'Denied','web')",[manager.id,randomBytes(32).toString("hex")]),/Employee already has an approved device/);
    const employeeHeaders={authorization:"Bearer "+employee.token,"x-installation":employee.installation};
    await expect(request("me","GET",undefined,employeeHeaders));
    const endpoint=`employees/${manager.id}/devices`;
    await expect(request(endpoint,"PATCH",{allow:true},employeeHeaders),403);
    await expect(request(endpoint,"PATCH",{allow:true},browser));
    await expect(request("auth/mobile","POST",{phone,password:password+"b"}));
    assert.equal((await expect(request(endpoint,"GET",undefined,browser))).sessions.filter((s:any)=>s.active).length,2);
    await expect(request(endpoint,"PATCH",{allow:false},browser));
    const restricted=await expect(request(endpoint,"GET",undefined,browser));
    assert.equal(restricted.sessions.filter((s:any)=>s.active).length,1);
    assert.equal(restricted.devices.filter((d:any)=>!d.unbound_at).length,1);
    await expect(request("employees/"+owner.id,"DELETE",{},browser),403);
    await expect(request("employees/"+manager.id,"DELETE",{},browser));
    const replacement=await expect(request("employees","POST",{name:"Replacement",phone:manager.phone,employee_type:"worker"},browser));
    assert.notEqual(replacement.id,manager.id);
    await expect(request("employees/"+manager.id,"GET",undefined,browser),404);
    assert.ok(!(await expect(request("employees","GET",undefined,browser))).some((p:any)=>p.id===manager.id));
    // The header search index stays behind the people scope.
    const restrictedAdmin=await expect(request("employees","POST",{name:"QA Restricted",employee_type:"administrative",role:"admin",phone:"+966590000019",password,admin_permissions:["dashboard"]},browser));
    const restrictedLogin=await request("auth/login","POST",{phone:"+966590000019",password});
    assert.equal(restrictedLogin.status,200);
    const restrictedHeaders={cookie:restrictedLogin.headers.getSetCookie().map(v=>v.split(";")[0]).join("; ")};
    await expect(request("employees?view=header-search","GET",undefined,restrictedHeaders),403);
    await expect(request("employees/"+restrictedAdmin.id,"DELETE",{},browser));
  });
  await t.test("push registration accepts FIDs; reminders retry failed devices without duplicating successful deliveries",async pushTest=>{
    const fid="c"+"a".repeat(21),legacy="legacy:"+"a".repeat(60);
    await expect(request("push/token","POST",{token:fid,platform:"android"},browser));
    await expect(request("push/token","POST",{token:"short",platform:"android"},browser),422);
    await expect(request("push/token","POST",{token:fid,platform:"web"},browser),422);
    await expect(request("push/token","DELETE",{token:fid},browser));
    assert.equal((await one(db,"SELECT count(*)::int count FROM push_tokens WHERE token=$1",[fid])).count,0);
    await expect(request("push/token","POST",{token:fid,platform:"android"},browser));
    await expect(request("push/token","POST",{token:legacy,platform:"android"},browser));
    const originalFetch=globalThis.fetch,originalAccount=process.env.FIREBASE_SERVICE_ACCOUNT_JSON;
    const {privateKey}=generateKeyPairSync("rsa",{modulusLength:2048});
    process.env.FIREBASE_SERVICE_ACCOUNT_JSON=JSON.stringify({project_id:"test",client_email:"test@example.com",private_key:privateKey.export({type:"pkcs8",format:"pem"})});
    const sent:string[]=[];let failLegacy=true;
    globalThis.fetch=async(input,init)=>{
      const url=String(input);
      if(url==="https://oauth2.googleapis.com/token")return Response.json({access_token:"test",expires_in:3600});
      assert.ok(url.startsWith("https://fcm.googleapis.com/"));
      const message=JSON.parse(String(init?.body)).message;
      assert.equal(message.android.notification.channel_id,"attendance_alerts_v2");
      assert.equal(message.android.notification.sound,"notification");
      const target=message.fid??message.token;sent.push(target);
      if(target===fid)assert.equal(message.fid,fid);
      if(target===legacy&&failLegacy)return Response.json({error:{status:"UNAVAILABLE"}},{status:503});
      return Response.json({name:"accepted"});
    };
    try{
      const manual=await expect(request("notifications/send","POST",{title:"Test",body:"Test",imageUrl:"https://example.com/image.png"},browser));
      assert.equal(manual.recipients,1);assert.equal(manual.failed,1);
      const inbox=await expect(request("notifications?inbox=1","GET",undefined,browser));
      const preview=await expect(request("notifications?inbox=1&view=preview","GET",undefined,browser));
      assert.deepEqual(preview.rows,inbox.rows.slice(0,5));assert.equal(preview.unread,inbox.unread);
      await pushTest.test("leave requests validate proof, notify administrators, and send private decisions to employees",async()=>{
        const employeeToken="employee:"+"b".repeat(60);
        await expect(request("push/token","POST",{token:employeeToken,platform:"android"},newDevice));
        sent.length=0;
        await expect(request("notifications/send","POST",{title:"Targeted employee announcement",body:"Private audience",recipientIds:[alice.id]},browser));
        assert.deepEqual(sent,[employeeToken]);
        assert.ok(!(await expect(request("notifications","GET",undefined,browser))).some((row:any)=>row.title==="Targeted employee announcement"));
        await expect(request("notifications/send","POST",{title:"Empty audience",body:"Do not broadcast",recipientIds:[]},browser),422);
        const leaveInput={kind:"ordinary",start_day:"2026-12-01",end_day:"2026-12-02",reason:"Family appointment"};
        await expect(request("leaves","POST",{...leaveInput,kind:"sick"},newDevice),422);
        await expect(request("leaves","POST",leaveInput,browser),403);
        sent.length=0;
        const ordinary=await expect(request("leaves","POST",leaveInput,newDevice));
        assert.ok(sent.includes(fid));assert.ok(!sent.includes(employeeToken));
        assert.ok((await expect(request("leaves?all=1","GET",undefined,browser))).some((row:any)=>row.id===ordinary.id));
        await expect(request(`leaves/${ordinary.id}/review`,"POST",{approve:true,response:"Approved"},newDevice),403);
        sent.length=0;
        await expect(request(`leaves/${ordinary.id}/review`,"POST",{approve:true,response:"Approved"},browser));
        assert.deepEqual(sent,[employeeToken]);
        await expect(request(`leaves/${ordinary.id}/review`,"POST",{approve:false,response:"Rejected"},browser),409);
        const proof="data:application/pdf;base64,"+Buffer.from("%PDF-1.4 test").toString("base64");
        const sick=await expect(request("leaves","POST",{...leaveInput,start_day:"2026-12-03",end_day:"2026-12-04",kind:"sick",attachment_name:"proof.pdf",attachment_type:"application/pdf",attachment_data:proof},newDevice));
        assert.equal((await expect(request(`leaves/${sick.id}`,"GET",undefined,browser))).attachment_data,proof);
        await expect(request(`leaves/${sick.id}`,"GET",undefined,newDevice),403);
        sent.length=0;
        await expect(request(`leaves/${sick.id}/review`,"POST",{approve:false,response:"More evidence needed"},browser));
        assert.deepEqual(sent,[employeeToken]);
        for(const approve of [true,false]){
          sent.length=0;
          const correction=await expect(request("corrections","POST",{work_day:"2026-11-18",requested_in:"2026-11-18T06:00:00+03:00",requested_out:"2026-11-18T15:00:00+03:00",reason:"Please correct my attendance"},newDevice));
          assert.ok(sent.includes(fid));assert.ok(!sent.includes(employeeToken));
          sent.length=0;
          await expect(request('corrections/'+correction.id+'/review','POST',{approve,reason:approve?'Approved correction':'Rejected correction'},browser));
          assert.deepEqual(sent,[employeeToken]);
          const count=(await db.query('SELECT count(*)::int count FROM notifications')).rows[0].count;
          await expect(request('corrections/'+correction.id+'/review','POST',{approve,reason:'Repeated'},browser),409);
          assert.equal((await db.query('SELECT count(*)::int count FROM notifications')).rows[0].count,count);
        }
        for(const resolve of [true,false]){
          sent.length=0;
          const complaint=await expect(request('complaints','POST',{subject:'Notification test',message:'Please review'},newDevice));
          assert.ok(sent.includes(fid));assert.ok(!sent.includes(employeeToken));
          sent.length=0;
          await expect(request('complaints/'+complaint.id+'/review','POST',{resolve,response:resolve?'Resolved complaint':'Rejected complaint'},browser));
          assert.deepEqual(sent,[employeeToken]);
        }
        await db.query("INSERT INTO notifications(title,body,recipient_id) VALUES('Private admin message','Only owner',$1)",[owner.id]);
        await db.query("INSERT INTO notifications(title,body) VALUES('Legacy unscoped system message','Do not broadcast')");
        const employeeNotices=await expect(request("notifications","GET",undefined,newDevice));
        assert.ok(employeeNotices.some((row:any)=>row.title==="تمت الموافقة على الإجازة"));
        assert.ok(employeeNotices.some((row:any)=>row.title==="تم رفض طلب الإجازة"));
        assert.ok(employeeNotices.some((row:any)=>row.title==="Test"));
        assert.ok(!employeeNotices.some((row:any)=>["Private admin message","Legacy unscoped system message"].includes(row.title)));
        assert.ok(!employeeNotices.some((row:any)=>row.title==="طلب إجازة جديد"));
        const inbox=()=>expect(request("notifications?inbox=1","GET",undefined,newDevice));
        const before=await inbox();
        assert.equal(before.unread,employeeNotices.length);
        const notice=before.rows.find((row:any)=>row.destination==="leaves");
        assert.ok(notice);
        await expect(request("notifications/"+notice.id+"/read","PATCH",{},browser));
        await expect(request("notifications/"+notice.id,"DELETE",{},browser));
        assert.equal((await inbox()).unread,before.unread);
        await expect(request("notifications/"+notice.id+"/read","PATCH",{},newDevice));
        assert.equal((await inbox()).unread,before.unread-1);
        await expect(request("notifications/read-all","PATCH",{},newDevice));
        assert.equal((await inbox()).unread,0);
        await expect(request("notifications/"+notice.id,"DELETE",{},newDevice));
        assert.ok(!(await inbox()).rows.some((row:any)=>row.id===notice.id));
        await expect(request("push/token","DELETE",{token:employeeToken},newDevice));
      });
      sent.length=0;
      const policyId=(await one(db,"SELECT id FROM policies ORDER BY id DESC LIMIT 1")).id;
      await db.query("UPDATE projects SET start_time='09:00',end_time='18:00' WHERE id=$1",[B.id]);
      await db.query(`INSERT INTO attendance(user_id,work_day,in_at,out_at,in_project,policy_id) VALUES
        ($1,'2026-11-15','2026-11-15T06:00:00+03:00','2026-11-15T15:00:00+03:00',$2,$5),
        ($3,'2026-11-15','2026-11-15T09:00:00+03:00','2026-11-15T18:00:00+03:00',$4,$5)`,[owner.id,A.id,alice.id,B.id,policyId]);
      const reminderEmployeeToken="reminder:"+"c".repeat(60);
      await db.query("INSERT INTO push_tokens(user_id,token,platform) VALUES($1,$2,'android')",[alice.id,reminderEmployeeToken]);
      const time=new Date("2026-11-16T03:15:00Z");
      const first=await sendAttendanceReminders(db,"in",time);assert.equal(first.sent,1);assert.equal(first.failed,1);
      failLegacy=false;
      const retry=await sendAttendanceReminders(db,"in",time);assert.equal(retry.sent,1);
      assert.equal(sent.filter(x=>x===fid).length,1);assert.equal(sent.filter(x=>x===legacy).length,2);
      const again=await sendAttendanceReminders(db,"in",time);assert.equal(again.sent,0);
      sent.length=0;
      const later=await sendAttendanceReminders(db,"in",new Date("2026-11-16T06:10:00Z"));
      assert.equal(later.eligible,1);assert.deepEqual(sent,[reminderEmployeeToken]);
      const out=await sendAttendanceReminders(db,"out",new Date("2026-11-16T12:10:00Z"));assert.equal(out.sent,0);
      assert.equal((await sendAttendanceReminders(db,"in",new Date("2026-11-16T10:00:00Z"))).skipped,"outside_window");
      await db.query("INSERT INTO attendance(user_id,work_day,in_at,out_at,in_project,policy_id) VALUES($1,'2026-11-16','2026-11-16T09:00:00+03:00','2026-11-16T18:00:00+03:00',$2,$3)",[alice.id,B.id,policyId]);
      await db.query("INSERT INTO attendance(user_id,work_day,in_at,in_project,policy_id) VALUES($1,'2026-11-17','2026-11-17T06:00:00+03:00',$2,$3)",[alice.id,A.id,policyId]);
      sent.length=0;
      const missedIn=await sendAttendanceReminders(db,"in",new Date("2026-11-17T03:15:00Z"));
      assert.equal(missedIn.eligible,0);
      const alreadyCheckedIn=await sendAttendanceReminders(db,"in",new Date("2026-11-17T06:10:00Z"));
      assert.equal(alreadyCheckedIn.eligible,0);assert.equal(sent.length,0);
      sent.length=0;
      const missedOut=await sendAttendanceReminders(db,"out",new Date("2026-11-17T11:50:00Z"));
      assert.equal(missedOut.eligible,1);assert.deepEqual(sent,[reminderEmployeeToken]);
      await db.query("UPDATE attendance SET out_at='2026-11-17T12:00:00+03:00' WHERE user_id=$1 AND work_day='2026-11-17'",[alice.id]);
      sent.length=0;
      const afterCheckout=await sendAttendanceReminders(db,"out",new Date("2026-11-17T12:00:00Z"));
      assert.equal(afterCheckout.eligible,0);assert.equal(sent.length,0);
      delete process.env.FIREBASE_SERVICE_ACCOUNT_JSON;
      assert.equal((await request("notifications/send","POST",{title:"Test",body:"Test"},browser)).data.error,"push_not_configured");
    }finally{globalThis.fetch=originalFetch;if(originalAccount===undefined)delete process.env.FIREBASE_SERVICE_ACCOUNT_JSON;else process.env.FIREBASE_SERVICE_ACCOUNT_JSON=originalAccount;}
  });
  await t.test("auto-checkout waits six hours after project end even across midnight",async()=>{
    await db.query("UPDATE projects SET end_time='22:00' WHERE id=$1",[B.id]);
    const record=await one(db,`INSERT INTO attendance(user_id,work_day,in_at,in_project,policy_id)
      VALUES($1,'2026-12-06','2026-12-06T14:00:00+03:00',$2,(SELECT max(id) FROM policies)) RETURNING id`,[owner.id,B.id]);
    const deadline=new Date("2026-12-07T04:00:00+03:00");
    assert.equal((await autoCheckout(db,new Date(+deadline-1000))).closed,0);
    assert.equal((await autoCheckout(db,deadline)).closed,1);
    const closed=await one(db,"SELECT out_at,overtime_minutes,auto_closed FROM attendance WHERE id=$1",[record.id]);
    assert.equal(new Date(closed.out_at).toISOString(),new Date("2026-12-06T22:00:00+03:00").toISOString());
    assert.equal(closed.overtime_minutes,0);assert.equal(closed.auto_closed,true);
    const entry=await one(db,"SELECT detail FROM audit WHERE subject=$1 AND action='attendance_auto_checked_out'",[record.id]);
    assert.equal(entry.detail.auto_checkout_after,deadline.toISOString());
  });
  await audit(db,owner.id,"verified");await assert.rejects(db.query("DELETE FROM audit WHERE action='verified'"));
});
