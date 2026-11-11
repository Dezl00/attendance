"use client";
import { useCallback, useEffect, useState } from "react";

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
  }return data;
}
export function useData<T=any>(path:string|null) {
  const [version,setVersion]=useState(0),[result,setResult]=useState<{key:string;value:T}|null>(null),[fault,setFault]=useState<{key:string;code:string}|null>(null);
  const reload=useCallback(()=>setVersion(v=>v+1),[]);
  useEffect(()=>{
    if(!path)return;let alive=true;setFault(null);
    api<T>(path).then(value=>{if(alive)setResult({key:path,value});}).catch(e=>{if(alive)setFault({key:path,code:e.message});});
    return()=>{alive=false;};
  },[path,version]);
  return {data:result?.key===path?result?.value:undefined,error:fault?.key===path?fault.code:"",reload};
}
export function localDateTime(v:string){return v ? new Date(v.length===16?v+":00+03:00":v).toISOString():null;}
