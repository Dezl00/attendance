"use client";
import { useEffect,useRef,useState } from "react";
import { Fingerprint,Check } from "lucide-react";
import { api,useData,type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
import { useSession } from "./session";
import Link from "next/link";
import { Notice,Skeleton,stamp } from "./common";
import { riyadhDay } from "../lib/schedule";
import { WorkMetrics, RiyadhClock, useClock } from "./work-clock";

export function AttendanceAction(){
  const {user,device,online,syncVersion,refresh}=useSession(),{tr,today,locale}=useWorkspace();
  const field=useData(online?"attendance/today":null),projects=useData(online?"projects":null);
  const [cached,setCached]=useState<Row|null>(null),[queue,setQueue]=useState<Row[]>([]),[busy,setBusy]=useState(false),[result,setResult]=useState(""),[error,setError]=useState(""),[completion,setCompletion]=useState<"in"|"out"|null>(null);
  useEffect(()=>{const s=window.attendanceStore;if(!s)return;let live=true;
    void Promise.all([s.cache("field:"+user.id),s.queue(user.id)]).then(([v,q])=>{if(live){setCached(v);setQueue(q);}}).catch(()=>{});
    return()=>{live=false;};},[user.id,syncVersion]);
  useEffect(()=>{if(!field.data||!projects.data||!window.attendanceStore)return;
    const v={...field.data,projects:projects.data};setCached(v);void window.attendanceStore.put("field:"+user.id,v).catch(()=>{});
  },[field.data,projects.data,user.id]);
  // useData already loads on mount. Force a read only after sync or a day change.
  const previous=useRef({syncVersion,today});
  useEffect(()=>{
    if(previous.current.syncVersion!==syncVersion||previous.current.today!==today)field.reload();
    previous.current={syncVersion,today};
  },[syncVersion,field.reload,today]);
  const state=field.data??cached;
  const record=state?.record && (state.day===today || !state.record.out_at)?state.record:null;
  const pending=queue.filter(e=>(e.state==="waiting"||e.state==="review") && riyadhDay(new Date(e.client_at))===today);
  const last=pending.at(-1),done=!!record?.out_at || last?.kind==="out";
  const kind=record?.in_at||last?.kind==="in"?"out":"in";
  const canRecord=user.attendance_enabled!==false||(kind==="out"&&!done&&!!record?.in_at);
  const now = useClock();
  const [checkInLockedUntil,setCheckInLockedUntil]=useState(0);
  const entry=record?.in_at??(last?.kind==="in"?last.client_at:null);
  const departureTime=entry&&!done?Date.parse(entry)+15*60_000:0;
  const waiting=departureTime>(now?.getTime()??0);
  const coolingDown=waiting||checkInLockedUntil>(now?.getTime()??0);
  useEffect(() => {
    if (!completion) return;
    const timer = window.setTimeout(() => setCompletion(null), 1800);
    return () => window.clearTimeout(timer);
  }, [completion]);
  async function register(){
    if(busy||done||!canRecord||!state||Date.now()<departureTime||Date.now()<checkInLockedUntil)return;
    if(kind==="in")setCheckInLockedUntil(Date.now()+10_000);
    setBusy(true);setResult("");setError("");setCompletion(null);
    try {
      const storage=window.attendanceStore,coords=await storage.locate();
      const event:Row={id:crypto.randomUUID(),user_id:user.id,device_id:device,kind,client_at:new Date().toISOString(),...coords,state:"waiting",offline:!online||!!last};
      // Persist evidence before dispatch so a closed tab or lost reply can be retried with the same ID.
      await storage.update(event);
      if(online && last){
        await storage.flush(user.id);
        const saved=(await storage.queue(user.id)).find(row=>row.id===event.id);
        if(saved?.state==="approved")setCompletion(kind);
        else if(saved?.state==="rejected")setError(saved.reason);
      }else if(online){
        try{
          const res=await api("attendance/events","POST",event);
          await storage.update({...event,state:res.status,reason:res.reason,project_id:res.project_id,distance:res.distance});
          if(res.status==="rejected")setError(res.reason);else {setResult(res.status);if(res.status==="approved")setCompletion(kind);}
        }catch(e){if(e instanceof TypeError)setResult("waiting");else throw e;}
      }else setResult("waiting");
    }catch(e){setError((e as Error).message);}
    finally{refresh();setBusy(false);}
  }
  if(!state && !field.error)return <Skeleton variant="card"/>;
  const label = completion ? (completion === "in" ? "attendance_registered" : "departure_registered")
    : busy ? "loading" : done ? (record?.out_at ? "done" : "saved") : !canRecord?"attendance_disabled":kind;
  const confirmed = Boolean(completion || (record?.out_at && !last));
  return <section className="shift-module" aria-label={tr("attendance")}>
    <div className="shift-panel">
      <div className="shift-info">
        <h1>{locale==="ar"?"دوام اليوم":"Today's shift"}</h1>
        <RiyadhClock now={now}/>
        {waiting&&<p>{locale==="ar"?"الانصراف متاح من ":"Check-out available from "}<bdi>{stamp(new Date(departureTime).toISOString(),locale)}</bdi></p>}
        {(!online||last)&&<Link className="quiet-link" href="/sync">{!online?(locale==="ar"?"دون اتصال":"Offline"):tr("sync")} · {pending.length} {locale==="ar"?"قيد المزامنة":"pending"}</Link>}
      </div>
      <div className="shift-dial" data-phase={completion ? "success" : busy ? "working" : "idle"}>
        <svg viewBox="0 0 120 120" className="shift-ring" aria-hidden="true">
          <circle cx="60" cy="60" r="55" className="dial-ticks"/>
          <circle cx="60" cy="60" r="50" className="dial-track"/>
          <circle cx="60" cy="60" r="50" className="dial-progress" pathLength="100"/>
        </svg>
        <button type="button" className="shift-trigger" disabled={busy || coolingDown || !!completion || !state || done || !canRecord} onClick={register}>
          {confirmed ? <Check className="shift-check"/> : <Fingerprint className="attendance-fingerprint"/>}
          <span>{tr(label)}</span>
        </button>
      </div>
    </div>
    <WorkMetrics start={record?.in_at} end={record?.out_at} now={now}/>
    <div role="status" className="shift-feedback">{completion && tr(label)}</div>
    <Notice code={error || field.error}/><Notice code={result === "review" ? "saved" : result !== "approved" ? result : ""} good/>
  </section>;
}
