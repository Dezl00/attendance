"use client";
import Link from "next/link";
import { useCallback,useEffect,useRef,useState,type ReactNode } from "react";
import { ChartSpline,Eye,LocateFixed,Pencil,Plus,Search,X } from "lucide-react";
import type { CircleMarker, Circle, Map as LeafletMap } from "leaflet";
import "leaflet/dist/leaflet.css";
import { api,useData,type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
import { ActionForm,AdminPage,Field,Notice,QueryState,useLabels } from "./admin-ui";
import "./requests-ui.css";
import "./admin-projects.css";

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
  return <ActionForm onSave={async()=>{
    const body=Object.fromEntries(["name","code","region","latitude","longitude","radius","active","address","description","start_time","end_time"].map(k=>[k,value[k]]));
    await api("projects"+(project?"/"+project.id:""),project?"PATCH":"POST",body);onSaved();
  }} after={<button type="button" onClick={onCancel}>{t("cancel")}</button>}>
    <section className="project-part"><h3>{ar?"بيانات المشروع":"Project"}</h3>
      <div className="project-grid">{["name","code","region","address"].map(key=><Field key={key} label={t(key)}><input autoFocus={key==="name"} required={key!=="address"} maxLength={key==="address"?300:160} value={value[key]} onChange={e=>set(key,e.target.value)}/></Field>)}</div>
      <Field label={t("description")}><textarea rows={2} maxLength={1000} value={value.description} onChange={e=>set("description",e.target.value)}/></Field>
    </section>
    <section className="project-part"><h3>{t("project_location")}</h3>
      <div className="project-find">
        <input type="search" aria-label={t("search")} placeholder={ar?"ابحث عن مكان":"Search for a place"} value={place} onChange={e=>setPlace(e.target.value)} onKeyDown={e=>{if(e.key==="Enter"){e.preventDefault();void searchPlace();}}}/>
        <button type="button" disabled={searching||place.trim().length<3} onClick={searchPlace}><Search size={16} aria-hidden="true"/>{t("search")}</button>
        <button type="button" onClick={locate}><LocateFixed size={16} aria-hidden="true"/>{t("retry_gps")}</button>
      </div>
      {matches.length>0&&<div className="project-matches">{matches.map(p=><button type="button" key={p.place_id} onClick={()=>{changePoint(Number(p.lat),Number(p.lon));setMatches([]);}}>{p.display_name}</button>)}</div>}
      {gpsError&&<Notice message={gpsError}/>}
      <ProjectMap latitude={value.latitude} longitude={value.longitude} radius={value.radius} onChange={changePoint}/>
      <p className="project-hint">{t("map_hint")}</p>
      <Field label={`${t("radius")} · ${ar?"القطر":"diameter"} ${Number(value.radius)*2} ${ar?"م":"m"}`}><input type="range" min="1" max={Math.max(2000,Number(value.radius)||1)} step="1" value={value.radius||1} onChange={e=>set("radius",Number(e.target.value))}/></Field>
      <div className="project-grid three">{["latitude","longitude","radius"].map(key=><Field key={key} label={t(key)}><input lang="en" type="number" dir="ltr" required
        min={key==="latitude"?-90:key==="longitude"?-180:1} max={key==="latitude"?90:key==="longitude"?180:100000} step={key==="radius"?1:"any"} value={value[key]}
        onChange={e=>set(key,e.target.value===""?"":Number(e.target.value))}/></Field>)}</div>
    </section>
    <section className="project-part"><h3>{ar?"الدوام والحالة":"Hours and status"}</h3>
      <div className="project-grid"><Field label={t("starts")}><input type="time" required value={value.start_time} onChange={e=>set("start_time",e.target.value)}/></Field><Field label={t("ends")}><input type="time" required value={value.end_time} onChange={e=>set("end_time",e.target.value)}/></Field></div>
      <label className="admin-checkbox"><input type="checkbox" checked={value.active} onChange={e=>set("active",e.target.checked)}/>{t("active")}</label>
    </section>
  </ActionForm>;
}
// A native dialog traps focus and closes on Escape.
function Modal({label,onClose,children}:{label:string;onClose:()=>void;children:ReactNode}){
  const ref=useRef<HTMLDialogElement>(null),ar=useWorkspace().locale==="ar";
  useEffect(()=>{if(!ref.current?.open)ref.current?.showModal();},[]);
  return <dialog ref={ref} className="home-dialog request-dialog project-dialog dash-panel" aria-label={label} onClose={onClose}>
    <div className="project-dialog-head"><h2>{label}</h2><button type="button" className="project-close" aria-label={ar?"إغلاق":"Close"} onClick={onClose}><X size={18} aria-hidden="true"/></button></div>
    {children}
  </dialog>;
}
const hours=(p:Row)=>`${String(p.start_time??"06:00").slice(0,5)}–${String(p.end_time??"15:00").slice(0,5)}`;
export function Projects() {
  const t=useLabels(),ar=useWorkspace().locale==="ar",query=useData<Row[]>("projects?all=1");
  const [search,setSearch]=useState(""),[status,setStatus]=useState<"all"|"active"|"inactive">("all");
  const [editor,setEditor]=useState<Row|null|undefined>(undefined),[viewing,setViewing]=useState<Row|null>(null);
  const all=query.data??[],term=search.trim().toLocaleLowerCase();
  const visible=all.filter(p=>[p.name,p.code,p.region].join(" ").toLocaleLowerCase().includes(term)&&(status==="all"||p.active===(status==="active")));
  const count={all:all.length,active:all.filter(p=>p.active).length,inactive:all.filter(p=>!p.active).length};
  const state=(p:Row)=><span className={"home-badge "+(p.active?"tone-good":"tone-muted")}>{t(p.active?"active":"inactive")}</span>;
  const meters=(p:Row)=>p.radius+" "+(ar?"م":"m");
  return <AdminPage title={t("projects")} actions={<button className="admin-primary project-add" onClick={()=>setEditor(null)}><Plus size={17} aria-hidden="true"/>{t("add_project")}</button>}>
    <div className="requests">
      <div className="requests-bar">
        <div className="requests-tabs" role="group" aria-label={t("status")}>{(["all","active","inactive"] as const).map(key=>
          <button type="button" key={key} aria-pressed={status===key} onClick={()=>setStatus(key)}><span>{t(key)}</span><b>{query.data?count[key]:""}</b></button>)}</div>
        <input type="search" value={search} onChange={e=>setSearch(e.target.value)} aria-label={t("search")} placeholder={ar?"بحث بالاسم أو الرمز أو المنطقة":"Search name, code or region"}/>
      </div>
      <QueryState query={query}><div className="requests-table-box"><table className="requests-table project-list">
        <thead><tr><th scope="col">{t("name")}</th><th scope="col" className="wide-only col-code">{t("code")}</th><th scope="col" className="wide-only">{t("region")}</th><th scope="col" className="wide-only col-radius">{t("radius")}</th><th scope="col" className="wide-only col-hours">{t("schedule")}</th><th scope="col" className="col-state">{t("status")}</th><th scope="col" className="actions-col">{ar?"الإجراءات":"Actions"}</th></tr></thead>
        <tbody>{visible.length?visible.map(p=><tr key={p.id}>
          <td><b className="cell-line">{p.name}</b><span className="cell-sub">{p.code} · {p.region}</span></td>
          <td className="wide-only"><bdi>{p.code}</bdi></td>
          <td className="wide-only">{p.region}</td>
          <td className="wide-only">{meters(p)}</td>
          <td className="wide-only"><bdi dir="ltr">{hours(p)}</bdi></td>
          <td>{state(p)}</td>
          <td><div className="row-actions">
            <button type="button" className="icon-action" title={t("view_details")} aria-label={t("view_details")+" · "+p.name} onClick={()=>setViewing(p)}><Eye size={16} aria-hidden="true"/></button>
            <button type="button" className="icon-action" title={t("edit")} aria-label={t("edit")+" · "+p.name} onClick={()=>setEditor(p)}><Pencil size={16} aria-hidden="true"/></button>
            <Link className="icon-action" title={t("reports")} aria-label={t("reports")+" · "+p.name} href={"/admin/reports?type=project&project="+p.id}><ChartSpline size={16} aria-hidden="true"/></Link>
          </div></td>
        </tr>):<tr><td className="requests-empty" colSpan={7}>{t("empty")}</td></tr>}</tbody>
      </table></div></QueryState>
    </div>
    {viewing&&<Modal label={viewing.name} onClose={()=>setViewing(null)}>
      <dl>{([[t("status"),state(viewing)],[t("code"),viewing.code],[t("region"),viewing.region],[t("address"),viewing.address||"—"],[t("schedule"),<bdi key="h" dir="ltr">{hours(viewing)}</bdi>],[t("radius"),meters(viewing)],
        [t("project_location"),<a key="map" href={`https://www.openstreetmap.org/?mlat=${viewing.latitude}&mlon=${viewing.longitude}#map=17/${viewing.latitude}/${viewing.longitude}`} target="_blank" rel="noopener">{ar?"فتح الخريطة":"Open map"}</a>],
        [t("description"),viewing.description||"—"]] as [string,ReactNode][]).map(([name,value])=><div key={name}><dt>{name}</dt><dd>{value}</dd></div>)}</dl>
      <div className="request-dialog-actions">
        <button type="button" className="home-button primary" onClick={()=>{setEditor(viewing);setViewing(null);}}>{t("edit")}</button>
        <Link className="home-button" href={"/admin/reports?type=project&project="+viewing.id}>{t("reports")}</Link>
      </div>
    </Modal>}
    {editor!==undefined&&<Modal key={editor?.id??"new"} label={t(editor?"edit_project":"add_project")} onClose={()=>setEditor(undefined)}>
      <ProjectEditor project={editor??undefined} onCancel={()=>setEditor(undefined)} onSaved={()=>{setEditor(undefined);query.reload();}}/>
    </Modal>}
  </AdminPage>;
}
