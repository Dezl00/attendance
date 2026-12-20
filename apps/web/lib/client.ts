"use client";
import { createContext, useContext, useCallback, useEffect, useRef, useState } from "react";

export type Row=Record<string,any>;
export class ApiError extends Error {
  constructor(public code:string,public fields:string[]=[]) { super(code); }
}
interface OfflineStore {
  cache(k:string):Promise<any>;put(k:string,v:unknown):Promise<void>;queue(user:string):Promise<Row[]>;update(e:Row):Promise<void>;
  flush(user:string):Promise<void>;clear(user:string):Promise<void>;locate():Promise<{latitude:number;longitude:number;accuracy:number}>;
}
declare global { interface Window { attendanceStore:OfflineStore } }
export async function api<T=any>(path:string,method="GET",body?:unknown):Promise<T> {
  const res=await fetch("/api/v1/"+path,{method,cache:"no-store",headers:method==="GET"?{}:{"Content-Type":"application/json"},body:method==="GET"?undefined:JSON.stringify(body??{})});
  const data=await res.json();
  if(!res.ok){
    if(data.error==="login_required" && location.pathname!=="/login")location.assign("/login");
    if(data.error==="change_password" && location.pathname!=="/account")location.assign("/account");
    throw new ApiError(data.error??"error",Array.isArray(data.fields)?data.fields.filter((field:unknown)=>typeof field==="string"):[]);
  }
  if(method!=="GET"){
    window.dispatchEvent(new CustomEvent("attendance:changed",{detail:path}));
    if((path==="auth/login"||path==="auth/logout")&&typeof BroadcastChannel!=="undefined"){
      const channel=new BroadcastChannel("attendance-session");
      channel.postMessage("reset");channel.close();
    }
  }
  return data;
}
// One in-memory cache per signed-in workspace. Only successful GETs enter it.
// The second window allows instant rendering during a background refresh.
function lifetime(path:string){
  const route=path.split("?")[0];
  if(route==="attendance/today")return {fresh:5_000,keep:30_000};
  if(route==="dashboard"||route==="notifications"||route==="reports")
    return {fresh:15_000,keep:90_000};
  if(["planning","projects","policy","leave-rules"].includes(route))
    return {fresh:60_000,keep:300_000};
  if(/^employees\/[^/]+$/.test(route))return {fresh:5_000,keep:5_000};
  if(route==="me/devices"||route.endsWith("/devices")||route==="payroll")
    return {fresh:5_000,keep:5_000};
  return {fresh:30_000,keep:120_000};
}

export function createQueryCache(){
  type Entry={value:unknown;time:number};
  const entries=new Map<string,Entry>(), pending=new Map<string,Promise<unknown>>();
  function read(path:string){
    const hit=entries.get(path);
    if(hit&&Date.now()-hit.time<lifetime(path).keep)return hit;
  }
  function load(path:string,force=false){
    const request=pending.get(path);
    if(request)return request;
    const hit=read(path);
    if(!force&&hit&&Date.now()-hit.time<lifetime(path).fresh)return Promise.resolve(hit.value);
    const next=api(path).then(value=>{
      if(pending.get(path)===next){
        entries.delete(path);
        if(entries.size>=48)entries.delete(entries.keys().next().value!);
        entries.set(path,{value,time:Date.now()});
      }
      return value;
    }).finally(()=>{if(pending.get(path)===next)pending.delete(path);});
    pending.set(path,next);
    return next;
  }
  function clear(){entries.clear();pending.clear();}
  function invalidate(path:string){
    // Preferences only change presentation. Localized reports already include locale.
    if(path==="preferences"||path==="push/token")return;
    const scope=path==="notifications/read-all"?"notifications":path==="saved-reports"?"saved-reports":null;
    if(!scope)return clear();
    for(const map of [entries,pending])for(const key of map.keys()){
      if(key.split("?")[0]===scope)map.delete(key);
    }
  }
  return {read,load,clear,invalidate};
}
export const QueryContext=createContext<ReturnType<typeof createQueryCache>|null>(null);
export function usePrefetch(){
  const cache=useContext(QueryContext);
  return (path?:string)=>{
    if(path&&cache)void cache.load(path).catch(()=>{});
  };
}
export function useData<T=any>(path:string|null) {
  const cache=useContext(QueryContext);
  const [version,setVersion]=useState(0),[result,setResult]=useState<{key:string;value:T}|null>(null),[fault,setFault]=useState<{key:string;code:string}|null>(null);
  const manual=useRef(false);
  const reload=useCallback(()=>{manual.current=true;setVersion(v=>v+1);},[]);
  useEffect(()=>{
    const force=manual.current;
    manual.current=false;
    if(!path){setResult(null);setFault(null);return;}
    let alive=true;setFault(null);
    const request=cache?cache.load(path,force):api<T>(path);
    request.then(value=>{
      if(!alive)return;
      // A mutation can invalidate a pending GET while its screen is still open.
      if(cache&&cache.read(path)?.value!==value){setVersion(v=>v+1);return;}
      setResult({key:path,value:value as T});
    }).catch(e=>{if(alive)setFault({key:path,code:e.message});});
    // Recheck time-sensitive widgets on foreground, without a polling loop.
    const visible=()=>{
      if(!document.hidden&&navigator.onLine)setVersion(v=>v+1);
    };
    if(["attendance/today","dashboard","notifications"].includes(path.split("?")[0]))
      document.addEventListener("visibilitychange",visible);
    return()=>{alive=false;document.removeEventListener("visibilitychange",visible);};
  },[cache,path,version]);
  const data=path?(cache?.read(path)?.value as T|undefined)??(result?.key===path?result.value:undefined):undefined;
  return {data,error:fault?.key===path?fault.code:"",reload};
}
export function localDateTime(v:string){return v ? new Date(v.length===16?v+":00+03:00":v).toISOString():null;}
