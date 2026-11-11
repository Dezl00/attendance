"use client";
import { useEffect,useState } from "react";
import { LogIn,LogOut,Check } from "lucide-react";
import { api,useData,type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
import { useSession } from "./session";
import { Notice,Skeleton } from "./common";
import { riyadhDay } from "../lib/schedule";

export function AttendanceAction(){
  const {user,device,online,syncVersion,refresh}=useSession(),{tr,today}=useWorkspace();
  const field=useData(online?"attendance/today":null),projects=useData(online?"projects":null);
  const [cached,setCached]=useState<Row|null>(null),[queue,setQueue]=useState<Row[]>([]),[busy,setBusy]=useState(false),[result,setResult]=useState(""),[error,setError]=useState(""),[completion,setCompletion]=useState<"in"|"out"|null>(null);
  useEffect(()=>{const s=window.attendanceStore;if(!s)return;let live=true;
    void Promise.all([s.cache("field:"+user.id),s.queue(user.id)]).then(([v,q])=>{if(live){setCached(v);setQueue(q);}}).catch(()=>{});
    return()=>{live=false;};},[user.id,syncVersion]);
  useEffect(()=>{if(!field.data||!projects.data||!window.attendanceStore)return;
    const v={...field.data,projects:projects.data};setCached(v);void window.attendanceStore.put("field:"+user.id,v).catch(()=>{});
  },[field.data,projects.data,user.id]);
  useEffect(()=>{field.reload();},[syncVersion,field.reload,today]);
  const state=field.data??cached;
  const record=state?.record && (state.day===today || !state.record.out_at)?state.record:null;
  const pending=queue.filter(e=>(e.state==="waiting"||e.state==="review") && riyadhDay(new Date(e.client_at))===today);
  const last=pending.at(-1),done=!!record?.out_at || last?.kind==="out";
  const kind=record?.in_at||last?.kind==="in"?"out":"in";
  async function register(){
    if(busy||done||!state)return;setBusy(true);setResult("");setError("");setCompletion(null);
    try {
      const storage=window.attendanceStore,coords=await storage.locate();
      const event:Row={id:crypto.randomUUID(),user_id:user.id,device_id:device,kind,client_at:new Date().toISOString(),...coords,state:"waiting",offline:!online||!!last};
      // Persist evidence before dispatch so a closed tab or lost reply can be retried with the same ID.
      await storage.update(event);
      if(online){
        try{
          const res=await api("attendance/events","POST",event);
          await storage.update({...event,state:res.status,reason:res.reason,project_id:res.project_id,distance:res.distance});
          if(res.status==="rejected")setError(res.reason);else {setResult(res.status);if(res.status==="approved"){setCompletion(kind);window.setTimeout(()=>setCompletion(current=>current===kind?null:current),1600);}}
        }catch(e){if(e instanceof TypeError)setResult("waiting");else throw e;}
      }else setResult("waiting");
    }catch(e){setError((e as Error).message);}
    finally{refresh();setBusy(false);}
  }
  if(!state && !field.error)return <Skeleton variant="card"/>;
  return <section className="card attendance-card">
    <Notice code={error||field.error}/><Notice code={result} good/>
    <div className="mobile-attendance-control">
      <button className={"primary action-button mobile-attendance-button"+(busy?" is-registering":"")+(completion?" is-complete":"")} disabled={busy||!state||done} onClick={register} aria-live="polite">
        <svg className="attendance-ring" viewBox="0 0 100 100" aria-hidden="true"><circle className="attendance-ring-track" cx="50" cy="50" r="46"/><circle className="attendance-ring-progress" cx="50" cy="50" r="46"/></svg>
        <span className="attendance-button-content">{completion?<Check className="attendance-check" size={44}/>:busy?<span className="button-spinner" aria-hidden="true"/>:kind==="in"?<LogIn size={31}/>:<LogOut size={31}/>}<span>{tr(done?(last?"review":"done"):kind)}</span></span>
      </button>
      {completion&&<p className="mobile-attendance-caption">{tr(completion==="in"?"attendance_registered":"departure_registered")}</p>}
    </div>
  </section>;
}
