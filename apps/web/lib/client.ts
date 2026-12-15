"use client";
import { createContext, useContext, useCallback, useEffect, useState } from "react";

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
  if(method!=="GET")window.dispatchEvent(new Event("attendance:changed"));
  return data;
}
// Per authenticated layout. Nothing is persisted or shared across server requests.
export function createQueryCache(){
  type Entry={value:unknown;time:number};
  const entries=new Map<string,Entry>(), pending=new Map<string,Promise<unknown>>();
  function read(path:string){
    const hit=entries.get(path);
    if(hit&&Date.now()-hit.time<30000)return hit;
  }
  function load(path:string,force=false){
    const hit=read(path);
    if(!force&&hit&&Date.now()-hit.time<1200)return Promise.resolve(hit.value);
    const request=pending.get(path);
    if(request&&!force)return request;
    const next=api(path).then(value=>{
      if(pending.get(path)===next){
        entries.delete(path);
        if(entries.size>=32)entries.delete(entries.keys().next().value!);
        entries.set(path,{value,time:Date.now()});
      }
      return value;
    }).finally(()=>{if(pending.get(path)===next)pending.delete(path);});
    pending.set(path,next);
    return next;
  }
  return {read,load,clear(){entries.clear();pending.clear();}};
}
export const QueryContext=createContext<ReturnType<typeof createQueryCache>|null>(null);
export function usePrefetch(){
  const cache=useContext(QueryContext);
  return (path?:string)=>{
    if(path&&cache&&!cache.read(path))void cache.load(path).catch(()=>{});
  };
}
export function useData<T=any>(path:string|null) {
  const cache=useContext(QueryContext);
  const [version,setVersion]=useState(0),[result,setResult]=useState<{key:string;value:T}|null>(null),[fault,setFault]=useState<{key:string;code:string}|null>(null);
  const reload=useCallback(()=>setVersion(v=>v+1),[]);
  useEffect(()=>{
    if(!path)return;
    let alive=true;setFault(null);
    const request=cache?cache.load(path,version>0):api<T>(path);
    request.then(value=>{if(alive)setResult({key:path,value:value as T});}).catch(e=>{if(alive)setFault({key:path,code:e.message});});
    return()=>{alive=false;};
  },[cache,path,version]);
  const data=result?.key===path?result.value:path?cache?.read(path)?.value as T|undefined:undefined;
  return {data,error:fault?.key===path?fault.code:"",reload};
}
export function localDateTime(v:string){return v ? new Date(v.length===16?v+":00+03:00":v).toISOString():null;}
