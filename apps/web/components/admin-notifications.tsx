"use client";
import { SearchSelect } from "./search-select";
import { useEffect,useState,type FormEvent } from "react";
import { Busy, AdminPage } from "./admin-ui";
import { api,useData,type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
import "./admin-notifications.css";

export function NotificationComposer(){
  const {locale}=useWorkspace(),ar=locale==="ar";
  const [title,setTitle]=useState(""),[body,setBody]=useState(""),[imageUrl,setImageUrl]=useState(""),[sending,setSending]=useState(false),[notice,setNotice]=useState("");
  const [audience,setAudience]=useState('selected'),[selected,setSelected]=useState<string[]>([]);
  const directory=useData<Row[]>("notifications/audience"),people=directory.data??[];
  const [page,setPage]=useState(1),history=useData<Row[]>("notifications/sent?page="+page);
  const [search,setSearch]=useState(""),[job,setJob]=useState(""),[nationality,setNationality]=useState(""),[absent,setAbsent]=useState(false);
  const visible=people.filter(p=>(!job||p.job_title===job)&&(!nationality||p.nationality===nationality)&&(!absent||!p.attended)&&[p.name,p.employee_no,p.phone].some(v=>String(v??"").toLowerCase().includes(search.trim().toLowerCase())));
  async function submit(event:FormEvent){
    event.preventDefault();if(sending)return;setSending(true);setNotice("");
    try{
      const result=await api<{recipients:number;failed:number;deviceCount:number;removed:number}>("notifications/send","POST",{title,body,imageUrl,...(audience==='selected'?{recipientIds:selected}:{})});
      history.reload();
      if(result.failed){setNotice(ar?`قبلت خدمة الإشعارات الإرسال إلى ${result.recipients} جهاز، وفشل ${result.failed}. إعادة إرسال الرسالة قد تكررها للأجهزة الناجحة.`:`Accepted for ${result.recipients} devices; ${result.failed} failed. Sending again may duplicate successful messages.`);}
      else if(result.recipients){setNotice(ar?`قبلت خدمة الإشعارات الإرسال إلى ${result.recipients} جهاز`:`Notification service accepted delivery to ${result.recipients} devices`);setTitle("");setBody("");setImageUrl("");}
      else if(result.deviceCount===0)setNotice(ar?"لم يسجل أي جهاز إشعارات لهذه الحسابات بعد. افتح التطبيق على iPhone مع اتصال بالإنترنت وسجّل الدخول. إذا استمرت المشكلة، تحقق من نشر تحديثات الخادم وترحيل قاعدة البيانات 022.":"No devices are registered for these recipients yet. Open the iPhone app while online and sign in. If this continues, verify the server update and database migration 022 are deployed.");
      else if(result.removed>0)setNotice(ar?"عُثر على أجهزة، لكن Firebase رفض رموزها القديمة وحذفها. افتح التطبيق على الأجهزة المتأثرة مع اتصال بالإنترنت لإعادة التسجيل، ثم أعد المحاولة.":"Devices were found, but Firebase rejected and removed their stale tokens. Open the app on those devices while online to register again, then retry.");
      else setNotice(ar?"لم يقبل Firebase الإرسال إلى أي جهاز. تحقق من تسجيل الجهاز وإعداد APNs في Firebase وملف توقيع TestFlight.":"Firebase did not accept delivery to any device. Check device registration, Firebase APNs setup, and the TestFlight signing profile.");
    }
    catch(e){setNotice(e instanceof Error&&e.message==="push_not_configured"?(ar?"إعداد خدمة إرسال الإشعارات غير مكتمل. راجع إعدادات Firebase على الخادم.":"Notification sending is not configured. Check server Firebase settings."):(ar?"تعذر إرسال الإشعار. تحقق من إعداد خدمة الإشعارات.":"Could not send the notification. Check notification service setup."));}
    finally{setSending(false);}
  }
  return <AdminPage title={ar?"إشعارات المستخدمين":"User notifications"}><div className="campaign-layout"><section className="admin-card notification-composer"><div><h2>{ar?"إشعار للمستخدمين":"User notification"}</h2><p>{ar?"إرسال تنبيه فوري إلى الأجهزة المفعّلة.":"Send an instant alert to opted-in devices."}</p></div>
    <form className="notification-form" onSubmit={submit}>
      <label className="admin-field"><span>{ar?'المستلمون':'Recipients'}</span><SearchSelect value={audience} onChange={e=>setAudience(e.target.value)}><option value="selected">{ar?'موظفون محددون':'Selected employees'}</option><option value="all">{ar?'جميع الحسابات — إعلان عام':'All accounts — public announcement'}</option></SearchSelect></label>
      {audience==='selected'&&<fieldset className="audience"><legend>{ar?'اختر الموظفين':'Choose employees'}</legend><div className="audience-filters"><input aria-label={ar?"بحث الموظفين":"Search employees"} placeholder={ar?"اسم الموظف أو رقمه":"Employee name or number"} value={search} onChange={e=>setSearch(e.target.value)}/>
      {([[job,setJob,"المهنة","Profession","job_title"],[nationality,setNationality,"الجنسية","Nationality","nationality"]] as const).map(([value,set,arabic,english,key])=><label key={key}>{ar?arabic:english}<SearchSelect value={value} onChange={e=>set(e.target.value)}><option value="">{ar?"الكل":"All"}</option>{Array.from(new Set(people.map(p=>p[key]).filter(Boolean))).sort().map(v=><option key={v}>{v}</option>)}</SearchSelect></label>)}
      </div><div className="admin-actions"><label><input type="checkbox" checked={absent} onChange={e=>setAbsent(e.target.checked)}/>{ar?"لم يسجل حضور اليوم":"No check-in today"}</label>
      <button type="button" onClick={()=>setSelected(visible.map(p=>p.id))}>{ar?"تحديد نتائج الفلترة":"Select matching employees"} ({visible.length})</button><small>{ar?" المحددون ":" Selected "}{selected.length}</small></div><div className="audience-results">
      {!directory.data&&!directory.error?<Busy/>:directory.error?<p role="alert">{ar?'تعذر تحميل الموظفين، أعد فتح الصفحة':'Could not load employees. Reopen this page.'}</p>:visible.map(person=><label key={person.id} style={{display:'flex',gap:8,padding:6}}><input type="checkbox" checked={selected.includes(person.id)} onChange={e=>setSelected(ids=>e.target.checked?[...ids,person.id]:ids.filter(id=>id!==person.id))}/>{person.name}</label>)}</div></fieldset>}

      <label className="admin-field"><span>{ar?"العنوان":"Title"}</span><input required maxLength={120} value={title} onChange={e=>setTitle(e.target.value)}/></label>
      <label className="admin-field"><span>{ar?"الوصف":"Description"}</span><textarea required maxLength={1000} rows={3} value={body} onChange={e=>setBody(e.target.value)}/></label>
      <label className="admin-field"><span>{ar?"رابط الصورة (اختياري)":"Image URL (optional)"}</span><input type="url" value={imageUrl} onChange={e=>setImageUrl(e.target.value)} placeholder="https://" dir="ltr"/></label>
      {imageUrl&&<img className="notification-image-preview" src={imageUrl} alt={ar?"معاينة الصورة":"Notification image preview"}/>}
      <div className="admin-actions"><button className="admin-primary" disabled={sending||!title.trim()||!body.trim()||(audience==='selected'&&!selected.length)}>{sending?(ar?"جارٍ الإرسال…":"Sending…"):(ar?"إرسال الإشعار":"Send notification")}</button>{notice&&<span role="status">{notice}</span>}</div>
    </form>
  </section><aside className="admin-card"><h2>{ar?"سجل الإشعارات":"Notification history"}</h2>{history.error&&<button onClick={history.reload}>{ar?"إعادة المحاولة":"Retry"}</button>}{!history.data&&!history.error&&<Busy/>}{history.data?.map(n=><article key={n.id}><time>{new Date(n.created_at).toLocaleString(ar?"ar":"en",{timeZone:"Asia/Riyadh"})}</time><h3>{n.title}</h3><p>{n.body}</p><small>{ar?"المستهدفون":"Targeted"} {n.recipient_count} · {ar?"قُبل الإرسال لهم":"Accepted for"} {n.accepted_people??"—"} · {ar?"لم يُقبل لهم":"Not accepted for"} {n.accepted_people==null?"—":n.recipient_count-n.accepted_people}</small></article>)}<button disabled={page===1} onClick={()=>setPage(page-1)}>{ar?"السابق":"Previous"}</button><button disabled={history.data?.length!==80} onClick={()=>setPage(page+1)}>{ar?"التالي":"Next"}</button></aside></div></AdminPage>;
}
