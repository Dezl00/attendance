"use client";

import {Fragment, useState} from "react";
import {ChevronDown} from "lucide-react";
import {useReportText} from "./report-tools";
import type {Row} from "../lib/client";

type Cell=string|number|null;

// Rows are already paged, permission-filtered and formatted by the report service.
// Derive groups only from visible columns. No extra detail requests on expansion.
export function ReportList({doc,admin,live,drill}:{doc:Row;admin:boolean;live:boolean;drill:(id:string)=>void}){
  const {l}=useReportText();
  const keys:string[]=doc.keys,columns:string[]=doc.columns;
  const buckets=new Map<string,number[]>();
  const get=(row:Cell[],key:string)=>row[keys.indexOf(key)];
  const groups=live&&["status","in_at","out_at"].every(k=>keys.includes(k));
  const open=l("سجلات مفتوحة","Open records"),complete=l("سجلات مكتملة","Completed records");
  doc.rows.forEach((row:Cell[],i:number)=>{
    const title=groups?(get(row,"in_at")?(get(row,"out_at")?complete:open):String(get(row,"status")??"—")):"";
    if(!buckets.has(title))buckets.set(title,[]);
    buckets.get(title)!.push(i);
  });
  const primary=(!admin&&keys.includes("day"))?"day":keys.includes("name")?"name":keys[0];
  const preferred=["status","day","in_at","out_at","total","absences","net","late_count","rate",...keys];
  const brief=Array.from(new Set(preferred)).filter(k=>k!==primary&&keys.includes(k)&&
    !(live&&k==="day")&&(admin||k!=="name")).slice(0,live?3:4);
  return <div className="record-groups">
    {groups&&doc.total>doc.rows.length&&<small>{l("الأعداد تخص الصفحة المعروضة","Counts on this page")}</small>}
    {Array.from(buckets,([name,indices])=>{
      const entries=indices.map(i=><RecordLine key={String(doc.ids[i]??"")+"-"+i}
        title={get(doc.rows[i],primary)} fields={brief.map(k=>[columns[keys.indexOf(k)],get(doc.rows[i],k)])}
        columns={columns} row={doc.rows[i]} action={admin&&doc.ids[i]&&keys.includes("name")?()=>drill(doc.ids[i]):undefined}/>);
      return name?<details open key={name} className="record-group">
        <summary><span data-tone={name===complete?"good":name===open?"open":"neutral"}>{name}</span><bdi>{indices.length}</bdi></summary>
        {entries}</details>:<Fragment key="list">{entries}</Fragment>;
    })}
  </div>;
}

function RecordLine({title,fields,columns,row,action}:{
  title:Cell;fields:[string,Cell][];columns:string[];row:Cell[];action?:(()=>void)
}){
  const {l}=useReportText();
  const [expanded,toggle]=useState(false);
  return <div className="report-entry">
    <button className="entry-summary" type="button" aria-expanded={expanded} onClick={()=>toggle(!expanded)}>
      <strong><bdi>{title??"—"}</bdi></strong>
      <span className="entry-facts">{fields.map(([name,value],i)=><span key={i}><small>{name}</small><bdi>{value??"—"}</bdi></span>)}</span>
      <ChevronDown size={17}/>
    </button>
    {expanded&&<div className="entry-body">
      <dl>{columns.map((name,i)=><div key={i}><dt>{name}</dt><dd><bdi>{row[i]??"—"}</bdi></dd></div>)}</dl>
      {action&&<button onClick={action}>{l("عرض تقرير الموظف","View employee report")}</button>}
    </div>}
  </div>;
}
