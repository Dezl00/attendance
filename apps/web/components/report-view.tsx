"use client";
import {useRouter,useSearchParams} from "next/navigation";
import {useState,useEffect,useRef} from "react";
import {ArrowDown,ArrowUp,ChevronLeft,ChevronRight,Columns3,Download,Eye,RefreshCw,SlidersHorizontal,WalletCards} from "lucide-react";
import {useData,type Row} from "../lib/client";
import {duration,durationKeys} from "../lib/report-labels";
import {addDays,dateOf,iso} from "../lib/schedule";
import {Modal} from "./requests-ui";
import {monthName,periodRange,reportMonth} from "../lib/periods";
import {useWorkspace} from "./workspace";
import {AdminPage,Field,Notice,QueryState,types,useLabels} from "./admin-ui";
import {Pick,Multi,Payroll,ReportCharts,Saved,useReportText} from "./report-tools";
import {useViewState} from "./session";
import "./report-view.css";

type Filters=Record<string,string>;
// Shown by default, in order of usefulness; the rest is in the row's details.
const preferred=["name","day","status","in_at","out_at","total","absences","late_count","net","extra","charged","rate","people","project","region","employee_type","leave_type","holiday","reason","kind","requested_in","requested_out","streak","required","early","missing","in_project","shift_start","shift_end"];
const tones:Record<string,string>={present:"good",approved:"good",late:"warn",review:"warn",open:"warn",absent:"bad",rejected:"bad",leave:"",off:"",scheduled:""};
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
  const [dialog,show]=useState<"export"|"payroll"|null>(null),[row,openRow]=useState<number|null>(null),[filtering,showFilters]=useState(false);
  const [f,set]=useViewState<Filters>(view+".filters",()=>clean({...start,...initial,period:live?"daily":initial.from?"custom":initial.period??(initial.type==="daily"||initial.type==="weekly"?initial.type:start.period),type:live?start.type:["daily","weekly"].includes(initial.type)?"attendance":initial.type??start.type,status:initial.late_only==="true"?"late":initial.status,late_only:"",format:"",layout:"",page:""}));
  const [page,setPage]=useViewState(view+".page",1),[size,setSize]=useViewState(view+".size",40),[busy,exporting]=useState(""),[fault,error]=useState(""),[sign,signature]=useState(false);
  const [advanced,expand]=useState(false),[custom,customize]=useState(false),[search,searchFor]=useState(f.query??"");
  const usesPolicy=admin&&["week","previous_week","cycle","previous_cycle"].includes(f.period);
  const policy=useData<Row>(usesPolicy?"policy":null);
  const monthly=f.period==="monthly";
  const calendar=reportMonth(today,f.month);
  const year=calendar.month.slice(0,4),thisYear=today.slice(0,4);
  const [from,to]=monthly?[calendar.from,calendar.to]:f.period==="custom"?[f.from||today,f.to||today]:periodRange(f.period,today,policy.data?.payroll_day,policy.data?.week_start);
  const periodText=monthly?monthName(calendar.month,locale,true):live?from:from+" — "+to;
  const within=Date.parse(to)-Date.parse(from)<=30*86400000&&to>=from;
  const exceptional=["anomalies","corrections"].includes(f.type);
  const filter=new URLSearchParams(clean({...f,month:monthly?calendar.month:"",from,to,locale,size:String(size),page:String(page)}));
  const q=useData<Row>(usesPolicy&&!policy.data?null:"reports?"+filter);
  // Keep the last table on screen while the next one loads.
  const last=useRef<Row|null>(null);
  if(q.data)last.current=q.data;
  const doc=q.data??(q.error?null:last.current);
  // The day cards count everyone, not only the status being listed.
  const unfiltered=new URLSearchParams(filter);unfiltered.delete("status");unfiltered.set("page","1");unfiltered.set("size","1");
  const all=useData<Row>(live&&f.status?"reports?"+unfiltered:null);
  const stats:Row|undefined=f.status?all.data?.stats:doc?.stats;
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
  const goTo=(day:string)=>{if(day&&day<=today)update(day===today?{period:"daily"}:{period:"custom",from:day,to:day});};
  const shift=(days:number)=>goTo(iso(addDays(dateOf(from),days)));
  function reset(p:Filters){set({...p,...(live?{type:"attendance"}:{})});searchFor(p.query??"");setPage(1);customize(false);error("");}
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
  const title=live?l("الحضور والانصراف","Attendance"):l("التقارير","Reports");
  const analysis=!live&&mode==="analysis"&&!exceptional;
  const employeeReport=(id:string)=>live?router.push("/admin/reports?type=employee&employee="+id):update({employee:id,type:"employee",status:f.type==="absence"?"absent":""});
  const allowed=(k:string)=>admin||!["late_history","anomalies","project","employee_type","region"].includes(k);
  const kindName=(k:string)=>k==="late"?l("التأخير","Lateness"):label(k);
  const main=(admin?["monthly","attendance","absence","late","hours"]:["employee","attendance","late","hours"]).filter(allowed);
  const moreKinds=kinds.filter(k=>allowed(k)&&!main.includes(k));
  const cards:[string,string,string,string][]=[["total","present",l("حاضر","Present"),"good"],["late_count","late",l("متأخر","Late"),"warn"],["absences","absent",l("غائب","Absent"),"bad"],["open","open",l("لم ينصرف","Not checked out"),""]];
  const hidden=Object.keys(f).filter(k=>!["type","period","month","from","to","query","sort","order","columns","employee","project"].includes(k)&&!(live&&k==="status")).length;
  const changed=hidden>0||!!(f.employee||f.project||f.query||f.status);

  const keys:string[]=doc?.keys??[];
  const brief=()=>{const chosen=preferred.filter(k=>keys.includes(k)&&!(live&&k==="day")&&(admin||k!=="name")).slice(0,7);return keys.filter(k=>chosen.includes(k));};
  const shownKeys:string[]=!doc?[]:f.columns||f.type==="matrix"?keys:brief();
  const narrow=(k:string)=>shownKeys.indexOf(k)>2?"wide-only":undefined;
  const cell=(values:(string|number|null)[],k:string,i:number)=>{
    const value=values[keys.indexOf(k)];
    if(k==="name"&&admin&&doc!.ids[i])return <button type="button" className="rp-name" onClick={()=>employeeReport(doc!.ids[i])}>{value}</button>;
    if(k==="status"&&value){const key=Object.keys(tones).find(s=>label(s)===value);return <span className={"home-badge"+(key&&tones[key]?" tone-"+tones[key]:"")}>{value}</span>;}
    return <bdi>{value??"—"}</bdi>;
  };

  return <AdminPage title={title} actions={<div className="admin-actions">
    <button onClick={q.reload} aria-label={l("تحديث","Refresh")} title={l("تحديث","Refresh")}><RefreshCw size={15}/></button>
    {admin&&!live&&<button disabled={!within} title={within?undefined:l("اختر فترة لا تزيد على 31 يومًا","Choose a period of 31 days or less")} onClick={()=>show("payroll")}><WalletCards size={15}/>{l("إغلاق الرواتب","Payroll close")}</button>}
    <button className="admin-primary" disabled={!q.data||!!busy} onClick={()=>show("export")}><Download size={15}/>{busy?l("جارٍ التصدير…","Exporting…"):l("تصدير","Export")}</button></div>}>
    <div className="rp-page">
      {live?<div className="rp-days" role="group" aria-label={l("اليوم المعروض","Day shown")}>
        <button type="button" aria-label={l("اليوم السابق","Previous day")} onClick={()=>shift(-1)}>{locale==="ar"?<ChevronRight size={18}/>:<ChevronLeft size={18}/>}</button>
        <input type="date" dir="ltr" lang="en" aria-label={l("التاريخ","Date")} value={from} max={today} onChange={e=>goTo(e.target.value)}/>
        <button type="button" aria-label={l("اليوم التالي","Next day")} disabled={from>=today} onClick={()=>shift(1)}>{locale==="ar"?<ChevronLeft size={18}/>:<ChevronRight size={18}/>}</button>
        {from!==today&&<button type="button" className="rp-today" onClick={()=>goTo(today)}>{l("اليوم","Today")}</button>}
      </div>:<div className="requests-tabs rp-kinds" role="group" aria-label={l("نوع التقرير","Report type")}>
        {main.map(k=><button type="button" key={k} aria-pressed={f.type===k} onClick={()=>update({type:k})}><span>{kindName(k)}</span></button>)}
        <Pick name={l("تقارير أخرى","Other reports")} value={main.includes(f.type)?"":f.type} items={[["",l("تقارير أخرى","Other reports")],...moreKinds.map(k=>[k,kindName(k)])]} change={type=>type&&update({type})}/>
      </div>}

      <button type="button" className="rp-toggle" aria-expanded={filtering} onClick={()=>showFilters(!filtering)}><SlidersHorizontal size={16}/>{l("الفلاتر","Filters")}{!live&&<small>{periods[f.period]}{monthly&&" · "+periodText}</small>}</button>
      <div className="rp-bar" data-open={filtering}>
        {!live&&<Pick name={t("date_range")} value={f.period} items={Object.entries(periods)} change={period=>update({period,from,to})}/>}
        {!live&&monthly&&<>
          <Pick name={l("الشهر","Month")} value={calendar.month}
            items={Array.from({length:year===thisYear?Number(today.slice(5,7)):12},(_,i)=>{
              const key=year+"-"+String(i+1).padStart(2,"0");
              return [key,monthName(key,locale)];
            })} change={month=>update({month})}/>
          <Pick name={l("السنة","Year")} value={year} items={Array.from({length:Number(thisYear)-1999},(_,i)=>Array(2).fill(String(Number(thisYear)-i)))}
            change={y=>update({month:reportMonth(today,y+calendar.month.slice(4)).month})}/>
        </>}
        {!live&&f.period==="custom"&&<>{date("from",l("من","From"))}{date("to",l("إلى","To"))}</>}
        {admin&&<><Multi name={label("project_filter")} value={f.project} items={sites} change={project=>update({project})}/>
          <Multi name={label("employee_filter")} value={f.employee} items={employees} change={employee=>update({employee})}/></>}
        {!live&&pick("status",statuses)}
        <button type="button" className="rp-more" aria-expanded={advanced} onClick={()=>expand(!advanced)}><SlidersHorizontal size={16}/>{l("فلاتر متقدمة","More filters")}{hidden-(f.status&&!live?1:0)>0&&<b>{hidden-(f.status&&!live?1:0)}</b>}</button>
        {changed&&<button type="button" className="rp-clear" onClick={()=>reset(live?{...start,period:f.period,from:f.from,to:f.to}:start)}>{t("clear_filters")}</button>}
        <Saved parameters={f} apply={reset}/>
      </div>
      {advanced&&<div className="admin-fields rp-advanced">
        {live&&pick("status",statuses)}
        {admin&&<>{pick("employee_type",types,label("category"))}
          {["department","job_title","nationality"].map(k=>pick(k,Array.from(new Set<string>(employees.map(r=>r[k]).filter(Boolean)))))}
          <Field label={l("المنطقة","Region")}><input defaultValue={f.region} key={f.region} onBlur={e=>update({region:e.target.value})} onKeyDown={e=>{if(e.key==="Enter")e.currentTarget.blur();}}/></Field>
          {["in_project","out_project"].map(k=><Pick key={k} name={label(k)} all value={f[k]} items={sites.map(s=>[s.id,s.name])} change={v=>update({[k]:v})}/>)}
          {pick("active",["true","false"])}</>}
        {pick("source",["online","offline","corrected","auto"])}
        {["corrected","outside","auto_closed"].map(k=>pick(k,["true","false"]))}
        <Field label={label("min_late")}><input type="number" min={0} max={1440} value={f.min_late??""} onChange={e=>update({min_late:e.target.value})}/></Field>
      </div>}
      {f.project&&<p className="muted">{l("يشمل الفلتر مشروعي الدخول والخروج. تُنسب الساعات مرة واحدة لمشروع الدخول.","Matches check-in and check-out projects. Hours count once against the entry project.")}</p>}

      {live&&<div className="rp-cards">{cards.map(([key,status,name,tone])=>
        <button type="button" key={key} data-tone={tone} aria-pressed={f.status===status} onClick={()=>update({status:f.status===status?"":status})}>
          <span>{name}</span><strong>{stats?.[key]??"—"}</strong></button>)}</div>}

      {(fault||planning.error||policy.error)&&<Notice message={fault||planning.error||policy.error} retry={policy.error?policy.reload:planning.error?planning.reload:undefined}/>}
      {!policy.error&&(!doc?<QueryState query={q}>{null}</QueryState>:<>
        {!live&&!exceptional&&<div className="rp-views" role="group" aria-label={title}>
          <button type="button" aria-pressed={!analysis} onClick={()=>changeMode("list")}>{l("السجل","Records")}</button>
          <button type="button" aria-pressed={analysis} onClick={()=>changeMode("analysis")}>{l("التحليل","Analysis")}</button></div>}
        {analysis?<>
          <div className="rp-metrics">{["people","total","absences","late_count","net","extra"].map(k=><button key={k} onClick={()=>drill(k)}>
            <span>{label(k)}</span><strong dir="ltr">{durationKeys.includes(k)?duration(doc.stats[k]):doc.stats[k]}</strong></button>)}</div>
          {doc.total>0&&<ReportCharts charts={doc.charts} select={patch=>{update(patch);changeMode("list")}}/>}
        </>:<div className="rp-records" aria-busy={!q.data}>
          <div className="rp-toolbar"><h2>{live?label("attendance"):doc.title}<small><bdi>{periodText}</bdi> · {doc.total}{doc.locked&&" · "+label("locked")}</small></h2>
            {admin&&<input type="search" aria-label={label("query")} placeholder={l("بحث باسم الموظف","Search by employee")} value={search} onChange={e=>searchFor(e.target.value)}/>}
            <button type="button" aria-expanded={custom} onClick={()=>customize(!custom)}><Columns3 size={16}/>{l("الأعمدة","Columns")}</button></div>
          {custom&&<div className="rp-columns">{[...shownKeys,...doc.available.filter((k:string)=>!shownKeys.includes(k))].map((k:string,i:number)=>{
            const checked=shownKeys.includes(k);
            function move(d:number){const next=[...shownKeys];next.splice(i,1);next.splice(i+d,0,k);update({columns:next.join(",")});}
            return <div key={k}><label className="admin-checkbox"><input type="checkbox" checked={checked} disabled={checked&&shownKeys.length===1} onChange={()=>update({columns:(checked?shownKeys.filter(x=>x!==k):[...shownKeys,k]).join(",")})}/>{label(k)}</label>
              {checked&&<><button aria-label={l("تقديم","Earlier")} disabled={!i} onClick={()=>move(-1)}><ArrowUp size={13}/></button><button aria-label={l("تأخير","Later")} disabled={i===shownKeys.length-1} onClick={()=>move(1)}><ArrowDown size={13}/></button></>}</div>;
          })}<button onClick={()=>update({columns:""})}>{l("الافتراضي","Reset")}</button></div>}
          <div className="rp-table-box"><table className={"rp-table"+(f.type==="matrix"||f.columns?" rp-full":"")}>
            <thead><tr>{shownKeys.map(k=><th scope="col" key={k} className={f.columns||f.type==="matrix"?undefined:narrow(k)}><button type="button" onClick={()=>update({sort:k,order:f.sort===k&&f.order==="asc"?"desc":"asc"})}>{doc.columns[keys.indexOf(k)]}{f.sort===k&&(f.order==="asc"?" ↑":" ↓")}</button></th>)}<th scope="col" className="rp-eye"><span className="sr-only">{l("التفاصيل","Details")}</span></th></tr></thead>
            <tbody>{doc.rows.map((values:(string|number|null)[],i:number)=><tr key={i}>{shownKeys.map(k=><td key={k} className={f.columns||f.type==="matrix"?undefined:narrow(k)}>{cell(values,k,i)}</td>)}
              <td className="rp-eye"><div className="row-actions"><button type="button" className="icon-action" title={l("عرض التفاصيل","View details")} aria-label={l("عرض التفاصيل","View details")+" · "+(values[0]??"")} onClick={()=>openRow(i)}><Eye size={16}/></button></div></td></tr>)}
              {!doc.total&&<tr><td className="requests-empty" colSpan={shownKeys.length+1}>{l("لا توجد سجلات مطابقة","No matching records")}</td></tr>}</tbody>
            {!!doc.total&&!exceptional&&!live&&<tfoot><tr>{shownKeys.map((k,i)=><td key={k} className={f.columns||f.type==="matrix"?undefined:narrow(k)}>{!i?l("الإجمالي","Totals"):doc.stats[k]==null?"":durationKeys.includes(k)?duration(doc.stats[k]):doc.stats[k]+(k==="rate"?"%":"")}</td>)}<td className="rp-eye"/></tr></tfoot>}
          </table></div>
          {(page>1||doc.total>20)&&<div className="rp-line"><div className="admin-actions"><button disabled={page<=1} onClick={()=>setPage(page-1)}>{l("السابق","Previous")}</button><bdi>{page} / {Math.max(1,Math.ceil(doc.total/size))}</bdi><button disabled={page*size>=doc.total} onClick={()=>setPage(page+1)}>{l("التالي","Next")}</button></div>
            <Pick name={l("صفوف الصفحة","Rows per page")} items={["20","40","80","150"].map(k=>[k,k])} value={String(size)} change={n=>{setSize(+n);setPage(1);}}/></div>}
        </div>}
      </>)}
      {row!==null&&doc?.rows[row]&&<Modal label={String(doc.rows[row][0]??"—")} onClose={()=>openRow(null)}>
        <dl>{doc.columns.map((name:string,i:number)=><div key={i}><dt>{name}</dt><dd><bdi>{doc.rows[row][i]??"—"}</bdi></dd></div>)}</dl>
        {admin&&doc.ids[row]&&keys.includes("name")&&<div className="request-dialog-actions"><button type="button" className="home-button primary" onClick={()=>{openRow(null);employeeReport(doc.ids[row]);}}>{l("عرض تقرير الموظف","View employee report")}</button></div>}
      </Modal>}
      {dialog==="export"&&<Modal label={l("تصدير","Export")} onClose={()=>show(null)}>
        <div className="rp-export">
          <button type="button" className="home-button" disabled={!!busy} onClick={()=>{show(null);void download("pdf");}}>{l("تقرير تفصيلي","Detailed report")} · PDF</button>
          {!exceptional&&<button type="button" className="home-button" disabled={!!busy} onClick={()=>{show(null);void download("pdf","brief");}}>{l("ملخص تنفيذي","Executive summary")} · PDF</button>}
          {admin&&<button type="button" className="home-button" disabled={!!busy} onClick={()=>{show(null);void download("xlsx");}}>{l("جدول البيانات","Spreadsheet")} · Excel</button>}
          {admin&&!exceptional&&within&&<button type="button" className="home-button" disabled={!!busy} onClick={()=>{show(null);void download("xlsx","bundle");}}>{l("ملف الشهر · ٨ أوراق","Monthly workbook · 8 sheets")}</button>}
          <label className="admin-checkbox"><input type="checkbox" checked={sign} onChange={e=>signature(e.target.checked)}/>{l("توقيع الاعتماد","Signature line")}</label>
        </div></Modal>}
      {dialog==="payroll"&&<Modal label={l("مراجعة وإغلاق فترة الرواتب","Review and close payroll")} onClose={()=>show(null)}>
        <Payroll key={from+to} from={from} to={to} select={r=>{update({...r,period:"custom"});q.reload();}}/></Modal>}
    </div>
  </AdminPage>;
}
export default ReportsView;
