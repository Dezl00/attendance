"use client";
import Link from "next/link";
import { useState } from "react";
import { useData,type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
import { AdminPage, Choices, QueryState, useLabels } from "./admin-ui";
import { NotificationComposer } from "./admin-notifications";
import { Activity, CalendarCheck2, CircleAlert, CircleCheck, ClipboardList, Clock3, UserRoundCheck, Users } from "lucide-react";

export function Dashboard() {
  const t=useLabels(),{today}=useWorkspace(),query=useData<{stats:Row;types:Row[];projects:Row[];trend:Row[]}>("dashboard");
  const [range,setRange]=useState("month_trend"),data=query.data,trend=data?.trend.slice(range==="month_trend"?-30:-7)??[],peak=Math.max(1,...trend.map(r=>r.count));
  const iconByMetric:Record<string,typeof Users>={employees:Users,active:UserRoundCheck,checked_in:CalendarCheck2,absent:CircleAlert,completed:CircleCheck,open:Clock3,pending:ClipboardList,late:Activity};
  return <AdminPage title={t("dashboard")} actions={<time dateTime={today}><bdi>{today}</bdi></time>}><QueryState query={query}>{data&&<>
    <section className="admin-metrics" aria-label={t("metrics")}>{["employees","active","checked_in","absent","completed","open","pending","late"].filter(k=>data.stats[k]!=null).map(k=>{
      const Icon=iconByMetric[k]??Activity;return <div className="admin-metric" key={k}><span>{t(k==="active"?"stat_active":k)}</span><i className="admin-metric-icon"><Icon size={17} aria-hidden="true"/></i><strong>{data.stats[k]}</strong></div>;
    })}</section>
    <div className="admin-dashboard-overview">
      <section className="admin-card admin-trend-panel"><div className="admin-section-head"><div><h2>{t("attendance")}</h2><p>{t(range)}</p></div><label><Choices value={range} onChange={setRange} values={["weekly_trend","month_trend"]}/></label></div>
        <div className="admin-trend" role="img" aria-label={t(range)}>{trend.map(r=><span key={r.day} title={r.day+" · "+r.count} style={{height:Math.max(5,r.count/peak*100)+"%"}}/>)}</div>
        <div className="admin-scale"><time>{trend[0]?.day}</time><time>{trend.at(-1)?.day}</time></div>
        <details><summary>{t("view_details")}</summary><ul className="admin-list">{trend.map(row=><li key={row.day}><bdi>{row.day}</bdi><strong>{row.count}</strong></li>)}</ul></details>
      </section>
      <section className="admin-card admin-project-summary"><div className="admin-section-head"><h2>{t("project_summary")}</h2><Link href="/admin/projects">{t("projects")}</Link></div>
        {data.projects.length?<ul className="admin-list">{data.projects.slice(0,6).map(project=><li key={project.name}><span>{project.name}</span><strong>{project.count}</strong></li>)}</ul>:<p>{t("empty")}</p>}
      </section>
    </div>
    <div className="admin-dashboard-lower">
      <section className="admin-card"><div className="admin-section-head"><h2>{t("employee_count")}</h2><Users size={17}/></div>{data.types.length?<ul className="admin-list">{data.types.map(row=><li key={row.employee_type}><span>{t(row.employee_type)}</span><strong>{row.count}</strong></li>)}</ul>:<p>{t("empty")}</p>}</section>
      <section className="admin-card admin-shortcuts"><h2>{t("links")}</h2><Link href="/admin/reviews"><ClipboardList size={17}/>{t("reviews")}</Link><Link href="/admin/reports?type=missing_checkout"><Clock3 size={17}/>{t("missing_checkout")}</Link></section>
    </div>
    <NotificationComposer/>
  </>}</QueryState></AdminPage>;
}
