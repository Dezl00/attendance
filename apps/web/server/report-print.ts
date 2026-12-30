import { dateOf,type Locale } from "../lib/schedule";
import { monthEnd,monthName } from "../lib/periods";
import { reportLabel } from "../lib/report-labels";
import type { Fact } from "./facts";
import type { ReportFilter } from "./reports";
import type { ReportDocument } from "./report-files";

// Printed reports intentionally have a smaller schema than the interactive data grid.
const excluded = new Set([
  "outside","planned","raw","pending","rejected_ot","leave_type","holiday","days_off",
  "shift_start","shift_end","policy","corrected","auto_closed","charged","early","early_count",
  "net","actual","approved_ot","source","assignment","balance",
]);
export function printMetrics(keys:string[]) {
  return keys.filter(key=>!excluded.has(key));
}

export function printPeriod(from:string,to:string,locale:Locale): [string,string] {
  if (from === to) return [reportLabel("day",locale),from];
  if (from.endsWith("-01") && to===monthEnd(from)) {
    return [reportLabel("month",locale),monthName(from.slice(0,7),locale,true)];
  }
  return [reportLabel("period",locale),from+" — "+to];
}

export function printContext(f:ReportFilter, locale:Locale, issuer:string, selectedName:string,
  filters:string[], facts:Fact[]) {
  const label=(key:string)=>reportLabel(key,locale);
  const period=printPeriod(f.from,f.to,locale);
  const days=new Map<string,Set<string>>();
  for (const r of facts) {
    if (!r.in_at) continue;
    if (!days.has(r.user_id)) days.set(r.user_id,new Set());
    days.get(r.user_id)!.add(r.day);
  }
  const weekday=new Intl.DateTimeFormat(locale==="ar"?"ar-EG":"en-GB",{weekday:"long",timeZone:"UTC"});
  const names=new Map<string,string>();
  function dayName(day:string) {
    if (!names.has(day)) names.set(day,weekday.format(dateOf(day)));
    return names.get(day)!;
  }
  function header(title:string,input:Fact[]) {
    const ids=new Set<string>();
    for(const row of input)ids.add(row.user_id);
    const employee=ids.size===1?input[0].name:!ids.size?selectedName:"";
    const details:NonNullable<ReportDocument["details"]>=[
      [label("report_type"),title],
      employee?[label("name"),employee]:[label("people"),String(ids.size)],
      period,
    ];
    if(filters.length) details.push([label("filter_details"),filters.join("   ·   ")]);
    return {issuer:issuer.trim().split(/\s+/u).slice(0,2).join(" "),details,single:!!employee};
  }
  function project(kind:string,keys:string[],selection:string[],list:Fact[],input:Fact[],grouped:boolean) {
    const title=label(kind==="late"?"lateness_report":kind==="early"?"early_report":kind);
    const {single,...meta}=header(title,kind==="absence"?list:input);
    const allowed=printMetrics(keys);
    const chosen=printMetrics(selection);
    const fields=chosen.some(k=>k!=="name"&&k!=="day")?chosen:allowed;
    const subtotals:NonNullable<ReportDocument["subtotals"]>=[];
    const identity=keys[0];
    const body=fields.filter(k=>k!==identity&&k!=="day"&&k!=="total");
    const visible=identity==="name"&&single?[]:[identity];
    if (grouped) {
      // Keep the employee's attendance total on the same line as the other metrics.
      if(kind==="matrix"&&!body.some(k=>/^\d{4}-/.test(k))) {
        body.unshift(...allowed.filter(k=>/^\d{4}-/.test(k)));
      }
      visible.push(...body,"total");
      // Grand total for the employee summary: attendance days and
      // recorded overtime across every employee in scope.
      if(["monthly","weekly","hours"].includes(kind)&&list.length){
        const worked=new Set(input.filter(r=>r.in_at).map(r=>r.user_id+"|"+r.day));
        subtotals.push({after:list.length,days:worked.size,
          overtime:input.reduce((sum,r)=>sum+Number(r.extra??0),0)});
      }
    } else {
      visible.push("weekday","day",...body);
      const buckets=new Map<string,Fact[]>();
      for(const row of list){
        if(!buckets.has(row.user_id))buckets.set(row.user_id,[]);
        buckets.get(row.user_id)!.push(row);
      }
      const oneDay=f.from===f.to&&!single;
      if(oneDay)visible.push("total");
      const ordered:Fact[]=[];
      for(const [id,items] of buckets){
        if(!f.sort)items.sort((a,b)=>a.day.localeCompare(b.day));
        const total=days.get(id)?.size??0;
        for(const row of items)ordered.push(row);
        if(!oneDay)subtotals.push({after:ordered.length,days:total,name:single?undefined:items[0].name,
          overtime:kind==="employee"?undefined:items.reduce((sum,r)=>sum+Number(r.extra??0),0)});
      }
      list=ordered;
    }
    return {title,visible,list,meta:{...meta,subtotals}};
  }
  return {project,header,dayName,attendanceDays:(id:string)=>days.get(id)?.size??0};
}
