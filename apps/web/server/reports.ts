import { z } from "zod";
import { admin, isAdmin, type Auth } from "./identity";
import { currentPolicy, dayInput } from "./attendance";
import { requireThat, type DB } from "./db";
import { addDays, dateOf, iso, riyadhDay } from "../lib/schedule";
import type { ReportDocument } from "./report-files";

export const reportTypes=["attendance","daily","weekly","monthly","employee","employee_type","project","region","missing_checkout","corrections","late_history","anomalies","hours","matrix"] as const;
const filters=z.object({
  from:dayInput.optional(),to:dayInput.optional(),employee:z.uuid().optional(),employee_type:z.enum(["worker","supervisor","engineer","administrative"]).optional(),
  project:z.uuid().optional(),in_project:z.uuid().optional(),out_project:z.uuid().optional(),region:z.string().max(90).optional(),
  status:z.enum(["present","absent","late","off","leave","incomplete","review","scheduled"]).optional(),
  late_only:z.enum(["true","false"]).optional(),corrected:z.enum(["true","false"]).optional(),
  type:z.enum(reportTypes).default("attendance"),format:z.enum(["json","pdf","xlsx"]).default("json"),locale:z.enum(["ar","en"]).optional(),
  layout:z.enum(["default","mobile"]).default("default"),
  page:z.coerce.number().int().min(1).max(100000).default(1),
});
export function reportFilter(params:URLSearchParams) {
  const f=filters.parse(Object.fromEntries(params)), today=riyadhDay();
  const end=f.to ?? today;
  let start=f.from ?? end;
  if(!f.from && f.type==="weekly") start=iso(addDays(dateOf(end),-6));
  if(!f.from && ["monthly","matrix"].includes(f.type)) start=end.slice(0,7)+"-01";
  requireThat(start<=end && +dateOf(end)- +dateOf(start)<=366*86400000,422,"invalid_range");
  return {...f,from:start,to:end};
}
export type ReportFilter=ReturnType<typeof reportFilter>;
const names:Record<string,[string,string]>={
  attendance:["سجل الحضور","Attendance"],daily:["التقرير اليومي","Daily report"],weekly:["التقرير الأسبوعي","Weekly report"],
  monthly:["التقرير الشهري","Monthly report"],matrix:["مصفوفة الحضور","Attendance matrix"],employee:["تقرير الموظف","Employee report"],
  employee_type:["تقرير فئة الموظف","Employee type report"],project:["تقرير المشروع","Project report"],region:["تقرير المنطقة","Regional report"],
  missing_checkout:["سجلات دون انصراف","Missing check-outs"],corrections:["تاريخ التصحيحات","Correction history"],
  late_history:["التحليل التاريخي للتأخر","Historical lateness"],anomalies:["محاولات تحتاج انتباهًا","Attendance anomalies"],hours:["ساعات العمل","Working hours"],
  name:["الموظف","Employee"],day:["التاريخ","Date"],status:["الحالة","Status"],in_at:["وقت الحضور","Check-in"],
  out_at:["وقت الانصراف","Check-out"],in_project:["مشروع الحضور","Check-in project"],out_project:["مشروع الانصراف","Check-out project"],
  net:["صافي الدقائق","Net minutes"],actual:["الدقائق الفعلية","Actual minutes"],extra:["دقائق إضافية مسجلة","Recorded extra minutes"],late:["متأخر","Late"],
  historical_minutes:["دقائق بعد 6:00 AM","Minutes after 6:00 AM"],policy:["نسخة السياسة","Policy version"],enabled:["احتساب التأخر حينها","Enforcement at the time"],
  reason:["السبب","Reason"],response:["الرد","Response"],present:["حاضر","Present"],absent:["غائب","Absent"],off:["عطلة","Day off"],leave:["إجازة","Leave"],
  incomplete:["سجل مفتوح","Incomplete"],review:["قيد المراجعة","In review"],scheduled:["مجدول","Scheduled"],approved:["مقبول","Approved"],rejected:["مرفوض","Rejected"],
  total:["أيام الحضور","Days attended"],yes:["نعم","Yes"],no:["لا","No"],in:["حضور","Check-in"],out:["انصراف","Check-out"],kind:["النوع","Type"],
  poor_accuracy:["دقة الموقع ضعيفة","Low GPS accuracy"],outside_project:["خارج نطاق المشاريع","Outside project area"],invalid_time:["توقيت غير صالح","Invalid time"],
};
export async function reporting(db:DB,a:Auth,f:ReportFilter) {
  if(["late_history","anomalies"].includes(f.type) || f.format==="xlsx") admin(a);
  if(!isAdmin(a)) requireThat(!f.employee || f.employee===a.id,403,"forbidden");
  const values:any[]=[f.from,f.to];
  const bind=(value:any)=>{values.push(value);return "$"+values.length;};
  const predicates:string[]=[];
  const employee=isAdmin(a)?f.employee:a.id;
  if(employee) predicates.push("u.id="+bind(employee));
  if(f.employee_type) predicates.push("u.employee_type="+bind(f.employee_type));
  const policy=await currentPolicy(db);
  const locale=f.locale??a.locale;
  const label=(key:string)=>names[key]?.[locale==="ar"?0:1]??key;
  const where=()=>predicates.length?" AND "+predicates.join(" AND "):"";
  let columns:string[],list:Record<string,any>[];
  if(f.type==="corrections" || f.type==="anomalies") {
    const corr=f.type==="corrections", d=corr?"s.work_day":"(s.client_at AT TIME ZONE 'Asia/Riyadh')::date";
    columns=["name","day","status","reason",corr?"response":"kind"];
    const table=corr?"corrections":"events";
    if(!corr) {
      predicates.push("s.status IN ('review','rejected')");
      if(f.project) predicates.push("s.project_id="+bind(f.project));
      if(f.region) predicates.push("s.project_id IN (SELECT id FROM projects WHERE region="+bind(f.region)+")");
    }
    list=(await db.query(`SELECT u.id user_id,u.name,${d}::text AS day,s.status,s.reason,${corr?"s.response":"s.kind"}
      FROM ${table} s JOIN users u ON u.id=s.user_id WHERE ${d} BETWEEN $1 AND $2 ${where()} ORDER BY day DESC,u.name LIMIT 50001`,values)).rows;
  } else {
    if(f.project) {const p=bind(f.project); predicates.push("(r.in_project="+p+" OR r.out_project="+p+")");}
    if(f.in_project) predicates.push("r.in_project="+bind(f.in_project));
    if(f.out_project) predicates.push("r.out_project="+bind(f.out_project));
    if(f.region) {const p=bind(f.region);predicates.push("(pin.region="+p+" OR pout.region="+p+")");}
    if(f.corrected) predicates.push("r.corrected="+bind(f.corrected==="true"));
    if(f.type==="missing_checkout") predicates.push("r.id IS NOT NULL AND r.out_at IS NULL");
    if(f.type==="late_history") predicates.push("r.in_at IS NOT NULL");
    const enabled=bind(policy.late_enabled);
    const date=bind(riyadhDay());
    const status=f.status==="present"
      ? f.late_only==="true"?" WHERE status='late'":f.late_only==="false"?" WHERE status='present'":" WHERE status IN ('present','late')"
      : f.status?" WHERE status="+bind(f.status):"";
    list=(await db.query(`WITH daily AS (
      SELECT u.id user_id,u.name,d.day::date::text AS day,r.id,r.in_at,r.out_at,pin.name in_project,pout.name out_project,
      r.net_minutes net,r.actual_minutes actual,r.overtime_minutes extra,r.policy_id policy,p.late_enabled enabled,
      greatest(0,ceil(extract(epoch from (r.in_at-((d.day::date + COALESCE(pin.start_time,time '06:00')) AT TIME ZONE 'Asia/Riyadh')))/60))::int historical_minutes,
      CASE WHEN r.id IS NOT NULL THEN CASE WHEN r.late_minutes>0 AND ${enabled}::boolean THEN 'late' WHEN r.out_at IS NULL THEN 'incomplete' ELSE 'present' END
        WHEN x.kind='leave' THEN 'leave' WHEN EXISTS(SELECT 1 FROM events e WHERE e.user_id=u.id AND e.status='review' AND
        (e.client_at AT TIME ZONE 'Asia/Riyadh')::date=d.day::date) THEN 'review'
        WHEN extract(dow from d.day)=5 AND x.kind IS DISTINCT FROM 'friday_work' THEN 'off'
        WHEN d.day::date>${date}::date OR (d.day::date=${date}::date AND (now() AT TIME ZONE 'Asia/Riyadh')::time<COALESCE(pin.end_time,time '15:00')) THEN 'scheduled' ELSE 'absent' END status
      FROM users u CROSS JOIN generate_series($1::date,$2::date,interval '1 day') d(day)
      LEFT JOIN attendance r ON r.user_id=u.id AND r.work_day=d.day::date
      LEFT JOIN projects pin ON pin.id=r.in_project LEFT JOIN projects pout ON pout.id=r.out_project
      LEFT JOIN policies p ON p.id=r.policy_id LEFT JOIN exceptions x ON x.user_id=u.id AND x.work_day=d.day::date
      WHERE (r.id IS NOT NULL OR (u.active AND d.day::date >= (u.created_at AT TIME ZONE 'Asia/Riyadh')::date)) ${where()})
      SELECT * FROM daily${status} ORDER BY day DESC,name,user_id LIMIT 50001`,values)).rows;
    columns=f.type==="late_history"?["name","day","in_at","in_project","historical_minutes","policy","enabled"]:
      ["name","day","status","in_at","out_at","in_project","out_project","net","actual","extra"];
  }
  requireThat(list.length<=50000,422,"narrow_range");
  const time=(v:any)=>v?new Intl.DateTimeFormat(locale==="ar"?"ar-SA-u-ca-gregory-nu-latn":"en-GB",{timeZone:"Asia/Riyadh",hour:"2-digit",minute:"2-digit",hourCycle:"h12"}).format(new Date(v)):null;
  let rows:(string|number|null)[][],headers:string[];
  if(f.type==="matrix") {
    const dates:string[]=[]; for(let d=dateOf(f.from);iso(d)<=f.to;d=addDays(d,1)) dates.push(iso(d));
    requireThat(dates.length<=31,422,"matrix_month");
    const people=new Map<string,{name:string;days:Map<string,string>}>();
    for(const row of list) {
      if(!people.has(row.user_id)) people.set(row.user_id,{name:row.name,days:new Map()});
      people.get(row.user_id)!.days.set(row.day,row.status);
    }
    headers=[label("name"),...dates,label("total")];
    rows=Array.from(people,([,p])=>[p.name,...dates.map(d=>p.days.has(d)?label(p.days.get(d)!):null),
      [...p.days.values()].filter(s=>["present","late","incomplete"].includes(s)).length]);
  } else {
    if(f.layout==="mobile")columns=columns.filter(k=>!["net","actual"].includes(k));
    headers=columns.map(k=>f.layout==="mobile"&&k==="extra"?(locale==="ar"?"ساعات إضافية":"Overtime hours"):label(k));
    rows=list.map(row=>columns.map(k=>f.layout==="mobile"&&k==="extra"?Math.round(Number(row[k]??0)/60*100)/100:["in_at","out_at"].includes(k)?time(row[k]):k==="enabled"?label(row[k]?"yes":"no"):
      ["status","kind","reason"].includes(k)?label(row[k]??""):row[k]??null));
  }
  const doc:ReportDocument={title:label(f.type),locale,range:f.from+" — "+f.to,generatedAt:new Date().toISOString(),columns:headers,rows};
  return doc;
}
