"use client";

import { createContext, useContext, useEffect, useState, type ReactNode } from "react";
import { api, type Row } from "../lib/client";
import { useWorkspace } from "./workspace";

export interface Profile { id:string; name:string; phone:string; employee_no:string; employee_type:string; role:string; locale:"ar"|"en"; theme:"system"|"light"|"dark"; change_required:boolean }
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
