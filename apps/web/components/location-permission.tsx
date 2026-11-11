"use client";

import { MapPin, Settings2, ShieldCheck } from "lucide-react";
import { useEffect, useState } from "react";
import { useWorkspace } from "./workspace";
import { useSession } from "./session";

type State = "ready" | "requesting" | "denied" | "unavailable" | "insecure";

function locate() {
  return new Promise<void>((resolve,reject) => {
    if (!navigator.geolocation) return reject(new Error("gps_unavailable"));
    navigator.geolocation.getCurrentPosition(
      () => resolve(),
      error => reject(new Error(error.code===1 ? "gps_denied" : "gps_unavailable")),
      {enableHighAccuracy:true,maximumAge:0,timeout:20000},
    );
  });
}

export function LocationPermissionGate() {
  const {tr}=useWorkspace(),{user}=useSession();
  const [open,setOpen]=useState(!user.change_required),[state,setState]=useState<State>("ready");
  async function request() {
    if (!window.isSecureContext) { setState("insecure");return; }
    setState("requesting");
    try { await locate();setOpen(false); }
    catch(error) { setState(error instanceof Error && error.message==="gps_denied" ? "denied" : "unavailable"); }
  }
  useEffect(()=>{
    if (user.change_required) { setOpen(false);return; }
    setState("ready");setOpen(true);
  // Opening is automatic after sign-in; the native browser prompt is initiated by the user's button press.
  },[user.id,user.change_required]);
  if (!open) return null;
  const denied=state==="denied";
  return <div className="location-gate" role="dialog" aria-modal="true" aria-labelledby="location-title">
    <section className="location-dialog">
      <span className="location-symbol">{denied?<Settings2 size={27}/>:<MapPin size={27}/>}</span>
      <h2 id="location-title">{tr("location_permission_title")}</h2>
      <p>{tr(denied?"location_permission_denied":state==="insecure"?"location_https_required":state==="unavailable"?"gps_unavailable":"location_permission_body")}</p>
      {state==="requesting"?<div className="location-wait" role="status"><span className="button-spinner" aria-hidden="true"/>{tr("location_permission_wait")}</div>:
        state!=="insecure"&&<button className="primary location-permission-button" type="button" onClick={()=>void request()}><ShieldCheck size={18}/>{tr(denied?"location_permission_settings":state==="unavailable"?"retry_gps":"location_permission_allow")}</button>}
      {denied&&<small>{tr("location_permission_settings_hint")}</small>}
    </section>
  </div>;
}
