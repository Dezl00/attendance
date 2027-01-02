"use client";
import { useRef, useState } from "react";
import Link from "next/link";
import { Check, Eye, Paperclip, X } from "lucide-react";
import { api } from "../lib/client";
import { useWorkspace } from "./workspace";
import { formatStamp, useLabels } from "./admin-ui";
import { Modal, RequestsPage, tones, type Column, type Status } from "./requests-ui";

type Complaint={
  id:string;user_id:string;name:string;subject:string;message:string;status:"review"|"resolved"|"rejected";
  response:string|null;attachment_name:string|null;created_at:string;reviewed_at:string|null;reviewer_name:string|null;
};
const names:Record<Status,[string,string]>={review:["قيد المراجعة","Pending"],approved:["تمت المعالجة","Resolved"],rejected:["مرفوضة","Rejected"],all:["الكل","All"]};
const toneKey={review:"review",resolved:"approved",rejected:"rejected"} as const;

export function ComplaintReviews(){
  const {locale}=useWorkspace(),ar=locale==="ar",t=useLabels();
  const reload=useRef(()=>{});
  const [open,setOpen]=useState<Complaint|null>(null),[response,setResponse]=useState(""),[busy,setBusy]=useState(false),[error,setError]=useState("");
  const show=(c:Complaint)=>{setOpen(c);setResponse("");setError("");};
  async function review(resolve:boolean){
    if(!response.trim()){setError(ar?"اكتب الرد أولاً":"Write a response first");return;}
    setBusy(true);setError("");
    try{await api("complaints/"+open!.id+"/review","POST",{resolve,response:response.trim()});setOpen(null);reload.current();}
    catch(e){setError(t((e as Error).message));}
    finally{setBusy(false);}
  }
  const state=(c:Complaint)=>{const key=toneKey[c.status];return <span className={"home-badge tone-"+tones[key]}>{names[key][ar?0:1]}</span>;};
  const day=(value:string)=><bdi dir="ltr">{new Intl.DateTimeFormat("en-CA",{timeZone:"Asia/Riyadh"}).format(new Date(value))}</bdi>;
  const columns:Column<Complaint>[]=[
    {title:ar?"الموظف":"Employee",width:"auto",cell:c=><><Link prefetch={false} className="cell-line" href={"/admin/employees/"+c.user_id}>{c.name}</Link><span className="cell-sub">{c.subject}</span></>},
    {title:ar?"العنوان":"Subject",width:"18%",wide:true,cell:c=><span className="cell-line">{c.subject}</span>},
    {title:ar?"الشكوى":"Complaint",width:"32%",wide:true,cell:c=><span className="cell-line">{c.attachment_name&&<Paperclip size={14} aria-label={ar?"يوجد مرفق":"Has attachment"}/>} {c.message}</span>},
    {title:ar?"التاريخ":"Date",width:"110px",wide:true,cell:c=>day(c.created_at)},
    {title:ar?"الحالة":"Status",width:"120px",wide:true,cell:state},
  ];
  const action=(c:Complaint,label:string)=>label+" · "+c.name;
  return <RequestsPage<Complaint> title={ar?"الشكاوى":"Complaints"} resource="complaints" names={names} columns={columns} reloadRef={reload}
    empty={ar?"لا توجد شكاوى":"No complaints"} actions={c=><div className="row-actions">
      <button type="button" className="icon-action" title={ar?"عرض التفاصيل":"View details"} aria-label={action(c,ar?"عرض التفاصيل":"View details")} onClick={()=>show(c)}><Eye size={16}/></button>
      {c.status==="review"&&<>
        <button type="button" className="icon-action approve" title={ar?"معالجة":"Resolve"} aria-label={action(c,ar?"معالجة":"Resolve")} onClick={()=>show(c)}><Check size={16}/></button>
        <button type="button" className="icon-action reject" title={ar?"رفض":"Reject"} aria-label={action(c,ar?"رفض":"Reject")} onClick={()=>show(c)}><X size={16}/></button>
      </>}
    </div>}
    dialogs={open&&<Modal key={open.id} label={open.subject} onClose={()=>setOpen(null)}>
      <dl>{([
        [ar?"الموظف":"Employee",open.name],
        [ar?"الحالة":"Status",state(open)],
        [ar?"الشكوى":"Complaint",open.message],
        ...(open.attachment_name?[[ar?"المرفق":"Attachment",<span key="file">
          <a href={`/api/v1/complaints/${open.id}/file`} target="_blank" rel="noopener">{ar?"عرض":"View"}</a>{" · "}
          <a href={`/api/v1/complaints/${open.id}/file?download=1`}>{ar?"تحميل":"Download"}</a></span>]]:[]),
        [ar?"أُرسلت":"Sent",formatStamp(open.created_at,locale)],
        ...(open.status==="review"?[]:[
          [ar?"المراجع":"Reviewer",[open.reviewer_name,open.reviewed_at&&formatStamp(open.reviewed_at,locale)].filter(Boolean).join(" · ")||"—"],
          [ar?"الرد":"Response",open.response||"—"],
        ]),
      ] as [string,React.ReactNode][]).map(([name,value])=><div key={name}><dt>{name}</dt><dd>{value}</dd></div>)}</dl>
      {open.status==="review"&&<>
        <label className="admin-field"><span>{ar?"الرد على الموظف":"Response to employee"}</span><textarea rows={3} maxLength={1000} value={response} onChange={e=>{setResponse(e.target.value);setError("");}}/></label>
        {error&&<p role="alert">{error}</p>}
        <div className="request-dialog-actions">
          <button type="button" className="home-button primary" disabled={busy} onClick={()=>void review(true)}>{ar?"تمت المعالجة":"Resolve"}</button>
          <button type="button" className="home-button" disabled={busy} onClick={()=>void review(false)}>{ar?"رفض":"Reject"}</button>
        </div>
      </>}
    </Modal>}/>;
}
