"use client";
import Link from "next/link";
import { PushOptIn } from "./push-opt-in";
import { Bell, ListChecks } from "lucide-react";
import { useState } from "react";
import { api,useData,type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
export function NotificationMenu(){const [open,setOpen]=useState(false),query=useData<{rows:Row[];unread:number}>("notifications?inbox=1"),{locale}=useWorkspace(),ar=locale==="ar";return <div className="notification-menu"><button className="push-optin" aria-label={ar?"الإشعارات":"Notifications"} aria-expanded={open} onClick={()=>setOpen(!open)}><Bell size={19}/>{!!query.data?.unread&&<i/>}</button><section className="notification-popover" hidden={!open}><h2>{ar?"الإشعارات":"Notifications"}</h2><button className="read-all" disabled={!!!query.data?.unread} onClick={async()=>{await api("notifications/read-all","PATCH");query.reload()}}><ListChecks size={14}/>{ar?"قراءة الكل":"Mark all read"}</button>{query.data?.rows.slice(0,5).map(n=><article key={n.id}><strong>{n.destination==="vehicles"?<Link href="/vehicles" onClick={()=>setOpen(false)}>{n.title}</Link>:n.title}</strong><p>{n.body}</p><time>{new Date(n.created_at).toLocaleString(ar?"ar-SA":"en-GB")}</time></article>)}{!query.data?.rows.length&&<p>{ar?"لا توجد إشعارات":"No notifications"}</p>}<Link href="/notifications" onClick={()=>setOpen(false)}>{ar?"عرض الكل":"View all"}</Link></section></div>}
