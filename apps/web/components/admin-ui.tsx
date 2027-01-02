"use client";
import { LoadingShapes } from "./loading-shapes";
import { SearchSelect } from "./search-select";

import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { Bell,PanelLeftClose,PanelLeftOpen,Menu,Search,X,Sun,Moon,Globe, Settings, Activity, Car, BadgeDollarSign, CalendarDays, CalendarX2, ChartNoAxesCombined, ClipboardCheck, ClipboardPenLine, FileText, FolderKanban, LayoutDashboard, MessageSquareWarning, MonitorSmartphone, ScrollText, Settings2, ShieldCheck, Users } from "lucide-react";
import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { api, ApiError, usePrefetch, useData, type Row,isTransient} from "../lib/client";
import { translate } from "../lib/ui-text";
import { format, dateOf, latinDigits } from "../lib/schedule";
import { useWorkspace } from "./workspace";
import { useSession,useViewState } from "./session";
import { HeaderTime, Pane } from "./app-shell";
import { NotificationMenu } from "./notification-menu";
import { HeaderEmployeeSearch } from "./header-employee-search";
import { Logo, Breadcrumb } from "./common";

const extra: Record<string, [string,string]> = {
  invalid_payroll_start:["يجب أن يبدأ الراتب من أول يوم في دورة الرواتب المحددة","Choose the first day of a configured payroll cycle"],overlap:["تتداخل المدة مع سجل موجود","The dates overlap an existing entry"],payroll_closed:["الفترة مقفلة، يلزم فتحها أولًا","Reopen the locked period first"],payroll_pending:["الفترة لم تنته أو هناك طلبات معلقة","Period incomplete or pending reviews"],invalid_state:["تغيّرت حالة الفترة. حدّث الصفحة","Period changed. Refresh the page"],
  management:["أقسام الإدارة","Administration sections"], add_employee:["إضافة موظف","Add employee"], add_admin:["إضافة مسؤول","Add administrator"],
  add_project:["إضافة مشروع","Add project"], reset_password:["كلمة مرور بديلة","Replacement password"], no_change:["اتركها فارغة للاحتفاظ بكلمة المرور","Leave blank to keep the password"],
  location_map:["تحديد موقع المشروع على الخريطة","Choose the project location on the map"], project_location:["موقع المشروع","Project location"],
  yes:["نعم","Yes"],no:["لا","No"],present:["حاضر","Present"],absent:["غائب","Absent"],late:["متأخر","Late"],off:["عطلة أسبوعية","Weekly holiday"],
  mobile_attendance:["السماح بالحضور من خارج نطاق المشاريع","Mobile attendance outside project zones"],mobile_attendance_hint:["للسائقين والموظفين المتنقلين المحددين فقط. يعمل هذا الخيار في التطبيق، مع حفظ موقع البصمة والتحقق من دقته.","For selected drivers and mobile staff only. Works in the mobile app while saving and validating the check-in location."],
  scheduled:["مجدول","Scheduled"], approval_queue:["طلبات التصحيح","Correction requests"], offline_events:["حركات دون اتصال","Offline events"],
  reviewed:["تمت المراجعة","Reviewed"],created_by:["المستخدم","User"], unbound_at:["فك الارتباط","Unbound"], received_at:["وقت الاستلام","Received"],
  employee_search:["البحث بالاسم أو الجوال","Search by name or phone"], page:["صفحة","Page"], links:["روابط مرتبطة","Related actions"],
  metrics:["مؤشرات اليوم","Today's figures"],stat_active:["الموظفون النشطون","Active employees"],weekly_trend:["آخر 7 أيام","Last 7 days"],month_trend:["آخر 30 يومًا","Last 30 days"],
  leave_requests:["طلبات الإجازات","Leave requests"],leave_request:["طلب إجازة","Leave request"],complaints:["الشكاوى","Complaints"],salary:["الرواتب","Salaries"],
  all_types:["كل الفئات","All employee types"], project_summary:["الحضور حسب المشروع","Check-ins by project"],map_hint:["انقر على الخريطة لاختيار الموقع أو أدخل الإحداثيات.","Select a point on the map or enter the coordinates."],
  edit_employee:["تعديل الحساب","Edit account"], edit_project:["تعديل المشروع","Edit project"],attendance_adjust:["تصحيح سجل دوام","Correct attendance"], edit_detail:["تعديل البيانات","Edit details"],
  current_device:["ارتباط الجهاز الحالي","Current device binding"], linked:["مرتبط","Linked"], unlinked:["غير مرتبط","Unbound"],password_min:["10 أحرف على الأقل","At least 10 characters"],
  details_json:["تفاصيل الحدث","Event details"],detail:["التفاصيل","Details"],procedure:["الإجراء","Action"], employee_report:["تقرير الموظف","Employee report"],project_report:["تقرير المشروع","Project report"],
  confirm_reset:["يتطلب تغيير الجهاز تسجيل دخول جديدًا.","Changing the device requires a new sign-in."], download:["تنزيل","Download"],active_sessions:["جلسات نشطة","Active sessions"],
  narrow_range:["قلّل نطاق التواريخ أو أضف مرشّحًا","Narrow the date range or add a filter"],matrix_month:["حدد فترة لا تتجاوز 31 يومًا للمصفوفة","Choose up to 31 days for the matrix"],
  system_actor:["النظام","System"],ip_unavailable:["غير متاح","Unavailable"],map:["الخريطة","Map"],history_all:["التصحيحات السابقة","Correction history"],export_pdf:["تنزيل PDF","Download PDF"],
  export_xlsx:["تنزيل Excel","Download Excel"],field_filters:["فلاتر إضافية","Additional filters"],clear_filters:["مسح الفلاتر","Clear filters"],first_login:["إنشاء الحساب","Created"],
  for_day:["دوام اليوم","Today's attendance"],reason_decision:["سبب القرار","Reason for decision"],admin_role:["مسؤول","Administrator"],active_accounts:["الحسابات النشطة","Active accounts"],
  user_created:["إنشاء حساب","Account created"],user_updated:["تعديل حساب","Account updated"],device_enrolled:["ربط جهاز","Device enrolled"],
  device_revoke:["إنهاء جلسة","Session revoked"],device_unbind:["فك ربط جهاز","Device unbound"],policy_changed:["تغيير السياسة","Policy changed"],
  login_failed:["فشل تسجيل الدخول","Failed sign-in"],project_created:["إنشاء مشروع","Project created"],project_updated:["تعديل مشروع","Project updated"],
  correction_requested:["طلب تصحيح","Correction requested"],correction_reviewed:["مراجعة تصحيح","Correction reviewed"],exception_set:["تسجيل استثناء","Exception set"],
  adjustment_requested:["طلب تسوية","Adjustment requested"],adjustment_reviewed:["مراجعة تسوية","Adjustment reviewed"],report_export:["تصدير تقرير","Report exported"],
  password_changed:["تغيير كلمة المرور","Password changed"],event_reviewed:["مراجعة حركة","Event reviewed"],offline_evidence:["إثبات حضور دون اتصال","Offline evidence"],
  view_details:["عرض التفاصيل","View details"],current_policy:["السياسة الحالية","Current policy"],select_employee:["ابحث ثم اختر موظفًا","Find and select an employee"],
  correction_submit:["إرسال للمراجعة","Submit for review"], personnel:["سجل الموظفين","Personnel"], minute:["دقيقة","min"],date_preset:["الفترة","Period"],joined:["تاريخ الإنشاء","Created"],
  error_unknown:["تعذّر إتمام الطلب","The request could not be completed"], attendances:["سجلات الحضور","Attendance records"],not_found:["تعذّر العثور على السجل","Record not found"],
  rows:["صفوف","rows"], approvals:["الموافقات","Approvals"],reported_location:["الموقع المسجل","Recorded location"],price:["قيمة الاستقطاع","Deduction amount"],
  report_filters:["فلاتر التقرير","Report filters"],report_filter_hint:["اختر الفترة والحالة لتحديث النتائج مباشرة.","Choose a period and status to update results instantly."],
  report_period:["نوع الفترة","Period"],report_content:["محتوى التقرير","Report content"],month:["الشهر","Month"],late_only:["التأخر","Late arrival"],
  all_present:["كل الحضور","All present"],only_late:["المتأخرون فقط","Late only"],not_late:["غير المتأخرين","On time"],filter:["تصفية","Filters"],close:["إغلاق","Close"],
  personal_email:["البريد الشخصي","Personal email"],department:["القسم","Department"],job_title:["المسمى الوظيفي","Job title"],bank_account:["الحساب البنكي","Bank account"],nationality:["الجنسية","Nationality"],national_id:["رقم الهوية / الإقامة","National ID / residence permit"],residence_expiry:["انتهاء الإقامة","Residence permit expiry"],passport_number:["رقم جواز السفر","Passport number"],passport_expiry:["انتهاء الجواز","Passport expiry"],gender:["الجنس","Gender"],birth_date:["تاريخ الميلاد","Date of birth"],residency_status:["حالة الإقامة","Residency status"],marital_status:["الحالة الاجتماعية","Marital status"],address_street:["الشارع","Street"],address_country:["الدولة","Country"],address_city:["المدينة","City"],address_state:["الولاية / المنطقة","State / region"],address_postal_code:["الرمز البريدي","Postal code"],contract_reference:["مرجع العقد","Contract reference"],contract_start:["بدء العقد","Contract start"],contract_end:["انتهاء العقد","Contract end"],contract_type:["نوع العقد","Contract type"],insurance_document_no:["رقم وثيقة التأمين","Insurance document number"],insurance_expiry:["انتهاء التأمين","Insurance expiry"],contract_file:["ملف العقد","Contract file"],contract_file_name:["العقد المرفق","Attached contract"],upload_contract:["إرفاق العقد","Attach contract"],replace_contract:["استبدال العقد","Replace contract"],
  contracts:["العقود","Contracts"],contract_search:["البحث بالاسم أو الرقم أو الهوية","Search by name, number, or ID"],contract_profession:["المهنة","Profession"],all_professions:["كل المهن","All professions"],contract_status_filter:["حالة العقد","Contract status"],all_contract_statuses:["كل حالات العقود","All contract statuses"],contract_active:["ساري","Active"],contract_soon:["قارب","Expiring soon"],contract_expired:["منتهي","Expired"],contract_pending:["لم يبدأ","Not started"],contract_missing:["غير محدد","Not set"],contracts_active:["العقود السارية","Active contracts"],contracts_soon:["تقترب من الانتهاء","Expiring soon"],contracts_expired:["العقود المنتهية","Expired contracts"],contract_expiry_hint:["تنبيه مبكر قبل انتهاء العقد بـ ٦٥ يومًا","Alert 65 days before contract expiry"],days_remaining:["متبقي","remaining"],day_count:["يوم","days"],
  account_toggle:["حالة الدخول","Account access"],disable_account:["تعطيل الحساب","Disable account"],enable_account:["تفعيل الحساب","Enable account"],no_phone:["بدون رقم هاتف","No phone"],no_login_account:["لا يوجد حساب دخول حتى إضافة هاتف","No login until a phone is added"],phone_required_to_create_account:["لن يُنشأ حساب الدخول إلا بعد إضافة رقم هاتف فريد.","A login account is created after a unique phone number is added."],
  attendance_tracking:["تسجيل الحضور","Attendance tracking"],without_login:["بدون حساب دخول","No login account"],
  delete_employee:["حذف الموظف","Delete employee"],delete_employee_confirm:["هل تريد حذف هذا الموظف؟ لا يمكن التراجع عن هذا الإجراء.","Delete this employee? This action cannot be undone."],
  employees_empty:["لا يوجد موظفون لعرضهم","No employees to display"],employees_no_results:["لا توجد نتائج مطابقة","No matching employees"],
  attendance_disabled:["تسجيل الحضور متوقف لهذا الحساب","Attendance tracking is disabled for this account"],
};
export const types = ["worker","supervisor","engineer","administrative"];
export function useLabels() {
  const {locale}=useWorkspace();
  return (key:string) => extra[key]?.[locale==="ar"?0:1] ?? translate(key,locale);
}
export function formatStamp(value:unknown, locale:string) {
  if (!value) return "—";
  const date=new Date(String(value));
  if (!Number.isFinite(+date)) return String(value);
  return latinDigits(new Intl.DateTimeFormat(locale==="ar"?"ar-SA-u-ca-gregory-nu-latn":"en-GB", {
    timeZone:"Asia/Riyadh", dateStyle:"medium", timeStyle:"short", hourCycle:"h12",
  }).format(date));
}
export const adminSections = [
  ["","dashboard"],["employees","employees"],["projects","projects"],["attendance","attendance"],["reports","reports"],["reviews","reviews"],["leaves","leave_requests"],["complaints","complaints"],["salaries","salary"],
  ["devices","devices"],["administrators","administrators"],["audit","audit"],["policy","policy"],["exceptions","exceptions"],["adjustments","adjustments"],["contracts","contracts"],["vehicles","vehicles"],["notifications","notifications"],
];
const adminIcons=[LayoutDashboard,Users,FolderKanban,Activity,ChartNoAxesCombined,ClipboardCheck,CalendarDays,MessageSquareWarning,BadgeDollarSign,MonitorSmartphone,ShieldCheck,ScrollText,Settings2,CalendarX2,ClipboardPenLine,FileText,Car,Bell];
const groups=[
  {title:["إدارة العمل","Workspace"],items:[0,3,4,2,16]},
  {title:["شؤون الموظفين","People"],items:[1,15,6,8,5,14,7]},
  {title:["إدارة النظام","System"],items:[17,9,10,12,13,11]},
];
const warm:Record<string,string>={
  "":"dashboard?view=home",employees:"employees?q=&type=&active=&without_login=&page=1&role=employee&view=page",
  administrators:"employees?q=&type=&active=&without_login=&page=1&role=admin&view=page",
  contracts:"contracts?q=&profession=&status=&page=1",projects:"projects?all=1",devices:"employees?view=device-page&device=&q=&page=1",leaves:"leaves?all=1&view=page&status=review&q=&page=1",
  policy:"policy",reviews:"corrections?all=1&view=page&status=review&q=&page=1",exceptions:"exceptions?page=1",
  adjustments:"adjustments?page=1",audit:"audit?employee=&page=1",vehicles:"vehicles?state=all&page=1&archived=active&q=",
  complaints:"complaints?all=1&view=page&status=review&q=&page=1",salaries:"salaries?all=1",notifications:"notifications/sent?page=1",
};
export function AdminLayout({children}:{children:ReactNode}) {
  const t=useLabels(),path=usePathname(),{user,updateUser}=useSession(),{locale,dark,today}=useWorkspace();
  const [saving,setSaving]=useState(false),[prefError,setPrefError]=useState(false);
  const [folded,fold]=useViewState("navigation.folded",false);
  const [term,setTerm]=useState(""),[open,setOpen]=useState(false);
  const nav=useRef<HTMLElement>(null),trigger=useRef<HTMLButtonElement>(null),prefetch=usePrefetch();
  const router=useRouter();
  const hover=useRef<number|undefined>(undefined);
  const cancelWarm=()=>window.clearTimeout(hover.current);
  useEffect(()=>()=>window.clearTimeout(hover.current),[]);
  const ar=locale==="ar", searchLabel=ar?"بحث في القائمة":"Search navigation";
  async function preference(kind:"theme"|"locale"){
    if(saving)return;setSaving(true);setPrefError(false);
    const next={theme:kind==="theme"?(dark?"light" as const:"dark" as const):user.theme,locale:kind==="locale"?(ar?"en" as const:"ar" as const):user.locale};
    try{await api("preferences","PATCH",next);updateUser({...user,...next});}catch{setPrefError(true)}finally{setSaving(false)}
  }
  useEffect(()=>{setOpen(false);setTerm("");},[path]);
  useEffect(()=>{
    if(!open)return;
    const media=matchMedia("(max-width: 860px)");
    const close=()=>setOpen(false);
    media.addEventListener("change",close);
    nav.current?.querySelector("button")?.focus();
    return ()=>{media.removeEventListener("change",close);trigger.current?.focus({preventScroll:true});};
  },[open]);
  if (user.role==="employee") return <div className="content"><h1>{t("forbidden")}</h1><Link href="/">{t("back")}</Link></div>;
  const labels=adminSections.map(([slug,key])=>slug==="notifications"?(ar?"إشعارات المستخدمين":"User notifications"):t(key));
  const matches=(index:number)=>labels[index].toLowerCase().includes(term.trim().toLowerCase());
  return <section className="admin-layout" data-open={open} data-folded={folded} onKeyDown={e=>{if(e.key==="Escape")setOpen(false);}}>
    {open&&<div className="nav-scrim" onClick={()=>setOpen(false)}/>}
    <aside className="admin-sidebar" id="admin-sidebar" ref={nav} aria-label={t("management")}>
      <div className="side-brand"><Link href="/admin" onClick={()=>setOpen(false)}><Logo showName={false}/></Link>
        <button className="side-fold" aria-controls="admin-sidebar" aria-expanded={!folded}
          aria-label={folded?(ar?"توسيع القائمة":"Expand navigation"):(ar?"اختصار القائمة":"Collapse navigation")}
          onClick={()=>{setTerm("");fold(!folded)}}>{folded?<PanelLeftOpen size={20}/>:<PanelLeftClose size={20}/>}</button>
        <button className="drawer-button" onClick={()=>setOpen(false)} aria-label={t("close")}><X size={20}/></button></div>
      <label className="side-search"><Search size={16}/><input type="search" value={term} onChange={e=>setTerm(e.target.value)} aria-label={searchLabel} placeholder={searchLabel}/></label>
      <nav className="admin-navigation" aria-label={t("management")}>
        {groups.map(({title,items})=>items.some(matches)&&<section key={title[1]}>
          <h2>{title[ar?0:1]}</h2>
          {items.filter(matches).map(i=>{
            const [slug]=adminSections[i],href=slug?"/admin/"+slug:"/admin",Icon=adminIcons[i];
            const active=path===href||(slug&&path.startsWith(href+"/"))||(slug==="vehicles"&&path==="/vehicles");
            const prepare=()=>{
              cancelWarm();
              if(active)return;
              router.prefetch(href);
              prefetch(warm[slug]);
            };
            return <Link key={href} href={href} title={folded?labels[i]:undefined} aria-label={labels[i]} scroll={false} onClick={()=>{setOpen(false);setTerm("");}}
              prefetch={["attendance","reports","employees","projects"].includes(slug)} onMouseEnter={()=>{cancelWarm();hover.current=window.setTimeout(prepare,120);}}
              onMouseLeave={cancelWarm} onFocus={prepare} onTouchStart={prepare}
              aria-current={active?"page":undefined}><Icon size={18} strokeWidth={1.7}/><span>{labels[i]}</span></Link>;
          })}
        </section>)}
        {!labels.some((_,i)=>matches(i))&&<p>{ar?"لا توجد نتائج":"No results"}</p>}
      </nav>
      <Link href="/account" className="side-account" title={user.name} aria-label={ar?"إعدادات الحساب":"Account settings"} aria-current={path==="/account"?"page":undefined} onClick={()=>setOpen(false)}>
        <span>{user.name.trim().slice(0,1)}</span><div><strong>{user.name}</strong><small>{ar?"إعدادات الحساب":"Account settings"}</small></div><Settings size={17}/>
      </Link>
    </aside>
    <div className="admin-workspace" inert={open}>
      <header className="admin-top">
        <button ref={trigger} className="drawer-button" aria-label={t("management")} aria-expanded={open} aria-controls="admin-sidebar" onClick={()=>setOpen(true)}><Menu size={21}/></button>
        <Link className="compact-brand" href="/admin"><Logo showName={false}/></Link>
        <div className="admin-date"><CalendarDays size={17}/><time dateTime={today}>{format(dateOf(today),locale,{weekday:"long",day:"numeric",month:"long",year:"numeric"})}</time><HeaderTime/></div>
        <HeaderEmployeeSearch/>
        <div className="admin-tools">
          {prefError&&<small role="alert">{ar?"تعذر حفظ التفضيل":"Could not save preference"}</small>}
          <button disabled={saving} onClick={()=>preference("locale")} aria-label={ar?"English":"العربية"}><Globe size={17}/>{ar?"EN":"عربي"}</button>
          <button disabled={saving} onClick={()=>preference("theme")} aria-label={ar?"تغيير المظهر":"Switch theme"}>{dark?<Sun size={18}/>:<Moon size={18}/>}</button>
          <NotificationMenu/>
        </div>
      </header>
      <div className="admin-outlet">{children}</div>
    </div>
  </section>;
}
export function AdminPage({title,children,actions,id}:{title:string;children:ReactNode;actions?:ReactNode;id?:string}) {
  const path=usePathname();
  return <Pane id={id??path}><div className="admin-page"><header className="admin-heading"><Breadcrumb title={title}/>{actions}</header>{children}</div></Pane>;
}
export function Busy(){return <LoadingShapes/>;}
export function Notice({message,retry}:{message:string;retry?:()=>void}) {
  const t=useLabels();
  return <div className="admin-notice" role="alert">{t(message)} {retry&&<button type="button" onClick={retry}>{t("retry")}</button>}</div>;
}
export function QueryState({query,children}:{query:{data?:unknown;error:string;reload:()=>void};children:ReactNode}) {
  const keep=query.data!==undefined&&isTransient(query.error);
  if(query.error&&!keep)return <Notice message={query.error} retry={query.reload}/>;
  return query.data===undefined?<Busy/>:<>{keep&&<Notice message={query.error} retry={query.reload}/>}{children}</>;
}
export function Field({label,children}:{label:string;children:ReactNode}) {
  return <label className="admin-field"><span>{label}</span>{children}</label>;
}
export function Choices({values,value,onChange,all=false,disabled=false}:{values:string[];value:string;onChange:(val:string)=>void;all?:boolean;disabled?:boolean}) {
  const t=useLabels();
  return <SearchSelect value={value} onChange={e=>onChange(e.target.value)} disabled={disabled}>{all&&<option value="">{t("all")}</option>}{values.map(item=><option key={item} value={item}>{t(item==="admin"?"admin_role":item)}</option>)}</SearchSelect>;
}
export function useDebounced(value:string) {
  const [query,setQuery]=useState(value);
  useEffect(()=>{const id=setTimeout(()=>setQuery(value),220);return()=>clearTimeout(id);},[value]);
  return query;
}
export function EmployeePicker({value,onChange,required=false}:{value:string;onChange:(id:string)=>void;required?:boolean}) {
  const t=useLabels(),[search,setSearch]=useState(""),q=useDebounced(search);
  const users=useData<Row[]>("employees?view=options&q="+encodeURIComponent(q));
  const selected=useData<Row>(value && !users.data?.some(u=>u.id===value)?"employees/"+value:null);
  return <div className="employee-picker"><Field label={t("user_id")}>
    <SearchSelect value={value} onChange={e=>onChange(e.target.value)} onSearch={setSearch} loading={search!==q||(!users.data&&!users.error)} required={required}>
      <option value="">{t(required?"select":"all")}</option>
      {value&&!users.data?.some(u=>u.id===value)&&<option value={value}>{selected.data?.name??"…"}</option>}
      {(users.data??[]).map(u=><option key={u.id} value={u.id}>{u.name}</option>)}
    </SearchSelect></Field>
    {users.error&&<Notice message={users.error} retry={users.reload}/>}</div>;
}
export function ActionForm({children,onSave,button="save",disabled,after}:{children:ReactNode;onSave:()=>Promise<void>;button?:string;disabled?:boolean;after?:ReactNode}) {
  const t=useLabels(),[busy,setBusy]=useState(false),[fault,setFault]=useState(""),[fields,setFields]=useState<string[]>([]),[ok,setOk]=useState(false);
  async function submit(e:FormEvent) {
    e.preventDefault();if(busy)return;setBusy(true);setFault("");setFields([]);setOk(false);
    try{await onSave();setOk(true);}catch(err){setFault(err instanceof Error?err.message:"error");if(err instanceof ApiError)setFields(err.fields);}finally{setBusy(false);}
  }
  return <form className="admin-form" onSubmit={submit} onChange={()=>{setOk(false);setFault("");setFields([]);}}>{children}
    <div className="admin-actions"><button className="admin-primary" type="submit" disabled={busy||disabled}>{t(button)}</button>{after}
    {ok&&<span role="status">{t("saved")}</span>}</div>{fault&&<><Notice message={fault}/>{fields.length>0&&<p className="admin-field-errors">{fields.map(field=>t(field.split(".").at(-1)??field)).join("، ")}</p>}</>}</form>;
}
export function Pager({page,setPage,more}:{page:number;setPage:(n:number)=>void;more:boolean}) {
  const t=useLabels();if(page===1&&!more)return null;
  return <div className="admin-pager"><button type="button" disabled={page<=1} onClick={()=>setPage(page-1)}>{t("previous")}</button>
    <span>{t("page")} {page}</span><button type="button" disabled={!more} onClick={()=>setPage(page+1)}>{t("next")}</button></div>;
}
export function Grid({headers,rows,variant}:{headers:string[];rows:ReactNode[][];variant?:"devices"|"contracts"}) {
  const t=useLabels();
  if(!rows.length)return <div className="admin-empty">{t("empty")}</div>;
  return <div className="admin-table-scroll" data-variant={variant}><table className="admin-table"><thead><tr>{headers.map((h,i)=><th scope="col" key={i}>{h}</th>)}</tr></thead><tbody>{rows.map((row,i)=><tr key={i}>{row.map((cell,j)=><td key={j} data-title={headers[j]}>{typeof cell==="string"?latinDigits(cell):typeof cell==="number"?latinDigits(String(cell)):cell??"—"}</td>)}</tr>)}</tbody></table></div>;
}
export function AuditList({employee=""}:{employee?:string}) {
  const t=useLabels(),{locale}=useWorkspace(),[page,setPage]=useState(1);
  const query=useData<Row[]>("audit?employee="+encodeURIComponent(employee)+"&page="+page);
  return <QueryState query={query}><Grid headers={["created_at","created_by","action","detail"].map(t)} rows={(query.data??[]).map(r=>[
    formatStamp(r.created_at,locale),r.name??t("system_actor"),t(r.action),
    <details key={r.id}><summary>{t("view_details")}</summary><dl className="audit-fields"><dt>{t("subject")}</dt><dd><bdi>{r.subject||"—"}</bdi></dd>
    {Object.entries(r.detail??{}).map(([key,v])=><div key={key}><dt>{t(key)}</dt><dd>{typeof v==="object"?JSON.stringify(v):String(v)}</dd></div>)}</dl></details>,
  ])}/><Pager page={page} setPage={setPage} more={query.data?.length===80}/></QueryState>;
}
export function useMutation(){const [busy,setBusy]=useState(false),[error,setError]=useState("");async function mutate(path:string,body:unknown,onDone:()=>void,method="POST"){
  if(busy)return;setBusy(true);setError("");try{await api(path,method,body);onDone();}catch(e){setError(e instanceof Error?e.message:"error");}finally{setBusy(false);}
}return {busy,error,mutate};}
