"use client";
import Link from "next/link";
import { PushOptIn } from "./push-opt-in";
import { Bell } from "lucide-react";
import { useState } from "react";
import { useData,type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
export function NotificationMenu(){const [open,setOpen]=useState(false),query=useData<Row[]>("notifications"),{locale}=useWorkspace(),ar=locale==="ar";return <div className="notification-menu"><button className="notification-toggle" aria-label={ar?"الإشعارات":"Notifications"} aria-expanded={open} onClick={()=>setOpen(!open)}><Bell size={19}/>{!!query.data?.length&&<i/>}</button><section className="notification-popover" hidden={!open}><h2>{ar?"الإشعارات":"Notifications"}</h2><PushOptIn/>{query.data?.slice(0,5).map(n=><article key={n.id}><strong>{n.destination==="vehicles"?<Link href="/vehicles" onClick={()=>setOpen(false)}>{n.title}</Link>:n.title}</strong><p>{n.body}</p><time>{new Date(n.created_at).toLocaleString(ar?"ar-SA":"en-GB")}</time></article>)}{!query.data?.length&&<p>{ar?"لا توجد إشعارات":"No notifications"}</p>}<Link href="/notifications" onClick={()=>setOpen(false)}>{ar?"عرض الكل":"View all"}</Link></section></div>}
