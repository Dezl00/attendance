"use client";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { useState } from "react";
import { api,useData,localDateTime,type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
import { useSession } from "./session";
import { ActionForm,AdminPage,AuditList,Choices,EmployeePicker,Field,Grid,Pager,QueryState,types,useDebounced,useLabels,formatStamp } from "./admin-ui";

function PersonEditor({person,onSaved,onCancel,administrator=false}:{person?:Row;onSaved:(row:Row)=>void;onCancel:()=>void;administrator?:boolean}) {
  const t=useLabels();
  const [values,setValues]=useState<Row>(person?{name:person.name,employee_no:person.employee_no,phone:person.phone,employee_type:person.employee_type,active:person.active,role:person.role}:
    {name:"",employee_no:"",phone:"",employee_type:"worker",role:administrator?"admin":"employee",active:true});
  const [password,setPassword]=useState("");
  const set=(key:string,value:unknown)=>setValues(old=>({...old,[key]:value}));
  return <section className="admin-card"><h2>{t(person?"edit_employee":administrator?"add_admin":"add_employee")}</h2><ActionForm
    onSave={async()=>{const payload={...values};if(person?.role==="owner"){delete payload.role;delete payload.active;}if(password)payload.password=password;
      onSaved(await api("employees"+(person?"/"+person.id:""),person?"PATCH":"POST",payload));}}
    after={<button type="button" onClick={onCancel}>{t("cancel")}</button>}>
    <div className="admin-fields">
      {["name","employee_no","phone"].map(key=><Field key={key} label={t(key)}><input type={key==="phone"?"tel":"text"} inputMode={key==="phone"?"tel":undefined} placeholder={key==="phone"?"05XXXXXXXX أو +9665XXXXXXXX":undefined} dir={key==="name"?undefined:"ltr"} required maxLength={key==="phone"?34:160} value={values[key]} onChange={e=>set(key,e.target.value)}/></Field>)}
      <Field label={t("employee_type")}><Choices value={values.employee_type} values={types} onChange={v=>set("employee_type",v)}/></Field>
      {person?.role!=="owner"&&<><Field label={t("role")}><Choices value={values.role} values={["employee","admin"]} onChange={v=>set("role",v)}/></Field>
        <label className="admin-checkbox"><input type="checkbox" checked={values.active} onChange={e=>set("active",e.target.checked)}/>{t("active")}</label></>}
      <Field label={t(person?"reset_password":"password")}><input type="password" autoComplete="new-password" value={password} minLength={10} maxLength={128} required={!person} onChange={e=>setPassword(e.target.value)}/><small>{t(person?"no_change":"password_min")}</small></Field>
    </div>
  </ActionForm></section>;
}
export function People({administrators=false}:{administrators?:boolean}) {
  const t=useLabels(),router=useRouter();
  const [search,setSearch]=useState(""),[type,setType]=useState(""),[active,setActive]=useState(""),[page,setPage]=useState(1),[adding,setAdding]=useState(false);
  const term=useDebounced(search),query=useData<Row[]>("employees?"+new URLSearchParams({q:term,type,active,page:String(page),role:administrators?"admin":""}));
  return <AdminPage title={t(administrators?"administrators":"employees")} actions={<button className="admin-primary" type="button" onClick={()=>setAdding(true)}>{t(administrators?"add_admin":"add_employee")}</button>}>
    {adding&&<PersonEditor administrator={administrators} onCancel={()=>setAdding(false)} onSaved={row=>router.push("/admin/employees/"+row.id)}/>}
    <div className="admin-card admin-fields"><Field label={t("employee_search")}><input type="search" value={search} onChange={e=>{setSearch(e.target.value);setPage(1);}}/></Field>
      <Field label={t("employee_type")}><Choices all values={types} value={type} onChange={v=>{setType(v);setPage(1);}}/></Field>
      <Field label={t("status")}><select value={active} onChange={e=>{setActive(e.target.value);setPage(1);}}><option value="">{t("all")}</option><option value="true">{t("active")}</option><option value="false">{t("inactive")}</option></select></Field></div>
    <QueryState query={query}><Grid headers={["name","employee_no","phone","employee_type","role","status"].map(t)} rows={(query.data??[]).map(row=>[
      <Link key={row.id} href={"/admin/employees/"+row.id}>{row.name}</Link>,row.employee_no,<bdi key="phone">{row.phone}</bdi>,t(row.employee_type),t(row.role==="admin"?"admin_role":row.role),t(row.active?"active":"inactive"),
    ])}/><Pager page={page} setPage={setPage} more={query.data?.length===80}/></QueryState>
  </AdminPage>;
}
export function DeviceDetails({employee,protectedOwner=false}:{employee:string;protectedOwner?:boolean}) {
  const t=useLabels(),{locale}=useWorkspace(),query=useData<{devices:Row[];sessions:Row[]}>("employees/"+employee+"/devices");
  const [action,setAction]=useState("");
  return <section className="admin-card"><div className="admin-section-head"><h2>{t("devices")}</h2>{!protectedOwner&&<div className="admin-actions">
    <button type="button" onClick={()=>setAction("revoke")}>{t("revoke")}</button><button type="button" onClick={()=>setAction("unbind")}>{t("unbind")}</button></div>}</div>
    {action&&<ActionForm button="confirm" onSave={async()=>{await api("employees/"+employee+"/"+action,"POST");setAction("");query.reload();}} after={<button type="button" onClick={()=>setAction("")}>{t("cancel")}</button>}>
      <p>{t(action)} · {t("confirm_device")}</p></ActionForm>}
    <QueryState query={query}><p>{t("active_sessions")} · {query.data?.sessions.filter(s=>s.active).length??0}</p>
      <Grid headers={["label","platform","version","linked_at","last_seen","ip","status"].map(t)} rows={(query.data?.devices??[]).map(d=>[
        d.label,d.platform,d.version||"—",formatStamp(d.linked_at,locale),formatStamp(d.last_seen,locale),<bdi key={d.id}>{d.ip||"—"}</bdi>,t(d.unbound_at?"unlinked":"linked"),
      ])}/><h3>{t("sessions")}</h3><Grid headers={["created_at","expires_at","revoked_at","status"].map(t)} rows={(query.data?.sessions??[]).map(s=>[
        formatStamp(s.created_at,locale),formatStamp(s.expires_at,locale),formatStamp(s.revoked_at,locale),t(s.active?"active":"inactive"),
      ])}/>
    </QueryState></section>;
}
function AttendanceHistory({employee}:{employee:string}) {
  const t=useLabels(),{locale}=useWorkspace(),[page,setPage]=useState(1);
  const query=useData<Row[]>("attendance/history?employee="+employee+"&page="+page);
  const late=query.data?.some(row=>row.late_minutes!==null);
  return <QueryState query={query}><Grid headers={["work_day","in_at","out_at","in_project","out_project","net_minutes",...(late?["late_minutes"]:[]),"corrected","record_id"].map(t)} rows={(query.data??[]).map(r=>[
    r.work_day,formatStamp(r.in_at,locale),formatStamp(r.out_at,locale),r.in_project,r.out_project,r.net_minutes,...(late?[r.late_minutes]:[]),t(r.corrected?"yes":"no"),
    <Link key={r.id} href={"/admin/adjustments?employee="+employee+"&record="+r.id}>{t("adjustments")}</Link>,
  ])}/><Pager page={page} setPage={setPage} more={query.data?.length===80}/></QueryState>;
}
function CorrectAttendance({employee}:{employee:string}) {
  const t=useLabels(),{today}=useWorkspace(),[day,setDay]=useState(today),[inTime,setIn]=useState(""),[outTime,setOut]=useState(""),[reason,setReason]=useState("");
  return <ActionForm button="correction_submit" onSave={async()=>{await api("corrections","POST",{user_id:employee,work_day:day,requested_in:localDateTime(inTime),requested_out:localDateTime(outTime),reason});setReason("");}}>
    <div className="admin-fields"><Field label={t("work_day")}><input lang="en" dir="ltr" type="date" max={today} value={day} required onChange={e=>setDay(e.target.value)}/></Field>
      <Field label={t("requested_in")}><input type="datetime-local" required value={inTime} onChange={e=>setIn(e.target.value)}/></Field>
      <Field label={t("requested_out")}><input type="datetime-local" min={inTime} value={outTime} onChange={e=>setOut(e.target.value)}/></Field></div>
      <Field label={t("reason")}><textarea required minLength={3} maxLength={800} value={reason} onChange={e=>setReason(e.target.value)}/></Field></ActionForm>;
}
export function PersonDetail({id}:{id:string}) {
  const t=useLabels(),{locale}=useWorkspace(),{user}=useSession(),query=useData<Row>("employees/"+id),[editing,setEditing]=useState(false);
  const person=query.data,protectedOwner=person?.role==="owner"&&person.id!==user.id;
  return <AdminPage title={person?.name??t("details")} actions={<Link className="admin-link-button" href="/admin/employees">{t("employees")}</Link>}><QueryState query={query}>{person&&<>
    <section className="admin-card"><div className="admin-section-head"><h2>{t("profile")}</h2>{!protectedOwner&&<button onClick={()=>setEditing(true)}>{t("edit_detail")}</button>}</div>
      <dl className="admin-fields">{["employee_no","phone","employee_type","role","created_at","last_login"].map(key=><div key={key}><dt>{t(key)}</dt><dd>{key.endsWith("_at")||key==="last_login"?formatStamp(person[key],locale):["role","employee_type"].includes(key)?t(person[key]==="admin"?"admin_role":person[key]):<bdi>{person[key]}</bdi>}</dd></div>)}</dl>
      <nav className="admin-links"><Link href={"/admin/reports?type=employee&employee="+id}>{t("employee_report")}</Link><Link href={"/admin/reviews?employee="+id}>{t("corrections")}</Link></nav></section>
    {editing&&<PersonEditor person={person} onCancel={()=>setEditing(false)} onSaved={()=>{setEditing(false);query.reload();}}/>}
    <DeviceDetails employee={id} protectedOwner={protectedOwner}/>
    <section className="admin-card"><h2>{t("history")}</h2><AttendanceHistory employee={id}/><details><summary>{t("attendance_adjust")}</summary><CorrectAttendance employee={id}/></details></section>
    <section className="admin-card"><h2>{t("audit")}</h2><AuditList employee={id}/></section>
  </>}</QueryState></AdminPage>;
}
export function DevicesPage() {
  const t=useLabels(),params=useSearchParams(),[employee,setEmployee]=useState(params.get("employee")??""),{user}=useSession();
  const person=useData<Row>(employee?"employees/"+employee:null);
  return <AdminPage title={t("devices")}><div className="admin-card"><EmployeePicker value={employee} onChange={setEmployee}/></div>
    {employee&&<DeviceDetails key={employee} employee={employee} protectedOwner={person.data?.role==="owner"&&employee!==user.id}/>}</AdminPage>;
}
