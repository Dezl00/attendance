"use client";
import { useRef, useState } from "react";
import { api, ApiError } from "../lib/client";
import { useWorkspace } from "./workspace";

export type Decidable={id:string;name:string;type:"corrections"|"leaves"};
const faults:Record<string,[string,string]>={
  already_reviewed:["تمت مراجعة الطلب من قبل","Already reviewed"],
  self_review_forbidden:["لا يمكنك مراجعة طلبك بنفسك","You cannot review your own request"],
  payroll_closed:["الفترة مقفلة، يلزم فتحها أولًا","Reopen the locked period first"],
  overlap:["تتداخل المدة مع سجل موجود","The dates overlap an existing entry"],
  already_open:["يتداخل الوقت مع سجل حضور آخر","Overlaps another attendance record"],
  invalid_time:["وقت التصحيح غير صالح","The requested time is not valid"],
};

// One click approves; rejecting asks for the reason in a dialog.
export function useReviewDecision(reload:()=>void){
  const {locale}=useWorkspace(),ar=locale==="ar";
  const [busy,setBusy]=useState(""),[fault,setFault]=useState(""),[target,setTarget]=useState<Decidable|null>(null),[reason,setReason]=useState("");
  const ref=useRef<HTMLDialogElement>(null);
  async function decide(row:Decidable,approve:boolean,note:string){
    if(busy)return;setBusy(row.id);setFault("");
    const text=note.trim()||(ar?"تمت الموافقة":"Approved");
    try{
      await api(row.type+"/"+row.id+"/review","POST",row.type==="leaves"?{approve,response:text}:{approve,reason:text});
      ref.current?.close();reload();
    }catch(error){
      const code=error instanceof ApiError?error.code:"";
      setFault(faults[code]?.[ar?0:1]??(ar?"تعذر حفظ القرار":"Could not save the decision"));
    }finally{setBusy("");}
  }
  const approve=(row:Decidable)=>void decide(row,true,"");
  const reject=(row:Decidable)=>{setFault("");setReason("");setTarget(row);ref.current?.showModal();};
  const dialog=<>
    {fault&&!target&&<p role="alert" className="home-fault">{fault}</p>}
    <dialog ref={ref} className="home-dialog dash-panel" aria-labelledby="review-reject-title" onClose={()=>{setTarget(null);setFault("");}}>
      <form onSubmit={e=>{e.preventDefault();if(target&&reason.trim())void decide(target,false,reason);}}>
        <h2 id="review-reject-title">{ar?"رفض الطلب":"Reject request"}</h2>
        <p>{target?.name}</p>
        <textarea required maxLength={800} rows={3} value={reason} onChange={e=>setReason(e.target.value)} aria-label={ar?"سبب الرفض":"Reason"} placeholder={ar?"سبب الرفض":"Reason"}/>
        {fault&&<p role="alert" className="home-fault">{fault}</p>}
        <div><button type="submit" className="home-button primary" disabled={!!busy}>{ar?"تأكيد الرفض":"Reject"}</button><button type="button" className="home-button" onClick={()=>ref.current?.close()}>{ar?"إلغاء":"Cancel"}</button></div>
      </form>
    </dialog>
  </>;
  return {busy:!!busy,approve,reject,dialog};
}
