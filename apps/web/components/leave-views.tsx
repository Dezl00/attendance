"use client";
import { SearchSelect } from "./search-select";
import { PushOptIn } from "./push-opt-in";
import { Breadcrumb } from "./common";
import { useState,type FormEvent,type ReactNode } from "react";
import Link from "next/link";
import { ArrowRight,BriefcaseBusiness,CalendarDays,UserRound } from "lucide-react";
import { api,useData,type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
import { useSession } from "./session";
import { AdminLayout,QueryState } from "./admin-ui";
import { Pane } from "./app-shell";
import "./leave-views.css";

type Filter="all"|"review"|"approved"|"rejected";
const filters:Filter[]=["all","review","approved","rejected"];
function label(status:string,ar:boolean){const names:Record<string,[string,string]>={review:["قيد المراجعة","Pending"],approved:["مقبول","Approved"],rejected:["مرفوض","Rejected"]};return names[status]?.[ar?0:1]??status;}
function Tabs({value,change,ar}:{value:Filter;change:(value:Filter)=>void;ar:boolean}){return <div className="leave-tabs" role="group" aria-label={ar?"تصفية طلبات الإجازات":"Filter leave requests"}>{filters.map(f=><button type="button" key={f} className={value===f?"is-active":""} aria-pressed={value===f} onClick={()=>change(f)}>{f==="all"?(ar?"الكل":"All"):label(f,ar)}</button>)}</div>}
function Card({row,name,ar,children}:{row:Row;name:string;ar:boolean;children?:ReactNode}){return <article className="leave-request-card">
  <div className="leave-request-head"><div className="leave-person"><span className="leave-icon"><UserRound size={20} aria-hidden="true"/></span><strong>{name}</strong></div><span className={`leave-status leave-status-${row.status}`}>{label(row.status,ar)}</span></div>
  <div className="leave-request-details"><div className="leave-detail"><span className="leave-icon"><BriefcaseBusiness size={19} aria-hidden="true"/></span><div><span className="leave-label">{ar?"نوع الإجازة":"Leave type"}</span><strong>{row.kind==="sick"?(ar?"إجازة مرضية":"Sick leave"):(ar?"إجازة عادية":"Ordinary leave")}</strong></div></div><div className="leave-detail"><span className="leave-icon"><CalendarDays size={19} aria-hidden="true"/></span><div><span className="leave-label">{ar?"الفترة":"Date range"}</span><strong className="leave-date-range"><bdi dir="ltr">{row.start_day}</bdi><span>{ar?"إلى":"to"}</span><bdi dir="ltr">{row.end_day}</bdi></strong></div></div></div>
  {row.attachment_name&&<div className="leave-card-actions"><a href={`/api/v1/leaves/${row.id}/file`} target="_blank" rel="noopener">{ar?"عرض المرفق":"View attachment"}</a><a href={`/api/v1/leaves/${row.id}/file?download=1`}>{ar?"تحميل":"Download"}</a></div>}{row.reason&&<p className="leave-note">{row.reason}</p>}{row.response&&<p className="leave-response"><span>{ar?"الرد":"Response"}:</span> {row.response}</p>}{children&&<div className="leave-card-actions">{children}</div>}
</article>}
function Empty({ar}:{ar:boolean}){return <p className="leave-empty">{ar?"لا توجد طلبات في هذه الحالة":"No requests with this status"}</p>}
export function LeaveRequest(){
 const {locale}=useWorkspace(),{user}=useSession(),ar=locale==="ar",query=useData<Row[]>("leaves"),rules=useData<Row>("leave-rules").data;
 const [choice,setKind]=useState("ordinary"),[file,setFile]=useState<File|null>(null),[message,setMessage]=useState(""),[busy,setBusy]=useState(false),[filter,setFilter]=useState<Filter>("all");
 const kind=rules&&!rules[choice+"_enabled"]?(choice==="ordinary"?"sick":"ordinary"):choice;
 async function submit(e:FormEvent<HTMLFormElement>){e.preventDefault();setBusy(true);setMessage("");const form=new FormData(e.currentTarget);try{let attachment_data:string|undefined;if(file)attachment_data=await new Promise<string>((resolve,reject)=>{const reader=new FileReader();reader.onload=()=>resolve(String(reader.result));reader.onerror=reject;reader.readAsDataURL(file)});await api("leaves","POST",{kind,start_day:form.get("start_day"),end_day:form.get("end_day"),reason:form.get("reason"),...(file?{attachment_name:file.name,attachment_type:file.type,attachment_data}:{})});e.currentTarget.reset();setFile(null);query.reload();setMessage(ar?"تم إرسال طلب الإجازة للمسؤول":"Leave request sent to your administrator");}catch{setMessage(ar?"تعذر إرسال الطلب":"Could not send request");}finally{setBusy(false)}}
 const visible=(query.data??[]).filter(x=>filter==="all"||x.status===filter);
 return <Pane id="/leave"><div className="leave-page"><header className="page-heading leave-heading"><Breadcrumb title={ar?"طلبات الإجازات":"Leave requests"}/><Link className="leave-back" href="/more" aria-label={ar?"العودة":"Back"}><ArrowRight size={20} aria-hidden="true"/></Link></header>
 {rules&&(rules.ordinary_enabled||rules.sick_enabled)&&<details className="leave-compose"><summary>{ar?"طلب إجازة جديد":"New leave request"}</summary><form className="leave-form" onSubmit={submit}><label>{ar?"نوع الإجازة":"Leave type"}<SearchSelect value={kind} onChange={e=>setKind(e.target.value)}>{rules.ordinary_enabled&&<option value="ordinary">{ar?"إجازة عادية":"Ordinary leave"}</option>}{rules.sick_enabled&&<option value="sick">{ar?"إجازة مرضية":"Sick leave"}</option>}</SearchSelect></label><div className="leave-dates"><label>{ar?"من":"From"}<input name="start_day" type="date" required/></label><label>{ar?"إلى":"To"}<input name="end_day" type="date" required/></label></div>{kind==="sick"&&<label>{ar?"إثبات الإجازة (PDF أو صورة)":"Medical proof (PDF or image)"}<input type="file" accept="application/pdf,image/jpeg,image/png" required={rules.sick_proof} onChange={e=>setFile(e.target.files?.[0]??null)}/></label>}<label>{ar?"التفاصيل":"Details"}<textarea name="reason" maxLength={800} required rows={3}/></label><button className="primary" disabled={busy}>{busy?(ar?"جارٍ الإرسال…":"Sending…"):(ar?"إرسال الطلب":"Submit request")}</button>{message&&<p role="status">{message}</p>}</form></details>}
 <Tabs value={filter} change={setFilter} ar={ar}/><QueryState query={query}><div className="leave-list">{visible.map(x=><Card key={x.id} row={x} name={user.name} ar={ar}/>)}{visible.length===0&&<Empty ar={ar}/>}</div></QueryState></div></Pane>
}
export function NotificationList(){const {user}=useSession();return user.role==="employee"?<Inbox/>:<AdminLayout><Inbox/></AdminLayout>}
function Inbox(){const {user}=useSession();const {locale}=useWorkspace(),query=useData<Row[]>("notifications");return <Pane id="/notifications"><header className="page-heading"><Breadcrumb home={user.role==="employee"?"/":"/admin"} title={locale==="ar"?"كل الإشعارات":"All notifications"}/><PushOptIn/></header><section className="card"><QueryState query={query}>{query.data?.length===0?(locale==="ar"?"لا توجد إشعارات":"No notifications"):query.data?.map(n=><article className="notification-full-row" key={n.id}><strong>{n.destination==="vehicles"?<Link href="/vehicles">{n.title}</Link>:n.title}</strong><p>{n.body}</p><time>{new Date(n.created_at).toLocaleString(locale==="ar"?"ar-SA":"en-GB")}</time></article>)}</QueryState></section></Pane>}
