"use client";
import { usePathname, useRouter, useSearchParams } from "next/navigation";
import { useState, type FormEvent } from "react";
import { Download, FileSpreadsheet } from "lucide-react";
import { useData, type Row } from "../lib/client";
import { addDays,dateOf,iso } from "../lib/schedule";
import { useWorkspace } from "./workspace";
import { useSession } from "./session";
import { AdminPage, Choices, EmployeePicker, Field, Grid, Notice, Pager, QueryState, types, useLabels } from "./admin-ui";

const reportKinds = ["daily","weekly","monthly","attendance","employee","employee_type","project","region","missing_checkout","corrections","anomalies","late_history","hours","matrix"];
const statuses = ["present","absent","late","off","leave","incomplete","review","scheduled"];
type Report = { title:string;range:string;total:number;columns:string[];rows:(string|number|null)[][] };
function preset(kind:string,to:string) {
  if(kind==="weekly")return iso(addDays(dateOf(to),-6));
  if(kind==="monthly"||kind==="matrix")return to.slice(0,7)+"-01";
  return to;
}
export function ReportsView({admin=false,attendance=false}:{admin?:boolean;attendance?:boolean}) {
  const params=useSearchParams();
  return <ReportScreen key={params.toString()} initial={params.toString()} admin={admin} attendance={attendance}/>;
}
function ReportScreen({initial,admin,attendance}:{initial:string;admin:boolean;attendance:boolean}) {
  const path=usePathname(),router=useRouter(),t=useLabels(),{locale,today}=useWorkspace(),{user}=useSession();
  const parsed=new URLSearchParams(initial);
  const kind=parsed.get("type")??(attendance?"attendance":"daily"),end=parsed.get("to")??today;
  const selected:Record<string,string> = Object.fromEntries(parsed);
  selected.type=kind;selected.to=end;selected.from=parsed.get("from")??preset(kind,end);
  const [draft,setDraft]=useState(selected),[page,setPage]=useState(1),[exporting,setExporting]=useState(""),[fault,setFault]=useState("");
  const projects=useData<Row[]>(admin?"projects?all=1":null);
  const filter=new URLSearchParams(Object.entries(selected).filter(([k,v])=>!!v&&!["page","format","locale"].includes(k)));
  if(!admin && user)filter.set("employee",user.id);
  filter.set("locale",locale);
  const query=useData<Report>(user?"reports?"+filter+"&page="+page:null);
  const set=(key:string,value:string)=>setDraft(prev=>({...prev,[key]:value}));
  function changeKind(value:string) {
    setDraft(prev=>({...prev,type:value,from:preset(value,prev.to||today)}));
  }
  function apply(e:FormEvent) {
    e.preventDefault();
    const next=new URLSearchParams(Object.entries(draft).filter(([k,v])=>!!v&&!["page","format","locale"].includes(k)));
    if(!admin)next.delete("employee");
    router.replace(path+"?"+next.toString(),{scroll:false});setPage(1);
  }
  async function download(format:"pdf"|"xlsx") {
    if(exporting)return;setFault("");setExporting(format);
    try{
      const res=await fetch("/api/v1/reports?"+filter+"&format="+format,{cache:"no-store"});
      if(!res.ok){const failure=await res.json();throw Error(failure.error??"error");}
      const url=URL.createObjectURL(await res.blob());
      const a=document.createElement("a");a.href=url;a.download="Beyond-Attendance-"+kind+"-"+selected.from+"."+format;
      document.body.appendChild(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),30000);
    }catch(e){setFault(e instanceof Error?e.message:"error");}finally{setExporting("");}
  }
  const projectField=(key:string)=><Field key={key} label={t(key)}><select value={draft[key]??""} onChange={e=>set(key,e.target.value)}>
    <option value="">{t("all")}</option>{(projects.data??[]).map(p=><option value={p.id} key={p.id}>{p.name} · {p.code}</option>)}</select></Field>;
  const activeQuery=Boolean(selected.employee||selected.project||selected.in_project||selected.out_project||selected.region||selected.employee_type||selected.status||selected.corrected);
  return <AdminPage title={t(attendance?"attendance":"reports")}>
    <form className="admin-card admin-form" onSubmit={apply}><div className="admin-fields">
      <Field label={t("report_type")}><Choices value={draft.type} values={admin?reportKinds:["daily","weekly","monthly","attendance","hours","matrix"]} onChange={changeKind}/></Field>
      <Field label={t("from")}><input lang="en" dir="ltr" type="date" required value={draft.from} max={draft.to} onChange={e=>set("from",e.target.value)}/></Field>
      <Field label={t("to")}><input lang="en" dir="ltr" type="date" required value={draft.to} min={draft.from} onChange={e=>set("to",e.target.value)}/></Field>
    </div>
    {admin&&<details open={activeQuery||undefined}><summary>{t("field_filters")}</summary><div className="admin-form">
      <EmployeePicker value={draft.employee??""} onChange={id=>set("employee",id)}/>
      <div className="admin-fields">
        <Field label={t("employee_type")}><Choices all values={types} value={draft.employee_type??""} onChange={v=>set("employee_type",v)}/></Field>
        {draft.type!=="corrections"&&projectField("project")}
        {!["corrections","anomalies"].includes(draft.type)&&["in_project","out_project"].map(projectField)}
        {draft.type!=="corrections"&&<Field label={t("region")}><input value={draft.region??""} maxLength={90} onChange={e=>set("region",e.target.value)}/></Field>}
        {!["corrections","anomalies"].includes(draft.type)&&<><Field label={t("status")}><Choices all values={statuses} value={draft.status??""} onChange={v=>set("status",v)}/></Field>
        <Field label={t("corrected")}><select value={draft.corrected??""} onChange={e=>set("corrected",e.target.value)}><option value="">{t("all")}</option><option value="true">{t("yes")}</option><option value="false">{t("no")}</option></select></Field></>}
      </div></div></details>}
      <div className="admin-actions"><button className="admin-primary" type="submit">{t("preview")}</button>
      {initial&&<button type="button" onClick={()=>router.replace(path,{scroll:false})}>{t("clear_filters")}</button>}</div></form>
    <div className="admin-card report-grid"><QueryState query={query}>{query.data&&<>
      <header className="admin-section-head"><div><h2>{query.data.title}</h2><bdi>{query.data.range}</bdi> · {query.data.total} {t("rows")}</div><div className="admin-actions">
      <button type="button" onClick={()=>download("pdf")} disabled={!!exporting}><Download size={15}/>{t("export_pdf")}</button>
      {admin&&<button type="button" onClick={()=>download("xlsx")} disabled={!!exporting}><FileSpreadsheet size={15}/>{t("export_xlsx")}</button>}</div></header>
      {fault&&<Notice message={fault}/>}<Grid headers={query.data.columns} rows={query.data.rows}/><Pager page={page} setPage={setPage} more={page*80<query.data.total}/>
    </>}</QueryState></div>
  </AdminPage>;
}
export default ReportsView;
