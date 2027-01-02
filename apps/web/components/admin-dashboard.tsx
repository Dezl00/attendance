"use client";
import Link from "next/link";
import { useState, type ReactNode } from "react";
import { ChartSpline, ChevronLeft, ChevronRight, Send } from "lucide-react";
import { useData, type Row } from "../lib/client";
import { dateOf, format } from "../lib/schedule";
import { useWorkspace } from "./workspace";
import { useReviewDecision } from "./review-decision";
import { RowActions, TimeChange, useDetails, type Details } from "./requests-ui";
import { AdminPage, QueryState, formatStamp, useLabels } from "./admin-ui";

type Split={on_time:number;late:number;missing:number};
type Urgent={kind:"contract"|"residence"|"insurance"|"oil";id:string;title:string;days:number|null;overdue:boolean};
type Home={
  stats:{employees:number;active:number;checked_in:number;absent:number;open:number;late:number};
  days:(Split&{day:string})[]; projects:(Split&{name:string})[];
  urgent:Urgent[];
  contracts:{active:number;soon:number;expired:number}|null;
  vehicles:{ok:number;near:number;late:number;unknown:number}|null;
  requests:{total:number;rows:Row[]}|null;
  can_notify:boolean;
};
type Tone="good"|"warn"|"bad"|"plain"|"muted";
const percent=(part:number,all:number)=>all?Math.round(100*part/all):0;
const Badge=({tone,children}:{tone:Tone;children:ReactNode})=><span className={"home-badge tone-"+tone}>{children}</span>;

// Horizontal tangents keep the curve from overshooting the real values.
const curve=(points:[number,number][])=>points.map(([x,y],i)=>{
  if(!i)return `M${x},${y}`;
  const [px,py]=points[i-1],half=(x-px)/2;
  return `C${px+half},${py} ${x-half},${y} ${x},${y}`;
}).join(" ");

function Chart({days}:{days:Home["days"]}){
  const {locale}=useWorkspace(),ar=locale==="ar";
  const [range,setRange]=useState<7|30>(7),[focus,setFocus]=useState<number|null>(null);
  // Days off are left out so the line does not drop to zero on them.
  const data=days.slice(-range).filter(d=>d.on_time+d.late+d.missing>0).map(d=>({day:d.day,value:d.on_time+d.late}));
  const average=data.length?Math.round(data.reduce((n,d)=>n+d.value,0)/data.length):0;
  const today=days[days.length-1];
  const max=Math.max(4,Math.ceil(Math.max(0,...data.map(d=>d.value))/4)*4);
  const index=focus==null?null:Math.min(focus,data.length-1),item=index==null?null:data[index];
  // Position in percent. The oldest day is on the reading-start side.
  const x=(i:number)=>{const at=data.length>1?100*i/(data.length-1):50;return ar?100-at:at;};
  const y=(value:number)=>100-100*value/max;
  const points=data.map((d,i):[number,number]=>[x(i)*6,y(d.value)*1.8]);
  if(ar)points.reverse();
  const date=(day:string)=>format(dateOf(day),locale,{day:"numeric",month:"short"});
  const describe=(d:{day:string;value:number})=>date(d.day)+": "+d.value;
  const current=index??data.length-1;
  return <section className="dash-panel home-trend">
    <header><h2>{ar?"حركة الحضور":"Attendance"}</h2>
      <div className="home-range" role="group" aria-label={ar?"الفترة":"Period"}>{([[7,ar?"آخر أسبوع":"Week"],[30,ar?"آخر شهر":"Month"]] as const).map(([key,name])=>
        <button type="button" key={key} aria-pressed={range===key} onClick={()=>{setRange(key);setFocus(null);}}>{name}</button>)}</div>
    </header>
    <div className="home-average"><strong>{average}</strong><span>{ar?"متوسط الحضور اليومي":"Daily average"}</span>{today&&<Badge tone="plain">{(ar?"اليوم ":"Today ")+(today.on_time+today.late)}</Badge>}</div>
    {!data.length?<p className="home-empty">{ar?"لا توجد بيانات":"No data"}</p>:<>
      <div className="home-plot" dir="ltr" role="slider" tabIndex={0} aria-label={ar?"عدد الحضور لكل يوم":"Attendance per day"} aria-valuemin={1} aria-valuemax={data.length} aria-valuenow={current+1} aria-valuetext={describe(data[current])}
        onKeyDown={e=>{
          const newer=ar?"ArrowLeft":"ArrowRight",older=ar?"ArrowRight":"ArrowLeft";
          if(![newer,older,"Home","End"].includes(e.key))return;
          e.preventDefault();
          setFocus(e.key==="Home"?0:e.key==="End"?data.length-1:Math.max(0,Math.min(data.length-1,current+(e.key===newer?1:-1))));
        }}
        onFocus={e=>{if(e.currentTarget.matches(":focus-visible"))setFocus(data.length-1);}}
        onBlur={()=>setFocus(null)}
        onPointerDown={e=>{const r=e.currentTarget.getBoundingClientRect(),at=(e.clientX-r.left)/r.width;setFocus(Math.max(0,Math.min(data.length-1,Math.round((ar?1-at:at)*(data.length-1)))));}}
        onPointerMove={e=>{const r=e.currentTarget.getBoundingClientRect(),at=(e.clientX-r.left)/r.width;setFocus(Math.max(0,Math.min(data.length-1,Math.round((ar?1-at:at)*(data.length-1)))));}}
        onPointerLeave={e=>{if(e.pointerType==="mouse")setFocus(null);}}>
        {[0,1,2,3,4].map(i=><span className="home-rule" key={i} style={{bottom:i*25+"%"}}><span>{max*i/4}</span></span>)}
        <svg viewBox="0 0 600 180" preserveAspectRatio="none" aria-hidden="true">
          <defs><linearGradient id="home-fill" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stopColor="#2563eb" stopOpacity=".2"/><stop offset="1" stopColor="#2563eb" stopOpacity="0"/></linearGradient></defs>
          {data.length>1&&<path d={`${curve(points)} L600,180 L0,180 Z`} fill="url(#home-fill)"/>}
          <path className="home-line" d={curve(points)}/>
        </svg>
        {item&&index!=null&&<>
          <i className="home-dot" style={{left:x(index)+"%",top:y(item.value)+"%"}}/>
          <span className="home-tip" style={{left:x(index)+"%",top:y(item.value)+"%"}}>{item.value}</span>
        </>}
      </div>
      <div className="home-dates"><span>{date(data[0].day)}</span>{data.length>2&&<span>{date(data[Math.floor((data.length-1)/2)].day)}</span>}<span>{date(data[data.length-1].day)}</span></div>
    </>}
  </section>;
}

function UrgentList({rows}:{rows:Urgent[]}){
  const {locale}=useWorkspace(),ar=locale==="ar";
  const [at,setAt]=useState(0),pages=Math.max(1,Math.ceil(rows.length/5)),page=Math.min(at,pages-1);
  const shown=rows.slice(page*5,page*5+5);
  // Hidden rows keep a short last page as tall as the others.
  const filler=pages>1?rows.slice(0,5-shown.length):[];
  const name=(r:Urgent)=>r.kind==="contract"?(r.overdue?(ar?"عقد موظف منتهٍ":"Contract expired"):(ar?"عقد يقترب من الانتهاء":"Contract expiring"))
    :r.kind==="residence"?(r.overdue?(ar?"إقامة منتهية":"Residence permit expired"):(ar?"إقامة تقترب من الانتهاء":"Residence permit expiring"))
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
    <header><h2>{ar?"إجراءات عاجلة":"Urgent actions"}</h2><Badge tone="muted">{rows.length}</Badge></header>
    {!rows.length?<p className="home-empty">{ar?"لا توجد إجراءات عاجلة":"Nothing urgent"}</p>:<ul className="home-list">{[...shown,...filler].map((r,i)=>
      <li key={i} className={i<shown.length?undefined:"home-filler"} aria-hidden={i<shown.length?undefined:true}>
        <div><strong>{name(r)}</strong><span>{r.title}</span></div>
        <Badge tone={r.overdue?"bad":"warn"}>{when(r)}</Badge>
        <Link prefetch={false} className="home-button" href={r.kind==="contract"||r.kind==="residence"?"/admin/employees/"+r.id:"/admin/vehicles"}>{ar?"فتح":"Open"}</Link>
      </li>)}</ul>}
    {pages>1&&<nav className="home-pager" aria-label={ar?"تنقل الإجراءات العاجلة":"Urgent actions pages"}>
      <button type="button" aria-label={ar?"السابق":"Previous"} disabled={!page} onClick={()=>setAt(page-1)}>{ar?<ChevronRight size={16}/>:<ChevronLeft size={16}/>}</button>
      <bdi dir="ltr">{page+1} / {pages}</bdi>
      <button type="button" aria-label={ar?"التالي":"Next"} disabled={page===pages-1} onClick={()=>setAt(page+1)}>{ar?<ChevronLeft size={16}/>:<ChevronRight size={16}/>}</button>
    </nav>}
  </section>;
}

function Requests({data,reload}:{data:NonNullable<Home["requests"]>;reload:()=>void}){
  const {locale}=useWorkspace(),ar=locale==="ar";
  const review=useReviewDecision(reload),details=useDetails(review);
  const about=(r:Row):Details=>{
    const leave=r.type==="leaves";
    const period=<><bdi dir="ltr">{r.start_day}</bdi> {ar?"إلى":"to"} <bdi dir="ltr">{r.end_day}</bdi></>;
    return {title:r.name,pending:{id:r.id,name:r.name,type:r.type},fields:[
      [ar?"الطلب":"Request",leave?(r.kind==="sick"?(ar?"إجازة مرضية":"Sick leave"):(ar?"إجازة عادية":"Ordinary leave")):(ar?"تصحيح حضور":"Correction")],
      ...(leave?[[ar?"الفترة":"Dates",period]]:[
        [ar?"اليوم":"Day",r.start_day],
        [ar?"الحضور":"Check in",<TimeChange key="in" before={r.old_in} after={r.requested_in} day={r.start_day}/>],
        [ar?"الانصراف":"Check out",<TimeChange key="out" before={r.old_out} after={r.requested_out} day={r.start_day}/>],
      ]) as Details["fields"],
      [ar?"السبب":"Reason",r.reason],
      ...(r.attachment?[[ar?"المرفق":"Attachment",<a key="file" href={`/api/v1/leaves/${r.id}/file`} target="_blank" rel="noopener">{ar?"عرض المرفق":"View"}</a>] as Details["fields"][number]]:[]),
    ]};
  };
  return <section className="dash-panel">
    <header><h2>{ar?"طلبات التصحيح والإجازة":"Correction and leave requests"}</h2><Badge tone="plain">{data.total}</Badge></header>
    {!data.rows.length?<p className="home-empty">{ar?"لا توجد طلبات معلقة":"No pending requests"}</p>:<ul className="home-list home-requests">{data.rows.map(r=>
      <li key={r.id}>
        <div><strong>{r.name}</strong><span>{r.type==="leaves"?(ar?"إجازة":"Leave"):(ar?"تصحيح":"Correction")} · <bdi dir="ltr">{r.start_day}</bdi></span></div>
        <RowActions details={about(r)} review={review} open={details.open}/>
      </li>)}</ul>}
    {details.dialog}{review.dialog}
    <footer><Link className="home-button" href="/admin/reviews">{ar?"كل طلبات التصحيح":"All corrections"}</Link><Link className="home-button" href="/admin/leaves">{ar?"كل الإجازات":"All leaves"}</Link></footer>
  </section>;
}

function Projects({rows}:{rows:Home["projects"]}){
  const {locale}=useWorkspace(),t=useLabels(),ar=locale==="ar";
  return <section className="dash-panel">
    <header><h2>{t("project_summary")}</h2><Link href="/admin/projects">{t("projects")}</Link></header>
    {!rows.length?<p className="home-empty">{t("empty")}</p>:<ul className="home-projects">{rows.map(p=>{
      const present=p.on_time+p.late,all=present+p.missing,name=p.name||(ar?"بدون مشروع":"No project");
      const text=ar?`${name}: الحضور ${present} من ${all}`:`${name}: ${present} of ${all} present`;
      return <li key={p.name}>
        <span>{name}</span>
        <div className="home-track" role="img" aria-label={text} title={text}><i style={{width:(all?100*present/all:0)+"%"}}/></div>
        <span className="home-count"><bdi dir="ltr">{present}/{all}</bdi><b>{percent(present,all)}%</b></span>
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
        <UrgentList rows={data.urgent}/>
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
