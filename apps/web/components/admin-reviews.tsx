"use client";
import { useState } from "react";
import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { api,useData,type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
import { ActionForm,AdminPage,Choices,EmployeePicker,Field,Grid,Pager,QueryState,formatStamp,useLabels } from "./admin-ui";

function ReviewForm({section,id,after}:{section:string;id:string;after:()=>void}) {
  const t=useLabels(),[approve,setApprove]=useState("approve"),[reason,setReason]=useState("");
  return <ActionForm button="confirm" onSave={async()=>{await api(section+"/"+id+"/review","POST",{approve:approve==="approve",reason});after();}}>
    <div className="admin-fields"><Field label={t("decision")}><Choices value={approve} onChange={setApprove} values={["approve","reject"]}/></Field>
      <Field label={t("reason_decision")}><input required maxLength={800} value={reason} onChange={e=>setReason(e.target.value)}/></Field></div></ActionForm>;
}
export function ReviewsPage() {
  const t=useLabels(),{locale}=useWorkspace(),params=useSearchParams(),employee=params.get("employee");
  const [correctionPage,setCorrectionPage]=useState(1),[eventPage,setEventPage]=useState(1),[showAll,setShowAll]=useState(false);
  const corrections=useData<Row[]>("corrections?all=1&page="+correctionPage),events=useData<Row[]>("events?review=1&page="+eventPage);
  const list=(corrections.data??[]).filter(c=>(!employee||c.user_id===employee)&&(showAll||c.status==="review"));
  return <AdminPage title={t("reviews")}>
    <section className="admin-card"><div className="admin-section-head"><h2>{t("approval_queue")}</h2><label className="admin-checkbox"><input type="checkbox" checked={showAll} onChange={e=>setShowAll(e.target.checked)}/>{t("history_all")}</label></div>
    <QueryState query={corrections}><Grid headers={["name","work_day","requested_in","requested_out","reason","status","decision"].map(t)} rows={list.map(c=>[
      <Link key={c.id} href={"/admin/employees/"+c.user_id}>{c.name}</Link>,c.work_day,formatStamp(c.requested_in,locale),formatStamp(c.requested_out,locale),c.reason,t(c.status),
      c.status==="review"?<ReviewForm key={c.id} section="corrections" id={c.id} after={corrections.reload}/>:c.response,
    ])}/><Pager page={correctionPage} setPage={setCorrectionPage} more={corrections.data?.length===80}/></QueryState></section>
    <section className="admin-card"><h2>{t("offline_events")}</h2><QueryState query={events}>
      <Grid headers={["name","kind","client_at","received_at","project","accuracy","distance","reason","decision"].map(t)} rows={(events.data??[]).map(e=>[
        e.name,t(e.kind),formatStamp(e.client_at,locale),formatStamp(e.received_at,locale),e.project,e.accuracy,e.distance==null?"—":Math.round(e.distance),t(e.reason),
        <ReviewForm key={e.id} section="events" id={e.id} after={events.reload}/>,
      ])}/><Pager page={eventPage} setPage={setEventPage} more={events.data?.length===80}/></QueryState></section>
  </AdminPage>;
}
export function AdjustmentsPage() {
  const t=useLabels(),params=useSearchParams(),[employee,setEmployee]=useState(params.get("employee")??""),[record,setRecord]=useState(params.get("record")??"");
  const [kind,setKind]=useState("warning"),[amount,setAmount]=useState(0),[reason,setReason]=useState(""),[page,setPage]=useState(1),[historyPage,setHistoryPage]=useState(1);
  const policy=useData<Row>("policy"),records=useData<Row[]>(employee?"attendance/history?employee="+employee+"&page="+historyPage:null),query=useData<Row[]>("adjustments?page="+page);
  const options=["warning","deduction","overtime"].filter(k=>k==="overtime"?policy.data?.overtime!=="record":policy.data?.late_enabled && policy.data[k==="warning"?"warnings":"deductions"]);
  const allowed=policy.data&&options.includes(kind);
  return <AdminPage title={t("adjustments")}><section className="admin-card"><h2>{t("add")}</h2><QueryState query={policy}><ActionForm disabled={!allowed} onSave={async()=>{
    await api("adjustments","POST",{record_id:record,kind,amount:kind==="warning"?0:amount,reason});setReason("");query.reload();
  }}>
    <EmployeePicker value={employee} required onChange={id=>{setEmployee(id);setRecord("");setHistoryPage(1);}}/>
    <div className="admin-fields"><Field label={t("record_id")}><select required value={record} onChange={e=>setRecord(e.target.value)}><option value="">{t("select")}</option>
      {record&&!records.data?.some(r=>r.id===record)&&<option value={record}>{record}</option>}{(records.data??[]).map(r=><option key={r.id} value={r.id}>{r.work_day} · {r.in_project}</option>)}</select></Field>
      <Field label={t("kind")}><Choices values={["warning","deduction","overtime"]} value={kind} onChange={setKind}/></Field>
      {kind!=="warning"&&<Field label={t(kind==="deduction"?"price":"overtime_minutes")}><input lang="en" type="number" min={0} max={10000000} step={kind==="deduction"?"0.01":"1"} required value={amount} onChange={e=>setAmount(Number(e.target.value))}/></Field>}</div>
    {employee&&<Pager page={historyPage} setPage={setHistoryPage} more={records.data?.length===80}/>}
    {!allowed&&<p role="status">{t("policy_disabled")}</p>}
    <Field label={t("reason")}><textarea value={reason} required maxLength={160} onChange={e=>setReason(e.target.value)}/></Field>
  </ActionForm></QueryState></section>
    <QueryState query={query}><Grid headers={["name","kind","amount","reason","status","decision"].map(t)} rows={(query.data??[]).map(j=>[
      j.name,t(j.kind),j.kind==="warning"?"—":j.amount,j.reason,t(j.status),j.status==="review"?<ReviewForm key={j.id} section="adjustments" id={j.id} after={query.reload}/>:"—",
    ])}/><Pager page={page} setPage={setPage} more={query.data?.length===80}/></QueryState>
  </AdminPage>;
}
