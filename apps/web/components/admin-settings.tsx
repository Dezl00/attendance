"use client";
import {RuleFields,PlanningPanel} from "./work-settings";
import Link from "next/link";
import { useState } from "react";
import { api,useData,type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
import { ActionForm,AdminPage,AuditList,Choices,EmployeePicker,Field,Grid,Pager,QueryState,formatStamp,useLabels } from "./admin-ui";

function PolicyForm({initial,onSaved}:{initial:Row;onSaved:()=>void}) {
  const t=useLabels(),[value,setValue]=useState<Row>({...initial,reason:""});
  const set=(key:string,v:unknown)=>setValue(prev=>({...prev,[key]:v}));
  return <ActionForm onSave={async()=>{
    const payload=value;
    await api("policy","PATCH",payload);onSaved();
  }}><div className="admin-fields">
    {["late_enabled","grace_enabled","warnings","deductions"].map(key=><label key={key} className="admin-checkbox"><input type="checkbox" checked={value[key]} disabled={key!=="late_enabled"&&!value.late_enabled} onChange={e=>set(key,e.target.checked)}/>{t(key)}</label>)}
    <Field label={t("grace_minutes")}><input lang="en" type="number" min={0} max={540} required disabled={!value.late_enabled||!value.grace_enabled} value={value.grace_minutes} onChange={e=>set("grace_minutes",Number(e.target.value))}/></Field>
    <Field label={t("max_accuracy")}><input lang="en" type="number" min={1} max={1000} required value={value.max_accuracy} onChange={e=>set("max_accuracy",Number(e.target.value))}/></Field>
    <Field label={t("overtime")}><Choices values={["record","automatic","approval"]} value={value.overtime} onChange={v=>set("overtime",v)}/></Field></div>
    <RuleFields value={value} set={set}/>
    <Field label={t("reason")}><textarea value={value.reason} required maxLength={160} onChange={e=>set("reason",e.target.value)}/></Field></ActionForm>;
}
export function PolicyPage() {
  const t=useLabels(),{locale}=useWorkspace(),query=useData<Row>("policy"),[page,setPage]=useState(1),history=useData<Row[]>("policy/history?page="+page);
  return <AdminPage title={t("policy")} actions={<Link className="admin-link-button" href="/admin/reports?type=late_history">{t("late_history")}</Link>}>
    <section className="admin-card"><h2>{t("current_policy")}</h2><QueryState query={query}>{query.data&&<PolicyForm key={query.data.id} initial={query.data} onSaved={()=>{query.reload();history.reload();}}/>}</QueryState></section>
    {query.data&&<PlanningPanel policy={query.data}/>}
    <section className="admin-card"><h2>{t("history_policy")}</h2><QueryState query={history}>
      <Grid headers={["version","effective_at","late_enabled","grace_enabled","grace_minutes","overtime","reason"].map(t)} rows={(history.data??[]).map(p=>[
        p.id,formatStamp(p.effective_at,locale),t(p.late_enabled?"yes":"no"),t(p.grace_enabled?"yes":"no"),p.grace_minutes,t(p.overtime),p.reason,
      ])}/><Pager page={page} setPage={setPage} more={history.data?.length===80}/></QueryState></section>
  </AdminPage>;
}
export function AuditPage() {
  const t=useLabels(),[employee,setEmployee]=useState("");
  return <AdminPage title={t("audit")}><section className="admin-card"><EmployeePicker value={employee} onChange={setEmployee}/></section><AuditList key={employee} employee={employee}/></AdminPage>;
}
export function ExceptionsPage() {
  const t=useLabels(),{today}=useWorkspace(),[page,setPage]=useState(1),query=useData<Row[]>("exceptions?page="+page);
  const [employee,setEmployee]=useState(""),[day,setDay]=useState(today),[kind,setKind]=useState("leave"),[reason,setReason]=useState("");
  return <AdminPage title={t("exceptions")}><section className="admin-card"><h2>{t("add")}</h2><ActionForm onSave={async()=>{
    await api("exceptions","POST",{user_id:employee,work_day:day,kind,reason});setReason("");query.reload();
  }}><EmployeePicker value={employee} onChange={setEmployee} required/>
    <div className="admin-fields"><Field label={t("work_day")}><input lang="en" dir="ltr" type="date" required value={day} onChange={e=>setDay(e.target.value)}/></Field>
      <Field label={t("kind")}><Choices values={["leave","friday_work"]} value={kind} onChange={setKind}/></Field></div>
    <Field label={t("reason")}><textarea value={reason} maxLength={160} required onChange={e=>setReason(e.target.value)}/></Field>
  </ActionForm></section><QueryState query={query}><Grid headers={["name","work_day","kind","reason"].map(t)} rows={(query.data??[]).map(x=>[
    <Link key={x.user_id} href={"/admin/employees/"+x.user_id}>{x.name}</Link>,String(x.work_day).slice(0,10),t(x.kind),x.reason,
  ])}/><Pager page={page} setPage={setPage} more={query.data?.length===80}/></QueryState></AdminPage>;
}
