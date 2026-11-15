"use client";
import Link from "next/link";
import { useState } from "react";
import { useData,type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
import { AdminPage, Choices, QueryState, useLabels } from "./admin-ui";
import { NotificationComposer } from "./admin-notifications";

export function Dashboard() {
  const t=useLabels(),{today}=useWorkspace(),query=useData<{stats:Row;types:Row[];projects:Row[];trend:Row[]}>("dashboard");
  const [range,setRange]=useState("month_trend"),data=query.data,trend=data?.trend.slice(range==="month_trend"?-30:-7)??[],peak=Math.max(1,...trend.map(r=>r.count));
  return <AdminPage title={t("dashboard")} actions={<time dateTime={today}><bdi>{today}</bdi></time>}><QueryState query={query}>{data&&<>
    <section className="admin-metrics" aria-label={t("metrics")}>{["employees","active","checked_in","absent","completed","open","pending","late"].filter(k=>data.stats[k]!=null).map(k=>
      <div className="admin-metric" key={k}><span>{t(k==="active"?"stat_active":k)}</span><strong>{data.stats[k]}</strong></div>)}</section>
    <section className="admin-card"><div className="admin-section-head"><h2>{t("attendance")}</h2><label><Choices value={range} onChange={setRange} values={["weekly_trend","month_trend"]}/></label></div>
      <div className="admin-trend" role="img" aria-label={t(range)}>{trend.map(r=><span key={r.day} title={r.day+" · "+r.count} style={{height:(r.count/peak*95)+"%"}}/>)}</div>
      <div className="admin-scale"><time>{trend[0]?.day}</time><time>{trend.at(-1)?.day}</time></div>
      <details><summary>{t("view_details")}</summary><ul className="admin-list">{trend.map(r=><li key={r.day}><bdi>{r.day}</bdi><strong>{r.count}</strong></li>)}</ul></details>
    </section><div className="admin-columns">{[["project_summary",data.projects],["employee_count",data.types]].map(([id,rows])=>{
      const list=rows as Row[];return <section className="admin-card" key={String(id)}><h2>{t(String(id))}</h2>{list.length?<ul className="admin-list">{list.map(r=><li key={r.name??r.employee_type}><span>{r.name??t(r.employee_type)}</span><strong>{r.count}</strong></li>)}</ul>:<p>{t("empty")}</p>}</section>;
    })}</div><NotificationComposer/><nav className="admin-links" aria-label={t("links")}><Link href="/admin/reviews">{t("reviews")}</Link><Link href="/admin/reports?type=missing_checkout">{t("missing_checkout")}</Link></nav>
  </>}</QueryState></AdminPage>;
}
