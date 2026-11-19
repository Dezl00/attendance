"use client";

import { createContext, useContext, useEffect, useState, type ReactNode } from "react";
import { api, type Row } from "../lib/client";
import { useWorkspace } from "./workspace";

export interface Profile { id:string; name:string; phone:string|null; account_ready:boolean; email:string|null; personal_email:string|null; employee_type:string; role:string; locale:"ar"|"en"; theme:"system"|"light"|"dark"; change_required:boolean; department:string|null; job_title:string|null; bank_account:string|null; nationality:string|null; national_id:string|null; residence_expiry:string|null; passport_number:string|null; passport_expiry:string|null; gender:string|null; birth_date:string|null; residency_status:string|null; marital_status:string|null; address_street:string|null; address_country:string|null; address_city:string|null; address_state:string|null; address_postal_code:string|null; contract_reference:string|null; contract_start:string|null; contract_end:string|null; contract_type:string|null; insurance_document_no:string|null; insurance_expiry:string|null }
interface Session { user:Profile; device:string; online:boolean; updateUser:(u:Profile)=>void; syncVersion:number; refresh:()=>void }
const SessionContext=createContext<Session|null>(null);
export function useSession(){const s=useContext(SessionContext);if(!s)throw Error("Session required");return s;}
export function SessionProvider({initial,device,expires,children}:{initial:Profile;device:string;expires:number;children:ReactNode}) {
  const [user,updateUser]=useState(initial),[online,setOnline]=useState(true),[syncVersion,bump]=useState(0);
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
        if(queue.some(e=>e.state==="waiting")){
          const current=await api<Profile>("me");if(current.id!==user.id)return;
          await window.attendanceStore.flush(user.id);if(!disposed)bump(v=>v+1);
        }
      }catch{/* Each saved item remains available for the next attempt. */}
      finally{inFlight=false;}
    }
    const visible=()=>{if(!document.hidden)void sync();};
    void sync();window.addEventListener("online",sync);window.addEventListener("offline",sync);document.addEventListener("visibilitychange",visible);
    return()=>{disposed=true;window.removeEventListener("online",sync);window.removeEventListener("offline",sync);document.removeEventListener("visibilitychange",visible);};
  },[user.id,user.change_required]);
  return <SessionContext.Provider value={{user,device,online,updateUser,syncVersion,refresh:()=>bump(v=>v+1)}}>{children}</SessionContext.Provider>;
}
