"use client";
import { useEffect, useRef, useState, type ReactNode } from "react";
import { Check, Eye, X } from "lucide-react";
import { useData, usePrefetch } from "../lib/client";
import { useWorkspace } from "./workspace";
import { AdminPage, Pager, QueryState, useDebounced } from "./admin-ui";
import type { Decidable, useReviewDecision } from "./review-decision";
import "./requests-ui.css";

export type Status="review"|"approved"|"rejected"|"all";
const statuses:Status[]=["review","approved","rejected","all"];
export const statusNames:Record<Status,[string,string]>={review:["قيد المراجعة","Pending"],approved:["مقبولة","Approved"],rejected:["مرفوضة","Rejected"],all:["الكل","All"]};
export const tones={review:"warn",approved:"good",rejected:"bad"} as const;
type Review=ReturnType<typeof useReviewDecision>;
export type Details={title:string;fields:[string,ReactNode][];pending?:Decidable};

// A native dialog traps focus and closes on Escape.
export function Modal({label,onClose,className="",children}:{label:string;onClose:()=>void;className?:string;children:ReactNode}){
  const ref=useRef<HTMLDialogElement>(null),ar=useWorkspace().locale==="ar";
  useEffect(()=>{if(!ref.current?.open)ref.current?.showModal();},[]);
  return <dialog ref={ref} className={"home-dialog request-dialog dash-panel "+className} aria-label={label} onClose={onClose}>
    <div className="dialog-head"><h2>{label}</h2><button type="button" className="dialog-close" aria-label={ar?"إغلاق":"Close"} onClick={onClose}><X size={18} aria-hidden="true"/></button></div>
    {children}
  </dialog>;
}
export function useDetails(review:Review){
  const {locale}=useWorkspace(),ar=locale==="ar";
  const [info,setInfo]=useState<Details|null>(null);
  const ref=useRef<HTMLDialogElement>(null);
  const open=(next:Details)=>{setInfo(next);ref.current?.showModal();};
  const decide=(act:(row:Decidable)=>void)=>{const row=info!.pending!;ref.current?.close();act(row);};
  const dialog=<dialog ref={ref} className="home-dialog request-dialog dash-panel" aria-labelledby="request-details-title">
    {info&&<>
      <h2 id="request-details-title">{info.title}</h2>
      <dl>{info.fields.map(([name,value])=><div key={name}><dt>{name}</dt><dd>{value}</dd></div>)}</dl>
      <div className="request-dialog-actions">
        {info.pending&&<><button type="button" className="home-button primary" disabled={review.busy} onClick={()=>decide(review.approve)}>{ar?"موافقة":"Approve"}</button>
          <button type="button" className="home-button" disabled={review.busy} onClick={()=>decide(review.reject)}>{ar?"رفض":"Reject"}</button></>}
        <button type="button" className="home-button" onClick={()=>ref.current?.close()}>{ar?"إغلاق":"Close"}</button>
      </div>
    </>}
  </dialog>;
  return {open,dialog};
}

// The recorded time struck through, then the time the employee asks for.
export function TimeChange({before,after,day}:{before:string|null;after:string|null;day:string}){
  const {locale}=useWorkspace(),ar=locale==="ar",zone={timeZone:"Asia/Riyadh"} as const;
  const time=(value:string)=>{
    const at=new Date(value),clock=new Intl.DateTimeFormat(ar?"ar-SA-u-nu-latn":"en-GB",{...zone,hour:"numeric",minute:"2-digit",hour12:true}).format(at);
    // Night shifts can end on the next day.
    const date=new Intl.DateTimeFormat("en-CA",zone).format(at);
    return date===day?clock:clock+" ("+date.slice(5)+")";
  };
  const actual=before?time(before):null,wanted=after?time(after):null;
  if(!wanted||wanted===actual)return <span className="time-change">{actual??"—"} <em>{ar?"بدون تغيير":"unchanged"}</em></span>;
  return <span className="time-change">
    {actual?<s aria-label={(ar?"المسجل ":"Recorded ")+actual}>{actual}</s>:<em>{ar?"لا يوجد":"none"}</em>}
    <strong aria-label={(ar?"المطلوب ":"Requested ")+wanted}>{wanted}</strong>
  </span>;
}

export function RowActions({details,review,open}:{details:Details;review:Review;open:(d:Details)=>void}){
  const {locale}=useWorkspace(),ar=locale==="ar",row=details.pending;
  const name=(action:string)=>action+" · "+details.title;
  return <div className="row-actions">
    <button type="button" className="icon-action" title={ar?"عرض التفاصيل":"View details"} aria-label={name(ar?"عرض التفاصيل":"View details")} onClick={()=>open(details)}><Eye size={16}/></button>
    {row&&<>
      <button type="button" className="icon-action approve" title={ar?"موافقة":"Approve"} aria-label={name(ar?"موافقة":"Approve")} disabled={review.busy} onClick={()=>review.approve(row)}><Check size={16}/></button>
      <button type="button" className="icon-action reject" title={ar?"رفض":"Reject"} aria-label={name(ar?"رفض":"Reject")} disabled={review.busy} onClick={()=>review.reject(row)}><X size={16}/></button>
    </>}
  </div>;
}

export type Column<T>={title:string;cell:(row:T)=>ReactNode;width:string;wide?:boolean};
type Page<T>={rows:T[];counts:Record<Exclude<Status,"all">,number>;more:boolean};

// One table page for requests awaiting a decision. Counts stay on screen
// and the other tabs are fetched ahead, so switching does not jump.
export function RequestsPage<T extends {id:string}>({title,resource,extra,columns,actions,empty,children,dialogs,reloadRef,names=statusNames}:{
  title:string;resource:string;extra?:Record<string,string>;columns:Column<T>[];actions:(row:T)=>ReactNode;
  empty:string;names?:Record<Status,[string,string]>;children?:ReactNode;dialogs:ReactNode;reloadRef:{current:()=>void};
}){
  const {locale}=useWorkspace(),ar=locale==="ar",prefetch=usePrefetch();
  const [status,setStatus]=useState<Status>("review"),[search,setSearch]=useState(""),[page,setPage]=useState(1);
  const q=useDebounced(search.trim());
  const path=(tab:Status,at:number)=>resource+"?"+new URLSearchParams({all:"1",view:"page",status:tab,q,page:String(at),...extra});
  const query=useData<Page<T>>(path(status,page));
  reloadRef.current=query.reload;
  const last=useRef<Page<T>|null>(null);
  if(query.data)last.current=query.data;
  const shown=query.data??last.current,stale=!query.data&&!query.error;
  useEffect(()=>{
    if(query.data)for(const tab of statuses)if(tab!==status)prefetch(path(tab,1));
  },[query.data]);
  const count=(tab:Status)=>!shown?"":tab==="all"?shown.counts.review+shown.counts.approved+shown.counts.rejected:shown.counts[tab];
  return <AdminPage title={title}>
    <div className="requests">
      <div className="requests-bar">
        <div className="requests-tabs" role="group" aria-label={ar?"حالة الطلب":"Request status"}>{statuses.map(tab=>
          <button type="button" key={tab} aria-pressed={status===tab} onPointerEnter={()=>prefetch(path(tab,1))} onClick={()=>{setStatus(tab);setPage(1);}}>
            <span>{names[tab][ar?0:1]}</span><b>{count(tab)}</b>
          </button>)}</div>
        <input type="search" value={search} maxLength={80} onChange={e=>{setSearch(e.target.value);setPage(1);}} aria-label={ar?"بحث باسم الموظف":"Search by employee name"} placeholder={ar?"بحث باسم الموظف":"Search by employee name"}/>
      </div>
      {children}
      {!shown||query.error?<QueryState query={query}>{null}</QueryState>:<>
        <div className="requests-table-box" aria-busy={stale}>
          <table className="requests-table">
            <colgroup>{columns.map(c=><col key={c.title} className={c.wide?"wide-only":undefined} style={{width:c.width}}/>)}<col className="actions-col"/></colgroup>
            <thead><tr>{columns.map(c=><th scope="col" key={c.title} className={c.wide?"wide-only":undefined}>{c.title}</th>)}<th scope="col">{ar?"الإجراءات":"Actions"}</th></tr></thead>
            <tbody>{shown.rows.length?shown.rows.map(row=><tr key={row.id}>{columns.map(c=><td key={c.title} className={c.wide?"wide-only":undefined}>{c.cell(row)}</td>)}<td>{actions(row)}</td></tr>)
              :<tr><td className="requests-empty" colSpan={columns.length+1}>{stale?"":empty}</td></tr>}</tbody>
          </table>
        </div>
        <Pager page={page} setPage={setPage} more={shown.more}/>
      </>}
      {dialogs}
    </div>
  </AdminPage>;
}
