"use client";
import Link from "next/link";
import { Bell, ListChecks } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { api,useData,type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
import { LoadingShapes } from "./loading-shapes";

export function NotificationMenu(){
  const [open,setOpen]=useState(false),[error,setError]=useState(false),[busy,setBusy]=useState(false);
  const root=useRef<HTMLDivElement>(null);
  const query=useData<{rows:Row[];unread:number}>("notifications?inbox=1&view=preview",{refresh:60_000}),{locale,tr}=useWorkspace(),ar=locale==="ar";
  const title=ar?"الإشعارات":"Notifications";
  useEffect(()=>{
    if(!open)return;
    function outside(e:Event){if(!root.current?.contains(e.target as Node))setOpen(false);}
    document.addEventListener("pointerdown",outside);document.addEventListener("focusin",outside);
    return ()=>{document.removeEventListener("pointerdown",outside);document.removeEventListener("focusin",outside);};
  },[open]);
  async function readAll(){
    setBusy(true);setError(false);
    try{await api("notifications/read-all","PATCH");query.reload();}
    catch{setError(true);}finally{setBusy(false);}
  }
  return <div className="notification-menu" ref={root} onKeyDown={e=>{if(e.key==="Escape"){setOpen(false);root.current?.querySelector("button")?.focus();}}}>
    <button className="notification-toggle" aria-label={title} aria-expanded={open} onClick={()=>setOpen(!open)}><Bell size={19}/>{!!query.data?.unread&&<i/>}</button>
    {open&&<section className="notification-popover">
      <header><h2>{title}</h2><button disabled={busy||!query.data?.unread} onClick={readAll}><ListChecks size={14}/>{ar?"قراءة الكل":"Mark all read"}</button></header>
      {error&&<p role="alert">{tr("error")}</p>}
      {query.error&&!query.data?<button onClick={query.reload}>{tr("retry")}</button>:!query.data?<LoadingShapes variant="list"/>:
        !query.data.rows.length?<p>{ar?"لا توجد إشعارات":"No notifications"}</p>:query.data.rows.slice(0,5).map(n=>
          <article key={n.id}><strong>{n.destination==="vehicles"?<Link href="/vehicles" onClick={()=>setOpen(false)}>{n.title}</Link>:n.title}</strong>
            <p>{n.body}</p><time>{new Date(n.created_at).toLocaleString(ar?"ar-SA-u-ca-gregory-nu-latn":"en-GB")}</time></article>)}
      <Link href="/notifications" onClick={()=>setOpen(false)}>{ar?"عرض الكل":"View all"}</Link>
    </section>}
  </div>;
}
