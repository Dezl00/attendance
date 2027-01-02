import { z } from "zod";
import { hasScope,requireScope,type Auth } from "./identity";
import { one,requireThat,type DB } from "./db";
import { addDays,dateOf,iso,riyadhDay } from "../lib/schedule";
import { monthEnd } from "../lib/periods";
import { duration,durationKeys,reportLabel,reportTypes } from "../lib/report-labels";
import { dailyFacts,type Fact } from "./facts";
import type { ReportDocument } from "./report-files";
import { printContext,printMetrics } from "./report-print";
export { reportTypes };

const ids=z.string().transform(s=>s.split(",")).pipe(z.array(z.uuid()).max(100)).default([]);
const flag=z.enum(["true","false"]).optional(),term=z.string().max(120).optional();
const filters=z.object({
  from:z.iso.date().optional(),to:z.iso.date().optional(),month:z.string().regex(/^\d{4}-(0[1-9]|1[0-2])$/).optional(),employee:ids,project:ids,
  in_project:z.uuid().optional(),out_project:z.uuid().optional(),employee_type:term,region:term,
  department:term,job_title:term,nationality:term,query:term,active:flag,auto_closed:flag,corrected:flag,outside:flag,late_only:flag,
  min_late:z.coerce.number().int().min(0).max(1440).optional(),source:z.enum(["auto","offline","online","corrected"]).optional(),
  status:z.enum(["present","absent","late","off","leave","incomplete","open","review","scheduled","waiting","early","missing","approved","rejected","outside"]).optional(),
  type:z.enum(reportTypes).default("attendance"),format:z.enum(["json","pdf","xlsx"]).default("json"),locale:z.enum(["ar","en"]).optional(),
  layout:z.enum(["default","mobile","brief","bundle"]).default("default"),signature:flag,
  sort:term,order:z.enum(["asc","desc"]).default("asc"),columns:z.string().max(5000).optional(),
  page:z.coerce.number().int().min(1).max(100000).default(1),size:z.coerce.number().int().min(1).max(200).default(80)
});
export function reportFilter(params:URLSearchParams){
  const f=filters.parse(Object.fromEntries(params));
  const monthly=["monthly","matrix"].includes(f.type);
  const to=f.month?monthEnd(f.month+"-01"):f.to??(monthly?monthEnd(f.from??riyadhDay()):riyadhDay());
  const from=f.month?f.month+"-01":f.from??(f.type==="weekly"?iso(addDays(dateOf(to),-6)):monthly?to.slice(0,7)+"-01":to);
  const spanDays=(+dateOf(to)- +dateOf(from))/86400000;
  requireThat(from<=to&&spanDays<=366,422,"invalid_range");
  // File exports render every row in memory: cap their span tighter
  // than the paged JSON view. A single-employee export stays allowed
  // for a full year.
  if(f.format!=="json"&&f.employee.length!==1)requireThat(spanDays<=186,422,"narrow_range");
  if(f.type==="matrix"||f.layout==="bundle")requireThat(spanDays<=30,422,"matrix_month");
  return {...f,from,to};
}
export type ReportFilter=ReturnType<typeof reportFilter>;
const summary=["required","total","absences","leave","late_count","charged","early_count","early","planned","actual","net","balance","extra","approved_ot","pending","rejected_ot","missing","auto_closed","rate"];
const detail=["name","day","status","in_at","out_at","in_project","out_project","assignment","charged","early","net","actual","extra","approved_ot","source","outside"];
const grouped=["monthly","weekly","hours","absence","project","region","employee_type","matrix"];
const columns:Record<string,string[]>={
  monthly:["name",...summary],weekly:["name",...summary],hours:["name","total","planned","actual","net","balance","extra","approved_ot"],
  absence:["name","assignment","required","total","absences","streak","rate"],
  late:["name","day","shift_start","in_at","raw","charged","in_project","policy"],
  late_history:["name","day","shift_start","in_at","in_project","raw","charged","policy","enabled"],
  early:["name","day","shift_end","out_at","early","in_project","out_project"],
  overtime:["name","day","in_at","out_at","extra","approved_ot","pending","rejected_ot","in_project","out_project"],
  leaves:["name","day","leave_type","holiday","assignment","status"],
  missing_checkout:["name","day","in_at","shift_end","out_at","missing","auto_closed","in_project","out_project"],
  employee:[...detail.slice(0,13),"work_total",...detail.slice(13),"planned","raw","pending","rejected_ot","leave_type","holiday","shift_start","shift_end","policy","corrected","auto_closed"],
  corrections:["name","day","status","before_in","before_out","requested_in","requested_out","after_in","after_out","reason","response"],
  anomalies:["name","day","status","kind","reason","project","offline"]
};
function matches(r:Fact,f:ReportFilter){
  if(f.employee.length&&!f.employee.includes(r.user_id))return false;
  if(f.project.length&&![r.assigned,r.pin,r.pout,r.event_site].some(id=>f.project.includes(id)))return false;
  if(f.in_project&&r.pin!==f.in_project||f.out_project&&r.pout!==f.out_project)return false;
  if(f.region&&![r.region,r.out_region,r.assigned_region,r.event_region].includes(f.region))return false;
  if(f.query&&!r.name.toLowerCase().includes(f.query.toLowerCase()))return false;
  for(const k of ["employee_type","department","job_title","nationality"] as const)if(f[k]&&f[k]!==r[k])return false;
  for(const k of ["active","corrected","outside","auto_closed"] as const)if(f[k]&&!!r[k]!== (f[k]==="true"))return false;
  if(f.source&&!(f.source==="offline"?r.offline:f.source==="corrected"?r.corrected:r.source===f.source))return false;
  if(f.min_late&&(r.charged??0)<f.min_late||f.late_only&&!!r.charged!==(f.late_only==="true"))return false;
  switch(f.status){
    case "present":return !!r.id;
    case "incomplete":case "open":return r.id&&!r.out_at;
    case "waiting":return ["scheduled","absent"].includes(r.status);
    case "outside":return r.outside;
    case "missing":return r.missing;
    case "early":return r.early>0;
    default:return !f.status||f.status===r.status;
  }
}
function restrict(r:Fact,kind:string){
  switch(kind){
    case "late":return !!r.charged;
    case "late_history":return !!r.in_at;
    case "early":return !!r.early;
    case "overtime":return r.extra||r.approved||r.pending||r.rejected;
    case "leaves":return r.leave_type||r.holiday;
    case "missing_checkout":return r.id&&!r.out_at||r.auto_closed;
    default:return true;
  }
}
function group(rows:Fact[],key:(r:Fact)=>string){
  const buckets=new Map<string,Fact[]>();
  for(const r of rows){const k=key(r);if(!buckets.has(k))buckets.set(k,[]);buckets.get(k)!.push(r);}
  return buckets;
}
function totals(rows:Fact[]){
  const out:Fact=Object.fromEntries(summary.map(k=>[k,0]));
  out.waiting=rows.filter(r=>r.status==="scheduled"||r.status==="absent").length;
  out.open=rows.filter(r=>r.in_at&&!r.out_at).length;
  out.outside=rows.filter(r=>r.outside).length;
  out.people=new Set(rows.map(r=>r.user_id)).size;
  for(const r of rows){
    out.total+=Number(!!r.in_at);out.absences+=Number(r.status==="absent");out.leave+=Number(r.status==="leave");
    out.late_count+=Number(!!r.charged);out.early_count+=Number(!!r.early);
    for(const k of ["required","planned","actual","net","charged","early","extra","pending","missing","auto_closed"])out[k]+=Number(r[k]??0);
    out.approved_ot+=Number(r.approved??0);out.rejected_ot+=Number(r.rejected??0);
  }
  out.balance=out.net-out.planned;
  out.rate=out.required?Math.round((out.required-out.absences)*1000/out.required)/10:null;
  return out;
}
function build(rows:Fact[],kind:string,f:ReportFilter,label:(key:string)=>string){
  let keys=columns[kind]??detail,list=rows;
  if(grouped.includes(kind)){
    const site=["project","region","employee_type"].includes(kind);
    if(site)keys=[kind,"people",...summary];
    if(kind==="matrix"){
      keys=["name"];
      for(let d=dateOf(f.from);iso(d)<=f.to;d=addDays(d,1))keys.push(iso(d));
      keys.push("total","absences","leave","late_count","days_off","rate");
    }
    list=Array.from(group(rows,r=>kind==="project"?r.pin??r.assigned:site?r[kind]:r.user_id),([,items])=>{
      items.sort((a,b)=>a.day.localeCompare(b.day));
      const first=items[0],item:Fact={...totals(items),name:first.name,user_id:site?null:first.user_id,assignment:[...new Set(items.map(r=>r.assignment).filter(Boolean))].join("، ")};
      if(site)item[kind]=kind==="project"?first.in_project??first.assignment??label("unassigned"):first[kind]??label("unassigned");
      if(kind==="matrix"){
        item.days_off=0;
        for(const r of items){
          if(r.status==="off")item.days_off++;
          item[r.day]=label(r.auto_closed?"auto_closed":r.missing?"missing":r.status);
        }
      }
      if(kind==="absence"){
        let streak=0;item.streak=0;
        for(const r of items){if(r.required)streak=r.status==="absent"?streak+1:0;item.streak=Math.max(streak,item.streak);}
      }
      return item;
    });
    if(kind==="absence")list=list.filter(r=>r.absences>0);
  }
  if(f.layout==="mobile")keys=keys.filter(k=>!["actual","net","outside","source","approved_ot","assignment"].includes(k));
  return {keys,list};
}
export async function reporting(db:DB,a:Auth,f:ReportFilter){
  if(["late_history","anomalies"].includes(f.type)||f.format==="xlsx")requireScope(a,"reports");
  if(!hasScope(a,"reports"))requireThat(!f.employee.length||f.employee.every(id=>id===a.id),403,"forbidden");
  const locale=f.locale??a.locale,label=(key:string)=>reportLabel(key,locale);
  const people=hasScope(a,"reports")?f.employee:[a.id];
  const facts=await dailyFacts(db,f.from,f.to,people);
  const special=["corrections","anomalies"].includes(f.type);
  let base=facts;
  if(special){
    const corr=f.type==="corrections";
    const day=corr?"s.work_day":"(s.client_at AT TIME ZONE 'Asia/Riyadh')::date";
    const entries=await db.query(`SELECT s.user_id,u.name,u.active,u.employee_type,u.department,u.nationality,u.job_title,${day}::text AS day,s.status,s.reason,
      ${corr?"s.response,s.before_in,s.before_out,s.requested_in,s.requested_out,s.after_in,s.after_out":"s.kind,s.project_id event_site,p.name project,p.region event_region,s.offline"}
      FROM ${corr?"corrections s":"events s LEFT JOIN projects p ON p.id=s.project_id"} JOIN users u ON u.id=s.user_id
      WHERE ${day} BETWEEN $1 AND $2 AND ($3::uuid[] IS NULL OR s.user_id=ANY($3)) ${corr?"":"AND s.status IN ('review','rejected')"} ORDER BY s.id LIMIT 20001`,[f.from,f.to,people.length?people:null]);
    requireThat(entries.rows.length<=20000,422,"narrow_range");
    const index=new Map(facts.map(r=>[r.day+r.user_id,r]));
    base=entries.rows.map(r=>({...index.get(r.day+r.user_id),...r}));
  }
  const filtered=base.filter(r=>matches(r,f)).sort((a,b)=>b.day.localeCompare(a.day)||a.name.localeCompare(b.name)||a.user_id.localeCompare(b.user_id));
  const rows=filtered.filter(r=>restrict(r,f.type)),stats=totals(rows);
  // A file renders every row in memory; the paged JSON view may be
  // wider, an export may not.
  if(f.format!=="json")requireThat(rows.length<=20000,422,"narrow_range");
  const fmt=new Intl.DateTimeFormat(locale==="ar"?"ar-EG-u-nu-latn":"en-US",{timeZone:"Asia/Riyadh",hour:"2-digit",minute:"2-digit",hourCycle:"h12"});
  function cell(row:Fact,k:string):string|number|null{
    // Total working hours for the day: net shift hours plus recorded
    // overtime (late minutes are not deducted from overtime).
    const v=k==="work_total"?(row.net??0)+(row.extra??0):
      k==="approved_ot"?row.approved_ot??row.approved:k==="rejected_ot"?row.rejected_ot??row.rejected:row[k];
    if(v==null)return null;
    if(f.layout==="mobile"&&k==="extra")return Math.round(v/60*100)/100;
    if(durationKeys.includes(k))return duration(v);
    if(k==="rate")return v+"%";
    if(k==="shift_start"||k==="shift_end")return v.slice(0,5);
    if(["in_at","out_at","before_in","before_out","requested_in","requested_out","after_in","after_out"].includes(k))return fmt.format(new Date(v));
    if(typeof v==="boolean")return label(v?"yes":"no");
    if(["status","source","kind","employee_type","leave_type"].includes(k)||k==="reason"&&f.type==="anomalies")return label(v);
    return v;
  }
  const generatedAt=new Date().toISOString(),range=f.from+" — "+f.to;
  let print:ReturnType<typeof printContext>|undefined;
  if(f.format!=="json"){
    const issuer=await one(db,"SELECT name FROM users WHERE id=$1",[a.id]);
    const info:string[]=[];
    let selectedName="";
    if(people.length===1){
      selectedName=facts[0]?.name??(people[0]===a.id?issuer.name:(await db.query("SELECT name FROM users WHERE id=$1",[people[0]])).rows[0]?.name??"");
    }
    for(const [k,v] of Object.entries(f)){
      if(!v||!String(v)||["page","size","type","format","from","to","month","employee","columns","layout","locale","sort","order","signature"].includes(k))continue;
      const names=Array.isArray(v)&&v.length>3?String(v.length):["project","in_project","out_project"].includes(k)?(await db.query("SELECT name FROM projects WHERE id=ANY($1::uuid[])",[Array.isArray(v)?v:[v]])).rows.map(r=>r.name).join(", "):label(String(v)==="true"?"yes":String(v)==="false"?"no":String(v));
      info.push(label(k==="project"?"project_filter":k)+" · "+names);
    }
    // Count worked days in the selected scope, even for a report listing only exceptions.
    const scope={...f,status:undefined,min_late:undefined,late_only:undefined,source:undefined,
      corrected:undefined,outside:undefined,auto_closed:undefined};
    print=printContext(f,locale,issuer.name,selectedName,info,facts.filter(r=>r.in_at&&matches(r,scope)));
  }
  const header=(k:string)=>k==="total"&&print?label("attendance_total"):k==="extra"&&f.layout==="mobile"?(locale==="ar"?"ساعات إضافية":"Overtime hours"):label(k);
  function document(kind:string,input:Fact[],custom:boolean){
    const {keys,list}=build(input,kind,f,label);
    const chosen=custom&&f.columns?Array.from(new Set(f.columns.split(",").filter(k=>keys.includes(k)))):[];
    if(custom&&f.sort&&keys.includes(f.sort)){
      const key=f.sort==="approved_ot"&&!grouped.includes(kind)?"approved":f.sort==="rejected_ot"&&!grouped.includes(kind)?"rejected":f.sort;
      list.sort((a,b)=>((a[key]??"")<(b[key]??"")?-1:(a[key]??"")>(b[key]??"")?1:0)*(f.order==="desc"?-1:1));
    }
    const printed=print?.project(kind,keys,chosen,list,input,grouped.includes(kind));
    const visible=printed?.visible??(chosen.length?chosen:keys);
    const portion=printed?.list??list.slice((f.page-1)*f.size,f.page*f.size);
    const detailPrint=print&&!grouped.includes(kind)?print:undefined;
    function value(row:Fact,k:string){
      if(detailPrint&&k==="weekday")return detailPrint.dayName(row.day);
      if(detailPrint&&k==="total")return detailPrint.attendanceDays(row.user_id);
      return cell(row,k);
    }
    const bodyRows=portion.map(row=>visible.map(k=>value(row,k)));
    // Employee report: totals sit in the last cell of the overtime and
    // total-working-hours columns, over the whole period (not the page).
    if(kind==="employee"&&input.length&&(print||f.page*f.size>=list.length)){
      const extraTotal=input.reduce((sum,r)=>sum+Number(r.extra??0),0);
      const workTotal=input.reduce((sum,r)=>sum+Number(r.net??0)+Number(r.extra??0),0);
      bodyRows.push(visible.map((k,i)=>i===0?label("grand_total"):
        k==="extra"?cell({extra:extraTotal} as Fact,k):
        k==="work_total"?cell({net:workTotal,extra:0} as Fact,k):null));
    }
    return {title:printed?.title??label(kind),locale,range,generatedAt,...printed?.meta,columns:visible.map(header),keys:visible,available:keys,total:list.length,
      rows:bodyRows,ids:portion.map(row=>row.user_id),signature:f.signature==="true"};
  }
  const doc=document(f.type,rows,true);
  function executive(input:Fact[],values:Fact):ReportDocument{
    const title=label("summary");
    return {keys:["metric","value"],title,locale,range,generatedAt,...print?.header(title,input),subtotals:[],signature:doc.signature,
      columns:[label("metric"),label("value")],rows:printMetrics(["people",...summary.filter(k=>k!=="total"),"total"]).map(k=>[header(k),cell(values,k)])};
  }
  const chart=(key:string)=>Array.from(group(rows,r=>r[key]??label("unassigned")),([name,items])=>({name,count:items.length,present:items.filter(r=>r.in_at).length,hours:items.reduce((sum,r)=>sum+(r.net??0),0)}));
  let sheets:ReportDocument[]|undefined;
  if(f.format==="xlsx"&&f.layout==="bundle"){
    requireThat(!special,422,"invalid_fields");
    const overall=totals(filtered);
    sheets=[executive(filtered,overall),...["monthly","matrix","attendance","absence","late","overtime","missing_checkout"].map(k=>document(k,filtered.filter(r=>restrict(r,k)),false))];
  }
  const brief=f.layout==="brief"&&f.format==="pdf";
  // The day cards count everyone, not only the status being listed.
  const board=f.status&&f.type==="attendance"?totals(base.filter(r=>matches(r,{...f,status:undefined})).filter(r=>restrict(r,f.type))):undefined;
  return {...doc,...(brief?executive(rows,stats):{}),sheets,stats,board,locked:rows.some(r=>r.locked),
    charts:{days:chart("day").reverse(),projects:chart("project").sort((a,b)=>b.count-a.count).slice(0,12),status:chart("status")}};
}
