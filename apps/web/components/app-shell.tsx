"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { Bell,Car,BarChart3,Clock3,Ellipsis,FileClock,House,LayoutDashboard,Moon,Sun,UserCircle } from "lucide-react";
import { useEffect,useLayoutEffect,useRef,type ReactNode } from "react";
import { useWorkspace } from "./workspace";
import { useSession } from "./session";
import { LocationPermissionGate } from "./location-permission";
import { dateOf,format } from "../lib/schedule";
import { useClock } from "./work-clock";
import { NotificationMenu } from "./notification-menu";
import { Logo } from "./common";


const primary=[{href:"/",key:"today",icon:House},{href:"/history",key:"history",icon:FileClock},{href:"/reports",key:"reports",icon:BarChart3},{href:"/more",key:"more",icon:Ellipsis}];
// Temporarily disabled while the LAN preview is served without trusted HTTPS.
const locationPermissionPromptEnabled=false;
export function HeaderTime(){const now=useClock(),{locale}=useWorkspace();return <time>{now?.toLocaleTimeString(locale,{timeZone:"Asia/Riyadh",hour:"2-digit",minute:"2-digit"})}</time>}
export function AppShell({children}:{children:ReactNode}){
  const path=usePathname(),{tr,t,today,locale,switchTheme,dark}=useWorkspace(),{user}=useSession();
  let nav=user.change_required?[{href:"/account",key:"account",icon:UserCircle}]:user.role==="employee"?primary:[{href:"/admin",key:"dashboard",icon:LayoutDashboard},{href:"/account",key:"account",icon:UserCircle}];
  if(!user.change_required && (user.role!=="employee"||user.has_vehicles))nav=nav.concat({href:"/vehicles",key:"vehicles",icon:Car});
  useEffect(()=>{if(user.role!=="employee"&&!user.change_required&&!path.startsWith("/admin")&&!path.startsWith("/account")&&path!=="/vehicles"&&!path.startsWith("/notifications"))location.replace("/admin");},[user.role,user.change_required,path]);
  return <div className="shell"><a className="skip" href="#content">{t.skip}</a>
    {!(user.role!=="employee"&&!user.change_required&&(path.startsWith("/admin")||path==="/account"||path==="/notifications"||path==="/vehicles"))&&<><header className="topbar"><Link className="header-brand" href={user.change_required?"/account":user.role==="employee"?"/":"/admin"} aria-label="Beyond Attendance"><Logo showName={false}/></Link><div className="header-date"><HeaderTime/><span>{format(dateOf(today),locale,{weekday:"long",day:"numeric",month:"short",year:"numeric"})}</span></div><NotificationMenu/></header>
    <nav className="navigation" aria-label={t.menu}>{nav.map(({href,key,icon:Icon})=>{
      const active=path===href || href==="/admin" && path.startsWith("/admin/") || href==="/more" && ["/calendar","/week","/corrections","/sync","/account","/leave","/salary","/complaints","/notifications"].includes(path);
      return <Link key={href} href={href} prefetch={user.role==="employee"&&path!==href} scroll={false} aria-current={active?"page":undefined}><Icon size={20} aria-hidden="true"/><span>{tr(key)}</span></Link>;
    })}<span className="zone"><Clock3 size={15}/>{t.zone} <bdi>UTC+3</bdi></span></nav></>}
    <main id="content" tabIndex={-1}>{children}</main>{locationPermissionPromptEnabled&&<LocationPermissionGate/>}</div>;
}
export function Pane({id,children}:{id:string;children:ReactNode}){
  const {scrollPositions}=useWorkspace(),pane=useRef<HTMLDivElement>(null);
  useLayoutEffect(()=>{
    const el=pane.current;if(!el)return;const target=scrollPositions.current.get(id)??0;
    el.scrollTop=target;
    if(el.scrollTop>=target)return;
    const observer=new ResizeObserver(()=>{el.scrollTop=target;if(el.scrollTop>=target)observer.disconnect();});
    observer.observe(el.firstElementChild!);
    const cancel=()=>observer.disconnect();el.addEventListener("wheel",cancel);el.addEventListener("touchstart",cancel);
    return()=>{observer.disconnect();el.removeEventListener("wheel",cancel);el.removeEventListener("touchstart",cancel);};
  },[id,scrollPositions]);
  return <div className="pane" data-page={id} ref={pane} onScroll={e=>scrollPositions.current.set(id,e.currentTarget.scrollTop)}><div className="content">{children}</div></div>;
}
