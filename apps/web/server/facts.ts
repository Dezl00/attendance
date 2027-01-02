import { requireThat,type DB } from "./db";
import { hours,stamp } from "./work-rules";
import { placeName } from "./geocode";
export type Fact=Record<string,any>;

// Closed days come exclusively from their original snapshots, including days without a punch.
export async function dailyFacts(db:DB,from:string,to:string,people:string[]=[],resolvePlaces=true):Promise<Fact[]> {
  const values=[from,to,people.length?people:null];
  const rows=await db.query(`WITH days AS (
    SELECT $1::date+n AS day FROM generate_series(0,$2::date-$1::date) n
    WHERE NOT EXISTS(SELECT FROM payroll_periods pp WHERE state='closed' AND $1::date+n BETWEEN pp.starts AND pp.ends)
  ), ot AS (
    SELECT j.record_id,sum(amount) FILTER(WHERE status='approved')::int approved,
      sum(amount) FILTER(WHERE status='review')::int pending,sum(amount) FILTER(WHERE status='rejected')::int rejected
    FROM adjustments j JOIN attendance r ON r.id=j.record_id WHERE r.work_day BETWEEN $1 AND $2 AND j.kind='overtime' AND NOT superseded GROUP BY j.record_id
  )
  SELECT u.id user_id,u.name,u.employee_type,u.job_title,u.department,u.nationality,u.active,d.day::text,
    r.id,r.in_at,r.out_at,r.in_project pin,r.out_project pout,coalesce(pi.name,ei.place_name) in_project,coalesce(po.name,eo.place_name) out_project,
    ei.id in_event_id,ei.latitude in_lat,ei.longitude in_lng,ei.place_name in_place,eo.id out_event_id,eo.latitude out_lat,eo.longitude out_lng,eo.place_name out_place,
    pa.name assignment,w.assigned,coalesce(pi.region,pa.region) region,po.region out_region,pa.region assigned_region,
    r.net_minutes net,r.actual_minutes actual,r.overtime_minutes extra,r.late_minutes charged,
    r.raw_late_minutes,r.corrected,r.auto_closed,coalesce(ei.offline OR eo.offline,false) offline,
    (ei.id IS NOT NULL AND ei.project_id IS NULL OR eo.id IS NOT NULL AND eo.project_id IS NULL) outside,
    ot.approved,ot.pending,ot.rejected,p.id policy,p.late_enabled enabled,
    coalesce(r.schedule->>'shift_start',w.shift_start) shift_start,coalesce(r.schedule->>'shift_end',w.shift_end) shift_end,
    w.rest,w.holiday,w.leave_type,w.delay_minutes,p.break_mode,p.break_threshold,p.break_minutes,p.break_start,p.break_end,
    coalesce(r.schedule->'break_rules',w.break_rules) overrides,
    EXISTS(SELECT FROM events e WHERE e.user_id=u.id AND e.status='review' AND (e.client_at AT TIME ZONE 'Asia/Riyadh')::date=d.day) reviewing
  FROM users u CROSS JOIN days d
  LEFT JOIN attendance r ON r.user_id=u.id AND r.work_day=d.day
  JOIN policies p ON p.id=coalesce(r.policy_id,
    (SELECT id FROM policies WHERE effective_at<((d.day+1)::timestamp AT TIME ZONE 'Asia/Riyadh') ORDER BY id DESC LIMIT 1),
    (SELECT min(id) FROM policies))
  CROSS JOIN LATERAL work_plan(u.id,d.day,r.in_project,p.id) w
  LEFT JOIN projects pi ON pi.id=r.in_project LEFT JOIN projects po ON po.id=r.out_project LEFT JOIN projects pa ON pa.id=w.assigned
  LEFT JOIN events ei ON ei.id=r.in_event LEFT JOIN events eo ON eo.id=r.out_event LEFT JOIN ot ON ot.record_id=r.id
  WHERE ($3::uuid[] IS NULL OR u.id=ANY($3)) AND (r.id IS NOT NULL OR (
    -- Absent/scheduled rows only for active, attendance-tracked accounts;
    -- inactive or untracked accounts never inflate absence counts.
    u.active AND u.attendance_enabled AND
    d.day>=coalesce(u.hired_on,(u.created_at AT TIME ZONE 'Asia/Riyadh')::date) AND (u.left_on IS NULL OR d.day<=u.left_on)
    AND ((SELECT eligible FROM employee_eligibility v WHERE v.user_id=u.id AND v.since<=d.day ORDER BY since DESC LIMIT 1)
      -- Managers/owner with attendance enabled appear in the daily log
      -- like employees; absent rows only from today on, never retroactive.
      OR (u.attendance_enabled AND d.day>=(now() AT TIME ZONE 'Asia/Riyadh')::date))))
    AND (u.role='employee' OR u.attendance_enabled)
  LIMIT 60001`,values);
  const snapshots=await db.query(`SELECT payload FROM payroll_facts f JOIN payroll_periods p ON p.id=f.period_id
    WHERE p.state='closed' AND f.work_day BETWEEN $1 AND $2 AND ($3::uuid[] IS NULL OR f.user_id=ANY($3)) LIMIT 60001`,values);
  requireThat(rows.rows.length+snapshots.rows.length<=60000,422,"narrow_range");
  // Place names for out-of-zone punches are resolved in parallel
  // (bounded) and only for this response: a report GET never writes.
  // New events persist their place name at check-in time instead.
  const missing:{row:Fact;side:"in"|"out";lat:number;lng:number}[]=[];
  for(const r of resolvePlaces?rows.rows:[]){
    for(const side of ["in","out"] as const){
      const id=r[side+"_event_id"],lat=r[side+"_lat"],lng=r[side+"_lng"];
      if(missing.length>=10||!id||r[side+"_place"]||r[side==="in"?"pin":"pout"]||lat==null||lng==null)continue;
      missing.push({row:r,side,lat:Number(lat),lng:Number(lng)});
    }
    if(missing.length>=10)break;
  }
  // Small batches: parallel enough to not serialize the report,
  // gentle enough for the public Nominatim endpoint.
  // The whole lookup gets 1.5 seconds; a late name shows on the next load.
  let expired=false,timer:ReturnType<typeof setTimeout>|undefined;
  const lookups=(async()=>{
    for(let i=0;i<missing.length&&!expired;i+=3){
      await Promise.all(missing.slice(i,i+3).map(async item=>{
        const name=await placeName(item.lat,item.lng).catch(()=>null);
        if(name&&!expired){item.row[item.side+"_place"]=name;if(!item.row[item.side+"_project"])item.row[item.side+"_project"]=name;}
      }));
    }
  })();
  await Promise.race([lookups,new Promise<void>(done=>{timer=setTimeout(done,1500);})]);
  expired=true;clearTimeout(timer);
  const now=Date.now();
  const facts=rows.rows.map(r=>{
    const first=stamp(r.day,r.shift_start),last=stamp(r.day,r.shift_end);
    // Absent once 3 hours pass after shift start without a check-in,
    // not at shift end. Check-in itself closes at the same moment
    // (recordProblem in attendance.ts).
    const due=now>=first+3*3600000;
    const status=r.id?r.charged?"late":"present":r.leave_type?"leave":r.rest?"off":r.reviewing?"review":due?"absent":"scheduled";
    const planned=!r.rest&&!r.leave_type?hours(new Date(first),new Date(last),r.day,r.shift_start,r.shift_end,{...r,...r.overrides}).net:0;
    const raw=r.raw_late_minutes;
    if(r.out_at&&(r.net==null||r.actual==null)){
      const h=hours(new Date(r.in_at),new Date(r.out_at),r.day,r.shift_start,r.shift_end,{...r,...r.overrides});
      r.net??=h.net;r.actual??=h.actual;
    }
    const early=r.out_at&&!r.auto_closed?Math.max(0,Math.floor((last- +new Date(r.out_at))/60000)):0;
    const missing=!!r.id&&!r.out_at&&now>=last;
    const source=r.auto_closed?"auto":r.corrected?"corrected":r.offline?"offline":r.id?"online":null;
    return Object.assign(r,{status,planned,raw,early,missing,source,project:r.in_project??r.assignment,
      required:!r.rest&&!r.leave_type&&!["scheduled","review"].includes(status)?1:0});
  });
  return facts.concat(snapshots.rows.map(r=>({...r.payload,locked:true})));
}
