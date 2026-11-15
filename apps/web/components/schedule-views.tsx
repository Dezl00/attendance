"use client";

import Link from "next/link";
import { CalendarDays,ChevronLeft,ChevronRight,Clock3,FileClock,MapPin } from "lucide-react";
import { useState } from "react";
import { useWorkspace } from "./workspace";
import { useSession } from "./session";
import { Pane } from "./app-shell";
import { AttendanceAction } from "./attendance-action";
import { ProjectProximity } from "./project-proximity";
import { Empty,Heading,MenuLink,Retry,Skeleton,stamp } from "./common";
import { addDays,dateOf,format,iso,isFriday,weekOf } from "../lib/schedule";
import { useData,type Row } from "../lib/client";

function ScheduleCard(){
  const {t}=useWorkspace();return <section className="card"><div className="section-title"><h2>{t.schedule}</h2><Clock3 size={18}/></div>
    <div className="time-row"><div><span>{t.starts}</span><strong>{t.six}</strong></div><span className="time-separator">—</span><div><span>{t.ends}</span><strong>{t.three}</strong></div></div>
    <footer className="card-footer"><span>{t.breakValue}</span><span>{t.zone}</span></footer></section>;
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
  const {tr,t,today,locale}=useWorkspace();
  return <Pane id="/week"><Heading title={tr("week")}/><section className="card week-card">{weekOf(dateOf(today)).map(day=><div className="week-row" key={iso(day)} data-current={iso(day)===today}>
    <div><strong>{format(day,locale,{weekday:"long"})}</strong><span className="muted">{format(day,locale,{day:"numeric",month:"short"})}</span></div>
    <span>{isFriday(day)?t.rest:t.hours}</span></div>)}</section><ScheduleCard/></Pane>;
}
export function Calendar(){
  const {tr,t,locale,today,selectedDay,setSelectedDay}=useWorkspace();
  const selected=dateOf(selectedDay),year=selected.getUTCFullYear(),month=selected.getUTCMonth();
  const first=new Date(Date.UTC(year,month,1)),last=new Date(Date.UTC(year,month+1,0));
  const {user}=useSession();
  const result=useData("reports?type=matrix&from="+iso(first)+"&to="+iso(last)+"&employee="+user.id+"&locale="+locale);
  const start=addDays(first,-((first.getUTCDay()+1)%7)),days=Array.from({length:42},(_,i)=>addDays(start,i));
  const dayStatus=(day:Date)=>result.data?.rows?.[0]?.[day.getUTCDate()+1]??"";
  function changeMonth(delta:number){setSelectedDay(iso(new Date(Date.UTC(year,month+delta,1))));}
  return <Pane id="/calendar"><Heading title={tr("calendar")} action={<button onClick={()=>setSelectedDay(today)}>{t.jump}</button>}/>
    <section className="card calendar-card"><header className="calendar-controls"><button className="icon-button" aria-label={t.previous} onClick={()=>changeMonth(-1)}><ChevronRight/></button>
    <h2>{format(first,locale,{month:"long",year:"numeric"})}</h2><button className="icon-button" aria-label={t.next} onClick={()=>changeMonth(1)}><ChevronLeft/></button></header>
    <div className="calendar-grid">{weekOf(first).map(d=><span className="weekday" key={iso(d)}>{format(d,locale,{weekday:"short"})}</span>)}
      {days.map(d=><button type="button" key={iso(d)} className={"calendar-day "+(d.getUTCMonth()!==month?"outside-month":"")} data-selected={iso(d)===selectedDay} data-today={iso(d)===today}
      onClick={()=>setSelectedDay(iso(d))}><span>{format(d,locale,{day:"numeric"})}</span><small>{d.getUTCMonth()===month?dayStatus(d):""}</small></button>)}</div>
    <div className="calendar-selected"><strong>{format(selected,locale,{weekday:"long",day:"numeric",month:"long"})}</strong><span>{dayStatus(selected)||(isFriday(selected)?t.rest:t.hours)}</span></div>
    {result.error&&<Retry code={result.error} onRetry={result.reload}/>}</section></Pane>;
}
export function History(){
  const {tr,locale,today}=useWorkspace(),{user,online}=useSession(),[page,setPage]=useState(1),[selected,setSelected]=useState(today),[all,setAll]=useState(false);
  const day=dateOf(selected),first=new Date(Date.UTC(day.getUTCFullYear(),day.getUTCMonth(),1)),last=new Date(Date.UTC(day.getUTCFullYear(),day.getUTCMonth()+1,0));
  const result=useData<Row[]>(online?`attendance/history?page=${page}&from=${iso(first)}&to=${iso(last)}`:null);
  const [cached,setCached]=useState<Row[]>();
  // Keep only a small recent history snapshot for the same account.
  const rows=(result.data??cached)?.filter(r=>all?r.work_day>=iso(first)&&r.work_day<=iso(last):r.work_day===selected);
  ReactUseHistoryCache(user.id,result.data,setCached);
  return <Pane id="/history"><Heading title={tr("history")} action={<Link className="button" href="/calendar" scroll={false}><CalendarDays size={17}/>{tr("calendar")}</Link>}/>
    <section className="card"><header className="calendar-controls"><button aria-label={tr("previous")} onClick={()=>{setSelected(iso(new Date(Date.UTC(day.getUTCFullYear(),day.getUTCMonth()-1,1))));setPage(1);}}><ChevronRight/></button><h2>{format(first,locale,{month:"long",year:"numeric"})}</h2><button aria-label={tr("next")} onClick={()=>{setSelected(iso(new Date(Date.UTC(day.getUTCFullYear(),day.getUTCMonth()+1,1))));setPage(1);}}><ChevronLeft/></button></header>
    <div className="history-days" role="tablist">{Array.from({length:last.getUTCDate()},(_,i)=>addDays(first,i)).map(d=><button role="tab" aria-selected={!all&&iso(d)===selected} key={iso(d)} onClick={()=>{setSelected(iso(d));setAll(false);}}><small>{format(d,locale,{weekday:"short"})}</small><strong>{d.getUTCDate()}</strong></button>)}</div><button onClick={()=>setAll(!all)}>{all?(locale==="ar"?"عرض اليوم":"Show day"):(locale==="ar"?"عرض الشهر كاملًا":"Show month")}</button></section>
    {result.error?<Retry code={result.error} onRetry={result.reload}/>:!rows?<Skeleton/>:!rows.length?<Empty/>:
      <div className="record-list">{rows.map(r=><details className="card record" key={r.id}><summary><div><strong>{format(dateOf(r.work_day),locale,{weekday:"short",day:"numeric",month:"long"})}</strong>
        <small>{r.in_project}</small></div><div><span className={"badge "+(r.late_minutes?"warn":r.out_at?"positive":"")}>{tr(r.late_minutes?"late":r.out_at?"completed":"open")}</span>
        <span>{stamp(r.in_at,locale)} — {stamp(r.out_at,locale)}</span></div></summary><dl>{["in_at","out_at","in_project","out_project","net_minutes","actual_minutes","overtime_minutes",...(r.late_minutes?["late_minutes"]:[])].map(k=>
          <div key={k}><dt>{tr(k)}</dt><dd>{k.endsWith("_at")?stamp(r[k],locale,true):r[k]??"—"}</dd></div>)}</dl><Link className="button" href={"/corrections?day="+r.work_day} scroll={false}>{tr("corrections")}</Link></details>)}</div>}
    <div className="pagination"><button disabled={page===1} onClick={()=>setPage(page-1)}>{tr("previous")}</button><span>{page}</span><button disabled={!result.data||result.data.length<80} onClick={()=>setPage(page+1)}>{tr("next")}</button></div></Pane>;
}
import { useEffect } from "react";
function ReactUseHistoryCache(id:string,rows:Row[]|undefined,setCached:(r:Row[])=>void){
  useEffect(()=>{if(window.attendanceStore)void window.attendanceStore.cache("history:"+id).then(setCached).catch(()=>{});},[id,setCached]);
  useEffect(()=>{if(rows&&window.attendanceStore)void window.attendanceStore.put("history:"+id,rows).catch(()=>{});},[id,rows]);
}
