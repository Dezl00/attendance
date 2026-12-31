"use client";
import { SearchSelect } from "./search-select";
import { useRef,useState } from "react";
import Link from "next/link";
import { useRouter,useSearchParams } from "next/navigation";
import { api,useData,type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
import { ActionForm,AdminPage,Choices,EmployeePicker,Field,Grid,Pager,QueryState,formatStamp,useLabels } from "./admin-ui";
import { dateOf,format } from "../lib/schedule";
import { useReviewDecision } from "./review-decision";
import { RequestsPage,RowActions,statusNames,tones,useDetails,type Column,type Details } from "./requests-ui";

function ReviewForm({section,id,after}:{section:string;id:string;after:()=>void}) {
  const t=useLabels(),[approve,setApprove]=useState("approve"),[reason,setReason]=useState("");
  return <ActionForm button="confirm" onSave={async()=>{await api(section+"/"+id+"/review","POST",{approve:approve==="approve",reason});after();}}>
    <div className="admin-fields"><Field label={t("decision")}><Choices value={approve} onChange={setApprove} values={["approve","reject"]}/></Field>
      <Field label={t("reason_decision")}><input required maxLength={800} value={reason} onChange={e=>setReason(e.target.value)}/></Field></div></ActionForm>;
}
type Correction={
  id:string;user_id:string;name:string;work_day:string;reason:string;status:"review"|"approved"|"rejected";response:string|null;
  requested_in:string|null;requested_out:string|null;old_in:string|null;old_out:string|null;
  created_at:string;reviewed_at:string|null;reviewer_name:string|null;
};

export function ReviewsPage() {
  const {locale}=useWorkspace(),ar=locale==="ar",params=useSearchParams(),router=useRouter(),employee=params.get("employee");
  const reload=useRef(()=>{});
  const review=useReviewDecision(()=>reload.current()),details=useDetails(review);
  const time=(value:string,day:string)=>{
    const at=new Date(value),zone={timeZone:"Asia/Riyadh"} as const;
    const clock=new Intl.DateTimeFormat(ar?"ar-SA-u-nu-latn":"en-GB",{...zone,hour:"numeric",minute:"2-digit",hour12:true}).format(at);
    // Night shifts can end on the next day.
    const date=new Intl.DateTimeFormat("en-CA",zone).format(at);
    return date===day?clock:clock+" ("+date.slice(5)+")";
  };
  const change=(before:string|null,after:string|null,day:string)=>after
    ?<>{before&&<s aria-label={(ar?"المسجل ":"Recorded ")+time(before,day)}>{time(before,day)}</s>}<span>{time(after,day)}</span></>
    :<><span>{before?time(before,day):"—"}</span> <em>{ar?"بدون تغيير":"unchanged"}</em></>;
  const state=(r:Correction)=><span className={"home-badge tone-"+tones[r.status]}>{statusNames[r.status][ar?0:1]}</span>;
  const date=(r:Correction)=>format(dateOf(r.work_day),locale,{weekday:"short",day:"numeric",month:"short"});
  const about=(r:Correction):Details=>({
    title:r.name,
    pending:r.status==="review"?{id:r.id,name:r.name,type:"corrections"}:undefined,
    fields:[
      [ar?"الحالة":"Status",state(r)],
      [ar?"اليوم":"Day",format(dateOf(r.work_day),locale,{weekday:"long",day:"numeric",month:"long",year:"numeric"})],
      [ar?"الحضور":"Check in",change(r.old_in,r.requested_in,r.work_day)],
      [ar?"الانصراف":"Check out",change(r.old_out,r.requested_out,r.work_day)],
      [ar?"السبب":"Reason",r.reason],
      [ar?"أُرسل":"Sent",formatStamp(r.created_at,locale)],
      ...(r.status==="review"?[]:[
        [ar?"المراجع":"Reviewer",[r.reviewer_name,r.reviewed_at&&formatStamp(r.reviewed_at,locale)].filter(Boolean).join(" · ")||"—"],
        [ar?"الرد":"Response",r.response||"—"],
      ] as Details["fields"]),
    ],
  });
  const columns:Column<Correction>[]=[
    {title:ar?"الموظف":"Employee",width:"auto",cell:r=><><Link className="cell-line" href={"/admin/employees/"+r.user_id}>{r.name}</Link><span className="cell-sub">{date(r)}</span></>},
    {title:ar?"اليوم":"Day",width:"130px",wide:true,cell:date},
    {title:ar?"الحضور":"Check in",width:"150px",wide:true,cell:r=>change(r.old_in,r.requested_in,r.work_day)},
    {title:ar?"الانصراف":"Check out",width:"150px",wide:true,cell:r=>change(r.old_out,r.requested_out,r.work_day)},
    {title:ar?"السبب":"Reason",width:"22%",wide:true,cell:r=><span className="cell-line">{r.reason}</span>},
    {title:ar?"الحالة":"Status",width:"120px",wide:true,cell:state},
  ];
  return <RequestsPage<Correction> title={ar?"طلبات التصحيح":"Correction requests"} resource="corrections" extra={employee?{employee}:undefined}
    columns={columns} reloadRef={reload} empty={ar?"لا توجد طلبات":"No requests"}
    actions={r=><RowActions details={about(r)} review={review} open={details.open}/>} dialogs={<>{details.dialog}{review.dialog}</>}>
    {employee&&<div><button type="button" onClick={()=>router.replace("/admin/reviews")}>{ar?"طلبات موظف واحد · عرض الكل ✕":"One employee · show all ✕"}</button></div>}
  </RequestsPage>;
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
