import { riyadhDay } from "../lib/schedule";
import { contractOverview } from "./contracts";
import type { DB } from "./db";
import { dailyFacts } from "./facts";
import { hasScope, type Auth,requireScope} from "./identity";
import { dashboard } from "./management";

const shiftDay=(day:string,by:number)=>new Date(Date.parse(day+"T00:00:00Z")+by*86_400_000).toISOString().slice(0,10);
type Split={on_time:number;late:number;missing:number};
const empty=():Split=>({on_time:0,late:0,missing:0});
function add(split:Split,status:string){
  if(status==="present")split.on_time++;
  else if(status==="late")split.late++;
  // Days off are not counted; everything else is a person without a check-in.
  else if(status!=="off")split.missing++;
}
type Urgent={kind:"contract"|"residence"|"insurance"|"oil";id:string;title:string;days:number|null;overdue:boolean};

// Everything the admin home page shows. Each block is returned only to
// an admin who holds the scope of the page it summarises.
async function contractPages(db:DB,status:string,today:string){
  const pages:Awaited<ReturnType<typeof contractOverview>>[]=[];
  for(let offset=0,more=true;more;offset+=80){
    const found=await contractOverview(db,{query:"",profession:"",status,offset,today});
    pages.push(found);more=found.more;
  }
  return pages;
}
// Residence permits expired or expiring within the contract window.
async function residencePermits(db:DB,today:string){
  return (await db.query<Record<string,any>>(
    `SELECT id,name,residence_expiry FROM users
     WHERE deleted_at IS NULL AND role='employee' AND active
       AND residence_expiry ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
       AND residence_expiry::date <= $1::date + 65
     ORDER BY residence_expiry::date`,[today])).rows;
}
async function pendingRequests(db:DB){
    const rows=(await db.query<Record<string,any>>(`SELECT * FROM (
        SELECT 'corrections' AS type,c.id,c.user_id,u.name,c.work_day::text AS start_day,NULL::text AS end_day,c.requested_in,c.requested_out,r.in_at AS old_in,r.out_at AS old_out,c.reason,NULL::text AS kind,false AS attachment,c.created_at
          FROM corrections c JOIN users u ON u.id=c.user_id
          LEFT JOIN attendance r ON r.user_id=c.user_id AND r.work_day=c.work_day WHERE c.status='review'
        UNION ALL
        SELECT 'leaves',l.id,l.user_id,u.name,l.start_day::text,l.end_day::text,NULL,NULL,NULL,NULL,l.reason,l.kind,l.attachment_name IS NOT NULL,l.created_at
          FROM leave_requests l JOIN users u ON u.id=l.user_id WHERE l.status='review'
      ) pending ORDER BY created_at,id LIMIT 5`)).rows;
    const count=(await db.query<{n:number}>("SELECT ((SELECT count(*) FROM corrections WHERE status='review')+(SELECT count(*) FROM leave_requests WHERE status='review'))::int n")).rows[0];
  return {total:count.n,rows};
}
export async function homeOverview(db:DB,a:Auth){
  requireScope(a,"dashboard"); // before any query starts
  const today=riyadhDay();
  // Independent reads run together: each one is a round trip to the database.
  const month=dailyFacts(db,shiftDay(today,-29),today,[],false);
  const [base,countedRows,allFacts,contractLists,permitRows,carRows,pending]=await Promise.all([
    dashboard(db,a,true,month.then(rows=>rows.filter(r=>r.day===today))),
    db.query<{id:string}>("SELECT id FROM users WHERE deleted_at IS NULL AND attendance_enabled AND active"),
    month,
    hasScope(a,"people")?Promise.all(["expired","soon"].map(status=>contractPages(db,status,today))):null,
    hasScope(a,"people")?residencePermits(db,today):null,
    hasScope(a,"vehicles")?db.query<Record<string,any>>("SELECT id,plate,make,model,state,insurance_end::text,insurance_notice,km,oil_km,oil_interval,oil_notice FROM vehicle_status WHERE archived_at IS NULL"):null,
    hasScope(a,"reviews")?pendingRequests(db):null,
  ]);
  const counted=new Set(countedRows.rows.map(r=>r.id));
  const facts=allFacts.filter(f=>counted.has(f.user_id));
  const days=Array.from({length:30},(_,i)=>({day:shiftDay(today,i-29),...empty()}));
  const byDay=new Map(days.map(d=>[d.day,d]));
  const byProject=new Map<string,Split>(base.projects.map((p:any)=>[String(p.name),empty()]));
  for(const f of facts){
    const day=byDay.get(f.day);if(day)add(day,f.status);
    if(f.day!==today||f.status==="off")continue;
    const name=String(f.project??"");
    if(!byProject.has(name))byProject.set(name,empty());
    add(byProject.get(name)!,f.status);
  }
  const projects=[...byProject].map(([name,split])=>({name,...split}))
    .sort((x,y)=>(y.on_time+y.late)-(x.on_time+x.late)||(y.missing-x.missing)||x.name.localeCompare(y.name));

  const urgent:Urgent[]=[];
  let contracts:{active:number;soon:number;expired:number}|null=null;
  (contractLists??[]).forEach((pages,i)=>{for(const found of pages){
    contracts=found.counts;
    for(const person of found.rows)urgent.push({kind:"contract",id:person.id,title:person.name,days:person.days_remaining,overdue:i===0});
  }});
  for(const person of permitRows??[]){
    const left=Math.round((Date.parse(person.residence_expiry)-Date.parse(today))/86_400_000);
    urgent.push({kind:"residence",id:person.id,title:person.name,days:left,overdue:left<0});
  }
  let vehicles:{ok:number;near:number;late:number;unknown:number}|null=null;
  if(carRows){
    vehicles={ok:0,near:0,late:0,unknown:0};
    for(const car of carRows.rows){
      if(car.state in vehicles)vehicles[car.state as keyof typeof vehicles]++;
      const title=[car.make,car.model,car.plate].join(" ");
      const left=Math.round((Date.parse(car.insurance_end)-Date.parse(today))/86_400_000);
      if(left<=car.insurance_notice){urgent.push({kind:"insurance",id:car.id,title,days:left,overdue:left<0});}
      if(car.oil_km!=null){
        const remaining=car.oil_km+car.oil_interval-car.km;
        if(remaining<=car.oil_notice){urgent.push({kind:"oil",id:car.id,title,days:null,overdue:remaining<=0});}
      }
    }
  }
  // Overdue first, then the closest date.
  urgent.sort((x,y)=>Number(y.overdue)-Number(x.overdue)||(x.days??0)-(y.days??0));

  return {stats:base.stats,days,projects,urgent,contracts,vehicles,requests:pending,
    can_notify:hasScope(a,"notifications")};
}
