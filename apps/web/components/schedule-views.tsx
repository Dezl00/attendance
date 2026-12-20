"use client";

import Link from "next/link";
import { CalendarDays,Check,ChevronLeft,ChevronRight,Clock3,FileClock,MapPin } from "lucide-react";
import { useEffect,useRef,useState } from "react";
import { useWorkspace } from "./workspace";
import { useSession,useViewState } from "./session";
import { Pane } from "./app-shell";
import { AttendanceAction } from "./attendance-action";
import { ProjectProximity } from "./project-proximity";
import { Empty,Heading,MenuLink,Retry,Skeleton,stamp } from "./common";
import { addDays,dateOf,format,iso,latinDigits,weekOf } from "../lib/schedule";
import { useData,type Row } from "../lib/client";

function ScheduleCard(){
  const {t,locale}=useWorkspace(),{data:v}=useData("attendance/today");return <section className="card"><div className="section-title"><h2>{t.schedule}</h2><Clock3 size={18}/></div>
    <div className="time-row"><div><span>{t.starts}</span><strong>{v?.shift_start?.slice(0,5)??"—"}</strong></div><span className="time-separator">—</span><div><span>{t.ends}</span><strong>{v?.shift_end?.slice(0,5)??"—"}</strong></div></div>
    <footer className="card-footer"><span>{v?.rest?t.rest:v&&v.break_mode!=="none"?t.break+" · "+(v.break_mode==="window"?v.break_start+" – "+v.break_end:v.break_minutes+(locale==="ar"?" دقيقة":" min")):"—"}</span><span>{t.zone}</span></footer></section>;
}
export function Today(){
  const {tr}=useWorkspace(),{user}=useSession();
  return <Pane id="/"><AttendanceAction/><ProjectProximity/><div className="home-grid home-details"><ScheduleCard/>
    <section className="card"><div className="section-title"><h2>{user.name}</h2><span className="badge">{tr(user.employee_type)}</span></div>
      <div className="menu-list"><MenuLink href="/history" icon={<FileClock size={19}/>}>{tr("history")}</MenuLink>
      <MenuLink href="/calendar" icon={<CalendarDays size={19}/>}>{tr("calendar")}</MenuLink>
      <MenuLink href="/reports" icon={<Clock3 size={19}/>}>{tr("reports")}</MenuLink></div></section>
  </div></Pane>;
}
export function Week(){
  const {tr,t,today,locale}=useWorkspace(),week=useData<Row[]>("attendance/week");
  return <Pane id="/week"><Heading title={tr("week")}/>{week.error?<Retry code={week.error} onRetry={week.reload}/>:!week.data?<Skeleton/>:<section className="card week-card">{week.data.map(r=>{const day=dateOf(r.day);return <div className="week-row" key={iso(day)} data-current={iso(day)===today}>
    <div><strong>{format(day,locale,{weekday:"long"})}</strong><span className="muted">{format(day,locale,{day:"numeric",month:"short"})}</span></div>
    <span>{r.leave_type?tr('leave'):r.rest?r.holiday||t.rest:r.shift_start.slice(0,5)+' – '+r.shift_end.slice(0,5)}</span></div>})}</section>}<ScheduleCard/></Pane>;
}
export function Calendar(){
  const {tr,t,locale,today,selectedDay,setSelectedDay}=useWorkspace();
  const selected=dateOf(selectedDay),year=selected.getUTCFullYear(),month=selected.getUTCMonth();
  const first=new Date(Date.UTC(year,month,1)),last=new Date(Date.UTC(year,month+1,0));
  const {user}=useSession();
  const result=useData("reports?type=matrix&from="+iso(first)+"&to="+iso(last)+"&employee="+user.id+"&locale="+locale);
  const start=addDays(first,-((first.getUTCDay()+1)%7)),days=Array.from({length:42},(_,i)=>addDays(start,i));
  const dayStatus=(day:Date)=>latinDigits(String(result.data?.rows?.[0]?.[day.getUTCDate()]??""));
  function changeMonth(delta:number){setSelectedDay(iso(new Date(Date.UTC(year,month+delta,1))));}
  return <Pane id="/calendar"><Heading title={tr("calendar")} action={<button onClick={()=>setSelectedDay(today)}>{t.jump}</button>}/>
    <section className="card calendar-card"><header className="calendar-controls"><button className="icon-button" aria-label={t.previous} onClick={()=>changeMonth(-1)}><ChevronRight/></button>
    <h2>{format(first,locale,{month:"long",year:"numeric"})}</h2><button className="icon-button" aria-label={t.next} onClick={()=>changeMonth(1)}><ChevronLeft/></button></header>
    <div className="calendar-grid">{weekOf(first).map(d=><span className="weekday" key={iso(d)}>{format(d,locale,{weekday:"short"})}</span>)}
      {days.map(d=><button type="button" key={iso(d)} className={"calendar-day "+(d.getUTCMonth()!==month?"outside-month":"")} data-selected={iso(d)===selectedDay} data-today={iso(d)===today}
      onClick={()=>setSelectedDay(iso(d))}><span>{format(d,locale,{day:"numeric"})}</span><small>{d.getUTCMonth()===month?dayStatus(d):""}</small></button>)}</div>
    <div className="calendar-selected"><strong>{format(selected,locale,{weekday:"long",day:"numeric",month:"long"})}</strong><span>{dayStatus(selected)||"—"}</span></div>
    {result.error&&<Retry code={result.error} onRetry={result.reload}/>}</section></Pane>;
}
export function History(){
  const {tr,locale,today}=useWorkspace(),{user,online}=useSession(),[page,setPage]=useViewState("history.page",1),[selected,setSelected]=useViewState("history.day",today),[all,setAll]=useViewState("history.all",false);
  const daysRef=useRef<HTMLDivElement>(null);
  const day=dateOf(selected),first=new Date(Date.UTC(day.getUTCFullYear(),day.getUTCMonth(),1)),last=new Date(Date.UTC(day.getUTCFullYear(),day.getUTCMonth()+1,0));
  const result=useData<Row[]>(online?`attendance/history?page=${page}&from=${iso(first)}&to=${iso(last)}`:null);
  const [cached,setCached]=useState<Row[]>();
  // Keep only a small recent history snapshot for the same account.
  const rows=(result.data??cached)?.filter(r=>all?r.work_day>=iso(first)&&r.work_day<=iso(last):r.work_day===selected);
  ReactUseHistoryCache(user.id,result.data,setCached);
  useEffect(()=>{daysRef.current?.querySelector('[aria-selected="true"]')?.scrollIntoView({block:"nearest",inline:"center",behavior:"instant"});},[selected]);
  return <Pane id="/history"><Heading title={tr("history")} action={<Link className="button" href="/calendar" scroll={false}><CalendarDays size={17}/>{tr("calendar")}</Link>}/>
    <section className="card"><header className="calendar-controls"><button aria-label={tr("previous")} onClick={()=>{setSelected(iso(new Date(Date.UTC(day.getUTCFullYear(),day.getUTCMonth()-1,1))));setPage(1);}}><ChevronRight/></button><h2>{format(first,locale,{month:"long",year:"numeric"})}</h2><button aria-label={tr("next")} onClick={()=>{setSelected(iso(new Date(Date.UTC(day.getUTCFullYear(),day.getUTCMonth()+1,1))));setPage(1);}}><ChevronLeft/></button></header>
    <div className="history-days" role="tablist" ref={daysRef}>{Array.from({length:last.getUTCDate()},(_,i)=>addDays(first,i)).map(d=><button role="tab" aria-selected={!all&&iso(d)===selected} key={iso(d)} onClick={()=>{setSelected(iso(d));setAll(false);}}><small>{format(d,locale,{weekday:"short"})}</small><strong>{latinDigits(String(d.getUTCDate()))}</strong></button>)}</div><div className="history-tools"><button onClick={()=>{setSelected(today);setPage(1);setAll(false)}}>{tr("today")}</button>
      <input aria-label={tr("history")} type="date" dir="ltr" value={selected} onChange={e=>{if(e.target.value){setSelected(e.target.value);setPage(1);setAll(false)}}}/>
      <button onClick={()=>{setAll(!all);setPage(1)}}>{all?(locale==="ar"?"عرض اليوم":"Show day"):(locale==="ar"?"عرض الشهر كاملًا":"Show month")}</button></div></section>
    {result.error?<Retry code={result.error} onRetry={result.reload}/>:!rows?<Skeleton/>:!rows.length?<Empty/>:
      <div className="record-list">{rows.map(r=><article className="card timeline-card" key={r.id}>
        <header className="timeline-summary"><strong>{format(dateOf(r.work_day),locale,{weekday:"long",day:"numeric",month:"long"})}</strong><span className={"badge "+(r.late_minutes?"warn":r.out_at?"positive":"")}>{tr(r.late_minutes?"late":r.out_at?"completed":"open")}</span></header>
        <div className="attendance-timeline">{[{key:"in",label:tr("in_at"),time:r.in_at,project:r.in_project},{key:"out",label:tr("out_at"),time:r.out_at,project:r.out_project}].map((step,index)=><div className="timeline-step" key={step.key}>
          <div className="timeline-rail"><span className={"timeline-marker "+(step.time?"is-complete":"")}>{step.time?<Check size={15}/>:<Clock3 size={14}/>}</span>{index===0&&<span className="timeline-connector"/>}</div>
          <div className="timeline-entry"><div className="timeline-entry-head"><strong>{step.label}</strong><time dir="ltr">{stamp(step.time,locale)}</time></div><span className="timeline-project"><MapPin size={14}/>{step.project||"—"}</span></div>
        </div>)}</div>
        <footer className="timeline-footer"><span>{tr("net_minutes")}: <bdi>{latinDigits(String(r.net_minutes??"—"))}</bdi></span><Link className="quiet-link" href={"/corrections?day="+r.work_day} scroll={false}>{tr("corrections")}</Link></footer>
      </article>)}</div>}
    {(page>1||Number(result.data?.length)>=80)&&<div className="pagination"><button disabled={page===1} onClick={()=>setPage(page-1)}>{tr("previous")}</button><span>{page}</span><button disabled={!result.data||result.data.length<80} onClick={()=>setPage(page+1)}>{tr("next")}</button></div>}</Pane>;
}
function ReactUseHistoryCache(id:string,rows:Row[]|undefined,setCached:(r:Row[])=>void){
  useEffect(()=>{if(window.attendanceStore)void window.attendanceStore.cache("history:"+id).then(setCached).catch(()=>{});},[id,setCached]);
  useEffect(()=>{if(rows&&window.attendanceStore)void window.attendanceStore.put("history:"+id,rows).catch(()=>{});},[id,rows]);
}
