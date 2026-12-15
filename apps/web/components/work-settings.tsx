"use client";
import {useState} from "react";
import {api,useData,type Row} from "../lib/client";
import {useWorkspace} from "./workspace";
import {ActionForm,Field,Grid,QueryState,useLabels} from "./admin-ui";
import {SearchSelect} from "./search-select";
import "./work-settings.css";

function useText(){
  const {locale}=useWorkspace();
  return (ar:string,en:string)=>locale==="ar"?ar:en;
}
type FormProps={value:Row;set:(key:string,value:any)=>void};
function useWeekdays(){
  const {locale}=useWorkspace();
  return Array.from({length:7},(_,i)=>new Intl.DateTimeFormat(locale,{weekday:"long",timeZone:"UTC"}).format(new Date(Date.UTC(2026,0,4+i))));
}
function RestDays({days,change}:{days:number[];change:(v:number[])=>void}){
  const names=useWeekdays();
  return <div className="rule-days">{names.map((name,i)=><label key={i} className="admin-checkbox"><input type="checkbox" checked={days.includes(i)} onChange={e=>change(e.target.checked?[...days,i]:days.filter(d=>d!==i))}/>{name}</label>)}</div>;
}
function BreakFields({value:v,set}:FormProps){
  const l=useText();
  return <div className="admin-fields"><Field label={l("خصم الاستراحة","Break deduction")}><SearchSelect value={v.break_mode} onChange={e=>set("break_mode",e.target.value)}>
    <option value="none">{l("بدون خصم","No deduction")}</option><option value="duration">{l("مدة ثابتة","Fixed duration")}</option><option value="window">{l("وقت التداخل فقط","Overlapping time only")}</option>
  </SearchSelect></Field>
  {v.break_mode==="duration"&&<Field label={l("مدة الاستراحة بالدقائق","Break minutes")}><input type="number" min={0} max={1440} required value={v.break_minutes} onChange={e=>set("break_minutes",+e.target.value)}/></Field>}
  {v.break_mode==="window"&&["break_start","break_end"].map((k,i)=><Field key={k} label={i?l("نهاية الاستراحة","Break ends"):l("بداية الاستراحة","Break starts")}><input type="time" required value={v[k]} onChange={e=>set(k,e.target.value)}/></Field>)}
  {v.break_mode!=="none"&&<Field label={l("أقل دوام للخصم بالدقائق","Minimum shift minutes")}><input type="number" min={0} max={1440} required value={v.break_threshold} onChange={e=>set("break_threshold",+e.target.value)}/></Field>}</div>;
}
export function RuleFields({value:v,set}:FormProps){
  const l=useText(),days=useWeekdays();
  function toggle(k:string,label:string){return <label className="admin-checkbox"><input type="checkbox" checked={v[k]} onChange={e=>set(k,e.target.checked)}/>{label}</label>;}
  function num(k:string,label:string,max=1440){return <Field label={label}><input type="number" required min={max===31?1:0} max={max} value={v[k]} onChange={e=>set(k,+e.target.value)}/></Field>;}
  return <>
    <div className="admin-fields"><Field label={l("بعد تجاوز السماح","Once grace is exceeded")}><SearchSelect value={v.late_mode} onChange={e=>set("late_mode",e.target.value)}>
      <option value="full">{l("احتساب كامل التأخير","Charge full delay")}</option><option value="excess">{l("احتساب الزيادة فقط","Only excess minutes")}</option></SearchSelect></Field>
      {num("absence_delay",l("مهلة الغياب بعد الدوام بالدقائق","Absence delay after shift in minutes"))}</div>
    <h3 className="rule-title">{l("الاستراحة والعمل الإضافي","Breaks and overtime")}</h3>
    <BreakFields value={v} set={set}/>
    <div className="admin-fields">{num("overtime_min",l("الحد الأدنى للإضافي بالدقائق","Minimum overtime minutes"))}
      <Field label={l("تقريب الإضافي لأسفل بالدقائق","Round OT down in minutes")}><SearchSelect value={String(v.overtime_step)} onChange={e=>set("overtime_step",+e.target.value)}>{[1,15,30,60].map(x=><option key={x} value={x}>{x}</option>)}</SearchSelect></Field>
      {toggle("count_early",l("احتساب ما قبل الدوام كإضافي","Include pre-shift overtime"))}</div>
    <h3 className="rule-title">{l("دورة الرواتب والإجازات","Payroll and leave")}</h3>
    <div className="admin-fields">{num("payroll_day",l("يوم بداية الدورة بالشهر","Cycle start day of month"),31)}
      <Field label={l("بداية الأسبوع","Week starts on")}><SearchSelect value={String(v.week_start)} onChange={e=>set("week_start",+e.target.value)}>{days.map((d,i)=><option value={i} key={d}>{d}</option>)}</SearchSelect></Field></div>
    <p className="muted">{l("لو اليوم غير موجود في شهر قصير، تبدأ الدورة في آخر يوم منه. حدّد أيام الراحة الأسبوعية أدناه.","Short months use their last day. Select weekly days off below.")}</p>
    <RestDays days={v.days_off} change={d=>set("days_off",d)}/>
    <div className="rule-days">{toggle("ordinary_enabled",l("طلبات الإجازة العادية","Ordinary leave requests"))}{toggle("sick_enabled",l("طلبات الإجازة المرضية","Sick leave requests"))}{toggle("sick_proof",l("إلزام الإثبات الطبي","Require medical proof"))}</div>
  </>;
}

export function PlanningPanel({policy}:{policy:Row}){
  const q=useData<Row>("planning"),l=useText();
  const tabs={assign:l("تكليفات الموظفين","Assignments"),site:l("قواعد المشروع","Project rules"),holiday:l("العطلات الرسمية","Public holidays"),employment:l("فترة التوظيف","Employment dates")};
  const [tab,select]=useState("assign");
  return <section className="admin-card"><div className="rule-tabs">{Object.entries(tabs).map(([k,v])=><button key={k} aria-pressed={tab===k} onClick={()=>select(k)}>{v}</button>)}</div>
    <QueryState query={q}>{q.data&&<PlanForm key={tab} action={tab} policy={policy} data={q.data} reload={q.reload}/>}</QueryState></section>;
}
function PlanForm({action,data,policy,reload}:{action:string;data:Row;policy:Row;reload:()=>void}){
  const l=useText(),t=useLabels(),{today}=useWorkspace(),week=useWeekdays();
  const [v,change]=useState<Row>({starts:today,days_off:null}),[revision,setRevision]=useState(0);
  const set=(k:string,value:any)=>change(old=>({...old,[k]:value}));
  const assign=action==="assign",holiday=action==="holiday",site=action==="site",employment=action==="employment";
  function picker(k:string,options:Row[],label:string,optional=false){
    return <Field label={label}><SearchSelect required={!optional} value={v[k]??""} onChange={e=>{
      const id=e.target.value,row=options.find(r=>r.id===id);
      change(old=>({...old,[k]:id,...(site?{days_off:row?.days_off??null,break_rules:row?.break_rules??null}:employment?{hired_on:row?.hired_on,left_on:row?.left_on}:{})}));
    }}><option value="">{optional?l("كل المشاريع","All projects"):l("اختر","Select")}</option>{options.map(r=><option value={r.id} key={r.id}>{r.name}</option>)}</SearchSelect></Field>;
  }
  const date=(k:string,label:string,required=false)=><Field label={label}><input type="date" required={required} value={v[k]??""} onChange={e=>set(k,e.target.value)}/></Field>;
  async function save(){
    await api("planning","POST",{...v,action,ends:v.ends||null,project_id:v.project_id||null,hired_on:v.hired_on||null,left_on:v.left_on||null});
    reload();change({starts:today,days_off:null});setRevision(n=>n+1);
  }
  return <>
    {assign&&<p className="muted">{l("التكليف يحدد جدول الغياب. يظل الدخول والخروج متاحين من مشروعين مختلفين، ويُحسب الدوام حسب مشروع الدخول.","Assignments determine absence schedules. Entry and exit can use different sites. Entry sets the shift.")}</p>}
    <ActionForm onSave={save} disabled={((assign||employment)&&!v.user_id)||((assign||site)&&!v.project_id)}>
      <div className="admin-fields" key={revision}>
        {(assign||employment)&&picker("user_id",data.employees,l("الموظف","Employee"))}
        {holiday&&<Field label={l("اسم العطلة","Holiday name")}><input required maxLength={100} value={v.title??""} onChange={e=>set("title",e.target.value)}/></Field>}
        {!employment&&picker("project_id",data.sites,l("المشروع","Project"),holiday)}
        {(assign||holiday)&&<>{date("starts",l("من","From"),true)}{date("ends",l("إلى","To"),holiday)}</>}
        {employment&&<>{date("hired_on",l("تاريخ المباشرة","First day"))}{date("left_on",l("آخر يوم عمل","Last day"))}</>}
      </div>
      {(assign||site)&&<><label className="admin-checkbox"><input type="checkbox" checked={!!v.days_off} onChange={e=>set("days_off",e.target.checked?policy.days_off:null)}/>{l("تخصيص أيام الراحة","Override days off")}</label>{v.days_off&&<RestDays days={v.days_off} change={d=>set("days_off",d)}/>}</>}
      {site&&<><label className="admin-checkbox"><input type="checkbox" checked={!!v.break_rules} onChange={e=>set("break_rules",e.target.checked?policy:null)}/>{l("تخصيص الاستراحة لهذا المشروع","Override break rules")}</label>
        {v.break_rules&&<BreakFields value={v.break_rules} set={(k,b)=>set("break_rules",{...v.break_rules,[k]:b})}/>}</>}
    </ActionForm>
    {(assign||holiday)&&<Grid headers={[assign?t("name"):l("العطلة","Holiday"),l("المشروع","Project"),l("من","From"),l("إلى","To"),...(assign?[l("الراحة","Days off")]:[]),t("procedure")]} rows={(assign?data.assignments:data.holidays).map((r:Row)=>[
      r.name??r.title,r.project??t("all"),r.starts,r.ends??"—",...(assign?[r.days_off?.map((d:number)=>week[d]).join(" · ")??"—"]:[]),<PlanActions key={r.id} row={r} assign={assign} reload={reload}/>
    ])}/>}
  </>;
}
function PlanActions({row,assign,reload}:{row:Row;assign:boolean;reload:()=>void}){
  const l=useText(),[ends,setEnd]=useState("");
  return <details><summary>{l("تعديل","Edit")}</summary><ActionForm button={ends?l("إنهاء","End"):l("حذف","Delete")} onSave={async()=>{
    if(!ends&&!window.confirm(l("تأكيد الحذف؟","Confirm deletion?")))return;
    await api("planning","POST",{action:ends?"end_assignment":assign?"remove_assignment":"remove_holiday",id:row.id,ends:ends||undefined});reload();
  }}>{assign&&!row.ends&&<Field label={l("آخر يوم للتكليف","Last assigned day")}><input type="date" min={row.starts} value={ends} onChange={e=>setEnd(e.target.value)}/></Field>}</ActionForm></details>;
}
