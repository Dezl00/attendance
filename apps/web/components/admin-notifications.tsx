"use client";
import { useState,type FormEvent } from "react";
import { Copy, Eye, Send } from "lucide-react";
import { SearchSelect } from "./search-select";
import { AdminPage, Busy, formatStamp, Pager } from "./admin-ui";
import { Modal } from "./requests-ui";
import { api,useData,type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
import "./admin-notifications.css";

export function NotificationComposer(){
  const {locale}=useWorkspace(),ar=locale==="ar";
  const [view,setView]=useState<"compose"|"history">("compose");
  const [title,setTitle]=useState(""),[body,setBody]=useState(""),[imageUrl,setImageUrl]=useState("");
  const [sending,setSending]=useState(false),[confirming,setConfirming]=useState(false),[notice,setNotice]=useState<{text:string;good:boolean}|null>(null);
  const [audience,setAudience]=useState<"selected"|"all">("selected"),[selected,setSelected]=useState<string[]>([]);
  const directory=useData<Row[]>("notifications/audience"),people=directory.data??[];
  const [page,setPage]=useState(1),history=useData<Row[]>("notifications/sent?page="+page);
  const [search,setSearch]=useState(""),[job,setJob]=useState(""),[nationality,setNationality]=useState(""),[absent,setAbsent]=useState(false);
  const [details,setDetails]=useState<Row|null>(null);
  const visible=people.filter(p=>(!job||p.job_title===job)&&(!nationality||p.nationality===nationality)&&(!absent||!p.attended)&&[p.name,p.employee_no,p.phone].some(v=>String(v??"").toLowerCase().includes(search.trim().toLowerCase())));
  const chosen=new Set(selected),allVisible=visible.length>0&&visible.every(p=>chosen.has(p.id));
  const tooMany=audience==="selected"&&selected.length>500;
  const missing=audience==="selected"&&!selected.length?(ar?"اختر مستلمًا واحدًا على الأقل":"Choose at least one recipient")
    :tooMany?(ar?"الحد الأقصى 500 موظف في المرة الواحدة":"Up to 500 employees at a time")
    :!title.trim()?(ar?"اكتب العنوان":"Write a title"):!body.trim()?(ar?"اكتب نص الإشعار":"Write the message"):"";
  const target=audience==="all"?(ar?"جميع الحسابات":"All accounts"):(ar?`${selected.length} موظف`:`${selected.length} employees`);
  function toggleVisible(){
    const ids=new Set(visible.map(p=>p.id));
    setSelected(current=>allVisible?current.filter(id=>!ids.has(id)):[...current,...visible.filter(p=>!chosen.has(p.id)).map(p=>p.id)]);
  }
  function submit(event:FormEvent){event.preventDefault();if(!missing&&!sending)setConfirming(true);}
  async function send(){
    setConfirming(false);setSending(true);setNotice(null);
    try{
      const result=await api<{recipients:number;failed:number;deviceCount:number;removed:number}>("notifications/send","POST",{title,body,imageUrl,...(audience==='selected'?{recipientIds:selected}:{})});
      history.reload();setPage(1);
      const say=(text:string,good=false)=>setNotice({text,good});
      if(result.failed)say(ar?`قبلت خدمة الإشعارات الإرسال إلى ${result.recipients} جهاز، وفشل ${result.failed}. إعادة إرسال الرسالة قد تكررها للأجهزة الناجحة.`:`Accepted for ${result.recipients} devices; ${result.failed} failed. Sending again may duplicate successful messages.`);
      else if(result.recipients){say(ar?`قبلت خدمة الإشعارات الإرسال إلى ${result.recipients} جهاز`:`Notification service accepted delivery to ${result.recipients} devices`,true);setTitle("");setBody("");setImageUrl("");setSelected([]);}
      else if(result.deviceCount===0)say(ar?"لم يسجل أي جهاز إشعارات لهذه الحسابات بعد. افتح التطبيق على iPhone مع اتصال بالإنترنت وسجّل الدخول. إذا استمرت المشكلة، تحقق من نشر تحديثات الخادم وترحيل قاعدة البيانات 022.":"No devices are registered for these recipients yet. Open the iPhone app while online and sign in. If this continues, verify the server update and database migration 022 are deployed.");
      else if(result.removed>0)say(ar?"عُثر على أجهزة، لكن Firebase رفض رموزها القديمة وحذفها. افتح التطبيق على الأجهزة المتأثرة مع اتصال بالإنترنت لإعادة التسجيل، ثم أعد المحاولة.":"Devices were found, but Firebase rejected and removed their stale tokens. Open the app on those devices while online to register again, then retry.");
      else say(ar?"لم يقبل Firebase الإرسال إلى أي جهاز. تحقق من تسجيل الجهاز وإعداد APNs في Firebase وملف توقيع TestFlight.":"Firebase did not accept delivery to any device. Check device registration, Firebase APNs setup, and the TestFlight signing profile.");
    }
    catch(e){setNotice({good:false,text:e instanceof Error&&e.message==="push_not_configured"?(ar?"إعداد خدمة إرسال الإشعارات غير مكتمل. راجع إعدادات Firebase على الخادم.":"Notification sending is not configured. Check server Firebase settings."):(ar?"تعذر إرسال الإشعار. تحقق من إعداد خدمة الإشعارات.":"Could not send the notification. Check notification service setup.")});}
    finally{setSending(false);}
  }
  function reuse(n:Row){setTitle(n.title);setBody(n.body);setImageUrl(n.image_url??"");setNotice(null);setDetails(null);setView("compose");}
  const audienceName=(n:Row)=>n.audience==="all"?(ar?"الجميع":"Everyone"):n.audience==="selected"?(ar?"محددون":"Selected"):"—";
  const delivered=(n:Row)=>n.accepted_people==null?"—":<bdi dir="ltr">{n.accepted_people} / {n.recipient_count}</bdi>;
  const filters=[[job,setJob,ar?"كل المهن":"All professions","job_title"],[nationality,setNationality,ar?"كل الجنسيات":"All nationalities","nationality"]] as const;

  return <AdminPage title={ar?"إشعارات المستخدمين":"User notifications"}><div className="requests">
    <div className="requests-tabs" role="group" aria-label={ar?"الإشعارات":"Notifications"}>
      <button type="button" aria-pressed={view==="compose"} onClick={()=>setView("compose")}><span>{ar?"إشعار جديد":"New notification"}</span></button>
      <button type="button" aria-pressed={view==="history"} onClick={()=>setView("history")}><span>{ar?"سجل الإشعارات":"History"}</span></button>
    </div>
    {view==="compose"?<form className="notify" onSubmit={submit}>
      <section className="notify-card">
        <h2><i>1</i>{ar?"المستلمون":"Recipients"}</h2>
        <div className="notify-segment" role="group" aria-label={ar?"المستلمون":"Recipients"}>
          <button type="button" aria-pressed={audience==="selected"} onClick={()=>setAudience("selected")}>{ar?"موظفون محددون":"Selected employees"}</button>
          <button type="button" aria-pressed={audience==="all"} onClick={()=>setAudience("all")}>{ar?"جميع الحسابات":"All accounts"}</button>
        </div>
        {audience==="all"?<p className="notify-hint">{ar?"إعلان عام يصل إلى كل الحسابات النشطة.":"A public announcement to every active account."}</p>:<>
          <input type="search" aria-label={ar?"بحث الموظفين":"Search employees"} placeholder={ar?"اسم الموظف أو رقمه":"Employee name or number"} value={search} onChange={e=>setSearch(e.target.value)}/>
          <div className="notify-filters">
            {filters.map(([value,set,all,key])=><SearchSelect key={key} aria-label={all} value={value} onChange={e=>set(e.target.value)}><option value="">{all}</option>{Array.from(new Set(people.map(p=>p[key]).filter(Boolean))).sort().map(v=><option key={v}>{v}</option>)}</SearchSelect>)}
            <button type="button" className="notify-chip" aria-pressed={absent} onClick={()=>setAbsent(v=>!v)}>{ar?"لم يسجل حضور اليوم":"No check-in today"}</button>
          </div>
          <div className="notify-count">
            <button type="button" disabled={!visible.length} onClick={toggleVisible}>{allVisible?(ar?"إلغاء تحديد النتائج":"Unselect results"):(ar?"تحديد كل النتائج":"Select all results")} ({visible.length})</button>
            <span>{ar?"المحدد":"Selected"} <b>{selected.length}</b>{selected.length>0&&<button type="button" className="notify-link" onClick={()=>setSelected([])}>{ar?"مسح":"Clear"}</button>}</span>
          </div>
          <div className="notify-people">
            {!directory.data&&!directory.error?<Busy/>:directory.error?<p role="alert">{ar?"تعذر تحميل الموظفين":"Could not load employees"} <button type="button" onClick={directory.reload}>{ar?"إعادة المحاولة":"Retry"}</button></p>
              :!visible.length?<p className="notify-hint">{ar?"لا توجد نتائج":"No matches"}</p>
              :visible.map(p=><label key={p.id}><input type="checkbox" checked={chosen.has(p.id)} onChange={e=>setSelected(ids=>e.target.checked?[...ids,p.id]:ids.filter(id=>id!==p.id))}/><span>{p.name}</span><small>{p.job_title}</small></label>)}
          </div>
        </>}
      </section>
      <section className="notify-card">
        <h2><i>2</i>{ar?"الرسالة":"Message"}</h2>
        <label className="notify-field"><span>{ar?"العنوان":"Title"}<small><bdi dir="ltr">{title.length}/120</bdi></small></span><input required maxLength={120} value={title} onChange={e=>setTitle(e.target.value)}/></label>
        <label className="notify-field"><span>{ar?"نص الإشعار":"Message"}<small><bdi dir="ltr">{body.length}/1000</bdi></small></span><textarea required maxLength={1000} rows={5} value={body} onChange={e=>setBody(e.target.value)}/></label>
        <label className="notify-field"><span>{ar?"رابط الصورة (اختياري)":"Image URL (optional)"}</span><input type="url" value={imageUrl} onChange={e=>setImageUrl(e.target.value)} placeholder="https://" dir="ltr"/></label>
        <h3>{ar?"المعاينة":"Preview"}</h3>
        <div className="notify-preview">
          <strong dir="auto">{title||(ar?"عنوان الإشعار":"Notification title")}</strong>
          <p dir="auto">{body||(ar?"نص الإشعار يظهر هنا":"Your message appears here")}</p>
          {imageUrl&&<img src={imageUrl} alt={ar?"معاينة الصورة":"Image preview"}/>}
        </div>
      </section>
      <div className="notify-send">
        {notice&&<p role="status" data-good={notice.good}>{notice.text}</p>}
        <span>{missing||(ar?"سيُرسل إلى: ":"Sending to: ")+target}</span>
        <button className="home-button primary" disabled={sending||!!missing}><Send size={16} aria-hidden="true"/>{sending?(ar?"جارٍ الإرسال…":"Sending…"):(ar?"إرسال الإشعار":"Send notification")}</button>
      </div>
    </form>:<>
      {history.error?<p role="alert">{ar?"تعذر تحميل السجل":"Could not load history"} <button type="button" onClick={history.reload}>{ar?"إعادة المحاولة":"Retry"}</button></p>:!history.data?<Busy/>:<>
        <div className="requests-table-box"><table className="requests-table notify-table">
          <colgroup><col/><col className="wide-only col-body"/><col className="wide-only col-small"/><col className="col-small"/><col className="wide-only col-date"/><col className="actions-col"/></colgroup>
          <thead><tr><th scope="col">{ar?"العنوان":"Title"}</th><th scope="col" className="wide-only">{ar?"النص":"Message"}</th><th scope="col" className="wide-only">{ar?"الفئة":"Audience"}</th>
            <th scope="col">{ar?"وصل إلى":"Reached"}</th><th scope="col" className="wide-only">{ar?"التاريخ":"Sent"}</th><th scope="col">{ar?"الإجراءات":"Actions"}</th></tr></thead>
          <tbody>{history.data.length?history.data.map(n=><tr key={n.id}>
            <td><span className="cell-line">{n.title}</span><span className="cell-sub">{formatStamp(n.created_at,locale)}</span></td>
            <td className="wide-only"><span className="cell-line">{n.body}</span></td>
            <td className="wide-only">{audienceName(n)}</td>
            <td>{delivered(n)}</td>
            <td className="wide-only">{formatStamp(n.created_at,locale)}</td>
            <td><div className="row-actions">
              <button type="button" className="icon-action" title={ar?"عرض التفاصيل":"View details"} aria-label={(ar?"عرض التفاصيل · ":"View details · ")+n.title} onClick={()=>setDetails(n)}><Eye size={16}/></button>
              <button type="button" className="icon-action" title={ar?"استخدام مرة أخرى":"Use again"} aria-label={(ar?"استخدام مرة أخرى · ":"Use again · ")+n.title} onClick={()=>reuse(n)}><Copy size={16}/></button>
            </div></td>
          </tr>):<tr><td className="requests-empty" colSpan={6}>{ar?"لم تُرسل إشعارات بعد":"No notifications sent yet"}</td></tr>}</tbody>
        </table></div>
        <Pager page={page} setPage={setPage} more={history.data.length===80}/>
      </>}
    </>}
    {confirming&&<Modal label={ar?"تأكيد الإرسال":"Confirm sending"} onClose={()=>setConfirming(false)}>
      <p>{(ar?"سيُرسل «":"“")+title.trim()+(ar?"» إلى ":"” will be sent to ")+target+"."}</p>
      <div className="request-dialog-actions"><button type="button" className="home-button primary" onClick={()=>void send()}>{ar?"إرسال":"Send"}</button>
        <button type="button" className="home-button" autoFocus onClick={()=>setConfirming(false)}>{ar?"رجوع":"Back"}</button></div>
    </Modal>}
    {details&&<Modal key={details.id} label={details.title} onClose={()=>setDetails(null)}>
      <dl>{([
        [ar?"النص":"Message",details.body],
        ...(details.image_url?[[ar?"الصورة":"Image",<a key="image" href={details.image_url} target="_blank" rel="noopener noreferrer">{ar?"عرض":"View"}</a>]]:[]),
        [ar?"الفئة":"Audience",audienceName(details)],
        [ar?"المستهدفون":"Targeted",details.recipient_count],
        [ar?"قُبل الإرسال لهم":"Accepted for",details.accepted_people??"—"],
        [ar?"لم يُقبل لهم":"Not accepted for",details.accepted_people==null?"—":details.recipient_count-details.accepted_people],
        [ar?"أُرسل":"Sent",formatStamp(details.created_at,locale)],
      ] as [string,React.ReactNode][]).map(([name,value])=><div key={name}><dt>{name}</dt><dd>{value}</dd></div>)}</dl>
      <div className="request-dialog-actions"><button type="button" className="home-button primary" onClick={()=>reuse(details)}>{ar?"استخدام مرة أخرى":"Use again"}</button></div>
    </Modal>}
  </div></AdminPage>;
}
