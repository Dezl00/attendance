"use client";

import { createContext, useContext, useEffect, useLayoutEffect, useMemo, useState, type ReactNode } from "react";
import { createQueryCache, QueryContext, api, type Row } from "../lib/client";
import { useWorkspace } from "./workspace";

// Session profile: identity and shell fields only. The sensitive HR
// fields are optional because they arrive only from me/details on
// the account screen, never with the session itself.
export interface Profile { has_vehicles?:boolean; admin_permissions?:string[]; id:string; employee_no?:string; name:string; phone:string|null; active:boolean; attendance_enabled:boolean; mobile_attendance?:boolean; account_ready:boolean; email:string|null; employee_type:string; role:string; locale:"ar"|"en"; theme:"system"|"light"|"dark"; change_required:boolean; department:string|null; job_title:string|null;
  personal_email?:string|null; bank_account?:string|null; nationality?:string|null; national_id?:string|null; residence_expiry?:string|null; passport_number?:string|null; passport_expiry?:string|null; gender?:string|null; birth_date?:string|null; residency_status?:string|null; marital_status?:string|null; address_street?:string|null; address_country?:string|null; address_city?:string|null; address_state?:string|null; address_postal_code?:string|null; contract_reference?:string|null; contract_start?:string|null; contract_end?:string|null; contract_type?:string|null; insurance_document_no?:string|null; insurance_expiry?:string|null }
interface Session { views:Map<string,unknown>; user:Profile; device:string; online:boolean; updateUser:(u:Profile)=>void; syncVersion:number; refresh:()=>void }
const SessionContext=createContext<Session|null>(null);
export function useSession(){const s=useContext(SessionContext);if(!s)throw Error("Session required");return s;}
// Short-lived view preferences only. Never persist search text, forms or records on disk.
export function useViewState<T>(key:string, initial:T | (()=>T)) {
  const {views}=useSession();
  const [value,setValue]=useState<T>(()=>views.has(key)?views.get(key) as T:
    typeof initial==="function"?(initial as ()=>T)():initial);
  useLayoutEffect(()=>{
    views.delete(key);
    views.set(key,value);
    if(views.size>128)views.delete(views.keys().next().value!);
  },[views,key,value]);
  return [value,setValue] as const;
}
export function SessionProvider({initial,device,expires,children}:{initial:Profile;device:string;expires:number;children:ReactNode}) {
  const [user,updateUser]=useState(initial),[online,setOnline]=useState(true),[syncVersion,bump]=useState(0);
  const views=useMemo(()=>new Map<string,unknown>(),[user.id,user.role]);
  const cache=useMemo(()=>createQueryCache(),[user.id,user.role]);
  useEffect(()=>{
    const changed=(event:Event)=>cache.invalidate((event as CustomEvent<string>).detail);
    const channel=typeof BroadcastChannel!=="undefined"?new BroadcastChannel("attendance-session"):null;
    if(channel)channel.onmessage=()=>{cache.clear();location.reload();};
    window.addEventListener("attendance:changed",changed);
    return ()=>{channel?.close();window.removeEventListener("attendance:changed",changed);cache.clear();};
  },[cache,user.id,user.role]);
  const {applyLocale}=useWorkspace();
  useEffect(()=>{
    applyLocale(user.locale);document.documentElement.dataset.theme=user.theme;
    document.cookie="ba-theme="+user.theme+"; Path=/; Max-Age=31536000; SameSite=Lax";
    const storage=window.attendanceStore;
    if(storage)void storage.put("identity",{id:user.id,name:user.name,locale:user.locale,theme:user.theme,device,expires:user.change_required?0:expires}).catch(()=>{});
  },[user,device,expires]); // Preferences belong to the active account.
  useEffect(()=>{
    let disposed=false,inFlight=false;
    async function sync() {
      setOnline(navigator.onLine);
      if(inFlight || !navigator.onLine || user.change_required || !window.attendanceStore)return;
      inFlight=true;
      try {
        const queue=await window.attendanceStore.queue(user.id);
        if(queue.some(e=>e.state==="waiting" || e.state==="review")){
          const current=await api<Profile>("me");if(current.id!==user.id)return;
          try{await window.attendanceStore.flush(user.id);}
          finally{if(!disposed){cache.clear();bump(v=>v+1);}}
        }
      }catch{/* Each saved item remains available for the next attempt. */}
      finally{inFlight=false;}
    }
    const visible=()=>{if(!document.hidden)void sync();};
    void sync();window.addEventListener("online",sync);window.addEventListener("offline",sync);document.addEventListener("visibilitychange",visible);
    return()=>{disposed=true;window.removeEventListener("online",sync);window.removeEventListener("offline",sync);document.removeEventListener("visibilitychange",visible);};
  },[cache,user.id,user.change_required]);
  useEffect(()=>{
    let active=true;
    const reconcile=async()=>{try{const profile=await api<Profile>("me");if(active && profile.id===user.id){updateUser(profile);if(!profile.has_vehicles&&profile.role==="employee"&&location.pathname==="/vehicles")location.replace("/");}}catch{/* Retry on the next foreground event. */}};
    const visible=()=>{if(!document.hidden&&location.pathname==="/vehicles")void reconcile();};
    window.addEventListener("vehicle-assignment",reconcile);document.addEventListener("visibilitychange",visible);
    return()=>{active=false;window.removeEventListener("vehicle-assignment",reconcile);document.removeEventListener("visibilitychange",visible);};
  },[user.id]);
  return <SessionContext.Provider value={{views,user,device,online,updateUser,syncVersion,refresh:()=>{cache.clear();bump(v=>v+1);}}}><QueryContext.Provider value={cache}>{children}</QueryContext.Provider></SessionContext.Provider>;
}
