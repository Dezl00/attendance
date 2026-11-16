"use client";
import { useState,type FormEvent } from "react";
import { api } from "../lib/client";
import { useWorkspace } from "./workspace";
import "./admin-notifications.css";

export function NotificationComposer(){
  const {locale}=useWorkspace(),ar=locale==="ar";
  const [title,setTitle]=useState(""),[body,setBody]=useState(""),[imageUrl,setImageUrl]=useState(""),[sending,setSending]=useState(false),[notice,setNotice]=useState("");
  async function submit(event:FormEvent){
    event.preventDefault();if(sending)return;setSending(true);setNotice("");
    try{
      const result=await api<{recipients:number;failed:number}>("notifications/send","POST",{title,body,imageUrl});
      if(result.failed){setNotice(ar?`قبلت خدمة الإشعارات الإرسال إلى ${result.recipients} جهاز، وفشل ${result.failed}. إعادة إرسال الرسالة قد تكررها للأجهزة الناجحة.`:`Accepted for ${result.recipients} devices; ${result.failed} failed. Sending again may duplicate successful messages.`);}
      else if(result.recipients){setNotice(ar?`قبلت خدمة الإشعارات الإرسال إلى ${result.recipients} جهاز`:`Notification service accepted delivery to ${result.recipients} devices`);setTitle("");setBody("");setImageUrl("");}
      else setNotice(ar?"لا توجد أجهزة مسجلة وصالحة للإرسال. افتح التطبيق وفعّل الإشعارات ثم أعد المحاولة.":"No valid registered devices. Open the app and enable notifications, then retry.");
    }
    catch(e){setNotice(e instanceof Error&&e.message==="push_not_configured"?(ar?"إعداد خدمة إرسال الإشعارات غير مكتمل. راجع إعدادات Firebase على الخادم.":"Notification sending is not configured. Check server Firebase settings."):(ar?"تعذر إرسال الإشعار. تحقق من إعداد خدمة الإشعارات.":"Could not send the notification. Check notification service setup."));}
    finally{setSending(false);}
  }
  return <section className="admin-card notification-composer"><div><h2>{ar?"إشعار للمستخدمين":"User notification"}</h2><p>{ar?"إرسال تنبيه فوري إلى الأجهزة المفعّلة.":"Send an instant alert to opted-in devices."}</p></div>
    <form className="notification-form" onSubmit={submit}>
      <label className="admin-field"><span>{ar?"العنوان":"Title"}</span><input required maxLength={120} value={title} onChange={e=>setTitle(e.target.value)}/></label>
      <label className="admin-field"><span>{ar?"الوصف":"Description"}</span><textarea required maxLength={1000} rows={3} value={body} onChange={e=>setBody(e.target.value)}/></label>
      <label className="admin-field"><span>{ar?"رابط الصورة (اختياري)":"Image URL (optional)"}</span><input type="url" value={imageUrl} onChange={e=>setImageUrl(e.target.value)} placeholder="https://" dir="ltr"/></label>
      {imageUrl&&<img className="notification-image-preview" src={imageUrl} alt={ar?"معاينة الصورة":"Notification image preview"}/>}
      <div className="admin-actions"><button className="admin-primary" disabled={sending||!title.trim()||!body.trim()}>{sending?(ar?"جارٍ الإرسال…":"Sending…"):(ar?"إرسال الإشعار":"Send notification")}</button>{notice&&<span role="status">{notice}</span>}</div>
    </form>
  </section>;
}
