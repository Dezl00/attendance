"use client";
import {useState} from "react";
import {Bookmark} from "lucide-react";
import {Modal} from "./requests-ui";
import {api,useData,type Row} from "../lib/client";
import {useWorkspace} from "./workspace";
import {useSession} from "./session";
import {duration,reportLabel} from "../lib/report-labels";
import {ActionForm,Field,Grid,QueryState} from "./admin-ui";
import {SearchSelect} from "./search-select";

export function useReportText(){
  const {locale}=useWorkspace();
  return {l:(ar:string,en:string)=>locale==="ar"?ar:en,label:(k:string)=>reportLabel(k,locale)};
}
export function Pick({name,value,items,change,all=false}:{name:string;value:string;items:string[][];change:(v:string)=>void;all?:boolean}){
  const {l}=useReportText();
  return <Field label={name}><SearchSelect value={value||""} onChange={e=>change(e.target.value)}>
    {all&&<option value="">{l("الكل","All")}</option>}
    {items.map(([key,text])=><option key={key} value={key}>{text}</option>)}
  </SearchSelect></Field>;
}
export function Multi({name,value,items,change}:{name:string;value:string;items:Row[];change:(v:string)=>void}){
  const {l}=useReportText(),ids=value?value.split(","):[];
  return <div className="rp-multi"><Pick name={name} value="" change={v=>change(v?[...ids,v].join(","):"")}
    items={[["",ids.length?l("إضافة اختيار","Add selection"):l("الكل","All")],...items.filter(r=>!ids.includes(r.id)).map(r=>[r.id,r.name])]}/>
    {ids.map(id=><button key={id} type="button" onClick={()=>change(ids.filter(x=>x!==id).join(","))}>{items.find(r=>r.id===id)?.name??"…"} ×</button>)}
  </div>;
}
export function Saved({parameters,apply}:{parameters:Record<string,string>;apply:(p:Record<string,string>)=>void}){
  const {l}=useReportText(),[open,toggle]=useState(false),q=useData<Row[]>("saved-reports"),[name,setName]=useState("");
  return <div className="rp-saved">
    {q.data?.map(r=><button type="button" key={r.id} onClick={()=>apply(r.parameters)}><Bookmark size={14} aria-hidden="true"/>{r.name}</button>)}
    <button type="button" className="rp-save" onClick={()=>toggle(true)}>{q.data?.length?l("إدارة المحفوظات","Manage saved"):l("حفظ الفلتر الحالي","Save this filter")}</button>
    {open&&<Modal label={l("التقارير المحفوظة","Saved reports")} onClose={()=>toggle(false)}>
      <ActionForm disabled={!name.trim()} onSave={async()=>{await api("saved-reports","POST",{name,parameters});setName("");q.reload();}}>
        <Field label={l("اسم الفلتر الحالي","Current filter name")}><input required maxLength={80} value={name} onChange={e=>setName(e.target.value)}/></Field>
      </ActionForm>
      <QueryState query={q}>{q.data?.map(r=><div className="rp-saved-row" key={r.id}><span>{r.name}</span>
        <ActionForm children={null} button={l("حذف","Delete")} onSave={async()=>{await api("saved-reports","POST",{remove:r.id});q.reload();}}/></div>)}</QueryState>
    </Modal>}
  </div>;
}
export function Payroll({from,to,select}:{from:string;to:string;select:(v:Row)=>void}){
  const {l}=useReportText(),{user}=useSession(),{today}=useWorkspace(),[reason,setReason]=useState("");
  const q=useData<Row>("payroll?starts="+from+"&ends="+to),p=q.data;
  const states:Record<string,string>={review:l("قيد المراجعة","In review"),open:l("مفتوحة","Open"),closed:l("مقفلة","Closed"),reopened:l("أعيد فتحها","Reopened")};
  const checks:Record<string,string>={missing:l("دون انصراف","Open shifts"),automatic:l("انصراف تلقائي","Automatic exits"),corrections:l("تصحيحات","Corrections"),adjustments:l("تسويات","Adjustments"),leaves:l("إجازات","Leave"),events:l("بصمات","Punches")};
  const action=p?.state==="closed"?"reopen":p?.state==="review"?"close":"review";
  return <div className="rp-payroll">
    <QueryState query={q}>{p&&<>
      <p><strong dir="ltr">{from} — {to}</strong> <span className="home-badge">{states[p.state]}</span></p>
      <div className="rp-checks">{Object.entries(checks).map(([k,label])=><span key={k}>{label} <b>{p.issues[k]}</b></span>)}</div>
      <p className="muted">{l("الإغلاق يثبّت سجلات جميع الموظفين في الفترة بصرف النظر عن الفلاتر. راجع الانصراف التلقائي قبل الإغلاق.","Closing freezes all employees in the period regardless of filters. Review automatic exits first.")}</p>
      {to>=today&&<p>{l("الإغلاق متاح بعد انتهاء آخر يوم.","Closing is available after the last day ends.")}</p>}
      {action==="reopen"&&user.role!=="owner"?<p>{l("يمكن للمالك فقط إعادة الفتح.","Only the owner can reopen.")}</p>:
        <ActionForm disabled={action==="close"&&p.blocked} button={action==="review"?l("بدء المراجعة","Start review"):action==="close"?l("إقفال الفترة","Close period"):l("إعادة فتح الفترة","Reopen period")} onSave={async()=>{
          await api("payroll","POST",{starts:from,ends:to,action,reason});setReason("");q.reload();select({from,to});
        }}><Field label={l("سبب الإجراء","Reason for change")}><input required value={reason} maxLength={300} onChange={e=>setReason(e.target.value)}/></Field></ActionForm>}
      {p.history.length>0&&<Grid headers={[l("الفترة","Period"),l("الحالة","State"),l("المسؤول","Actor"),l("السبب","Reason")]} rows={p.history.map((r:Row)=>[<button dir="ltr" key={r.starts} onClick={()=>select({from:r.starts,to:r.ends})}>{r.starts} — {r.ends}</button>,states[r.state],r.name,r.reason])}/>}
    </>}</QueryState></div>;
}

export function ReportCharts({charts,select}:{charts:Row;select:(patch:Row)=>void}){
  const {l,label}=useReportText(),[tab,setTab]=useState("days"),[focus,setFocus]=useState<number|null>(null);
  const tabs={days:l("الحضور اليومي","Daily attendance"),projects:l("المشاريع","Projects"),status:l("الحالات","Statuses"),hours:l("ساعات العمل","Working hours")};
  const series:Row[]=charts[tab==="hours"?"days":tab],key=tab==="hours"?"hours":tab==="days"?"present":"count";
  const max=Math.max(1,...series.map(x=>x[key])),item=series[focus??series.length-1];
  const describe=(r:Row)=>[tab==="status"?label(r.name):r.name,key==="hours"?duration(r.hours):r[key]].join(" · ");
  return <details className="admin-card rp-plot" open><summary>{l("تحليل الفترة","Period analysis")}</summary>
    <div className="rp-line"><div className="admin-actions">{Object.entries(tabs).map(([k,v])=><button key={k} aria-pressed={tab===k} onClick={()=>{setTab(k);setFocus(null);}}>{v}</button>)}</div>
    <bdi>{item&&describe(item)}</bdi></div>
    <div className="rp-bars" dir="ltr" onMouseLeave={()=>setFocus(null)}>{series.map((r,i)=><button key={i} title={describe(r)} aria-label={describe(r)}
      onMouseEnter={()=>setFocus(i)} onFocus={()=>setFocus(i)} onClick={()=>tab==="status"?select({status:r.name}):tab==="projects"?select({projectName:r.name}):select({from:r.name,to:r.name,period:"custom"})}>
      <i style={{height:Math.max(2,100*r[key]/max)+"%",background:["var(--blue)","var(--teal)","var(--purple)"][tab==="days"?0:tab==="hours"?1:i%3]}}/>
      <small>{tab==="days"||tab==="hours"?(i%Math.ceil(series.length/12)===0?r.name.slice(5):""):tab==="status"?label(r.name):r.name}</small>
    </button>)}</div>
  </details>;
}
