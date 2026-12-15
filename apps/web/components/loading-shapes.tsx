"use client";
import { usePathname } from "next/navigation";
import { useWorkspace } from "./workspace";

export function LoadingShapes({variant}:{variant?:string}){
  const path=usePathname(),{tr}=useWorkspace();
  const page=path.split("/").at(-1);
  const kind=variant??(path==="/admin"?"overview":path.startsWith("/admin/employees/")?"profile":
    ["employees","administrators","devices"].includes(page!)?"people":
    ["notifications","leaves","complaints","salaries"].includes(page!)?"list":
    ["adjustments","policy","exceptions"].includes(page!)?"form":"table");
  const repeat=(n:number)=>Array.from({length:n},(_,i)=>i);
  return <div className={"loading-shapes shape-"+kind} role="status" aria-label={tr("loading")} aria-busy="true">
    {kind==="overview"?<>
      <div className="dash-metrics">{repeat(4).map(i=><div key={i}><i/><span><i/><i/></span></div>)}</div>
      <div className="dash-grid">
        <section className="dash-panel"><i/><div className="shape-chart">{[38,56,78,50,65,85,72,88,62,54,74,92].map((h,i)=><i key={i} style={{height:h+"%"}}/>)}</div></section>
        <section className="dash-panel"><i/><i className="shape-ring"/><i/></section>
      </div>
    </>:kind==="form"||kind==="profile"?<div className="shape-fields">{repeat(kind==="profile"?9:6).map(i=><div key={i}><i/><i/></div>)}</div>:
      repeat(kind==="list"?3:6).map(i=><div key={i} className="shape-row">
        {kind==="people"&&<i/>}<span style={{width:60+(7*i)%37+"%"}}><i/>{kind!=="table"&&<i/>}</span>
        {kind==="table"&&<><i/><i/></>}<i/><i/>
      </div>)}
  </div>;
}
