"use client";
import { SearchSelect } from "./search-select";
import { useState } from "react";
import Link from "next/link";
import { useRouter,useSearchParams } from "next/navigation";
import { api,useData,type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
import { ActionForm,AdminPage,Choices,EmployeePicker,Field,Grid,Pager,QueryState,formatStamp,useDebounced,useLabels } from "./admin-ui";
import { dateOf,format } from "../lib/schedule";
import { useReviewDecision } from "./review-decision";
import "./admin-reviews.css";

function ReviewForm({section,id,after}:{section:string;id:string;after:()=>void}) {
  const t=useLabels(),[approve,setApprove]=useState("approve"),[reason,setReason]=useState("");
  return <ActionForm button="confirm" onSave={async()=>{await api(section+"/"+id+"/review","POST",{approve:approve==="approve",reason});after();}}>
    <div className="admin-fields"><Field label={t("decision")}><Choices value={approve} onChange={setApprove} values={["approve","reject"]}/></Field>
      <Field label={t("reason_decision")}><input required maxLength={800} value={reason} onChange={e=>setReason(e.target.value)}/></Field></div></ActionForm>;
}
type Status="review"|"approved"|"rejected"|"all";
type Correction={
  id:string;user_id:string;name:string;work_day:string;reason:string;status:Exclude<Status,"all">;response:string|null;
  requested_in:string|null;requested_out:string|null;old_in:string|null;old_out:string|null;
  created_at:string;reviewed_at:string|null;reviewer_name:string|null;
};
type Corrections={rows:Correction[];counts:Record<Exclude<Status,"all">,number>;more:boolean};
const tones={review:"warn",approved:"good",rejected:"bad"};
const statusNames:Record<Status,[string,string]>={review:["قيد المراجعة","Pending"],approved:["مقبولة","Approved"],rejected:["مرفوضة","Rejected"],all:["الكل","All"]};

export function ReviewsPage() {
  const {locale}=useWorkspace(),ar=locale==="ar",params=useSearchParams(),router=useRouter(),employee=params.get("employee");
  const [status,setStatus]=useState<Status>("review"),[search,setSearch]=useState(""),[page,setPage]=useState(1);
  const q=useDebounced(search.trim());
  const query=useData<Corrections>("corrections?"+new URLSearchParams({all:"1",view:"page",status,q,page:String(page),...(employee?{employee}:{})}));
  const review=useReviewDecision(query.reload);
  const counts=query.data?.counts;
  const time=(value:string,day:string)=>{
    const at=new Date(value),zone={timeZone:"Asia/Riyadh"} as const;
    const clock=new Intl.DateTimeFormat(ar?"ar-SA-u-nu-latn":"en-GB",{...zone,hour:"numeric",minute:"2-digit",hour12:true}).format(at);
    // Night shifts can end on the next day.
    const date=new Intl.DateTimeFormat("en-CA",zone).format(at);
    return date===day?clock:clock+" ("+date.slice(5)+")";
  };
  const Time=({title,before,after,day}:{title:string;before:string|null;after:string|null;day:string})=><div>
    <dt>{title}</dt>
    <dd>{after?<>{before&&<s aria-label={(ar?"المسجل ":"Recorded ")+time(before,day)}>{time(before,day)}</s>}<span>{time(after,day)}</span></>
      :<><span>{before?time(before,day):"—"}</span><em>{ar?"بدون تغيير":"No change"}</em></>}</dd>
  </div>;
  return <AdminPage title={ar?"طلبات التصحيح":"Correction requests"}>
    <div className="corrections">
      <div className="corrections-bar">
        <div className="corrections-tabs" role="group" aria-label={ar?"حالة الطلب":"Request status"}>{(["review","approved","rejected","all"] as Status[]).map(key=>
          <button type="button" key={key} aria-pressed={status===key} onClick={()=>{setStatus(key);setPage(1);}}>
            {statusNames[key][ar?0:1]}{counts&&<b>{key==="all"?counts.review+counts.approved+counts.rejected:counts[key]}</b>}
          </button>)}</div>
        <input type="search" value={search} maxLength={80} onChange={e=>{setSearch(e.target.value);setPage(1);}} aria-label={ar?"بحث باسم الموظف":"Search by employee name"} placeholder={ar?"بحث باسم الموظف":"Search by employee name"}/>
      </div>
      {employee&&<div><button type="button" onClick={()=>router.replace("/admin/reviews")}>{ar?"طلبات موظف واحد · عرض الكل ✕":"One employee · show all ✕"}</button></div>}
      <QueryState query={query}>{query.data&&<>
        {!query.data.rows.length?<p className="dash-panel corrections-empty">{status==="review"&&!q?(ar?"لا توجد طلبات بانتظار المراجعة":"Nothing waiting for review"):(ar?"لا توجد طلبات مطابقة":"No matching requests")}</p>:
        <div className="corrections-grid">{query.data.rows.map(r=><article className="dash-panel correction" key={r.id}>
          <div className="correction-head">
            <span className="correction-avatar" aria-hidden="true">{r.name.trim().slice(0,1)}</span>
            <div><Link href={"/admin/employees/"+r.user_id}>{r.name}</Link><small>{format(dateOf(r.work_day),locale,{weekday:"long",day:"numeric",month:"long",year:"numeric"})}</small></div>
            <span className={"home-badge tone-"+tones[r.status]}>{statusNames[r.status][ar?0:1]}</span>
          </div>
          <dl className="correction-times">
            <Time title={ar?"الحضور":"Check in"} before={r.old_in} after={r.requested_in} day={r.work_day}/>
            <Time title={ar?"الانصراف":"Check out"} before={r.old_out} after={r.requested_out} day={r.work_day}/>
          </dl>
          <p>{r.reason}</p>
          <span className="correction-meta">{ar?"أُرسل ":"Sent "}{formatStamp(r.created_at,locale)}</span>
          {r.status!=="review"&&<span className="correction-meta">{[r.reviewer_name,r.reviewed_at&&formatStamp(r.reviewed_at,locale),r.response].filter(Boolean).join(" · ")}</span>}
          {r.status==="review"&&<div className="correction-actions">
            <button type="button" className="home-button primary" disabled={review.busy} onClick={()=>review.approve({id:r.id,name:r.name,type:"corrections"})}>{ar?"موافقة":"Approve"}</button>
            <button type="button" className="home-button" disabled={review.busy} onClick={()=>review.reject({id:r.id,name:r.name,type:"corrections"})}>{ar?"رفض":"Reject"}</button>
          </div>}
        </article>)}</div>}
        <Pager page={page} setPage={setPage} more={query.data.more}/>
      </>}</QueryState>
      {review.dialog}
    </div>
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
    <div className="admin-fields"><Field label={t("record_id")}><SearchSelect required value={record} onChange={e=>setRecord(e.target.value)}><option value="">{t("select")}</option>
      {record&&!records.data?.some(r=>r.id===record)&&<option value={record}>{record}</option>}{(records.data??[]).map(r=><option key={r.id} value={r.id}>{r.work_day} · {r.in_project}</option>)}</SearchSelect></Field>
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
