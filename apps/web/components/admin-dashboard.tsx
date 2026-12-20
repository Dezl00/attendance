"use client";
import Link from "next/link";
import { useViewState } from "./session";
import { useState } from "react";
import { ArrowUpRight, ChartSpline, Clock3, ClipboardCheck, UsersRound, UserCheck, UserX, type LucideIcon } from "lucide-react";
import { useData } from "../lib/client";
import { dateOf,format } from "../lib/schedule";
import { useWorkspace } from "./workspace";
import { AdminPage, QueryState, useLabels, types } from "./admin-ui";

type Day={day:string;count:number};
type Distribution={employee_type:string;count:number};
type Summary={
  stats:{employees:number;active:number;checked_in:number;absent:number;pending:number;completed:number;open:number;late?:number};
  projects:{name:string;count:number}[]; trend:Day[]; types:Distribution[];
};
const colors=["var(--blue)","var(--teal)","var(--amber)","var(--purple)"];

function Trend({days}:{days:Day[]}){
  const {locale}=useWorkspace(),ar=locale==="ar",t=useLabels();
  const [range,setRange]=useState(30),[focus,setFocus]=useState<number|null>(null);
  const data=days.slice(-range),peak=Math.max(4,...data.map(r=>r.count));
  const unit=Math.ceil(peak/4),max=unit*4;
  const x=(i:number)=>i/Math.max(data.length-1,1)*100;
  const points=data.map(({count},i)=>[x(i)*6,180*(1-count/max)]);
  const line=points.map(([a,b],i)=>{
    if(!i)return "M"+a+","+b;
    const [prev,y]=points[i-1],delta=(a-prev)*.36;
    return "C"+(prev+delta)+","+y+" "+(a-delta)+","+b+" "+a+","+b;
  }).join(" ");
  const label=(day:string)=>format(dateOf(day),locale,{day:"numeric",month:"short"});
  const index=focus??data.length-1,item=data[index];
  return <section className="dash-panel trend-panel">
    <header><h2>{ar?"حركة الحضور":"Attendance trend"}</h2>
      <div className="period-switch" role="group" aria-label={t("date_preset")}>
        {[7,30].map(n=><button type="button" key={n} aria-pressed={n===range} onClick={()=>{setRange(n);setFocus(null);}}>{n} {ar?(n===7?"أيام":"يومًا"):"days"}</button>)}
      </div>
    </header>
    {item&&<div className="trend-readout"><i/>{t("checked_in")} <strong>{item.count}</strong><span>·</span>{label(item.day)}</div>}
    {item&&<div className="plot" dir="ltr" role="slider" tabIndex={0} aria-label={t("attendance")} aria-valuemin={1} aria-valuemax={data.length} aria-valuenow={index+1} aria-valuetext={label(item.day)+" · "+item.count}
      onKeyDown={e=>{
        if(!["ArrowRight","ArrowLeft","Home","End","ArrowUp","ArrowDown"].includes(e.key))return;
        e.preventDefault();setFocus(e.key==="Home"?0:e.key==="End"?data.length-1:Math.min(data.length-1,Math.max(0,index+(["ArrowRight","ArrowUp"].includes(e.key)?1:-1))));
      }}
      onPointerMove={e=>{const r=e.currentTarget.getBoundingClientRect();setFocus(Math.max(0,Math.min(data.length-1,Math.round((e.clientX-r.left)/r.width*(data.length-1)))));}}
      onPointerLeave={e=>{if(e.pointerType==="mouse")setFocus(null);}}>
      {[0,1,2,3,4].map(i=><span className="plot-rule" key={i} style={{bottom:i*25+"%"}}><span>{unit*i}</span></span>)}
      <svg viewBox="0 0 600 180" preserveAspectRatio="none" aria-hidden="true">
        <path d={line+" L600,180 L0,180 Z"} fill="currentColor" fillOpacity=".055"/>
        <path d={line} fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" vectorEffect="non-scaling-stroke"/>
      </svg>
      <span className="plot-marker" style={{left:x(index)+"%"}}><i style={{bottom:item.count/max*100+"%"}}/></span>
      <div className="plot-dates">{Array.from({length:6},(_,i)=><span key={i}>{label(data[Math.round(i*(data.length-1)/5)].day)}</span>)}</div>
    </div>}
    <details><summary>{t("view_details")}</summary><ul className="dash-list">{data.map(row=><li key={row.day}><bdi>{row.day}</bdi><strong>{row.count}</strong></li>)}</ul></details>
  </section>;
}

function DistributionChart({rows}:{rows:Distribution[]}){
  const t=useLabels(),[focus,setFocus]=useState<number|null>(null);
  const total=rows.reduce((a,b)=>a+b.count,0);
  const slices=types.map((key,i)=>{
    const count=rows.find(r=>r.employee_type===key)?.count??0;
    return {name:t(key),count,portion:total?100*count/total:0,color:colors[i]};
  });
  return <section className="dash-panel breakdown">
    <h2>{t("employee_count")}</h2>
    <div className="ring">
      <svg viewBox="0 0 120 120" aria-hidden="true">
        {!total&&<circle cx="60" cy="60" r="51" fill="none" stroke="var(--border)" strokeWidth="13"/>}
        {slices.map(({name,portion,color},i)=>portion>0&&<circle key={name} cx="60" cy="60" r="51" transform="rotate(-90 60 60)" fill="none"
          pathLength={100} stroke={color} strokeWidth={focus===i?17:13} strokeDasharray={Math.max(portion*.7,portion-(portion===100?0:.7))+" 100"}
          strokeDashoffset={-slices.slice(0,i).reduce((a,b)=>a+b.portion,0)}
          onPointerEnter={()=>setFocus(i)} onPointerLeave={()=>setFocus(null)}/>)}
      </svg>
      <div><strong>{focus===null?total:Math.round(slices[focus].portion)+"%"}</strong><span>{focus===null?t("employees"):slices[focus].name}</span></div>
    </div>
    <div className="ring-legend">{slices.map(({name,color,count},i)=>
      <button key={name} aria-pressed={focus===i} onMouseEnter={()=>setFocus(i)} onMouseLeave={()=>setFocus(null)} onFocus={()=>setFocus(i)} onBlur={()=>setFocus(null)} onClick={()=>setFocus(i)}>
        <i style={{background:color}}/>{name}<strong>{count}</strong>
      </button>)}</div>
  </section>;
}

export function Dashboard(){
  const {locale}=useWorkspace(),t=useLabels(),ar=locale==="ar";
  const [analysis,showAnalysis]=useViewState("dashboard.analysis",false);
  const query=useData<Summary>("dashboard?view=overview"),data=query.data,s=data?.stats;
  const metrics:[string,number,LucideIcon,string,string][] = !s?[]:[
    [t("stat_active"),s.active,UsersRound,"blue","employees?scope=attendance"],
    [t("checked_in"),s.checked_in,UserCheck,"teal","attendance?status=present"],
    [ar?"الغياب":"Absent",s.absent,UserX,"red","attendance?status=absent"],
    [t("pending"),s.pending,ClipboardCheck,"amber","reviews"],
  ];
  return <AdminPage title={ar?"نظرة عامة":"Overview"} actions={<Link className="admin-link-button" href="/admin/reports"><ChartSpline size={17}/>{ar?"عرض التقارير":"View reports"}</Link>}>
    <QueryState query={query}>{data&&s&&<>
      <section className="dash-metrics" aria-label={t("metrics")}>{metrics.map(([name,value,Icon,color,slug])=>
        <Link href={"/admin/"+slug} key={slug}><i style={{color:"var(--"+color+")"}}><Icon size={21}/></i><div><span>{name}</span><strong>{value}</strong></div><ArrowUpRight size={16}/></Link>)}</section>
      <div className="view-tabs" role="group" aria-label={t("dashboard")}>
        <button aria-pressed={!analysis} onClick={()=>showAnalysis(false)}>{ar?"متابعة اليوم":"Today"}</button>
        <button aria-pressed={analysis} onClick={()=>showAnalysis(true)}>{ar?"التحليل":"Analysis"}</button>
      </div>
      {analysis?<div className="dash-grid"><Trend days={data.trend}/><DistributionChart rows={data.types}/></div>:
      <div className="dash-grid today-grid">
        <section className="dash-panel projects-panel">
          <header><h2>{t("project_summary")}</h2><Link href="/admin/projects">{t("projects")} <ArrowUpRight size={15}/></Link></header>
          {!data.projects.length?<p>{t("empty")}</p>:data.projects.slice(0,6).map(({name,count},i)=>
            <div className="project-line" key={name+i}><span>{name}</span><div><i style={{width:100*count/Math.max(1,data.projects[0].count)+"%",background:colors[i%4]}}/></div><strong>{count}</strong></div>)}
        </section>
        <section className="dash-panel">
          <header><h2>{t("for_day")}</h2><Clock3 size={17}/></header>
          <ul className="dash-list">
            <li><Link href="/admin/attendance?status=open">{t("open")}</Link><strong>{s.open}</strong></li>
            <li>{t("completed")}<strong>{s.completed}</strong></li>
            {s.late!=null&&<li><Link href="/admin/attendance?status=present&late_only=true">{t("late")}</Link><strong>{s.late}</strong></li>}
          </ul>
        </section>
      </div>}
    </>}</QueryState>
  </AdminPage>;
}
