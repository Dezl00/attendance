"use client";
import Link from "next/link";
import { ChevronLeft, FileSearch, RefreshCw } from "lucide-react";
import { useWorkspace } from "./workspace";
import type { ReactNode } from "react";
import { latinDigits } from "../lib/schedule";

export function Logo({showName=true}:{showName?:boolean}){return <div className="brand"><img className="logo logo-light" src="/logo.svg" alt="Beyond" width="93" height="31"/><img className="logo logo-dark" src="/logo-dark.svg" alt="Beyond" width="93" height="31"/>{showName&&<span lang="en" dir="ltr">Beyond Attendance</span>}</div>;}
export function Heading({title,sub,action}:{title:string;sub?:string;action?:ReactNode}){return <header className="page-heading"><div><h1>{title}</h1>{sub&&<p>{sub}</p>}</div>{action}</header>;}
export function Skeleton({variant="list"}:{variant?:"list"|"card"|"form"|"chart"|"table"|"profile"|"detail"}){
  return <div className={"skeleton sk-"+variant} aria-busy="true" aria-live="polite">{Array.from({length:variant==="card"?2:4},(_,i)=><span key={i}/>)}</div>;
}
export function Empty(){const {tr}=useWorkspace();return <div className="empty"><FileSearch size={24}/><span>{tr("empty")}</span></div>;}
export function Notice({code,good=false}:{code?:string;good?:boolean}) {const {tr}=useWorkspace();return code?<p className={"notice "+(good?"good":"bad")} role={good?"status":"alert"}>{tr(code)}</p>:null;}
export function Retry({code,onRetry}:{code:string;onRetry:()=>void}){const {tr}=useWorkspace();return <div><Notice code={code}/><button type="button" onClick={onRetry}><RefreshCw size={16}/>{tr("retry")}</button></div>;}
export function MenuLink({href,children,icon}:{href:string;children:ReactNode;icon?:ReactNode}){return <Link className="menu-link" href={href} scroll={false}>{icon}<span>{children}</span><ChevronLeft className="chev" size={18}/></Link>;}
export function stamp(value:unknown,locale:string,date=false) {
  if(!value)return "—";
  const options:Intl.DateTimeFormatOptions={timeZone:"Asia/Riyadh",hour:"2-digit",minute:"2-digit",hourCycle:"h12"};
  if(date)Object.assign(options,{year:"numeric",month:"short",day:"numeric"});
  return latinDigits(new Intl.DateTimeFormat(locale==="ar"?"ar-SA-u-ca-gregory-nu-latn":"en-GB",options).format(new Date(String(value))));
}
