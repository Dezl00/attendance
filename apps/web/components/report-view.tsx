"use client";
import { SearchSelect } from "./search-select";
import { usePathname, useRouter, useSearchParams } from "next/navigation";
import { useEffect, useState, type FormEvent, type ReactNode } from "react";
import { Download, FileSpreadsheet, Filter, X } from "lucide-react";
import { useData, type Row } from "../lib/client";
import { addDays,dateOf,iso } from "../lib/schedule";
import { useWorkspace } from "./workspace";
import { useSession } from "./session";
import { AdminPage, Choices, EmployeePicker, Field, Grid, Notice, Pager, QueryState, types, useLabels } from "./admin-ui";
import "./report-view.css";

const periods = ["daily","weekly","monthly","custom"];
const reportKinds = ["attendance","employee","employee_type","project","region","missing_checkout","corrections","anomalies","late_history","hours","matrix"];
const legacyPeriods = ["daily","weekly","monthly"];
const statuslessKinds = ["missing_checkout","corrections","anomalies","late_history"];
type Filters = Record<string,string>;
type Report = { title:string;range:string;total:number;columns:string[];rows:(string|number|null)[][] };
function monthRange(month:string,today:string):[string,string] {
  const [year,number]=month.split("-").map(Number);
  const from=month+"-01";
  const last=new Date(Date.UTC(year,number,0)).toISOString().slice(0,10);
  return [from,last>today?today:last];
}
function periodRange(period:string,to:string,month:string):[string,string] {
  if(period==="weekly")return [iso(addDays(dateOf(to),-6)),to];
  if(period==="monthly")return monthRange(month,to);
  return [to,to];
}
function mobileViewport() {
  return typeof window!=="undefined" && window.matchMedia("(max-width: 650px)").matches;
}
export function ReportsView({admin=false,attendance=false}:{admin?:boolean;attendance?:boolean}) {
  const params=useSearchParams();
  return <ReportScreen key={params.toString()} initial={params.toString()} admin={admin} attendance={attendance}/>;
}
function ReportScreen({initial,admin,attendance}:{initial:string;admin:boolean;attendance:boolean}) {
  const path=usePathname(),router=useRouter(),t=useLabels(),{locale,today}=useWorkspace(),{user}=useSession();
  const parsed=new URLSearchParams(initial);
  const rawKind=parsed.get("type")??(attendance?"attendance":"attendance");
  const kind=legacyPeriods.includes(rawKind)?"attendance":rawKind;
  const period=parsed.get("period")??(legacyPeriods.includes(rawKind)?rawKind:parsed.has("from")&&parsed.has("to")?"custom":"daily");
  const selected:Filters=Object.fromEntries(parsed);
  const requestedMonth=parsed.get("month")??(parsed.get("to")??today).slice(0,7);
  const month=/^\d{4}-(0[1-9]|1[0-2])$/.test(requestedMonth)&&requestedMonth<=today.slice(0,7)
    ? requestedMonth
    : today.slice(0,7);
  const range=parsed.has("from")&&parsed.has("to")
    ? [parsed.get("from")!,parsed.get("to")!] as [string,string]
    : periodRange(period,parsed.get("to")??today,month);
  selected.type=reportKinds.includes(kind)?kind:"attendance";
  selected.period=periods.includes(period)?period:"daily";
  selected.month=month;
  selected.from=range[0];selected.to=range[1];
  if(statuslessKinds.includes(selected.type)){delete selected.status;delete selected.late_only;}
  if(selected.type==="corrections"){delete selected.project;delete selected.region;}
  if(selected.status!=="present")delete selected.late_only;
  const [draft,setDraft]=useState<Filters>(selected),[secondaryDraft,setSecondaryDraft]=useState<Filters>(selected),[page,setPage]=useState(1),[exporting,setExporting]=useState(""),[fault,setFault]=useState(""),[filtersOpen,setFiltersOpen]=useState(false);
  const projects=useData<Row[]>(admin?"projects?all=1":null);
  const filter=new URLSearchParams(Object.entries(selected).filter(([k,v])=>!!v&& !["page","format","locale"].includes(k)));
  if(!admin && user)filter.set("employee",user.id);
  filter.set("locale",locale);
  const query=useData<Report>(user?"reports?"+filter+"&page="+page:null);

  function applyFilters(values:Filters) {
    const next=new URLSearchParams(Object.entries(values).filter(([k,v])=>!!v&& !["page","format","locale"].includes(k)));
    if(!admin)next.delete("employee");
    router.replace(path+"?"+next.toString(),{scroll:false});
    setPage(1);
  }
  function update(key:string,value:string,immediate=false) {
    const next={...draft,[key]:value};
    if(key==="status"&&value!=="present")delete next.late_only;
    if(key==="type"&&statuslessKinds.includes(value)){delete next.status;delete next.late_only;}
    if(key==="type"&&value==="corrections"){delete next.project;delete next.region;}
    setDraft(next);
    if(immediate||(!mobileViewport()&&key!=="region")){setSecondaryDraft(next);applyFilters(next);}
  }
  useEffect(()=>{
    if(mobileViewport()||draft.region===selected.region)return;
    const timer=setTimeout(()=>applyFilters(draft),350);
    return ()=>clearTimeout(timer);
  },[draft.region,selected.region]);
  function changePeriod(value:string) {
    const currentMonth=draft.month||today.slice(0,7);
    const next:Filters={...draft,period:value,month:currentMonth};
    if(value==="monthly")[next.from,next.to]=monthRange(currentMonth,today);
    else if(value==="daily"||value==="weekly")[next.from,next.to]=periodRange(value,today,currentMonth);
    setDraft(next);
    applyFilters(next);
  }
  function changeMonth(value:string) {
    if(!/^\d{4}-\d{2}$/.test(value)||value>today.slice(0,7))return;
    const next:Filters={...draft,month:value};
    [next.from,next.to]=monthRange(value,today);
    setDraft(next);
    applyFilters(next);
  }
  function changeDate(key:"from"|"to",value:string) {
    const next={...draft,[key]:value,period:"custom"};
    setDraft(next);
    if(!value)return;
    applyFilters(next);
  }
  function submitPreview(e:FormEvent) {
    e.preventDefault();
    const next={...draft};
    for(const key of ["type","employee","employee_type","project","region"]) {
      if(secondaryDraft[key])next[key]=secondaryDraft[key];else delete next[key];
    }
    if(statuslessKinds.includes(next.type)){delete next.status;delete next.late_only;}
    if(next.type==="corrections"){delete next.project;delete next.region;}
    setDraft(next);
    setSecondaryDraft(next);
    applyFilters(next);
    setFiltersOpen(false);
  }
  function clearFilters() {
    setFiltersOpen(false);
    router.replace(path,{scroll:false});
    setPage(1);
  }
  function closeFilters() {
    setSecondaryDraft(draft);
    setFiltersOpen(false);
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
  function updateExtra(key:string,value:string,dialog=false) {
    const source=dialog?secondaryDraft:draft;
    const next={...source,[key]:value};
    if(dialog)setSecondaryDraft(next);
    else update(key,value);
  }
  const extraFilters=(dialog=false)=>{
    const source=dialog?secondaryDraft:draft;
    return <>
      <Field label={t("report_content")}><Choices value={source.type??"attendance"} values={reportKinds} onChange={v=>updateExtra("type",v,dialog)}/></Field>
      <EmployeePicker value={source.employee??""} onChange={id=>updateExtra("employee",id,dialog)}/>
      <Field label={t("employee_type")}><Choices all values={types} value={source.employee_type??""} onChange={v=>updateExtra("employee_type",v,dialog)}/></Field>
      {admin&&source.type!=="corrections"&&<Field label={t("project")}><SearchSelect value={source.project??""} onChange={e=>updateExtra("project",e.target.value,dialog)}>
        <option value="">{t("all")}</option>{(projects.data??[]).map(p=><option value={p.id} key={p.id}>{p.name} · {p.code}</option>)}</SearchSelect></Field>}
      {source.type!=="corrections"&&<Field label={t("region")}><input value={source.region??""} maxLength={90} onChange={e=>updateExtra("region",e.target.value,dialog)}/></Field>}
    </>;
  };
  const lateChoices:ReactNode=<><option value="">{t("all_present")}</option><option value="true">{t("only_late")}</option><option value="false">{t("not_late")}</option></>;
  const activeExtra=["employee","employee_type","project","region"].filter(k=>!!secondaryDraft[k]).length+(secondaryDraft.type&&secondaryDraft.type!=="attendance"?1:0);
  const attendanceKind=!statuslessKinds.includes(draft.type);
  const filterFields=<div className="report-filter-primary">
    {attendanceKind&&<Field label={t("status")}><SearchSelect value={draft.status??""} onChange={e=>update("status",e.target.value,true)}>
      <option value="">{t("all")}</option><option value="present">{t("present")}</option><option value="absent">{t("absent")}</option>
    </SearchSelect></Field>}
    {attendanceKind&&draft.status==="present"&&<Field label={t("late_only")}><SearchSelect value={draft.late_only??""} onChange={e=>update("late_only",e.target.value,true)}>{lateChoices}</SearchSelect></Field>}
    <Field label={t("report_period")}><Choices values={periods} value={draft.period??"daily"} onChange={changePeriod}/></Field>
    {draft.period==="monthly"&&<Field label={t("month")}><input lang="en" dir="ltr" type="month" required value={draft.month??month} max={today.slice(0,7)} onChange={e=>changeMonth(e.target.value)}/></Field>}
    {draft.period==="custom"&&<div className="report-custom-range">
      <Field label={t("from")}><input lang="en" dir="ltr" type="date" required value={draft.from??today} max={draft.to??today} onChange={e=>changeDate("from",e.target.value)}/></Field>
      <Field label={t("to")}><input lang="en" dir="ltr" type="date" required value={draft.to??today} min={draft.from} max={today} onChange={e=>changeDate("to",e.target.value)}/></Field>
    </div>}
  </div>;
  return <AdminPage title={t(attendance?"attendance":"reports")}>
    <section className="admin-card report-filter-card" aria-label={t("report_filters")}>
      <header className="report-filter-heading"><div><span>{t("report_filters")}</span><p>{t("report_filter_hint")}</p></div>
        {admin&&<button type="button" className="report-mobile-filter-trigger" aria-label={t("filter")} onClick={()=>setFiltersOpen(true)}><Filter size={18}/><span>{t("filter")}</span>{activeExtra>0&&<b>{activeExtra}</b>}</button>}
      </header>
      {filterFields}
      {admin&&<div className="report-filter-secondary" aria-label={t("field_filters")}>{extraFilters()}</div>}
      {initial&&<div className="report-filter-actions"><button type="button" onClick={clearFilters}>{t("clear_filters")}</button></div>}
    </section>
    {filtersOpen&&<div className="report-filter-backdrop" onMouseDown={e=>{if(e.target===e.currentTarget)closeFilters();}}>
      <section className="report-filter-dialog" onKeyDown={e=>{if(e.key==="Escape")closeFilters()}} role="dialog" aria-modal="true" aria-labelledby="report-filter-title">
        <header><div><h2 id="report-filter-title">{t("field_filters")}</h2><p>{t("report_filter_hint")}</p></div><button autoFocus type="button" aria-label={t("close")} onClick={closeFilters}><X size={18}/></button></header>
        <form onSubmit={submitPreview}><div className="report-filter-secondary">{extraFilters(true)}</div>
          <div className="report-filter-actions"><button className="admin-primary" type="submit">{t("preview")}</button>{initial&&<button type="button" onClick={clearFilters}>{t("clear_filters")}</button>}</div>
        </form>
      </section>
    </div>}
    <div className="admin-card report-grid"><QueryState query={query}>{query.data&&<>
      <header className="admin-section-head"><div><h2>{query.data.title}</h2><span><bdi>{query.data.range}</bdi> · {query.data.total} {t("rows")}</span></div><div className="admin-actions">
        <button type="button" onClick={()=>download("pdf")} disabled={!!exporting}><Download size={15}/>{t("export_pdf")}</button>
        {admin&&<button type="button" onClick={()=>download("xlsx")} disabled={!!exporting}><FileSpreadsheet size={15}/>{t("export_xlsx")}</button>}</div></header>
      {fault&&<Notice message={fault}/>}<Grid headers={query.data.columns} rows={query.data.rows}/><Pager page={page} setPage={setPage} more={page*80<query.data.total}/>
    </>}</QueryState></div>
  </AdminPage>;
}
export default ReportsView;
