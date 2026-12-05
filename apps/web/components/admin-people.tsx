"use client";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { useState } from "react";
import { api,useData,localDateTime,type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
import { useSession } from "./session";
import { ActionForm,AdminPage,AuditList,Choices,EmployeePicker,Field,Grid,Pager,QueryState,types,useDebounced,useLabels,formatStamp } from "./admin-ui";

function PersonEditor({person,onSaved,onCancel,administrator=false}:{person?:Row;onSaved:(row:Row)=>void;onCancel:()=>void;administrator?:boolean}) {
  const t=useLabels();
  const [values,setValues]=useState<Row>(person?{...person}:
    {name:"",phone:"",employee_type:"worker",role:administrator?"admin":"employee",active:true,mobile_attendance:false});
  const [password,setPassword]=useState("");
  const set=(key:string,value:unknown)=>setValues(old=>({...old,[key]:value}));
  return <section className="admin-card"><h2>{t(person?"edit_employee":administrator?"add_admin":"add_employee")}</h2><ActionForm
    onSave={async()=>{const payload:Row={name:values.name,employee_type:values.employee_type,...Object.fromEntries(hrFields.map(key=>[key,values[key]??""]))};if(values.role==="employee")payload.mobile_attendance=values.mobile_attendance===true;if(!person||(values.phone && values.phone!==person.phone))payload.phone=values.phone;if(!person?.role||person.role!=="owner")Object.assign(payload,{role:values.role,active:values.active});if(password)payload.password=password;
      onSaved(await api("employees"+(person?"/"+person.id:""),person?"PATCH":"POST",payload));}}
    after={<button type="button" onClick={onCancel}>{t("cancel")}</button>}>
    <div className="admin-fields">
      <Field label={t("name")}><input required maxLength={160} value={values.name??""} onChange={e=>set("name",e.target.value)}/></Field>
      <Field label={t("phone")}><input type="tel" inputMode="tel" placeholder="05XXXXXXXX أو +9665XXXXXXXX" dir="ltr" required={!person||!!person.account_ready} maxLength={34} disabled={!!person&&person.role!=="employee"} value={values.phone??""} onChange={e=>set("phone",e.target.value)}/>{person&&!person.account_ready&&<small>{t("phone_required_to_create_account")}</small>}</Field>
      {hrFields.map(key=><Field key={key} label={t(key)}><input type={dateFields.has(key)&&(!values[key]||/^\d{4}-\d{2}-\d{2}$/.test(String(values[key])))?"date":key.includes("email")?"email":"text"} dir="ltr" maxLength={500} value={values[key]??""} onChange={e=>set(key,e.target.value)}/></Field>)}
      <Field label={t("employee_type")}><Choices value={values.employee_type} values={types} onChange={v=>set("employee_type",v)}/></Field>
      {values.role==="employee"&&<div><label className="admin-checkbox"><input type="checkbox" checked={values.mobile_attendance===true} onChange={e=>set("mobile_attendance",e.target.checked)}/>{t("mobile_attendance")}</label><small>{t("mobile_attendance_hint")}</small></div>}
      {person?.role!=="owner"&&<><Field label={t("role")}><Choices value={values.role} values={["employee","admin"]} disabled={!!person&&!person.account_ready} onChange={v=>set("role",v)}/></Field>
        <label className="admin-checkbox"><input type="checkbox" checked={values.active} disabled={!!person&&!person.account_ready} onChange={e=>set("active",e.target.checked)}/>{t("active")}</label></>}
      {(person||administrator)&&<Field label={t(person?"reset_password":"password")}><input type="password" autoComplete="new-password" value={password} minLength={10} maxLength={128} required={!person&&administrator} onChange={e=>setPassword(e.target.value)}/><small>{t(person?"no_change":"password_min")}</small></Field>}
    </div>
  </ActionForm></section>;
}
export function People({administrators=false}:{administrators?:boolean}) {
  const t=useLabels(),router=useRouter();
  const [search,setSearch]=useState(""),[type,setType]=useState(""),[active,setActive]=useState(""),[withoutLogin,setWithoutLogin]=useState(false),[page,setPage]=useState(1),[adding,setAdding]=useState(false);
  const term=useDebounced(search),query=useData<Row[]>("employees?"+new URLSearchParams({q:term,type,active,without_login:withoutLogin?"true":"",page:String(page),role:administrators?"admin":""}));
  const [toggleError,setToggleError]=useState("");
  const [optimistic,setOptimistic]=useState<Record<string,boolean>>({}),[pendingToggles,setPendingToggles]=useState<string[]>([]);
  async function toggle(row:Row,key:"active"|"attendance_enabled") {const field=row.id+":"+key;if(pendingToggles.includes(field))return;const current=optimistic[field]??(row[key]===true),next=!current;setToggleError("");setOptimistic(old=>({...old,[field]:next}));setPendingToggles(old=>[...old,field]);try{await api("employees/"+row.id,"PATCH",{[key]:next});query.reload();}catch(e){setOptimistic(old=>({...old,[field]:current}));setToggleError((e as Error).message);}finally{setPendingToggles(old=>old.filter(x=>x!==field));}}
  return <AdminPage title={t(administrators?"administrators":"employees")} actions={<button className="admin-primary" type="button" onClick={()=>setAdding(true)}>{t(administrators?"add_admin":"add_employee")}</button>}>
    <div className="people-screen">
    {adding&&<PersonEditor administrator={administrators} onCancel={()=>setAdding(false)} onSaved={row=>router.push("/admin/employees/"+row.id)}/>}
    <div className="admin-card admin-fields"><Field label={t("employee_search")}><input type="search" value={search} onChange={e=>{setSearch(e.target.value);setPage(1);}}/></Field>
      <Field label={t("employee_type")}><Choices all values={types} value={type} onChange={v=>{setType(v);setPage(1);}}/></Field>
      <Field label={t("status")}><select value={active} onChange={e=>{setActive(e.target.value);setPage(1);}}><option value="">{t("all")}</option><option value="true">{t("active")}</option><option value="false">{t("inactive")}</option></select></Field>
      {!administrators&&<button type="button" className="people-filter-button" aria-pressed={withoutLogin} onClick={()=>{setWithoutLogin(value=>!value);setPage(1);}}>{t("without_login")}</button>}</div>
    {toggleError&&<p role="alert">{t(toggleError)}</p>}
    <QueryState query={query}><Grid headers={["name","phone","employee_type","role",...(!administrators?["attendance_tracking","account_toggle"]:["status"])].map(t)} rows={(query.data??[]).map(row=>[
      <Link key={row.id} href={"/admin/employees/"+row.id}>{row.name}</Link>,<bdi key="phone">{row.phone||t("no_phone")}</bdi>,t(row.employee_type),t(row.role==="admin"?"admin_role":row.role),
      ...(!administrators?[<button key="attendance" type="button" role="switch" aria-checked={optimistic[row.id+":attendance_enabled"]??(row.attendance_enabled!==false)} aria-label={t("attendance_tracking")+" · "+row.name} className="people-toggle" disabled={pendingToggles.includes(row.id+":attendance_enabled")} onClick={()=>void toggle(row,"attendance_enabled")}><span/></button>,
        <button key="login" type="button" role="switch" aria-checked={optimistic[row.id+":active"]??(row.active===true)} aria-label={t("account_toggle")+" · "+row.name} className="people-toggle" disabled={!row.account_ready||pendingToggles.includes(row.id+":active")} title={!row.account_ready?t("no_login_account"):undefined} onClick={()=>void toggle(row,"active")}><span/></button>]:[t(row.active?"active":"inactive")]),
    ])}/><Pager page={page} setPage={setPage} more={query.data?.length===80}/></QueryState>
    </div>
  </AdminPage>;
}
export function DeviceDetails({employee,protectedOwner=false}:{employee:string;protectedOwner?:boolean}) {
  const t=useLabels(),{locale}=useWorkspace(),query=useData<{devices:Row[];sessions:Row[];role:string;allow_multiple_devices:boolean}>("employees/"+employee+"/devices");
  const [action,setAction]=useState("");
  return <section className="admin-card"><div className="admin-section-head"><h2>{t("devices")}</h2>{!protectedOwner&&<div className="admin-actions">
    <button type="button" onClick={()=>setAction("revoke")}>{t("revoke")}</button><button type="button" onClick={()=>setAction("unbind")}>{t("unbind")}</button></div>}</div>
    {action&&<ActionForm button="confirm" onSave={async()=>{await api("employees/"+employee+"/"+action,"POST");setAction("");query.reload();}} after={<button type="button" onClick={()=>setAction("")}>{t("cancel")}</button>}>
      <p>{t(action)} · {t("confirm_device")}</p></ActionForm>}
    <QueryState query={query}><p>{t("active_sessions")} · {query.data?.sessions.filter(s=>s.active).length??0}</p>
      {!protectedOwner&&query.data?.role==="employee"&&<label className="admin-checkbox"><input type="checkbox" checked={query.data.allow_multiple_devices} onChange={event=>void api("employees/"+employee+"/devices","PATCH",{allow:event.target.checked}).then(()=>query.reload())}/><span>السماح بتسجيل الدخول من أجهزة متعددة</span></label>}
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
  const person=query.data,protectedOwner=person?.role==="owner"&&person.id!==user.id;
  return <AdminPage title={person?.name??t("details")} actions={<Link className="admin-link-button" href="/admin/employees">{t("employees")}</Link>}><QueryState query={query}>{person&&<>
    <section className="admin-card"><div className="admin-section-head"><h2>{t("profile")}</h2>{!protectedOwner&&<button onClick={()=>setEditing(true)}>{t("edit_detail")}</button>}</div>
      <dl className="admin-fields">{profileFields.map(key=><div key={key}><dt>{t(key)}</dt><dd>{dateFields.has(key)?String(person[key]??"—"):key==="mobile_attendance"?t(person[key]?"yes":"no"):key==="employee_type"||key==="role"?t(person[key]==="admin"?"admin_role":person[key]):<bdi>{person[key]||"—"}</bdi>}</dd></div>)}
        <div><dt>{t("created_at")}</dt><dd>{formatStamp(person.created_at,locale)}</dd></div><div><dt>{t("last_login")}</dt><dd>{formatStamp(person.last_login,locale)}</dd></div></dl>
      <nav className="admin-links"><Link href={"/admin/reports?type=employee&employee="+id}>{t("employee_report")}</Link><Link href={"/admin/reviews?employee="+id}>{t("corrections")}</Link></nav></section>
    {editing&&<PersonEditor person={person} onCancel={()=>setEditing(false)} onSaved={()=>{setEditing(false);query.reload();}}/>}
    <ContractFile person={person} onSaved={query.reload}/>
    <DeviceDetails employee={id} protectedOwner={protectedOwner}/>
    <section className="admin-card"><h2>{t("history")}</h2><AttendanceHistory employee={id}/><details><summary>{t("attendance_adjust")}</summary><CorrectAttendance employee={id}/></details></section>
    <section className="admin-card"><h2>{t("audit")}</h2><AuditList employee={id}/></section>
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
  const t=useLabels(),params=useSearchParams(),[page,setPage]=useState(Number(params.get("page")||1)),[search,setSearch]=useState(""),[selected,setSelected]=useState<string[]>([]),[details,setDetails]=useState<Row|null>(null),[confirm,setConfirm]=useState(""),[error,setError]=useState(""),[busy,setBusy]=useState(false),{user}=useSession();
  const query=useData<Row[]>("employees?"+new URLSearchParams({q:search,page:String(page)}));
  const rows=query.data??[];
  async function run(action:string,targets=rows.filter(row=>selected.includes(row.id))) {
    setBusy(true);setError("");
    try { const result=await api<{updated:number;skipped:number}>("employees/bulk","POST",{action,ids:targets.map(row=>row.id)});if(result.skipped)setError("تم تجاوز "+result.skipped+" حسابات محمية"); }
    catch(e) { setError((e as Error).message); }
    setConfirm("");setBusy(false);setSelected([]);query.reload();
  }
  return <AdminPage title={t("devices")}><section className="admin-card">
    <div className="admin-section-head"><h2>الأجهزة والجلسات لكل الحسابات</h2><input type="search" placeholder="بحث بالاسم أو الهاتف" value={search} onChange={event=>{setSearch(event.target.value);setPage(1);setSelected([]);}}/></div>
    {error&&<p role="alert">{error}</p>}
    <div className="admin-actions">{(["enable","disable","alternate_device","revoke","delete"] as const).map(action=><button key={action} type="button" disabled={!selected.length||busy} onClick={()=>action==="delete"||action==="revoke"||action==="alternate_device"?setConfirm(action):void run(action)}>{({enable:"تفعيل الحسابات",disable:"تعطيل الحسابات",alternate_device:"السماح بجهاز بديل",revoke:"إنهاء الجلسات الحالية",delete:"حذف الحسابات"} as const)[action]}</button>)}</div>
    {confirm&&<div className="admin-modal" role="dialog" aria-modal="true" aria-labelledby="device-action-confirm"><section className="admin-card"><h2 id="device-action-confirm">تأكيد {confirm==="delete"?"حذف الحسابات":confirm==="alternate_device"?"السماح بجهاز بديل":"إنهاء الجلسات الحالية"}</h2><p>{confirm==="alternate_device"?"سيتم إنهاء الجلسات الحالية وإلغاء ربط الأجهزة القديمة، ثم يُسمح لكل حساب بجهاز واحد بديل.":""} سيُطبّق الإجراء على {selected.length} حسابات محددة.</p><div className="admin-actions"><button type="button" disabled={busy} onClick={()=>void run(confirm)}>{busy?"جارٍ التنفيذ":"تأكيد"}</button><button type="button" onClick={()=>setConfirm("")}>إلغاء</button></div></section></div>}
    {selected.length>0&&<button type="button" disabled={!rows.length} onClick={()=>setSelected(current=>rows.every(row=>current.includes(row.id))?current.filter(id=>!rows.some(row=>row.id===id)):[...new Set([...current,...rows.map(row=>row.id)])])}>{rows.every(row=>selected.includes(row.id))?"إلغاء تحديد الحسابات الظاهرة":"تحديد كل الحسابات الظاهرة"}</button>}
    <QueryState query={query}><Grid headers={["تحديد","الاسم","الهاتف","الحالة","الجلسات"]} rows={rows.map(row=>[
      <input key={"select-"+row.id} type="checkbox" aria-label={"تحديد "+row.name} checked={selected.includes(row.id)} onChange={event=>setSelected(current=>event.target.checked?[...current,row.id]:current.filter(id=>id!==row.id))}/>,
      <Link key={"name-"+row.id} href={"/admin/employees/"+row.id}>{row.name}</Link>,row.phone||"—",
      <label key={"active-"+row.id} className="admin-checkbox"><input type="checkbox" aria-label={row.active?"تعطيل "+row.name:"تفعيل "+row.name} checked={!!row.active} disabled={!row.account_ready||busy||row.role==="owner"} onChange={()=>void api("employees/"+row.id,"PATCH",{active:!row.active}).then(()=>query.reload()).catch(e=>setError((e as Error).message))}/></label>,
      <button key={"sessions-"+row.id} type="button" onClick={()=>setDetails(row)}>عرض {row.active_sessions??0} جلسات</button>,
    ])}/><Pager page={page} setPage={setPage} more={rows.length===80}/></QueryState>
  </section>
  {details&&<div className="admin-modal" role="dialog" aria-modal="true" aria-label={"جلسات "+details.name}><section className="admin-card"><div className="admin-section-head"><h2>جلسات {details.name}</h2><button type="button" onClick={()=>setDetails(null)}>إغلاق</button></div><DeviceDetails key={details.id} employee={details.id} protectedOwner={details.role==="owner"&&details.id!==user.id}/></section></div>}</AdminPage>;
}
