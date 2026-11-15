"use client";
import {useState} from "react";
import {useData,type Row} from "../lib/client";
import {useWorkspace} from "./workspace";
export function ProjectProximity(){
 const {locale}=useWorkspace(),ar=locale==="ar",projects=useData<Row[]>("projects");
 const [fix,setFix]=useState<{latitude:number;longitude:number;accuracy:number}>(),[busy,setBusy]=useState(false),[error,setError]=useState("");
 async function locate(){setBusy(true);setError("");try{setFix(await window.attendanceStore.locate());}catch{setError(ar?"تعذر تحديد الموقع. راجع سماح الموقع في إعدادات الجهاز.":"Location unavailable. Check device permissions.");}finally{setBusy(false);}}
 return <section className="card"><div className="section-title"><h2>{ar?"موقعك ونطاق الحضور":"Your attendance zone"}</h2><button onClick={locate} disabled={busy}>{busy?<span className="button-spinner"/>:ar?"تحديث الموقع":"Locate me"}</button></div>
 {error&&<p role="alert">{error}</p>}{fix?<><p>{ar?"دقة القياس":"Accuracy"}: ±{Math.round(fix.accuracy)} {ar?"متر":"m"}</p>{projects.data?.map(p=>{
 const rad=Math.PI/180,a=Math.sin((p.latitude-fix.latitude)*rad/2)**2+Math.cos(fix.latitude*rad)*Math.cos(p.latitude*rad)*Math.sin((p.longitude-fix.longitude)*rad/2)**2;
 const distance=6371000*2*Math.atan2(Math.sqrt(a),Math.sqrt(Math.max(0,1-a))),uncertain=Math.abs(distance-p.radius)<=fix.accuracy,inside=distance<=p.radius;
 return <div className="week-row" key={p.id}><strong>{p.name}</strong><span dir="ltr">{Math.round(distance)} {ar?"متر":"m"}</span><span className={`badge ${uncertain?"warn":inside?"positive":"negative"}`}>{uncertain?(ar?"قرب الحدود — يلزم قياس أدق":"Near boundary"):inside?(ar?"داخل النطاق":"Inside zone"):(ar?"خارج النطاق":"Outside zone")}</span></div>;
 })}</>:<p className="muted">{ar?"حدد موقعك لعرض المسافة إلى مركز كل موقع عمل بالمتر.":"Locate yourself to see the distance to each work site."}</p>}</section>;
}
