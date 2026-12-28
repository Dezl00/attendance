"use client";
import { SearchSelect } from "./search-select";

import { useEffect,useState,type FormEvent } from "react";
import { AdminLayout } from "./admin-ui";
import Link from "next/link";
import { CalendarDays,CalendarRange,CloudUpload,FilePenLine,LayoutDashboard,LogOut,MessageCircle,Settings2,UserCircle,Wallet } from "lucide-react";
import { useSearchParams } from "next/navigation";
import { api,useData,localDateTime,type Row } from "../lib/client";
import { useSession,type Profile } from "./session";
import { useWorkspace } from "./workspace";
import { Pane } from "./app-shell";
import { Empty,Heading,MenuLink,Notice,Retry,Skeleton,stamp } from "./common";
import { format,dateOf } from "../lib/schedule";

export function More(){
  const {tr}=useWorkspace(),{user}=useSession();
  return <Pane id="/more"><Heading title={tr("more")}/><section className="card menu-list">
    {[["/account","account",UserCircle],["/corrections","corrections",FilePenLine],...(user.role==="employee"?[["/sync","sync",CloudUpload],["/leave","leave_request",CalendarDays],["/complaints","complaints",MessageCircle],["/salary","salary",Wallet]]:[["/admin/leaves","leave_requests",CalendarDays],["/admin/complaints","complaints",MessageCircle],["/admin/salaries","salary",Wallet],["/sync","sync",CloudUpload]]),["/calendar","calendar",CalendarDays],["/week","week",CalendarRange],
      ...(user.role!=="employee"?[["/admin","dashboard",LayoutDashboard]]:[])].map(([href,key,Icon])=><MenuLink key={String(href)} href={String(href)} icon={<Icon size={19}/>}>{tr(String(key))}</MenuLink>)}
  </section></Pane>;
}
export function Account(){
  const {user}=useSession();
  return user.role==="employee"||user.change_required?<AccountContent/>:<AdminLayout><AccountContent/></AdminLayout>;
}

function RamadanSettings(){
  const {locale}=useWorkspace();
  const [flags,setFlags]=useState<{ramadan_icon:boolean,ramadan_splash:boolean}|null>(null);
  const [busy,setBusy]=useState(false),[error,setError]=useState("");
  useEffect(()=>{let active=true;
    api("app/version").then(d=>{if(active)setFlags({ramadan_icon:d.ramadan_icon===true,ramadan_splash:d.ramadan_splash===true});}).catch(()=>{});
    return()=>{active=false;};},[]);
  async function set(key:"ramadan_icon"|"ramadan_splash",value:boolean){
    setBusy(true);setError("");
    try{const d=await api("app/ramadan-settings","PATCH",{[key]:value});
      setFlags({ramadan_icon:d.ramadan_icon===true,ramadan_splash:d.ramadan_splash===true});}
    catch(e){setError((e as Error).message);}finally{setBusy(false);}
  }
  const ar=locale==="ar";
  return <section className="card"><h2>{ar?"رمضان":"Ramadan"}</h2><Notice code={error}/>
    {([["ramadan_icon",ar?"عرض أيقونة رمضان":"Show Ramadan icon"],
       ["ramadan_splash",ar?"عرض شاشة رمضان":"Show Ramadan screen"]] as const).map(([key,label])=>
      <label key={key} className="switch-row"><span>{label}</span>
        <input type="checkbox" role="switch" disabled={!flags||busy}
          checked={flags?.[key]??false}
          onChange={e=>set(key,e.target.checked)}/></label>)}
  </section>;
}

function AccountContent(){
  const requested=useSearchParams().get("section")??"settings";
  const {user,updateUser,online}=useSession(),{tr,locale}=useWorkspace();
  const section=user.change_required?"security":(["settings","appearance","security","sessions"].includes(requested)?requested:"settings");
  const devices=useData<Row>(section==="sessions"?"me/devices":null);
  // Sensitive own fields load only on the profile section.
  const details=useData<Row>(section==="settings"&&!user.change_required?"me/details":null);
  const profile={...user,...(details.data??{})};
  const [busy,setBusy]=useState(false),[error,setError]=useState(""),[notice,setNotice]=useState("");
  async function preferences(e:FormEvent<HTMLFormElement>){
    e.preventDefault();setBusy(true);setError("");setNotice("");
    try{const data=Object.fromEntries(new FormData(e.currentTarget));await api("preferences","PATCH",data);updateUser({...user,...data} as Profile);setNotice("saved");}
    catch(e){setError((e as Error).message);}finally{setBusy(false);}
  }
  async function password(e:FormEvent<HTMLFormElement>){
    e.preventDefault();setBusy(true);setError("");setNotice("");const form=e.currentTarget;
    try{await api("me/password","POST",Object.fromEntries(new FormData(form)));updateUser({...user,change_required:false});form.reset();setNotice("saved");}
    catch(e){setError((e as Error).message);}finally{setBusy(false);}
  }
  async function logout(){
    setBusy(true);setError("");
    try{const s=window.attendanceStore,queue=await s.queue(user.id);
      if(queue.some(q=>q.state==="waiting")){setError("queued_logout");return;}
      const pushToken=localStorage.getItem("beyond-push-token");
      if(pushToken){try{await api("push/token","DELETE",{token:pushToken});}catch{/* Sign-out must still work if push cleanup is unavailable. */}localStorage.removeItem("beyond-push-token");}
      await api("auth/logout","POST");await s.clear(user.id);location.replace("/login");
    }catch(e){setError((e as Error).message);}finally{setBusy(false);}
  }
  return <Pane id={"/account/"+section}><Heading home={user.role==="employee"?"/":"/admin"} title={tr("account")} action={!user.change_required&&<Link className="quiet-link" href="/notifications">{locale==="ar"?"كل الإشعارات":"All notifications"}</Link>}/>
    {!user.change_required&&<nav className="account-tabs">
      {[["settings","الملف الشخصي","Profile"],["appearance","المظهر واللغة","Appearance and language"],["security","الحماية","Security"],["sessions","الجلسات","Sessions"]].map(([key,arabic,english])=>
        <Link key={key} scroll={false} aria-current={section===key?"page":undefined} href={"/account?section="+key}>{locale==="ar"?arabic:english}</Link>)}
    </nav>}<Notice code={error}/><Notice code={notice} good/>
    {user.change_required&&<Notice code="change_password"/>}
    <section hidden={section!=="settings"} className="card account-profile"><span className="profile-mark" aria-hidden="true">{user.name.trim().slice(0,1)}</span><div className="section-title"><h2>{user.name}</h2><span className="badge">{tr(user.employee_type)}</span></div>
      <dl>{profileFields.filter(key=>profile[key]).map(key=><div key={key}><dt>{tr(key)}</dt><dd><bdi>{profile[key]||"—"}</bdi></dd></div>)}</dl></section>
    <section hidden={section!=="settings"} className="card menu-list" aria-label={tr("more")}>
      <MenuLink href={user.role==="employee"?"/leave":"/admin/leaves"} icon={<CalendarDays size={19}/>}>{tr("leave_request")}</MenuLink>
      <MenuLink href={user.role==="employee"?"/complaints":"/admin/complaints"} icon={<MessageCircle size={19}/>}>{tr("complaints")}</MenuLink>
      <MenuLink href={user.role==="employee"?"/salary":"/admin/salaries"} icon={<Wallet size={19}/>}>{tr("salary")}</MenuLink>
    </section>
    {!user.change_required&&<section hidden={section!=="appearance"} className="card"><h2>{tr("preferences")}</h2><form className="form" onSubmit={preferences}>
      <div className="form-grid"><label>{tr("language")}<SearchSelect key={user.locale} name="locale" defaultValue={user.locale}><option value="ar">العربية</option><option value="en">English</option></SearchSelect></label>
      <label>{tr("theme")}<SearchSelect key={user.theme} name="theme" defaultValue={user.theme}>{["system","light","dark"].map(k=><option key={k} value={k}>{tr(k)}</option>)}</SearchSelect></label></div>
      <div><button className="primary" disabled={busy||!online}>{tr("save")}</button></div></form></section>}
    {user.role==="owner"&&section==="appearance"&&<RamadanSettings/>}
    <section hidden={section!=="security"} className="card"><h2>{tr("update_password")}</h2><form className="form" onSubmit={password}><div className="form-grid">
      <label>{tr("old")}<input name="old" type="password" autoComplete="current-password" required maxLength={128}/></label>
      <label>{tr("new_password")}<input name="password" type="password" autoComplete="new-password" required minLength={10} maxLength={128}/></label></div>
      <div><button className="primary" disabled={busy||!online}>{tr("save")}</button></div></form></section>
    {!user.change_required&&<section hidden={section!=="sessions"} className="card"><h2>{tr("devices")}</h2>
      {devices.error?<Retry code={devices.error} onRetry={devices.reload}/>:!devices.data?<Skeleton variant="profile"/>:
      <>{devices.data.devices.map((d:Row)=><details key={d.id} open={!d.unbound_at}><summary>{d.label}</summary><dl>{["platform","version","linked_at","last_seen","ip"].map(k=><div key={k}><dt>{tr(k)}</dt><dd>{k.endsWith("_at")||k==="last_seen"?stamp(d[k],locale,true):d[k]||"—"}</dd></div>)}</dl></details>)}
        <h3>{tr("sessions")}</h3>{devices.data.sessions.map((s:Row)=><div className="week-row" key={s.id}><div><strong>{stamp(s.created_at,locale,true)}</strong>{s.expires_at&&<small>{tr("expires_at")} {stamp(s.expires_at,locale,true)}</small>}</div><span className={"badge "+(s.active?"positive":"")}>{tr(s.active?"active":"closed")}</span></div>)}</>}
      </section>}
    <button disabled={busy||!online} onClick={logout}><LogOut size={17}/>{tr("logout")}</button>
  </Pane>;
}

const profileFields=["phone","email","personal_email","department","job_title","bank_account","nationality","national_id","residence_expiry","passport_number","passport_expiry","gender","birth_date","residency_status","marital_status","address_street","address_country","address_city","address_state","address_postal_code","contract_reference","contract_start","contract_end","contract_type","insurance_document_no","insurance_expiry"] as const;
export function Corrections(){
  const {tr,today,locale}=useWorkspace(),search=useSearchParams(),{online}=useSession(),result=useData<Row[]>("corrections");
  const [error,setError]=useState(""),[notice,setNotice]=useState(""),[busy,setBusy]=useState(false);
  async function submit(e:FormEvent<HTMLFormElement>){
    e.preventDefault();setBusy(true);setError("");setNotice("");
    const form=e.currentTarget,f=Object.fromEntries(new FormData(form)) as Record<string,string>;
    try{
      if(!f.requested_in&&!f.requested_out){
        setError("correction_time_required");
        form.querySelector<HTMLInputElement>("[name=requested_in]")?.focus();
        return;
      }
      await api("corrections","POST",{work_day:f.work_day,requested_in:localDateTime(f.requested_in),requested_out:localDateTime(f.requested_out),reason:f.reason});
      setNotice("saved");form.reset();result.reload();
    }catch(e){setError((e as Error).message);}finally{setBusy(false);}
  }
  return <Pane id="/corrections"><Heading title={tr("corrections")}/><section className="card"><form className="form" onSubmit={submit}>
    <div className="form-grid"><label>{tr("work_day")}<input lang="en" dir="ltr" name="work_day" type="date" required defaultValue={search.get("day")??today} max={today}/></label>
      <label>{tr("requested_in")}<input name="requested_in" type="datetime-local"/></label><label>{tr("requested_out")}<input name="requested_out" type="datetime-local"/></label></div>
      <label>{tr("reason")}<textarea name="reason" required maxLength={800}/></label><small>{locale==="ar"?"تُدخل الأوقات بتوقيت الرياض.":"Enter times in Riyadh time."}</small>
      <Notice code={error}/><Notice code={notice} good/><div><button className="primary" disabled={busy||!online}>{tr(busy?"loading":"send")}</button></div></form></section>
    {result.error?<Retry code={result.error} onRetry={result.reload}/>:!result.data?<Skeleton/>:!result.data.length?<Empty/>:result.data.map(r=><article className="card" key={r.id}>
      <div className="section-title"><h2>{format(dateOf(r.work_day),locale,{day:"numeric",month:"long",year:"numeric"})}</h2><span className={"badge "+(r.status==="approved"?"positive":r.status==="rejected"?"negative":"warn")}>{tr(r.status)}</span></div>
      <p>{r.reason}</p><dl><div><dt>{tr("requested_in")}</dt><dd>{stamp(r.requested_in,locale,true)}</dd></div><div><dt>{tr("requested_out")}</dt><dd>{stamp(r.requested_out,locale,true)}</dd></div></dl>
      {r.response&&<p>{tr("response")} · {r.response}</p>}</article>)}</Pane>;
}
export function SyncQueue(){
  const {user,online,syncVersion,refresh}=useSession(),{tr,locale}=useWorkspace();
  const [queue,setQueue]=useState<Row[]>(),[busy,setBusy]=useState(false),[error,setError]=useState("");
  const remote=useData<Row[]>("events");
  useEffect(()=>{let active=true;if(window.attendanceStore)void window.attendanceStore.queue(user.id).then(q=>{if(active)setQueue(q);}).catch(()=>setError("error"));
    return()=>{active=false;};},[user.id,syncVersion]);
  async function sync(){
    setBusy(true);setError("");
    try{const me=await api("me");if(me.id!==user.id)throw Error("login_required");await window.attendanceStore.flush(user.id);remote.reload();}
    catch(e){setError((e as Error).message);}finally{setBusy(false);refresh();}
  }
  const records=new Map<string,Row>();for(const r of remote.data??[])records.set(r.id,r);for(const q of queue??[])if(!records.has(q.id))records.set(q.id,{...q,status:q.state});
  return <Pane id="/sync"><Heading title={tr("sync")} action={<button onClick={sync} disabled={busy||!online}><CloudUpload size={17}/>{tr(busy?"syncing":"sync_now")}</button>}/>
    <Notice code={error}/>{!queue?<Skeleton/>:records.size===0?<Empty/>:[...records.values()].map(r=><article className="card" key={r.id}>
      <div className="section-title"><h2>{tr(r.kind)}</h2><span className={"badge "+(r.status==="approved"?"positive":r.status==="rejected"?"negative":"warn")}>{tr(r.status)}</span></div>
      <p>{stamp(r.client_at,locale,true)}</p>{r.project&&<p className="muted">{r.project}</p>}{r.reason&&<Notice code={r.reason}/>}
      {r.review_note&&<p>{r.review_note}</p>}</article>)}</Pane>;
}
