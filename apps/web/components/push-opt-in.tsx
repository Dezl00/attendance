"use client";
import { useEffect,useState } from "react";
import { enableWebPush } from "../lib/push";
import { useWorkspace } from "./workspace";
import "./push-opt-in.css";

export function PushOptIn(){
  const {locale}=useWorkspace(),[busy,setBusy]=useState(false),[enabled,setEnabled]=useState(false),[error,setError]=useState("");
  useEffect(()=>{if("Notification" in window&&Notification.permission==="granted")void activate();},[]);
  async function activate(){
    if(busy||enabled)return;setBusy(true);setError("");
    try{await enableWebPush();setEnabled(true);}
    catch(e){const code=e instanceof Error?e.message:"notification_setup_failed";setError(locale==="ar"?({notification_permission_denied:"إذن الإشعارات مرفوض",notifications_not_supported:"المتصفح لا يدعم الإشعارات",firebase_web_not_configured:"إعداد إشعارات الويب غير مكتمل"}[code]??"تعذر تفعيل الإشعارات"):code.replaceAll("_"," "));}
    finally{setBusy(false);}
  }
  return <div className="push-optin-wrap"><button type="button" className="push-optin" onClick={activate} disabled={busy||enabled} aria-label={enabled?(locale==="ar"?"الإشعارات مفعلة":"Notifications enabled"):(locale==="ar"?"تفعيل الإشعارات":"Enable notifications")} title={error||(enabled?(locale==="ar"?"الإشعارات مفعلة":"Notifications enabled"):(locale==="ar"?"تفعيل الإشعارات":"Enable notifications"))}>
    {busy&&<span className="push-spinner"/>}{enabled?(locale==="ar"?"الإشعارات مفعّلة":"Notifications enabled"):(locale==="ar"?"تفعيل إشعارات الجهاز":"Enable device notifications")}</button>{error&&<span className="push-error" role="status">{error}</span>}</div>;
}
