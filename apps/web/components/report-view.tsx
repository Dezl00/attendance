"use client";
import {useRouter,useSearchParams} from "next/navigation";
import {useState,useEffect} from "react";
import {ArrowDown,ArrowUp,Columns3,Download,FileSpreadsheet,RefreshCw,SlidersHorizontal} from "lucide-react";
import {useData,type Row} from "../lib/client";
import {duration,durationKeys} from "../lib/report-labels";
import {monthName,periodRange,reportMonth} from "../lib/periods";
import {useWorkspace} from "./workspace";
import {AdminPage,Field,Notice,QueryState,types,useLabels} from "./admin-ui";
import {Pick,Multi,Payroll,ReportCharts,Saved,useReportText} from "./report-tools";
import {ReportList} from "./report-list";
import {useViewState} from "./session";
import "./report-view.css";

type Filters=Record<string,string>;
const clean=(p:Filters)=>Object.fromEntries(Object.entries(p).filter(([,v])=>!!v));
export function ReportsView({admin=false,attendance=false}:{admin?:boolean;attendance?:boolean}){
  const params=useSearchParams();
  return <ReportScreen key={params.toString()} initial={Object.fromEntries(params)} admin={admin} live={attendance}/>;
}
function ReportScreen({initial,admin,live}:{initial:Filters;admin:boolean;live:boolean}){
  const {today,locale}=useWorkspace(),{l,label}=useReportText(),t=useLabels();
  const router=useRouter();
  const planning=useData<Row>(admin?"planning?view=filters":null);
  const sites:Row[]=planning.data?.sites??[],employees:Row[]=planning.data?.employees??[];
  const periods:Filters={daily:l("اليوم","Today"),yesterday:l("أمس","Yesterday"),week:l("هذا الأسبوع","This week"),previous_week:l("الأسبوع السابق","Previous week"),weekly:l("آخر ٧ أيام","Last 7 days"),monthly:l("شهري","Monthly"),previous_month:l("الشهر السابق","Previous month"),thirty:l("آخر ٣٠ يوم","Last 30 days"),...(admin?{cycle:l("دورة الرواتب الحالية","Payroll cycle"),previous_cycle:l("الدورة السابقة","Previous cycle")} : {}),custom:l("فترة محددة","Custom dates")};
  const start:Filters=live?{type:"attendance",period:"daily"}:{type:admin?"monthly":"employee",period:"monthly"};
  const view=(live?"today":admin?"reports":"personal")+JSON.stringify(initial);
  const [mode,changeMode]=useViewState(view+".mode","list");
  const [filters,showFilters]=useState(false);
  const [f,set]=useViewState<Filters>(view+".filters",()=>clean({...start,...initial,period:live?"daily":initial.from?"custom":initial.period??(initial.type==="daily"||initial.type==="weekly"?initial.type:start.period),type:live?start.type:["daily","weekly"].includes(initial.type)?"attendance":initial.type??start.type,status:initial.late_only==="true"?"late":initial.status,late_only:"",format:"",layout:"",page:""}));
  const [page,setPage]=useViewState(view+".page",1),[size,setSize]=useViewState(view+".size",40),[busy,exporting]=useState(""),[fault,error]=useState(""),[sign,signature]=useState(false);
  const [advanced,expand]=useState(false),[custom,customize]=useState(false),[search,searchFor]=useState(f.query??"");
  const usesPolicy=admin&&["week","previous_week","cycle","previous_cycle"].includes(f.period);
  const policy=useData<Row>(usesPolicy?"policy":null);
  const monthly=f.period==="monthly";
  const calendar=reportMonth(today,f.month);
  const year=calendar.month.slice(0,4),thisYear=today.slice(0,4);
  const [from,to]=monthly?[calendar.from,calendar.to]:f.period==="custom"?[f.from||today,f.to||today]:periodRange(f.period,today,policy.data?.payroll_day,policy.data?.week_start);
  const periodText=monthly?monthName(calendar.month,locale,true):live?today:from+" — "+to;
  const within=Date.parse(to)-Date.parse(from)<=30*86400000&&to>=from;
  const exceptional=["anomalies","corrections"].includes(f.type);
  const filter=new URLSearchParams(clean({...f,month:monthly?calendar.month:"",from,to,locale,size:String(size),page:String(page)}));
  const q=useData<Row>(usesPolicy&&!policy.data?null:"reports?"+filter),doc=q.data;
  function update(p:Filters){
    if(p.projectName){p.project=sites.find(s=>s.name===p.projectName)?.id??"";delete p.projectName;}
    set(old=>{
      const changed=!!p.type&&p.type!==old.type;
      const defaultPeriod=changed&&["daily","weekly"].includes(p.type)?p.type:changed&&(["monthly","matrix"].includes(p.type)||["daily","weekly"].includes(old.type))?"monthly":undefined;
      const next:Filters={...old,...(changed?{columns:"",sort:"",status:""}:{}),...(defaultPeriod?{period:defaultPeriod}:{}),...p};
      if(next.period!=="monthly")delete next.month;
      if(next.period!=="custom"){delete next.from;delete next.to;}
      if(next.type==="matrix"&&(p.month||p.period)){delete next.columns;delete next.sort;}
      return clean(next);
    });setPage(1);error("");
  }
  function reset(p:Filters){set({...p,...(live?{period:"daily",type:"attendance"}:{})});searchFor(p.query??"");setPage(1);customize(false);error("");}
  useEffect(()=>{
    if(search===(f.query??""))return;
    const id=setTimeout(()=>{set(old=>clean({...old,query:search}));setPage(1);},300);
    return ()=>clearTimeout(id);
  },[search,f.query]);
  useEffect(()=>{if(live){const id=setInterval(()=>{if(!document.hidden)q.reload();},120000);return ()=>clearInterval(id);}},[live,q.reload]);
  const pick=(k:string,values:string[],name=label(k))=><Pick key={k} name={name} value={f[k]} all items={values.map(v=>[v,v==="true"?label("yes"):v==="false"?label("no"):label(v)])} change={v=>update({[k]:v})}/>;
  const date=(k:string,name:string)=><Field label={name}><input type="date" dir="ltr" value={k==="from"?from:to} onChange={e=>e.target.value&&update({from,to,period:"custom",[k]:e.target.value})}/></Field>;
  const kinds=["monthly","weekly","daily","attendance","matrix","absence","late","early","hours","overtime","project","region","employee_type","leaves","missing_checkout","anomalies","corrections","late_history","employee"];
  const statuses=exceptional?["review","approved","rejected"]:["present","waiting","open","late","early","missing","outside","absent","leave","off","scheduled","review"];
  async function download(format:string,layout="default"){
    if(busy)return;exporting(format);error("");
    try{
      const res=await fetch("/api/v1/reports?"+filter+"&format="+format+"&layout="+layout+"&signature="+sign,{cache:"no-store"});
      if(!res.ok)throw Error((await res.json()).error);
      const url=URL.createObjectURL(await res.blob()),a=document.createElement("a");
      a.href=url;a.download=["Beyond",f.type,from,to,layout].join("-")+"."+format;
      document.body.appendChild(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),30000);
    }catch(e){error(e instanceof Error?e.message:"error");}finally{exporting("");}
  }
  function drill(k:string){
    const patch:Filters={type:"attendance",status:"",columns:"",sort:""};
    if(["open","waiting","outside","missing"].includes(k))patch.status=k;
    if(k==="early_count")patch.status="early";
    if(k==="total")patch.status="present";
    if(k==="late_count")patch.status="late";
    if(k==="absences")patch.status="absent";
    if(k==="net")patch.type="hours";
    if(k==="extra")patch.type="overtime";
    if(k==="people")patch.type="monthly";
    if(live&&["people","extra","net"].includes(k))router.push("/admin/reports?"+new URLSearchParams(clean({...f,...patch,period:"daily"})));
    else {update(patch);changeMode("list");}
  }
  const title=live?l("الحضور اليوم","Attendance today"):l("مركز التقارير","Reports");
  const analysis=mode==="analysis"&&!exceptional;
  const additional=Object.keys(f).filter(k=>!["type","period","month","from","to","query","sort","order","columns","status"].includes(k));
  const filterText=[!live&&label(f.type),periods[f.period],f.status&&label(f.status),additional.length>0&&"+"+additional.length].filter(Boolean).join(" · ");
  const employeeReport=(id:string)=>live?router.push("/admin/reports?type=employee&employee="+id):update({employee:id,type:"employee",status:f.type==="absence"?"absent":""});
  return <AdminPage title={title} actions={<div className="admin-actions"><button onClick={q.reload}><RefreshCw size={15}/>{l("تحديث","Refresh")}</button>
    <button disabled={!doc||!!busy} onClick={()=>download("pdf")}><Download size={15}/>PDF</button>
    {admin&&<button className="admin-primary" disabled={!doc||!!busy} onClick={()=>download("xlsx")}><FileSpreadsheet size={16}/>Excel</button>}</div>}>
    <div className="report-head">
      <div className="view-tabs" role="group" aria-label={title}>
        <button aria-pressed={!analysis&&mode!=="table"} onClick={()=>changeMode("list")}>{l("السجل","List")}</button>
        <button aria-pressed={mode==="table"} onClick={()=>changeMode("table")}>{l("الجدول","Table")}</button>
        {!exceptional&&<button aria-pressed={analysis} onClick={()=>changeMode("analysis")}>{live?l("المؤشرات","Metrics"):l("التحليل","Analysis")}</button>}
      </div>
      <button className="filter-summary" aria-expanded={filters} onClick={()=>showFilters(!filters)}>
        <SlidersHorizontal size={17}/>{l("الفلاتر","Filters")} · {filterText}
      </button>
      {!filters&&<bdi>{periodText}</bdi>}
    </div>
    {filters&&<section className="admin-card rp-filters">
      <div className="admin-fields">
        {!live&&<><Pick name={l("التقرير","Report")} value={f.type} items={kinds.filter(k=>admin||!["late_history","anomalies","project","employee_type","region"].includes(k)).map(k=>[k,k==="late"?l("تحليل التأخير","Lateness"):label(k)])} change={type=>update({type})}/>
          <Pick name={t("date_range")} value={f.period} items={Object.entries(periods)} change={period=>update({period,from,to})}/></>}
        {!live&&monthly&&<>
          <Pick name={l("الشهر","Month")} value={calendar.month}
            items={Array.from({length:year===thisYear?Number(today.slice(5,7)):12},(_,i)=>{
              const key=year+"-"+String(i+1).padStart(2,"0");
              return [key,monthName(key,locale)];
            })} change={month=>update({month})}/>
          <Pick name={l("السنة","Year")} value={year} items={Array.from({length:Number(thisYear)-1999},(_,i)=>Array(2).fill(String(Number(thisYear)-i)))}
            change={y=>update({month:reportMonth(today,y+calendar.month.slice(4)).month})}/>
        </>}
        {admin&&<><Multi name={label("employee_filter")} value={f.employee} items={employees} change={employee=>update({employee})}/>
          <Multi name={label("project_filter")} value={f.project} items={sites} change={project=>update({project})}/></>}
        {pick("status",statuses)}
      </div>
      {!live&&f.period==="custom"&&<div className="admin-fields">{date("from",l("من","From"))}{date("to",l("إلى","To"))}</div>}
      {f.project&&<p className="muted">{l("يشمل الفلتر مشروعي الدخول والخروج. تُنسب الساعات مرة واحدة لمشروع الدخول.","Matches check-in and check-out projects. Hours count once against the entry project.")}</p>}
      {advanced&&<div className="admin-fields rp-advanced">
        {admin&&<>{pick("employee_type",types,label("category"))}
          {["department","job_title","nationality"].map(k=>pick(k,Array.from(new Set<string>(employees.map(r=>r[k]).filter(Boolean)))))}
          <Field label={l("المنطقة","Region")}><input defaultValue={f.region} key={f.region} onBlur={e=>update({region:e.target.value})} onKeyDown={e=>{if(e.key==="Enter")e.currentTarget.blur();}}/></Field>
          {["in_project","out_project"].map(k=><Pick key={k} name={label(k)} all value={f[k]} items={sites.map(s=>[s.id,s.name])} change={v=>update({[k]:v})}/>)}
          {pick("active",["true","false"])}</>}
        {pick("source",["online","offline","corrected","auto"])}
        {["corrected","outside","auto_closed"].map(k=>pick(k,["true","false"]))}
        <Field label={label("min_late")}><input type="number" min={0} max={1440} value={f.min_late??""} onChange={e=>update({min_late:e.target.value})}/></Field>
      </div>}
      <div className="rp-line"><div className="admin-actions"><button aria-expanded={advanced} onClick={()=>expand(!advanced)}><SlidersHorizontal size={16}/>{t("field_filters")}</button><button onClick={()=>reset(start)}>{t("clear_filters")}</button>
          <button className="admin-primary" onClick={()=>showFilters(false)}>{l("عرض النتائج","Show results")}</button></div>
        <bdi>{periodText}</bdi></div>
    </section>}
    {(fault||planning.error||policy.error)&&<Notice message={fault||planning.error||policy.error} retry={policy.error?policy.reload:planning.error?planning.reload:undefined}/>}
    {!policy.error&&<QueryState query={q}>{doc&&<>
      {analysis&&<div className={"rp-metrics"+(live?" rp-live":"")}>{(live?["total","waiting","open","late_count","early_count","missing","outside","absences"]:["people","total","absences","late_count","net","extra"]).map(k=><button key={k} onClick={()=>drill(k)}>
        <span>{k==="total"&&live?label("present"):k==="absences"&&live?label("absent"):label(k)}</span>
        <strong dir="ltr">{durationKeys.includes(k)?duration(doc.stats[k]):doc.stats[k]}</strong></button>)}</div>}
      {analysis&&!live&&doc.total>0&&<ReportCharts charts={doc.charts} select={patch=>{update(patch);changeMode("list")}}/>}
      {!analysis&&
      <section className="admin-card report-grid">
        <div className="rp-line"><h2>{doc.title} · {doc.total} {doc.locked&&" · "+label("locked")}</h2><div className="admin-actions">
          {admin&&<input aria-label={label("query")} placeholder={l("بحث باسم الموظف","Search by employee")} value={search} onChange={e=>searchFor(e.target.value)}/>}
          <button onClick={()=>customize(!custom)}><Columns3 size={16}/>{l("الأعمدة","Columns")}</button></div></div>
        {custom&&<div className="rp-columns">{[...doc.keys,...doc.available.filter((k:string)=>!doc.keys.includes(k))].map((k:string,i:number)=>{
          const checked=doc.keys.includes(k);
          function move(d:number){const keys=[...doc!.keys];keys.splice(i,1);keys.splice(i+d,0,k);update({columns:keys.join(",")});}
          return <div key={k}><label className="admin-checkbox"><input type="checkbox" checked={checked} disabled={checked&&doc.keys.length===1} onChange={()=>update({columns:(checked?doc.keys.filter((x:string)=>x!==k):[...doc.keys,k]).join(",")})}/>{label(k)}</label>
            {checked&&<><button aria-label={l("تقديم","Earlier")} disabled={!i} onClick={()=>move(-1)}><ArrowUp size={13}/></button><button aria-label={l("تأخير","Later")} disabled={i===doc.keys.length-1} onClick={()=>move(1)}><ArrowDown size={13}/></button></>}</div>;
        })}<button onClick={()=>update({columns:""})}>{l("الافتراضي","Reset")}</button></div>}
        {mode!=="table"?<ReportList key={filter.toString()} doc={doc} live={live} admin={admin} drill={employeeReport}/>:
        <div className="admin-table-scroll rp-scroll"><table className="admin-table"><thead><tr>{doc.columns.map((v:string,i:number)=><th key={i}><button onClick={()=>update({sort:doc.keys[i],order:f.sort===doc.keys[i]&&f.order==="asc"?"desc":"asc"})}>{v}{f.sort===doc.keys[i]&&(f.order==="asc"?" ↑":" ↓")}</button></th>)}</tr></thead>
          <tbody>{doc.rows.map((row:any[],i:number)=><tr key={i}>{row.map((v,j)=><td key={j}>{doc.keys[j]==="name"&&doc.ids[i]&&admin?<button className="rp-name" onClick={()=>employeeReport(doc.ids[i])}>{v}</button>:<bdi>{v??"—"}</bdi>}</td>)}</tr>)}</tbody>
          {!!doc.total&&!exceptional&&<tfoot><tr>{doc.keys.map((k:string,i:number)=><td key={k}>{!i?l("الإجمالي","Totals"):doc.stats[k]==null?"":durationKeys.includes(k)?duration(doc.stats[k]):doc.stats[k]+(k==="rate"?"%":"")}</td>)}</tr></tfoot>}
        </table></div>}
        {!doc.total&&<p>{l("لا توجد سجلات مطابقة","No matching records")}</p>}
        <div className="rp-line"><div className="admin-actions"><button disabled={page<=1} onClick={()=>setPage(page-1)}>{l("السابق","Previous")}</button><bdi>{page} / {Math.max(1,Math.ceil(doc.total/size))}</bdi><button disabled={page*size>=doc.total} onClick={()=>setPage(page+1)}>{l("التالي","Next")}</button></div>
        <Pick name={l("صفوف الصفحة","Rows per page")} items={["20","40","80","150"].map(k=>[k,k])} value={String(size)} change={n=>{setSize(+n);setPage(1);}}/></div>
      </section>}
      <details className="admin-card rp-exports"><summary>{l("خيارات التصدير","Export options")}</summary><div className="rp-line"><div className="admin-actions">
        {!exceptional&&<button disabled={!!busy} onClick={()=>download("pdf","brief")}>{l("ملخص تنفيذي","Executive PDF")} · PDF</button>}
        <button disabled={!!busy} onClick={()=>download("pdf")}>{l("تقرير تفصيلي","Detailed report")} · PDF</button>
        {admin&&!exceptional&&within&&<button disabled={!!busy} onClick={()=>download("xlsx","bundle")}>{l("ملف الشهر · ٨ أوراق","Monthly workbook · 8 sheets")}</button>}</div>
        <label className="admin-checkbox"><input type="checkbox" checked={sign} onChange={e=>signature(e.target.checked)}/>{l("توقيع الاعتماد","Signature line")}</label>
      </div></details>
    </>}</QueryState>}
    <Saved parameters={f} apply={reset}/>
    {admin&&!live&&within&&<Payroll key={from+to} from={from} to={to} select={r=>{update({...r,period:"custom"});q.reload();}}/>}
  </AdminPage>;
}
export default ReportsView;
