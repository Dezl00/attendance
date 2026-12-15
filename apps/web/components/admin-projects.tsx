"use client";
import Link from "next/link";
import { useCallback,useEffect,useRef,useState } from "react";
import type { CircleMarker, Circle, Map as LeafletMap } from "leaflet";
import "leaflet/dist/leaflet.css";
import { api,useData,type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
import { ActionForm,AdminPage,Choices,Field,Grid,Notice,QueryState,useLabels } from "./admin-ui";

function ProjectMap({latitude,longitude,radius,onChange}:{latitude:number;longitude:number;radius:number;onChange:(lat:number,lng:number)=>void}) {
  const node=useRef<HTMLDivElement>(null),map=useRef<LeafletMap|null>(null),circle=useRef<Circle|null>(null),point=useRef<CircleMarker|null>(null);
  const callback=useRef(onChange),t=useLabels(),[fault,setFault]=useState("");
  callback.current=onChange;
  useEffect(()=>{
    let disposed=false;let resize:ResizeObserver|undefined;
    import("leaflet").then(L=>{
      if(disposed||!node.current)return;
      const current=L.map(node.current,{attributionControl:true}).setView([latitude,longitude],15);
      L.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png",{maxZoom:19,referrerPolicy:"strict-origin-when-cross-origin",attribution:'&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>'}).on("tileerror",()=>setFault("error")).addTo(current);
      circle.current=L.circle([latitude,longitude],{radius,color:"#1777de",weight:1,fillColor:"#1777de",fillOpacity:.1}).addTo(current);
      point.current=L.circleMarker([latitude,longitude],{radius:5,color:"#175da6",weight:2,fillColor:"#1777de",fillOpacity:1}).addTo(current);
      current.on("click",event=>callback.current(Number(event.latlng.lat.toFixed(6)),Number(event.latlng.lng.toFixed(6))));
      map.current=current;resize=new ResizeObserver(()=>current.invalidateSize());resize.observe(node.current);
    }).catch(()=>setFault("error"));
    return()=>{disposed=true;resize?.disconnect();map.current?.remove();map.current=null;};
  },[]);
  useEffect(()=>{
    if(!Number.isFinite(latitude)||!Number.isFinite(longitude)||Math.abs(latitude)>90||Math.abs(longitude)>180)return;
    point.current?.setLatLng([latitude,longitude]);circle.current?.setLatLng([latitude,longitude]).setRadius(radius);map.current?.panTo([latitude,longitude],{animate:false});
  },[latitude,longitude,radius]);
  return <><div ref={node} className="admin-map" role="application" aria-label={t("location_map")} tabIndex={0}/>{fault&&<Notice message={fault}/>}</>;
}
function ProjectEditor({project,onSaved,onCancel}:{project?:Row;onSaved:()=>void;onCancel:()=>void}) {
  const ar=useWorkspace().locale==="ar",t=useLabels(),[value,setValue]=useState<Row>(project?{...project,start_time:String(project.start_time??"06:00").slice(0,5),end_time:String(project.end_time??"15:00").slice(0,5)}:{name:"",code:"",region:"",latitude:24.7136,longitude:46.6753,radius:100,active:true,address:"",description:"",start_time:"06:00",end_time:"15:00"});
  const [gpsError,setGpsError]=useState(""),[place,setPlace]=useState(""),[matches,setMatches]=useState<Row[]>([]),[searching,setSearching]=useState(false);
  async function searchPlace(){
    if(searching||place.trim().length<3)return;
    setSearching(true);setGpsError("");
    try{const response=await fetch("https://nominatim.openstreetmap.org/search?format=jsonv2&limit=5&q="+encodeURIComponent(place.trim()),{referrerPolicy:"strict-origin-when-cross-origin"});if(!response.ok)throw Error("error");setMatches(await response.json());}
    catch{setGpsError("error");}finally{setSearching(false);}
  }
  const set=(key:string,v:unknown)=>setValue(prev=>({...prev,[key]:v}));
  const changePoint=useCallback((latitude:number,longitude:number)=>setValue(prev=>({...prev,latitude,longitude})),[]);
  async function locate() {setGpsError("");try{const point=await window.attendanceStore.locate();changePoint(point.latitude,point.longitude);}catch(err){setGpsError(err instanceof Error?err.message:"gps_unavailable");}}
  return <section className="admin-card"><h2>{t(project?"edit_project":"add_project")}</h2><ActionForm onSave={async()=>{
    const body=Object.fromEntries(["name","code","region","latitude","longitude","radius","active","address","description","start_time","end_time"].map(k=>[k,value[k]]));
    await api("projects"+(project?"/"+project.id:""),project?"PATCH":"POST",body);onSaved();
  }} after={<button type="button" onClick={onCancel}>{t("cancel")}</button>}>
    <div className="admin-fields">{["name","code","region","address"].map(key=><Field key={key} label={t(key)}><input autoFocus={key==="name"} required={key!=="address"} maxLength={key==="address"?300:160} value={value[key]} onChange={e=>set(key,e.target.value)}/></Field>)}</div>
    <Field label={t("search")}><input type="search" value={place} onChange={e=>setPlace(e.target.value)} onKeyDown={e=>{if(e.key==="Enter"){e.preventDefault();void searchPlace();}}}/></Field>
    <button type="button" disabled={searching||place.trim().length<3} onClick={searchPlace}>{t("search")}</button>
    {matches.map(p=><button type="button" key={p.place_id} onClick={()=>{changePoint(Number(p.lat),Number(p.lon));setMatches([]);}}>{p.display_name}</button>)}
    <p>{t("map_hint")}</p><ProjectMap latitude={value.latitude} longitude={value.longitude} radius={value.radius} onChange={changePoint}/>
    <Field label={`${t("radius")} · ${value.radius} m`}><input type="range" min="1" max={Math.max(2000,Number(value.radius)||1)} step="1" value={value.radius||1} onChange={e=>set("radius",Number(e.target.value))}/><small>{ar?"قطر الدائرة":"Diameter"} <b dir="ltr">{Number(value.radius)*2}</b> {ar?"متر":"m"}</small></Field>
    <div className="admin-fields"><Field label={t("starts")}><input type="time" required value={value.start_time} onChange={e=>set("start_time",e.target.value)}/></Field><Field label={t("ends")}><input type="time" required value={value.end_time} onChange={e=>set("end_time",e.target.value)}/></Field></div>
    <div className="admin-fields">{["latitude","longitude","radius"].map(key=><Field key={key} label={t(key)}><input lang="en" type="number" dir="ltr" required
      min={key==="latitude"?-90:key==="longitude"?-180:1} max={key==="latitude"?90:key==="longitude"?180:100000} step={key==="radius"?1:"any"} value={value[key]}
      onChange={e=>set(key,e.target.value===""?"":Number(e.target.value))}/></Field>)}</div>
    <div><button type="button" onClick={locate}>{t("retry_gps")}</button>{gpsError&&<Notice message={gpsError}/>}</div>
    <Field label={t("description")}><textarea maxLength={1000} value={value.description} onChange={e=>set("description",e.target.value)}/></Field>
    <label className="admin-checkbox"><input type="checkbox" checked={value.active} onChange={e=>set("active",e.target.checked)}/>{t("active")}</label>
  </ActionForm></section>;
}
export function Projects() {
  const t=useLabels(),query=useData<Row[]>("projects?all=1"),[search,setSearch]=useState(""),[status,setStatus]=useState(""),[editor,setEditor]=useState<Row|null|undefined>(undefined);
  const visible=(query.data??[]).filter(p=>[p.name,p.code,p.region].join(" ").toLocaleLowerCase().includes(search.toLocaleLowerCase())&&(!status||p.active===(status==="active")));
  return <AdminPage title={t("projects")} actions={<button className="admin-primary" onClick={()=>setEditor(null)}>{t("add_project")}</button>}>
    {editor!==undefined&&<div className="admin-modal" role="dialog" aria-modal="true" aria-label={t(editor?"edit_project":"add_project")} onKeyDown={e=>{if(e.key==="Escape")setEditor(undefined)}}><ProjectEditor key={editor?.id??"new"} project={editor??undefined} onCancel={()=>setEditor(undefined)} onSaved={()=>{setEditor(undefined);query.reload();}}/></div>}
    <div className="admin-fields"><Field label={t("search")}><input type="search" value={search} onChange={e=>setSearch(e.target.value)}/></Field><Field label={t("status")}><Choices all values={["active","inactive"]} value={status} onChange={setStatus}/></Field></div>
    <QueryState query={query}><Grid headers={["name","code","region","radius","schedule","status","details"].map(t)} rows={visible.map(p=>[
      p.name,p.code,p.region,p.radius,<bdi key="time" dir="ltr">{`${String(p.start_time??"06:00").slice(0,5)}–${String(p.end_time??"15:00").slice(0,5)}`}</bdi>,t(p.active?"active":"inactive"),<div className="admin-actions" key={p.id}><button type="button" onClick={()=>setEditor(p)}>{t("edit")}</button><Link href={"/admin/reports?type=project&project="+p.id}>{t("reports")}</Link></div>,
    ])}/></QueryState>
  </AdminPage>;
}
