"use client";
import Link from "next/link";
import { useRef, useState, type ReactNode } from "react";
import { ChartSpline, Send } from "lucide-react";
import { api, ApiError, useData, type Row } from "../lib/client";
import { dateOf, format } from "../lib/schedule";
import { useWorkspace } from "./workspace";
import { AdminPage, QueryState, formatStamp, useLabels } from "./admin-ui";

type Split={on_time:number;late:number;missing:number};
type Urgent={kind:"contract"|"insurance"|"oil";id:string;title:string;days:number|null;overdue:boolean};
type Home={
  stats:{employees:number;active:number;checked_in:number;absent:number;open:number;late:number};
  days:(Split&{day:string})[]; projects:(Split&{name:string})[];
  urgent:Urgent[]; urgent_total:number;
  contracts:{active:number;soon:number;expired:number}|null;
  vehicles:{ok:number;near:number;late:number;unknown:number}|null;
  requests:{total:number;rows:Row[]}|null;
  can_notify:boolean;
};
type Tone="good"|"warn"|"bad"|"plain";
const percent=(part:number,all:number)=>all?Math.round(100*part/all):0;
const Badge=({tone,children}:{tone:Tone;children:ReactNode})=><span className={"home-badge tone-"+tone}>{children}</span>;

function Legend({ar}:{ar:boolean}){
  return <ul className="home-legend">
    <li><i className="seg-on"/>{ar?"في الموعد":"On time"}</li>
    <li><i className="seg-late"/>{ar?"متأخر":"Late"}</li>
    <li><i className="seg-missing"/>{ar?"لم يسجل / إجازة":"Not registered / leave"}</li>
  </ul>;
}

const series=[["on_time","on"],["late","late"],["missing","missing"]] as const;
// Horizontal tangents keep the curve from overshooting the real values.
const curve=(points:[number,number][])=>points.map(([x,y],i)=>{
  if(!i)return `M${x},${y}`;
  const [px,py]=points[i-1],half=(x-px)/2;
  return `C${px+half},${py} ${x-half},${y} ${x},${y}`;
}).join(" ");

function Chart({days}:{days:Home["days"]}){
  const {locale}=useWorkspace(),ar=locale==="ar";
  const [focus,setFocus]=useState<number|null>(null);
  // Days off are left out so the lines do not drop to zero on them.
  const data=days.filter(d=>d.on_time+d.late+d.missing>0);
  const average=data.length?Math.round(data.reduce((n,d)=>n+d.on_time+d.late,0)/data.length):0;
  const today=days[days.length-1];
  const max=Math.max(4,Math.ceil(Math.max(0,...data.flatMap(d=>[d.on_time,d.late,d.missing]))/4)*4);
  const index=Math.min(focus??data.length-1,data.length-1),item=data[index];
  // Position in percent. The oldest day is on the reading-start side.
  const x=(i:number)=>{const at=data.length>1?100*i/(data.length-1):50;return ar?100-at:at;};
  const y=(value:number)=>100-100*value/max;
  const points=(key:keyof Split)=>{
    const list=data.map((d,i):[number,number]=>[x(i)*6,y(d[key])*1.8]);
    return ar?list.reverse():list;
  };
  const date=(day:string)=>format(dateOf(day),locale,{day:"numeric",month:"short"});
  const describe=(d:Home["days"][number])=>ar?`${date(d.day)}: في الموعد ${d.on_time}، متأخر ${d.late}، لم يسجل أو إجازة ${d.missing}`:`${date(d.day)}: ${d.on_time} on time, ${d.late} late, ${d.missing} not registered or on leave`;
  const move=(step:number)=>setFocus(Math.max(0,Math.min(data.length-1,index+step)));
  return <section className="dash-panel home-trend">
    <header><h2>{ar?"حركة الحضور · آخر 14 يومًا":"Attendance · last 14 days"}</h2></header>
    <div className="home-average"><strong>{average}</strong><span>{ar?"متوسط الحضور اليومي":"Daily average"}</span>{today&&<Badge tone="good">{(ar?"اليوم ":"Today ")+(today.on_time+today.late)}</Badge>}</div>
    {!item?<p className="home-empty">{ar?"لا توجد بيانات":"No data"}</p>:<>
      <p className="home-readout"><strong>{date(item.day)}</strong>
        <span><i className="seg-on"/>{item.on_time}</span><span><i className="seg-late"/>{item.late}</span><span><i className="seg-missing"/>{item.missing}</span></p>
      <div className="home-plot" dir="ltr" role="slider" tabIndex={0} aria-label={ar?"اختيار اليوم":"Select day"} aria-valuemin={1} aria-valuemax={data.length} aria-valuenow={index+1} aria-valuetext={describe(item)}
        onKeyDown={e=>{
          const newer=ar?"ArrowLeft":"ArrowRight",older=ar?"ArrowRight":"ArrowLeft";
          if(![newer,older,"Home","End"].includes(e.key))return;
          e.preventDefault();
          if(e.key==="Home")setFocus(0);else if(e.key==="End")setFocus(data.length-1);else move(e.key===newer?1:-1);
        }}
        onPointerDown={e=>e.currentTarget.focus()}
        onPointerMove={e=>{const r=e.currentTarget.getBoundingClientRect(),at=(e.clientX-r.left)/r.width;setFocus(Math.max(0,Math.min(data.length-1,Math.round((ar?1-at:at)*(data.length-1)))));}}
        onPointerLeave={e=>{if(e.pointerType==="mouse")setFocus(null);}}>
        {[0,1,2,3,4].map(i=><span className="home-rule" key={i} style={{bottom:i*25+"%"}}><span>{max*i/4}</span></span>)}
        <span className="home-cursor" style={{left:x(index)+"%"}}/>
        <svg viewBox="0 0 600 180" preserveAspectRatio="none" aria-hidden="true">
          <defs><linearGradient id="home-fill" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stopColor="#22c55e" stopOpacity=".22"/><stop offset="1" stopColor="#22c55e" stopOpacity="0"/></linearGradient></defs>
          {data.length>1&&<path d={`${curve(points("on_time"))} L600,180 L0,180 Z`} fill="url(#home-fill)"/>}
          {series.map(([key,tone])=><path key={key} className={"line-"+tone} d={curve(points(key))}/>)}
        </svg>
        {series.map(([key,tone])=><i key={key} className={"home-dot seg-"+tone} style={{left:x(index)+"%",top:y(item[key])+"%"}}/>)}
      </div>
      <div className="home-dates"><span>{date(data[0].day)}</span>{data.length>2&&<span>{date(data[Math.floor((data.length-1)/2)].day)}</span>}<span>{date(data[data.length-1].day)}</span></div>
    </>}
    <Legend ar={ar}/>
  </section>;
}

function UrgentList({rows,total}:{rows:Urgent[];total:number}){
  const {locale}=useWorkspace(),ar=locale==="ar";
  const name=(r:Urgent)=>r.kind==="contract"?(r.overdue?(ar?"عقد موظف منتهٍ":"Contract expired"):(ar?"عقد يقترب من الانتهاء":"Contract expiring"))
    :r.kind==="insurance"?(r.overdue?(ar?"تأمين سيارة منتهٍ":"Car insurance expired"):(ar?"تأمين سيارة يقترب من الانتهاء":"Car insurance expiring"))
    :(r.overdue?(ar?"تغيير زيت متأخر":"Oil change overdue"):(ar?"اقترب تغيير الزيت":"Oil change due soon"));
  const when=(r:Urgent)=>{
    if(r.days==null)return r.overdue?(ar?"متأخر":"Overdue"):(ar?"قرب الموعد":"Due soon");
    const n=Math.abs(r.days),span=n===1?"يوم":n===2?"يومين":n<=10?n+" أيام":n+" يومًا";
    if(r.days<0)return ar?"منتهٍ منذ "+span:`${n} days ago`;
    if(r.days===0)return ar?"ينتهي اليوم":"Ends today";
    return ar?"باقي "+span:`${n} days left`;
  };
  return <section className="dash-panel">
    <header><h2>{ar?"إجراءات عاجلة":"Urgent actions"}</h2><Badge tone={total?"bad":"good"}>{total}</Badge></header>
    {!rows.length?<p className="home-empty">{ar?"لا توجد إجراءات عاجلة":"Nothing urgent"}</p>:<ul className="home-list">{rows.map(r=>
      <li key={r.kind+r.id}>
        <div><strong>{name(r)}</strong><span>{r.title}</span></div>
        <Badge tone={r.overdue?"bad":"warn"}>{when(r)}</Badge>
        <Link className="home-button" href={r.kind==="contract"?"/admin/employees/"+r.id:"/admin/vehicles"}>{ar?"فتح":"Open"}</Link>
      </li>)}</ul>}
  </section>;
}

const faults:Record<string,[string,string]>={
  already_reviewed:["تمت مراجعة الطلب من قبل","Already reviewed"],
  self_review_forbidden:["لا يمكنك مراجعة طلبك بنفسك","You cannot review your own request"],
  payroll_closed:["الفترة مقفلة، يلزم فتحها أولًا","Reopen the locked period first"],
  overlap:["تتداخل المدة مع سجل موجود","The dates overlap an existing entry"],
  already_open:["يتداخل الوقت مع سجل حضور آخر","Overlaps another attendance record"],
  invalid_time:["وقت التصحيح غير صالح","The requested time is not valid"],
};

function Requests({data,reload}:{data:NonNullable<Home["requests"]>;reload:()=>void}){
  const {locale}=useWorkspace(),ar=locale==="ar";
  const [busy,setBusy]=useState(""),[fault,setFault]=useState(""),[target,setTarget]=useState<Row|null>(null),[reason,setReason]=useState("");
  const dialog=useRef<HTMLDialogElement>(null);
  async function decide(row:Row,approve:boolean,note:string){
    if(busy)return;setBusy(row.id);setFault("");
    const text=note.trim()||(ar?"تمت الموافقة":"Approved");
    try{
      await api(row.type+"/"+row.id+"/review","POST",row.type==="leaves"?{approve,response:text}:{approve,reason:text});
      dialog.current?.close();reload();
    }catch(error){
      const code=error instanceof ApiError?error.code:"";
      setFault(faults[code]?.[ar?0:1]??(ar?"تعذر حفظ القرار":"Could not save the decision"));
    }finally{setBusy("");}
  }
  const detail=(r:Row)=>r.type==="leaves"
    ?<>{r.kind==="sick"?(ar?"إجازة مرضية":"Sick leave"):(ar?"إجازة عادية":"Ordinary leave")} · <bdi dir="ltr">{r.start_day}</bdi> {ar?"إلى":"to"} <bdi dir="ltr">{r.end_day}</bdi></>
    :[r.start_day,r.requested_in&&(ar?"حضور ":"In ")+formatStamp(r.requested_in,locale),r.requested_out&&(ar?"انصراف ":"Out ")+formatStamp(r.requested_out,locale)].filter(Boolean).join(" · ");
  return <section className="dash-panel">
    <header><h2>{ar?"طلبات التصحيح والإجازة":"Correction and leave requests"}</h2><Badge tone="plain">{data.total}</Badge></header>
    {!data.rows.length?<p className="home-empty">{ar?"لا توجد طلبات معلقة":"No pending requests"}</p>:<ul className="home-list home-requests">{data.rows.map(r=>
      <li key={r.id}>
        <div><strong>{r.name}</strong><span>{detail(r)}</span>{r.reason&&<span>{r.reason}</span>}
          {r.attachment&&<a href={`/api/v1/leaves/${r.id}/file`} target="_blank" rel="noopener">{ar?"عرض المرفق":"View attachment"}</a>}</div>
        <Badge tone="plain">{r.type==="leaves"?(ar?"إجازة":"Leave"):(ar?"تصحيح":"Correction")}</Badge>
        <button type="button" className="home-button primary" disabled={!!busy} onClick={()=>void decide(r,true,"")}>{ar?"موافقة":"Approve"}</button>
        <button type="button" className="home-button" disabled={!!busy} onClick={()=>{setFault("");setReason("");setTarget(r);dialog.current?.showModal();}}>{ar?"رفض":"Reject"}</button>
      </li>)}</ul>}
    {fault&&!target&&<p role="alert" className="home-fault">{fault}</p>}
    <footer><Link className="home-button" href="/admin/reviews">{ar?"كل طلبات التصحيح":"All corrections"}</Link><Link className="home-button" href="/admin/leaves">{ar?"كل الإجازات":"All leaves"}</Link></footer>
    <dialog ref={dialog} className="home-dialog" aria-labelledby="home-reject-title" onClose={()=>{setTarget(null);setFault("");}}>
      <form onSubmit={e=>{e.preventDefault();if(target&&reason.trim())void decide(target,false,reason);}}>
        <h2 id="home-reject-title">{ar?"رفض الطلب":"Reject request"}</h2>
        <p>{target?.name}</p>
        <textarea required maxLength={800} rows={3} value={reason} onChange={e=>setReason(e.target.value)} aria-label={ar?"سبب الرفض":"Reason"} placeholder={ar?"سبب الرفض":"Reason"}/>
        {fault&&<p role="alert" className="home-fault">{fault}</p>}
        <div><button type="submit" className="home-button primary" disabled={!!busy}>{ar?"تأكيد الرفض":"Reject"}</button><button type="button" className="home-button" onClick={()=>dialog.current?.close()}>{ar?"إلغاء":"Cancel"}</button></div>
      </form>
    </dialog>
  </section>;
}

function Projects({rows}:{rows:Home["projects"]}){
  const {locale}=useWorkspace(),t=useLabels(),ar=locale==="ar";
  return <section className="dash-panel">
    <header><h2>{t("project_summary")}</h2><Link href="/admin/projects">{t("projects")}</Link></header>
    <Legend ar={ar}/>
    {!rows.length?<p className="home-empty">{t("empty")}</p>:<ul className="home-projects">{rows.map(p=>{
      const all=p.on_time+p.late+p.missing,name=p.name||(ar?"بدون مشروع":"No project");
      const text=ar?`${name}: في الموعد ${p.on_time}، متأخر ${p.late}، لم يسجل أو إجازة ${p.missing}`:`${name}: ${p.on_time} on time, ${p.late} late, ${p.missing} not registered or on leave`;
      return <li key={p.name}>
        <span>{name}</span>
        <div className="home-track" role="img" aria-label={text} title={text}>{all>0&&<>
          <i className="seg-on" style={{flexGrow:p.on_time}}/><i className="seg-late" style={{flexGrow:p.late}}/><i className="seg-missing" style={{flexGrow:p.missing}}/>
        </>}</div>
        <bdi dir="ltr">{p.on_time+p.late}/{all}</bdi>
      </li>;
    })}</ul>}
  </section>;
}

function Summary({title,href,rows}:{title:string;href:string;rows:[string,number,Tone][]}){
  return <section className="dash-panel">
    <header><h2><Link href={href}>{title}</Link></h2></header>
    <ul className="home-summary">{rows.map(([name,value,tone])=><li key={name}><span>{name}</span><Badge tone={tone}>{value}</Badge></li>)}</ul>
  </section>;
}

export function Dashboard(){
  const {locale}=useWorkspace(),t=useLabels(),ar=locale==="ar";
  const query=useData<Home>("dashboard?view=home"),data=query.data,s=data?.stats;
  const metrics:{name:string;value:number;note:string;badge:string;tone:Tone;href:string}[]=!s?[]:[
    {name:ar?"الحاضرون اليوم":"Present today",value:s.checked_in,note:ar?`من ${s.active} موظفًا`:`of ${s.active} employees`,badge:percent(s.checked_in,s.active)+"%",tone:"good",href:"attendance?status=present"},
    {name:ar?"المتأخرون":"Late",value:s.late,note:ar?"من الحاضرين":"of those present",badge:percent(s.late,s.checked_in)+"%",tone:s.late?"warn":"good",href:"attendance?status=present&late_only=true"},
    {name:ar?"الغياب":"Absent",value:s.absent,note:s.absent?(ar?"بعد انتهاء مهلة الحضور":"past the check-in deadline"):(ar?"لا يوجد غياب مسجل":"No absences"),badge:percent(s.absent,s.active)+"%",tone:s.absent?"bad":"good",href:"attendance?status=absent"},
    {name:ar?"لم ينصرفوا بعد":"Not checked out",value:s.open,note:t("open"),badge:percent(s.open,s.checked_in)+"%",tone:"plain",href:"attendance?status=open"},
  ];
  return <AdminPage title={ar?"نظرة عامة":"Overview"} actions={<div className="home-actions">
      <Link className="admin-link-button" href="/admin/reports"><ChartSpline size={17}/>{ar?"عرض التقارير":"View reports"}</Link>
      {data?.can_notify&&<Link className="admin-link-button" href="/admin/notifications"><Send size={16}/>{ar?"إرسال إشعار":"Send notification"}</Link>}
    </div>}>
    <QueryState query={query}>{data&&s&&<>
      <section className="dash-metrics" aria-label={t("metrics")}>{metrics.map(m=>
        <Link href={"/admin/"+m.href} key={m.href}><div><span>{m.name}</span><strong>{m.value}</strong><small>{m.note}</small></div><Badge tone={m.tone}>{m.badge}</Badge></Link>)}</section>
      <div className="dash-grid">
        <UrgentList rows={data.urgent} total={data.urgent_total}/>
        <Chart days={data.days}/>
      </div>
      <div className={"dash-grid"+(data.requests?" home-wide":" home-single")}>
        {data.requests&&<Requests data={data.requests} reload={query.reload}/>}
        <Projects rows={data.projects}/>
      </div>
      {(data.contracts||data.vehicles)&&<div className={"dash-grid"+(data.contracts&&data.vehicles?"":" home-single")}>
        {data.contracts&&<Summary title={ar?"العقود":"Contracts"} href="/admin/contracts" rows={[
          [ar?"سارية":"Active",data.contracts.active,"good"],[ar?"تقترب من الانتهاء":"Expiring soon",data.contracts.soon,"warn"],[ar?"منتهية":"Expired",data.contracts.expired,"bad"]]}/>}
        {data.vehicles&&<Summary title={ar?"السيارات":"Vehicles"} href="/admin/vehicles" rows={[
          [ar?"سليمة":"Good",data.vehicles.ok,"good"],[ar?"قرب الموعد":"Due soon",data.vehicles.near,"warn"],[ar?"متأخرة":"Overdue",data.vehicles.late,"bad"],
          ...(data.vehicles.unknown?[[ar?"تحتاج بيانات":"Missing data",data.vehicles.unknown,"plain"] as [string,number,Tone]]:[])]}/>}
      </div>}
    </>}</QueryState>
  </AdminPage>;
}
