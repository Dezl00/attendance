"use client";
import {periodRange} from "../lib/periods";
import { SearchSelect } from "./search-select";

import { useState,type FormEvent } from "react";
import { api,useData,type Row } from "../lib/client";
import { useSession } from "./session";
import { useWorkspace } from "./workspace";
import { Pane } from "./app-shell";
import { Empty,Heading,Notice,Retry,Skeleton } from "./common";
import { AdminPage, useDebounced } from "./admin-ui";

const words={
  complaints:["الشكاوى","Complaints"],salary:["الراتب","Salary"],subject:["عنوان الشكوى","Subject"],message:["تفاصيل الشكوى","Complaint details"],
  send:["إرسال الشكوى","Send complaint"],response:["الرد","Response"],resolved:["تمت المعالجة","Resolved"],rejected:["مرفوض","Rejected"],review:["قيد المراجعة","Pending"],
  resolve:["تمت المعالجة","Resolve"],reject:["رفض","Reject"],period:["الشهر","Month"],amount:["المبلغ (ر.س)","Amount (SAR)"],note:["ملاحظة","Note"],
  employee:["الموظف","Employee"],employeeSearch:["البحث عن موظف بالاسم أو الجوال","Find employee by name or phone"],save:["حفظ الراتب","Save salary"],empty:["لا توجد سجلات بعد","No records yet"],
} as const;
function useWords(){const {locale}=useWorkspace();return (key:keyof typeof words)=>words[key][locale==="ar"?0:1];}

export function Complaints({admin=false}:{admin?:boolean}){
  const w=useWords(),{online}=useSession(),list=useData<Row[]>(admin?"complaints?all=1":"complaints");
  const [busy,setBusy]=useState(false),[error,setError]=useState(""),[notice,setNotice]=useState("");
  async function submit(e:FormEvent<HTMLFormElement>){e.preventDefault();const form=e.currentTarget;setBusy(true);setError("");setNotice("");
    try{await api("complaints","POST",Object.fromEntries(new FormData(form)));form.reset();list.reload();setNotice("saved");}
    catch(e){setError((e as Error).message);}finally{setBusy(false);}}
  async function review(id:string,resolve:boolean,response:string){setBusy(true);setError("");
    try{await api(`complaints/${id}/review`,"POST",{resolve,response});list.reload();}
    catch(e){setError((e as Error).message);}finally{setBusy(false);}}
  const content=<><Notice code={error}/><Notice code={notice} good/>
    {!admin&&<section className="card"><form className="form" onSubmit={submit}>
      <label>{w("subject")}<input name="subject" required maxLength={120}/></label>
      <label>{w("message")}<textarea name="message" required maxLength={2000} rows={4}/></label>
      <div><button className="primary" disabled={busy||!online}>{w("send")}</button></div>
    </form></section>}
    {list.error?<Retry code={list.error} onRetry={list.reload}/>:!list.data?<Skeleton/>:!list.data.length?<Empty/>:list.data.map(row=><article className="card" key={row.id}>
      <div className="section-title"><h2>{row.subject}</h2><span className={"badge "+(row.status==="resolved"?"positive":row.status==="rejected"?"negative":"warn")}>{w(row.status as "resolved"|"rejected"|"review")}</span></div>
      {admin&&<p className="muted">{row.name}</p>}<p>{row.message}</p>
      {row.response&&<p><strong>{w("response")}: </strong>{row.response}</p>}
      {admin&&row.status==="review"&&<ComplaintReview id={row.id} busy={busy} onReview={review}/>}
    </article>)}</>;
  return admin?<AdminPage title={w("complaints")}>{content}</AdminPage>:<Pane id="/complaints"><Heading title={w("complaints")}/>{content}</Pane>;
}
function ComplaintReview({id,busy,onReview}:{id:string;busy:boolean;onReview:(id:string,resolve:boolean,response:string)=>Promise<void>}){
  const w=useWords(),[response,setResponse]=useState("");return <div className="form">
    <label>{w("response")}<textarea value={response} onChange={e=>setResponse(e.target.value)} maxLength={1000} required/></label>
    <div className="actions"><button className="primary" disabled={busy||!response.trim()} onClick={()=>onReview(id,true,response)}>{w("resolve")}</button>
      <button disabled={busy||!response.trim()} onClick={()=>onReview(id,false,response)}>{w("reject")}</button></div>
  </div>;
}

export function Salaries({admin=false}:{admin?:boolean}){
  const w=useWords(),{online}=useSession(),{today,locale}=useWorkspace(),list=useData<Row[]>(admin?"salaries?all=1":"salaries"),policy=useData<Row>(admin?"policy":null);
  const [period,setPeriod]=useState("");
  const [cycleStart]=periodRange("cycle",today,policy.data?.payroll_day??1,policy.data?.week_start??6);
  const [search,setSearch]=useState(""),[employee,setEmployee]=useState("");
  const term=useDebounced(search);
  const employees=useData<Row[]>(admin?"employees?view=options&role=employee&q="+encodeURIComponent(term):null);
  const [busy,setBusy]=useState(false),[error,setError]=useState(""),[notice,setNotice]=useState("");
  async function submit(e:FormEvent<HTMLFormElement>){e.preventDefault();const form=e.currentTarget;setBusy(true);setError("");setNotice("");
    try{await api("salaries","POST",Object.fromEntries(new FormData(form)));list.reload();setNotice("saved");}
    catch(e){setError((e as Error).message);}finally{setBusy(false);}}
  const content=<><Notice code={error}/><Notice code={notice} good/>
    {admin&&<section className="card"><form className="form" onSubmit={submit}>
      <div className="form-grid"><label>{w("employee")}<SearchSelect onSearch={setSearch} loading={term!==search||(!employees.data&&!employees.error)} name="user_id" required value={employee} onChange={e=>setEmployee(e.target.value)}><option value="">—</option>{employees.data?.filter(e=>e.role==="employee").map(e=><option key={e.id} value={e.id}>{e.name}</option>)}</SearchSelect></label>
      <label>{w("period")}<input name="period" type="date" dir="ltr" min="2000-01-01" max="2100-12-31" required value={period||cycleStart} onChange={e=>setPeriod(e.target.value)}/><small>{locale==="ar"?"نهاية دورة الرواتب ":"Payroll cycle ends "}<bdi>{periodRange("cycle",period||cycleStart,policy.data?.payroll_day??1,policy.data?.week_start??6)[1]}</bdi></small></label><label>{w("amount")}<input name="amount" type="number" min="0" step="0.01" required dir="ltr"/></label></div>
      <label>{w("note")}<textarea name="note" maxLength={500}/></label><div><button className="primary" disabled={busy||!online}>{w("save")}</button></div>
    </form></section>}
    {list.error?<Retry code={list.error} onRetry={list.reload}/>:!list.data?<Skeleton/>:!list.data.length?<Empty/>:list.data.map(row=><article className="card" key={row.id}>
      <div className="section-title"><h2><bdi>{row.period?.slice(0,10)+" — "+row.period_end?.slice(0,10)}</bdi></h2><strong><bdi>{Number(row.amount).toLocaleString("en-US",{minimumFractionDigits:2,maximumFractionDigits:2})} {row.currency}</bdi></strong></div>
      {admin&&<p>{row.name}</p>}{row.note&&<p className="muted">{row.note}</p>}
    </article>)}</>;
  return admin?<AdminPage title={w("salary")}>{content}</AdminPage>:<Pane id="/salary"><Heading title={w("salary")}/>{content}</Pane>;
}
