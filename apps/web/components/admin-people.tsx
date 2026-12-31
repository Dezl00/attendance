"use client";
import { SearchSelect } from "./search-select";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { Eye, Plus, UserRound, Pencil, Trash2 } from "lucide-react";
import { api,useData,usePrefetch,localDateTime,type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
import { useSession,useViewState } from "./session";
import { ActionForm,AdminPage,AuditList,Choices,Field,Grid,Pager,QueryState,types,useDebounced,useLabels,formatStamp } from "./admin-ui";
import { Modal } from "./requests-ui";
import "./admin-people.css";

const adminScopes:[string,string,string][]=[
  ["dashboard","لوحة المعلومات","Dashboard"],["people","الموظفون والعقود","Employees and contracts"],
  ["reviews","مراجعة الطلبات","Request reviews"],["salaries","الرواتب","Salaries"],
  ["projects","المشاريع","Projects"],["vehicles","السيارات","Vehicles"],
  ["reports","التقارير","Reports"],["planning","التخطيط","Planning"],
  ["policy","السياسات والاستثناءات","Policies and exceptions"],["notifications","إرسال الإشعارات","Sending notifications"],
  ["audit","سجل التدقيق","Audit log"]];
function PersonEditor({person,onSaved,onCancel,administrator=false}:{person?:Row;onSaved:(row:Row)=>void;onCancel:()=>void;administrator?:boolean}) {
  const t=useLabels(),ar=useWorkspace().locale==="ar",{user}=useSession();
  const isOwner=user.role==="owner";
  const [values,setValues]=useState<Row>(person?{...person}:
    {name:"",phone:"",employee_type:"worker",role:administrator?"admin":"employee",active:true,mobile_attendance:false,admin_permissions:adminScopes.map(([scope])=>scope)});
  const [password,setPassword]=useState("");
  const set=(key:string,value:unknown)=>setValues(old=>({...old,[key]:value}));
  return <section className="admin-card"><h2>{t(person?"edit_employee":administrator?"add_admin":"add_employee")}</h2><ActionForm
    onSave={async()=>{const payload:Row={name:values.name,employee_type:values.employee_type,...Object.fromEntries(hrFields.map(key=>[key,values[key]??""]))};if(values.role==="employee")payload.mobile_attendance=values.mobile_attendance===true;if(!person||(values.phone && values.phone!==person.phone))payload.phone=values.phone;if(!person?.role||person.role!=="owner")Object.assign(payload,{role:values.role,active:values.active});if(password)payload.password=password;
      if(isOwner&&values.role==="admin")payload.admin_permissions=Array.isArray(values.admin_permissions)?values.admin_permissions:adminScopes.map(([scope])=>scope);
      onSaved(await api("employees"+(person?"/"+person.id:""),person?"PATCH":"POST",payload));}}
    after={<button type="button" onClick={onCancel}>{t("cancel")}</button>}>
    <fieldset className="person-section"><legend>{ar?"البيانات الأساسية والعمل":"Basic information and work"}</legend><div className="admin-fields">
      <Field label={t("name")}><input autoFocus required maxLength={160} value={values.name??""} onChange={e=>set("name",e.target.value)}/></Field>
      <Field label={t("phone")}><input type="tel" inputMode="tel" placeholder="05XXXXXXXX / +9665XXXXXXXX" dir="ltr" required={!person||!!person.account_ready} maxLength={34} disabled={!!person&&person.role!=="employee"} value={values.phone??""} onChange={e=>set("phone",e.target.value)}/>{person&&!person.account_ready&&<small>{t("phone_required_to_create_account")}</small>}</Field>
      <Field label={t("employee_type")}><Choices value={values.employee_type} values={types} onChange={v=>set("employee_type",v)}/></Field>
      {["department","job_title","email","personal_email"].map(key=><Field key={key} label={t(key)}><input type={key.includes("email")?"email":"text"} dir="auto" maxLength={500} value={values[key]??""} onChange={e=>set(key,e.target.value)}/></Field>)}
    </div></fieldset>
    {[
      {title:ar?"الهوية والإقامة":"Identity and residence",fields:["nationality","national_id","residence_expiry","residency_status","passport_number","passport_expiry"]},
      {title:ar?"البيانات الشخصية والعنوان":"Personal information and address",fields:["gender","birth_date","marital_status","bank_account","address_street","address_city","address_country","address_state","address_postal_code"]},
      {title:ar?"العقد والتأمين":"Contract and insurance",fields:["contract_reference","contract_type","contract_start","contract_end","insurance_document_no","insurance_expiry"]}
    ].map(({title,fields})=><fieldset className="person-section" key={fields[0]}><legend>{title}</legend><div className="admin-fields">
      {fields.map(key=><Field key={key} label={t(key)}><input type={dateFields.has(key)&&(!values[key]||/^\d{4}-\d{2}-\d{2}$/.test(String(values[key])))?"date":"text"} dir="auto" maxLength={500} value={values[key]??""} onChange={e=>set(key,e.target.value)}/></Field>)}
    </div></fieldset>)}
    <fieldset className="person-section"><legend>{ar?"الحساب والوصول":"Account and access"}</legend><div className="admin-fields">
      {values.role==="employee"&&<div><label className="admin-checkbox"><input type="checkbox" checked={values.mobile_attendance===true} onChange={e=>set("mobile_attendance",e.target.checked)}/>{t("mobile_attendance")}</label><small>{t("mobile_attendance_hint")}</small></div>}
      {person?.role!=="owner"&&<><Field label={t("role")}><Choices value={values.role} values={["employee","admin"]} disabled={!!person&&!person.account_ready} onChange={v=>set("role",v)}/></Field>
        <label className="admin-checkbox"><input type="checkbox" checked={values.active} disabled={!!person&&!person.account_ready} onChange={e=>set("active",e.target.checked)}/>{t("active")}</label></>}
      {isOwner&&values.role==="admin"&&person?.role!=="owner"&&<div><small>{ar?"صلاحيات الأدمن — ما لم يُفعَّل لا يستطيع تنفيذه":"Admin permissions — anything off is blocked for them"}</small>
        {adminScopes.map(([scope,arLabel,enLabel])=>{const granted=(Array.isArray(values.admin_permissions)?values.admin_permissions:adminScopes.map(([x])=>x)).includes(scope);
          return <label key={scope} className="admin-checkbox"><input type="checkbox" checked={granted} onChange={e=>{const current=Array.isArray(values.admin_permissions)?values.admin_permissions:adminScopes.map(([x])=>x);set("admin_permissions",e.target.checked?[...current,scope]:current.filter((x:string)=>x!==scope));}}/>{ar?arLabel:enLabel}</label>;})}</div>}
      {(person||administrator)&&<Field label={t(person?"reset_password":"password")}><input type="password" autoComplete="new-password" value={password} minLength={10} maxLength={128} required={!person&&administrator} onChange={e=>setPassword(e.target.value)}/><small>{t(person?"no_change":"password_min")}</small></Field>}
    </div></fieldset>
  </ActionForm></section>;
}
type Tab="all"|"active"|"inactive"|"nologin";
type PeoplePage={rows:Row[];counts:Record<Tab,number>;more:boolean};
function PersonSummary({id,onClose,onEdit,tracking}:{id:string;onClose:()=>void;onEdit?:()=>void;tracking?:{on:boolean;toggle:()=>void}}){
  const t=useLabels(),{locale}=useWorkspace(),ar=locale==="ar",query=useData<Row>("employees/"+id),person=query.data;
  const show=(key:string)=>key==="mobile_attendance"||key==="active"?t(person![key]?"yes":"no"):key==="role"||key==="employee_type"?t(person![key]==="admin"?"admin_role":person![key]):<bdi>{String(person![key])}</bdi>;
  return <Modal label={person?.name??t("details")} onClose={onClose}>
    <QueryState query={query}>{person&&<>
      <dl>{profileFields.filter(key=>key!=="name"&&person[key]!=null&&person[key]!=="").map(key=><div key={key}><dt>{t(key)}</dt><dd>{show(key)}</dd></div>)}
        <div><dt>{t("last_login")}</dt><dd>{formatStamp(person.last_login,locale)}</dd></div></dl>
      <div className="request-dialog-actions">
        <Link className="home-button primary" href={"/admin/employees/"+id}>{ar?"فتح الملف الكامل":"Open full profile"}</Link>
        {onEdit&&<button type="button" className="home-button" onClick={onEdit}>{t("edit")}</button>}
        {tracking&&<button type="button" className="home-button" onClick={tracking.toggle}>{tracking.on?(ar?"إيقاف تسجيل الحضور":"Stop attendance tracking"):(ar?"تفعيل تسجيل الحضور":"Start attendance tracking")}</button>}
      </div>
    </>}</QueryState>
  </Modal>;
}
export function People({administrators=false}:{administrators?:boolean}) {
  const t=useLabels(),{locale}=useWorkspace(),ar=locale==="ar",router=useRouter(),{user}=useSession(),prefetch=usePrefetch();
  const [removing,setRemoving]=useState<Row|null>(null),[deleting,setDeleting]=useState(false);
  const scope=useSearchParams().get("scope")==="attendance"&&!administrators;
  const view=administrators?"admins.":scope?"activeEmployees.":"employees.";
  const [search,setSearch]=useViewState(view+"search",""),[type,setType]=useViewState(view+"type","");
  const [active,setActive]=useViewState(view+"active",scope?"true":""),[onlyTracked,track]=useViewState(view+"tracked",scope);
  const [withoutLogin,setWithoutLogin]=useViewState(view+"withoutLogin",false),[page,setPage]=useViewState(view+"page",1);
  const [adding,setAdding]=useState(false),[viewing,setViewing]=useState<string>();
  const term=useDebounced(search);
  const tabs:Tab[]=administrators?["all","active","inactive"]:["all","active","inactive","nologin"];
  const current:Tab=withoutLogin?"nologin":active==="true"?"active":active==="false"?"inactive":"all";
  const names:Record<Tab,string>={all:t("all"),active:t("active"),inactive:t("inactive"),nologin:t("without_login")};
  const path=(tab:Tab,at:number)=>"employees?"+new URLSearchParams({q:term,type,active:tab==="active"?"true":tab==="inactive"?"false":"",without_login:tab==="nologin"?"true":"",page:String(at),role:administrators?"admin":"employee",view:"page",...(onlyTracked?{tracked:"true"}:{})});
  const query=useData<PeoplePage>(path(current,page));
  // The last answer stays on screen while the next one loads, so nothing jumps.
  const last=useRef<PeoplePage|null>(null);
  if(query.data)last.current=query.data;
  const shown=query.data??last.current;
  useEffect(()=>{if(query.data)for(const tab of tabs)if(tab!==current)prefetch(path(tab,1));},[query.data]);
  const showTab=(tab:Tab)=>{setActive(tab==="active"?"true":tab==="inactive"?"false":"");setWithoutLogin(tab==="nologin");setPage(1);};
  const [toggleError,setToggleError]=useState("");
  const [optimistic,setOptimistic]=useState<Record<string,boolean>>({}),[pendingToggles,setPendingToggles]=useState<string[]>([]);
  const mutations=useRef<Record<string,Promise<unknown>>>({});
  const [editing,setEditing]=useState<Row|undefined>();
  const detail=useData<Row>(editing?"employees/"+editing.id:null);
  async function toggle(row:Row,key:"active"|"attendance_enabled") {const field=row.id+":"+key,current=optimistic[field]??(key==="attendance_enabled"?row[key]!==false:row[key]===true),next=!current;setToggleError("");setOptimistic(old=>({...old,[field]:next}));setPendingToggles(old=>old.includes(field)?old:[...old,field]);const prior=mutations.current[field]??Promise.resolve();const request=prior.catch(()=>undefined).then(()=>api("employees/"+row.id,"PATCH",{[key]:next}));mutations.current[field]=request;try{await request;if(mutations.current[field]===request)query.reload();}catch(e){if(mutations.current[field]===request){setOptimistic(old=>({...old,[field]:current}));setToggleError((e as Error).message);}}finally{if(mutations.current[field]===request){delete mutations.current[field];setPendingToggles(old=>old.filter(x=>x!==field));}}}
  const locked=(row:Row)=>row.role==="owner"&&row.id!==user.id;
  return <AdminPage title={t(administrators?"administrators":"employees")} actions={<button className="admin-primary people-add" type="button" onClick={()=>setAdding(true)}><Plus size={17} aria-hidden="true"/>{t(administrators?"add_admin":"add_employee")}</button>}>
    <div className="requests">
    {removing&&<div className="admin-modal" role="dialog" aria-modal="true" aria-labelledby="remove-person"
      onKeyDown={e=>{if(e.key==="Escape"&&!deleting)setRemoving(null);}}>
      <section className="admin-card"><h2 id="remove-person">{t("delete_employee")} · {removing.name}</h2><p>{t("delete_employee_confirm")}</p>
        <div className="admin-actions">
          <button className="danger-button" disabled={deleting} type="button" onClick={async()=>{
            setDeleting(true);setToggleError("");
            try{await api("employees/"+removing.id,"DELETE");query.reload();}
            catch(e){setToggleError((e as Error).message);}
            finally{setDeleting(false);setRemoving(null);}
          }}>{t("delete_employee")}</button>
          <button autoFocus type="button" disabled={deleting} onClick={()=>setRemoving(null)}>{t("cancel")}</button>
        </div>
      </section>
    </div>}
    {adding&&<div className="admin-modal" role="dialog" aria-modal="true" aria-label={t(administrators?"add_admin":"add_employee")} onKeyDown={e=>{if(e.key==="Escape")setAdding(false)}}><PersonEditor administrator={administrators} onCancel={()=>setAdding(false)} onSaved={row=>router.push("/admin/employees/"+row.id)}/></div>}
    {editing&&<div className="admin-modal" role="dialog" aria-modal="true" aria-label={t("edit_employee")} onKeyDown={e=>{if(e.key==="Escape")setEditing(undefined)}}><QueryState query={detail}>{detail.data&&<PersonEditor key={editing.id} person={detail.data} onCancel={()=>setEditing(undefined)} onSaved={()=>{setEditing(undefined);query.reload()}}/>}</QueryState>{!detail.data&&<button type="button" onClick={()=>setEditing(undefined)}>{t("cancel")}</button>}</div>}
    <div className="requests-bar">
      <div className="requests-tabs" role="group" aria-label={t("status")}>{tabs.map(tab=>
        <button type="button" key={tab} aria-pressed={current===tab} onPointerEnter={()=>prefetch(path(tab,1))} onClick={()=>showTab(tab)}><span>{names[tab]}</span><b>{shown?shown.counts[tab]:""}</b></button>)}</div>
      <div className="people-filters">
        <SearchSelect value={type} onChange={e=>{setType(e.target.value);setPage(1)}}><option value="">{t("all_types")}</option>{types.map(v=><option key={v} value={v}>{t(v)}</option>)}</SearchSelect>
        {<label className="people-tracked"><input type="checkbox" checked={onlyTracked} onChange={e=>{track(e.target.checked);setPage(1)}}/>{t("attendance_tracking")}</label>}
        <input type="search" value={search} aria-label={t("employee_search")} placeholder={t("employee_search")} onChange={e=>{setSearch(e.target.value);setPage(1);}}/>
      </div>
    </div>
    {toggleError&&<p role="alert">{t(toggleError)}</p>}
    {!shown||query.error?<QueryState query={query}>{null}</QueryState>:<>
      <div className="requests-table-box" aria-busy={!query.data}><table className={"requests-table people-list"+(administrators?" is-admins":"")}>
        <thead><tr><th scope="col">{t("name")}</th><th scope="col" className="wide-only col-phone">{t("phone")}</th>{!administrators&&<th scope="col" className="wide-only col-iqama">{ar?"رقم الإقامة":"Residence no."}</th>}<th scope="col" className="wide-only col-type">{t("employee_type")}</th><th scope="col" className="wide-only extra">{t("job_title")}</th><th scope="col" className="col-switch">{ar?"الحساب":"Account"}</th>{<th scope="col" className="wide-only col-switch">{ar?"الحضور":"Attendance"}</th>}<th scope="col" className="actions-col">{ar?"الإجراءات":"Actions"}</th></tr></thead>
        <tbody>{shown.rows.length?shown.rows.map(row=>{
          const on=optimistic[row.id+":active"]??(row.active===true),tracked=optimistic[row.id+":attendance_enabled"]??(row.attendance_enabled!==false);
          return <tr key={row.id}>
            <td><div className="people-identity"><span className="people-avatar"><UserRound size={18} aria-hidden="true"/></span><span className="people-details">
              <Link prefetch={false} className="cell-line" scroll={false} dir="auto" title={row.name} href={"/admin/employees/"+row.id}>{row.name}</Link>
              <span className="cell-sub"><bdi dir="ltr">{row.phone||t("no_phone")}</bdi></span></span></div></td>
            <td className="wide-only">{row.phone?<bdi dir="ltr">{row.phone}</bdi>:<span className="people-none">{t("no_phone")}</span>}</td>{!administrators&&<td className="wide-only">{row.national_id?<bdi dir="ltr">{row.national_id}</bdi>:<span className="people-none">—</span>}</td>}
            <td className="wide-only">{t(row.employee_type)}</td>
            <td className="wide-only extra"><span className="cell-line">{row.job_title||row.department||"—"}</span></td>
            <td><button type="button" role="switch" aria-checked={on} aria-label={t("account_toggle")+" · "+row.name} className="people-toggle" aria-busy={pendingToggles.includes(row.id+":active")} disabled={!row.account_ready||row.role==="owner"||row.id===user.id} title={!row.account_ready?t("no_login_account"):undefined} onClick={()=>void toggle(row,"active")}><span/></button></td>
            {<td className="wide-only"><button type="button" role="switch" aria-checked={tracked} aria-label={t("attendance_tracking")+" · "+row.name} className="people-toggle" aria-busy={pendingToggles.includes(row.id+":attendance_enabled")} onClick={()=>void toggle(row,"attendance_enabled")}><span/></button></td>}
            <td><div className="row-actions">
              <button type="button" className="icon-action" title={t("view_details")} aria-label={t("view_details")+" · "+row.name} onClick={()=>setViewing(row.id)}><Eye size={16} aria-hidden="true"/></button>
              <button type="button" className="icon-action" title={t("edit_employee")} aria-label={t("edit_employee")+" · "+row.name} disabled={locked(row)} onClick={()=>setEditing(row)}><Pencil size={16} aria-hidden="true"/></button>
              <button type="button" className="icon-action reject" title={t("delete_employee")} aria-label={t("delete_employee")+" · "+row.name} disabled={row.role==="owner"||row.id===user.id} onClick={()=>setRemoving(row)}><Trash2 size={16} aria-hidden="true"/></button>
            </div></td>
          </tr>;}):<tr><td className="requests-empty" colSpan={administrators?7:8}>{!query.data?"":search?t("employees_no_results"):t("employees_empty")}</td></tr>}</tbody>
      </table></div>
      <Pager page={page} setPage={setPage} more={shown.more}/>
    </>}
    {viewing&&(()=>{
      const row=shown?.rows.find(r=>r.id===viewing);
      const tracked=row&&(optimistic[row.id+":attendance_enabled"]??(row.attendance_enabled!==false));
      return <PersonSummary key={viewing} id={viewing} onClose={()=>setViewing(undefined)}
        onEdit={row&&!locked(row)?()=>{setViewing(undefined);setEditing(row);}:undefined}
        tracking={row?{on:!!tracked,toggle:()=>{setViewing(undefined);void toggle(row,"attendance_enabled");}}:undefined}/>;
    })()}
    </div>
  </AdminPage>;
}
export function DeviceDetails({employee,protectedOwner=false}:{employee:string;protectedOwner?:boolean}) {
  const t=useLabels(),{locale}=useWorkspace(),query=useData<{devices:Row[];sessions:Row[];role:string;allow_multiple_devices:boolean}>("employees/"+employee+"/devices");
  const [action,setAction]=useState(""),[deviceError,setDeviceError]=useState("");
  return <section className="admin-card"><div className="admin-section-head"><h2>{t("devices")}</h2>{!protectedOwner&&<div className="admin-actions">
    <button type="button" onClick={()=>setAction("revoke")}>{t("revoke")}</button><button type="button" onClick={()=>setAction("unbind")}>{t("unbind")}</button></div>}</div>
    {action&&<ActionForm button="confirm" onSave={async()=>{await api("employees/"+employee+"/"+action,"POST");setAction("");query.reload();}} after={<button type="button" onClick={()=>setAction("")}>{t("cancel")}</button>}>
      <p>{t(action)} · {t("confirm_device")}</p></ActionForm>}
    {deviceError&&<p role="alert">{t(deviceError)}</p>}
    <QueryState query={query}><p>{t("active_sessions")} · {query.data?.sessions.filter(s=>s.active).length??0}</p>
      {!protectedOwner&&query.data?.role==="employee"&&<label className="admin-checkbox"><input type="checkbox" checked={query.data.allow_multiple_devices} onChange={event=>void api("employees/"+employee+"/devices","PATCH",{allow:event.target.checked}).then(()=>{setDeviceError("");query.reload()}).catch(e=>setDeviceError(e.message))}/><span>{locale==="ar"?"السماح بتسجيل الدخول من أجهزة متعددة":"Allow sign-in from multiple devices"}</span></label>}
      <Grid headers={["label","platform","version","linked_at","last_seen","ip","status"].map(t)} rows={(query.data?.devices??[]).map(d=>[
        d.label,d.platform,d.version||"—",formatStamp(d.linked_at,locale),formatStamp(d.last_seen,locale),<bdi key={d.id}>{d.ip||"—"}</bdi>,t(d.unbound_at?"unlinked":"linked"),
      ])}/><h3>{t("sessions")}</h3><Grid headers={["created_at","revoked_at","status"].map(t)} rows={(query.data?.sessions??[]).map(s=>[
        formatStamp(s.created_at,locale),formatStamp(s.revoked_at,locale),t(s.active?"active":"inactive"),
      ])}/>
    </QueryState></section>;
}
function AttendanceHistory({employee}:{employee:string}) {
  const t=useLabels(),{locale}=useWorkspace(),[page,setPage]=useState(1);
  const query=useData<Row[]>("attendance/history?employee="+employee+"&page="+page);
  const late=query.data?.some(row=>row.late_minutes!==null);
  return <QueryState query={query}><Grid headers={["work_day","in_at","out_at","in_project","out_project","net_minutes",...(late?["late_minutes"]:[]),"corrected","record_id"].map(t)} rows={(query.data??[]).map(r=>[
    r.work_day,formatStamp(r.in_at,locale),formatStamp(r.out_at,locale),r.in_project,r.out_project,r.net_minutes,...(late?[r.late_minutes]:[]),t(r.corrected?"yes":"no"),
    <Link key={r.id} href={"/admin/adjustments?employee="+employee+"&record="+r.id}>{t("adjustments")}</Link>,
  ])}/><Pager page={page} setPage={setPage} more={query.data?.length===80}/></QueryState>;
}
function CorrectAttendance({employee}:{employee:string}) {
  const t=useLabels(),{today}=useWorkspace(),[day,setDay]=useState(today),[inTime,setIn]=useState(""),[outTime,setOut]=useState(""),[reason,setReason]=useState("");
  return <ActionForm button="correction_submit" onSave={async()=>{await api("corrections","POST",{user_id:employee,work_day:day,requested_in:localDateTime(inTime),requested_out:localDateTime(outTime),reason});setReason("");}}>
    <div className="admin-fields"><Field label={t("work_day")}><input lang="en" dir="ltr" type="date" max={today} value={day} required onChange={e=>setDay(e.target.value)}/></Field>
      <Field label={t("requested_in")}><input type="datetime-local" required value={inTime} onChange={e=>setIn(e.target.value)}/></Field>
      <Field label={t("requested_out")}><input type="datetime-local" min={inTime} value={outTime} onChange={e=>setOut(e.target.value)}/></Field></div>
      <Field label={t("reason")}><textarea required minLength={3} maxLength={800} value={reason} onChange={e=>setReason(e.target.value)}/></Field></ActionForm>;
}
export function PersonDetail({id}:{id:string}) {
  const t=useLabels(),{locale}=useWorkspace(),{user}=useSession(),query=useData<Row>("employees/"+id),[editing,setEditing]=useState(false);
  const [tab,select]=useViewState("person."+id,"profile");
  const person=query.data,protectedOwner=person?.role==="owner"&&person.id!==user.id;
  return <AdminPage title={person?.name??t("details")} actions={<Link className="admin-link-button" href="/admin/employees">{t("employees")}</Link>}><QueryState query={query}>{person&&<>
    <div className="view-tabs" role="group" aria-label={person.name}>
      {["profile","contract_file","history","devices","audit"].map(key=><button key={key} aria-pressed={tab===key} onClick={()=>select(key)}>{t(key)}</button>)}
    </div>
    {tab==="profile"&&<section className="admin-card"><div className="admin-section-head"><h2>{t("profile")}</h2>{!protectedOwner&&<button onClick={()=>setEditing(true)}>{t("edit_detail")}</button>}</div>
      <dl className="admin-fields">{profileFields.filter(key=>person[key]!=null&&person[key]!=="").map(key=><div key={key}><dt>{t(key)}</dt><dd>{dateFields.has(key)?String(person[key]??"—"):key==="mobile_attendance"||key==="active"?t(person[key]?"yes":"no"):key==="employee_type"||key==="role"?t(person[key]==="admin"?"admin_role":person[key]):<bdi>{person[key]||"—"}</bdi>}</dd></div>)}
        <div><dt>{t("created_at")}</dt><dd>{formatStamp(person.created_at,locale)}</dd></div><div><dt>{t("last_login")}</dt><dd>{formatStamp(person.last_login,locale)}</dd></div></dl>
      <nav className="admin-links"><Link href={"/admin/reports?type=employee&employee="+id}>{t("employee_report")}</Link><Link href={"/admin/reviews?employee="+id}>{t("corrections")}</Link></nav></section>}
    {editing&&<div className="admin-modal" role="dialog" aria-modal="true" aria-label={t("edit_employee")} onKeyDown={e=>{if(e.key==="Escape")setEditing(false)}}><PersonEditor person={person} onCancel={()=>setEditing(false)} onSaved={()=>{setEditing(false);query.reload();}}/></div>}
    {tab==="contract_file"&&<ContractFile person={person} onSaved={query.reload}/>}
    {tab==="devices"&&<DeviceDetails employee={id} protectedOwner={protectedOwner}/>}
    {tab==="history"&&<section className="admin-card"><h2>{t("history")}</h2><AttendanceHistory employee={id}/><details><summary>{t("attendance_adjust")}</summary><CorrectAttendance employee={id}/></details></section>}
    {tab==="audit"&&<section className="admin-card"><h2>{t("audit")}</h2><AuditList employee={id}/></section>}
  </>}</QueryState></AdminPage>;
}

const hrFields=["email","personal_email","department","job_title","bank_account","nationality","national_id","residence_expiry","passport_number","passport_expiry","gender","birth_date","residency_status","marital_status","address_street","address_country","address_city","address_state","address_postal_code","contract_reference","contract_start","contract_end","contract_type","insurance_document_no","insurance_expiry"];
const dateFields=new Set(["residence_expiry","passport_expiry","birth_date","contract_start","contract_end","insurance_expiry"]);
const profileFields=["name","phone","email",...hrFields.filter(k=>k!=="email"),"employee_type","role","mobile_attendance","active"];

function ContractFile({person,onSaved}:{person:Row;onSaved:()=>void}){
  const t=useLabels(),[busy,setBusy]=useState(false),[error,setError]=useState("");
  async function upload(file?:File){if(!file)return;setBusy(true);setError("");try{const type=file.type||({pdf:"application/pdf",doc:"application/msword",docx:"application/vnd.openxmlformats-officedocument.wordprocessingml.document"} as Record<string,string>)[file.name.split(".").pop()?.toLowerCase()??""];if(!type)throw new Error("invalid_fields");const encoded=await new Promise<string>((resolve,reject)=>{const reader=new FileReader();reader.onload=()=>resolve(String(reader.result));reader.onerror=()=>reject(reader.error);reader.readAsDataURL(file);});await api(`employees/${person.id}/contract`,"POST",{file_name:file.name,file_type:type,file_data:encoded});onSaved();}catch(e){setError((e as Error).message);}finally{setBusy(false);}}
  async function download(){setBusy(true);setError("");try{const file=await api<{file_name:string;file_type:string;file_data:string}>(`employees/${person.id}/contract`);const bytes=Uint8Array.from(atob(file.file_data.split(",")[1]),c=>c.charCodeAt(0));const blob=new Blob([bytes],{type:file.file_type});const url=URL.createObjectURL(blob);const link=document.createElement("a");link.href=url;link.download=file.file_name;link.click();URL.revokeObjectURL(url);}catch(e){setError((e as Error).message);}finally{setBusy(false);}}
  return <section className="admin-card"><h2>{t("contract_file")}</h2>{person.contract_file_name&&<p>{person.contract_file_name}</p>}
    <div className="admin-actions">{person.contract_file_name&&<button type="button" disabled={busy} onClick={download}>{t("download")}</button>}
      <label className="admin-link-button">{busy?t("loading"):t(person.contract_file_name?"replace_contract":"upload_contract")}<input hidden type="file" accept=".pdf,.doc,.docx,application/pdf,application/msword,application/vnd.openxmlformats-officedocument.wordprocessingml.document" disabled={busy} onChange={e=>void upload(e.currentTarget.files?.[0])}/></label></div>{error&&<p role="alert">{error}</p>}</section>;
}
export function DevicesPage() {
  const t=useLabels(),ar=useWorkspace().locale==="ar",{user}=useSession(),params=useSearchParams();
  const [page,setPage]=useViewState("devices.page",Number(params.get("page")||1)),[search,setSearch]=useViewState("devices.search",""),[selected,setSelected]=useState<string[]>([]);
  const [details,setDetails]=useState<Row|null>(null),[confirm,setConfirm]=useState(""),[error,setError]=useState(""),[busy,setBusy]=useState(false);
  const term=useDebounced(search),query=useData<Row[]>("employees?"+new URLSearchParams({q:term,page:String(page),view:"devices"}));
  const rows=query.data??[],eligible=rows.filter(row=>row.role!=="owner"&&row.id!==user.id);
  const actions:Record<string,string>=ar?
    {enable:"تفعيل الحسابات",disable:"تعطيل الحسابات",alternate_device:"السماح بجهاز بديل",revoke:"إنهاء الجلسات الحالية",delete:"حذف الحسابات"}:
    {enable:"Enable accounts",disable:"Disable accounts",alternate_device:"Allow replacement device",revoke:"End active sessions",delete:"Delete accounts"};
  function changePage(value:number){setPage(value);setSelected([]);}
  async function run(action:string) {
    setBusy(true);setError("");
    try {
      const result=await api<{updated:number;skipped:number}>("employees/bulk","POST",{action,ids:selected});
      if(result.skipped)setError((ar?"عدد الحسابات المحمية التي تم تجاوزها ":"Protected accounts skipped ")+result.skipped);
    }catch(e){setError(t((e as Error).message));}
    setConfirm("");setBusy(false);setSelected([]);query.reload();
  }
  const all=eligible.length>0&&eligible.every(row=>selected.includes(row.id));
  return <AdminPage title={t("devices")}><section className="admin-card">
    <div className="admin-section-head"><h2>{ar?"الأجهزة والجلسات لكل الحسابات":"Devices and sessions across accounts"}</h2>
      <input type="search" aria-label={t("employee_search")} placeholder={t("employee_search")} value={search} onChange={event=>{setSearch(event.target.value);changePage(1);}}/></div>
    {error&&<p role="alert">{error}</p>}
    <div className="admin-actions batch-actions" data-selected={selected.length>0}>
      <button type="button" disabled={!eligible.length||busy} onClick={()=>setSelected(all?[]:eligible.map(row=>row.id))}>
        {all?(ar?"إلغاء تحديد الكل":"Clear selection"):(ar?"تحديد الحسابات الظاهرة":"Select visible accounts")}
      </button>
      {selected.length>0&&<><strong>{selected.length}</strong>{Object.entries(actions).map(([key,label])=>
        <button key={key} className={key==="delete"?"danger-button":undefined} type="button" disabled={busy} onClick={()=>["delete","revoke","alternate_device"].includes(key)?setConfirm(key):void run(key)}>{label}</button>)}</>}
    </div>
    {confirm&&<div className="admin-modal" role="dialog" aria-modal="true" aria-labelledby="device-action-confirm" onKeyDown={e=>{if(e.key==="Escape"&&!busy)setConfirm("")}}>
      <section className="admin-card"><h2 id="device-action-confirm">{actions[confirm]}</h2>
        {confirm==="alternate_device"&&<p>{ar?"سيتم إنهاء الجلسات الحالية وإلغاء ربط الأجهزة القديمة، ثم يُسمح لكل حساب بجهاز واحد بديل.":"Active sessions will end and old devices will be unlinked. Each account can then link one replacement device."}</p>}
        <p>{ar?"عدد الحسابات المحددة":"Selected accounts"} · {selected.length}</p>
        <div className="admin-actions"><button type="button" className="admin-primary" disabled={busy} onClick={()=>void run(confirm)}>{t("confirm")}</button>
          <button type="button" autoFocus disabled={busy} onClick={()=>setConfirm("")}>{t("cancel")}</button></div>
      </section></div>}
    <QueryState query={query}><Grid variant="devices" headers={["select","name","phone","status","sessions"].map(t)} rows={rows.map(row=>[
      <input key={"select-"+row.id} type="checkbox" aria-label={t("select")+" "+row.name} disabled={busy||row.role==="owner"||row.id===user.id} checked={selected.includes(row.id)} onChange={event=>setSelected(current=>event.target.checked?[...current,row.id]:current.filter(id=>id!==row.id))}/>,
      <Link prefetch={false} key={"name-"+row.id} href={"/admin/employees/"+row.id}>{row.name}</Link>,<bdi dir="ltr" key="phone">{row.phone||"—"}</bdi>,
      <label key={"active-"+row.id} className="admin-checkbox"><input type="checkbox" aria-label={t(row.active?"disable_account":"enable_account")+" "+row.name} checked={!!row.active} disabled={!row.account_ready||busy||row.role==="owner"||row.id===user.id} onChange={()=>void api("employees/"+row.id,"PATCH",{active:!row.active}).then(()=>query.reload()).catch(e=>setError(t(e.message)))}/><span className="device-status-label">{t(row.active?"active":"inactive")}</span></label>,
      <button key={"sessions-"+row.id} type="button" onClick={()=>setDetails(row)}>{t("sessions")} · {row.active_sessions??0}</button>,
    ])}/><Pager page={page} setPage={changePage} more={rows.length===80}/></QueryState>
  </section>
  {details&&<div className="admin-modal" role="dialog" aria-modal="true" aria-label={t("sessions")+" "+details.name} onKeyDown={e=>{if(e.key==="Escape")setDetails(null)}}>
    <section className="admin-card"><div className="admin-section-head"><h2>{t("sessions")} · {details.name}</h2><button type="button" autoFocus onClick={()=>setDetails(null)}>{t("close")}</button></div>
    <DeviceDetails key={details.id} employee={details.id} protectedOwner={details.role==="owner"&&details.id!==user.id}/></section></div>}</AdminPage>;
}
