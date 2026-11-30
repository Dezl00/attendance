"use client";
import {useEffect,useRef,useState,type FormEvent} from "react";
import {api,useData,type Row} from "../lib/client";
import {useSession} from "./session";
import "./vehicles.css";

const states:Record<string,string>={all:"الكل",ok:"سليم",near:"قرب",late:"متأخر",unknown:"تحتاج بيانات"};
const kinds:Record<string,string>={reading:"قراءة العداد",oil:"تغيير زيت",maintenance:"طلب صيانة",fault:"بلاغ عطل",accident:"بلاغ حادث",assignment:"إسناد"};
const categories:Record<string,string>={tires:"كفرات",battery:"بطارية",brakes:"فرامل",oil:"زيت",other:"أخرى"};
function Field({name,title,type="text",required=true,value}:{name:string;title:string;type?:string;required?:boolean;value?:string|number}){
 return <label>{title}<input name={name} type={type} required={required} defaultValue={value} min={type==="number"?0:undefined} step={name==="cost"?"0.01":undefined}/></label>;
}
async function attachments(form:FormData){
 const files=form.getAll("files").filter((f):f is File=>f instanceof File&&f.size>0);
 if(files.length>4 || files.some(f=>f.size>3200000)||files.reduce((n,f)=>n+f.size,0)>3200000)throw Error("أقصى حجم إجمالي للمرفقات 3.2 ميجابايت");
 return Promise.all(files.map(async f=>({name:f.name,mime:f.type,data:await new Promise<string>((resolve,reject)=>{const r=new FileReader();r.onload=()=>resolve(String(r.result));r.onerror=reject;r.readAsDataURL(f)})})));
}
function Person({initial}:{initial?:string}){
 const [search,setSearch]=useState(""),query=useData<Row[]>("vehicles/people?q="+encodeURIComponent(search));
 return <><label>بحث عن موظف أو عامل<input value={search} onChange={e=>setSearch(e.target.value)}/></label><label>إسناد إلى<select name="assignee" defaultValue={initial||""}><option value="">بدون إسناد</option>{initial&&!query.data?.some(x=>x.id===initial)&&<option value={initial}>المسند إليه حاليًا</option>}{query.data?.map(x=><option key={x.id} value={x.id}>{x.name}</option>)}</select></label></>;
}
export function Vehicles(){
 const manager=useSession().user.role!=="employee";
 const [state,filter]=useState("all"),[page,setPage]=useState(1),[id,select]=useState(""),[mode,setMode]=useState(""),[category,choose]=useState("tires"),[fault,error]=useState(""),[busy,saving]=useState(false);
 const dialogRef=useRef<HTMLFormElement>(null);
 const list=useData("vehicles?state="+state+"&page="+page),history=useData<Row[]>(id?"vehicles/"+id+"/events":null);
 const car=list.data?.rows.find((x:Row)=>x.id===id);
 useEffect(()=>{
  if(!mode)return;
  const previousOverflow=document.body.style.overflow;
  document.body.style.overflow="hidden";
  dialogRef.current?.querySelector<HTMLElement>('input:not([type="hidden"]),select,textarea')?.focus();
   return()=>{document.body.style.overflow=previousOverflow};
 },[mode]);
 useEffect(()=>{
  if(!mode)return;
  const closeOnEscape=(event:KeyboardEvent)=>{if(event.key==="Escape"&&!busy){setMode("");error("")}};
  window.addEventListener("keydown",closeOnEscape);
  return()=>window.removeEventListener("keydown",closeOnEscape);
 },[mode,busy]);
 async function submit(e:FormEvent<HTMLFormElement>){
  e.preventDefault();if(busy)return;const f=new FormData(e.currentTarget),v=Object.fromEntries(f);saving(true);error("");
  try{
   const files=await attachments(f);
   if(mode==="new")await api("vehicles","POST",{...v,km:Number(v.km),oil_notice:Number(v.oil_notice),insurance_notice:Number(v.insurance_notice),oil_interval:Number(v.oil_interval),oil_km:v.oil_km?Number(v.oil_km):null,assignee:v.assignee||null,contract:files[0]});
   else if(mode==="assignment")await api("vehicles/"+id+"/assignment","POST",{assignee:v.assignee||null});
   else if(mode==="settings")await api("vehicles/"+id+"/settings","POST",{insurer:v.insurer,insurance_end:v.insurance_end,oil_notice:Number(v.oil_notice),insurance_notice:Number(v.insurance_notice),oil_interval:Number(v.oil_interval)});
   else if(mode.startsWith("review:"))await api("vehicles/"+id+"/review","POST",{event:mode.slice(7),response:v.response});
   else await api("vehicles/"+id+"/events","POST",{...v,kind:mode,id:v.request_id,files,km:v.km?Number(v.km):undefined,cost:v.cost?Number(v.cost):undefined});
   setMode("");list.reload();history.reload();
  }catch(e){error(e instanceof Error?e.message:"تعذر الحفظ")}finally{saving(false)}
 }
 const reset=(s:string)=>{setMode(s);error("");choose("tires")};
 return <main className="fleet" dir="rtl"><header><h1>السيارات</h1>{manager&&<button onClick={()=>reset("new")}>إضافة سيارة</button>}</header>
 {manager&&<div className="fleet-stats">{["ok","near","late"].map(k=><button key={k} data-state={k} aria-pressed={state===k} onClick={()=>{filter(k===state?"all":k);setPage(1);select("");reset("")}}>{states[k]} <b>{list.data?.counts[k]??"—"}</b></button>)}</div>}
 {list.error&&<p role="alert">{list.error}</p>}
 <table><thead><tr><th>السيارة</th><th>اللوحة</th><th>المسند إليه</th><th>الحالة</th></tr></thead><tbody>{list.data?.rows.map((v:Row)=><tr key={v.id}><td><button onClick={()=>{select(v.id);reset("")}}>{v.make} {v.model}</button></td><td>{v.plate}</td><td>{v.assignee_name||"—"}</td><td><span data-state={v.state}>{states[v.state]}</span></td></tr>)}</tbody></table>
 {list.data?.rows.length===0&&<p>لا توجد سيارات مطابقة</p>}
 {(page>1||list.data?.more)&&<div><button disabled={page===1} onClick={()=>setPage(page-1)}>السابق</button><button disabled={!list.data?.more} onClick={()=>setPage(page+1)}>التالي</button></div>}
 {car&&<section><h2>{car.make} {car.model} · {car.plate}</h2><p>رقم الهيكل {car.vin} · التأمين {car.insurer} حتى {car.insurance_end}</p><p>العداد {car.km} كم · التغيير القادم {car.oil_km==null?"غير محدد":car.oil_km+car.oil_interval} · موعد القراءة {car.reading_due}</p>
 {manager&&car.contract_name&&<a href={"/api/v1/vehicles/"+id+"/contract"} target="_blank" rel="noopener">عرض العقد</a>}
 <div className="fleet-actions">{["reading","maintenance","fault","accident",...(manager?["oil","assignment","settings"]:[])].map(k=><button key={k} onClick={()=>reset(k)}>{kinds[k]||"إعدادات السيارة"}</button>)}</div></section>}
 {mode&&(mode==="new"||car)&&<div className="fleet-modal-backdrop" role="presentation" onMouseDown={event=>{if(event.target===event.currentTarget&&!busy)reset("")}}><form ref={dialogRef} key={mode+id} className="fleet-modal" role="dialog" aria-modal="true" aria-labelledby="fleet-form-title" tabIndex={-1} onSubmit={submit}>
 <header className="fleet-modal-head"><h2 id="fleet-form-title">{mode==="new"?"إضافة سيارة":kinds[mode]||"تحديث السيارة"}</h2><button type="button" className="fleet-modal-close" aria-label="إغلاق" disabled={busy} onClick={()=>reset("")}>×</button></header>
 {mode==="new"&&<>{[["make","نوع السيارة"],["model","الموديل"],["plate","رقم اللوحة"],["vin","رقم الهيكل"]].map(([n,l])=><Field key={n} name={n} title={l}/>)}<Field name="km" title="العداد الحالي" type="number"/><Field name="oil_km" title="عداد آخر تغيير زيت" type="number" required={false}/></>}
 {["new","settings"].includes(mode)&&<><Field name="insurer" title="شركة التأمين" value={mode==="settings"?car.insurer:undefined}/><Field name="insurance_end" title="انتهاء التأمين" type="date" value={mode==="settings"?car.insurance_end:undefined}/><Field name="oil_interval" title="فترة تغيير الزيت بالكيلومتر" type="number" value={mode==="settings"?car.oil_interval:5000}/><Field name="oil_notice" title="تنبيه الزيت قبل (كم)" type="number" value={mode==="settings"?car.oil_notice:200}/><Field name="insurance_notice" title="تنبيه التأمين قبل (أيام)" type="number" value={mode==="settings"?car.insurance_notice:30}/></>}
 {["new","assignment"].includes(mode)&&<Person initial={mode==="assignment"?car.assignee:undefined}/>}
 {["reading","oil"].includes(mode)&&<Field name="km" title="قراءة العداد" type="number"/>}
 {mode==="oil"&&<><Field name="date" title="تاريخ التغيير" type="date"/><Field name="oil_type" title="نوع الزيت"/><Field name="cost" title="التكلفة" type="number"/></>}
 {mode==="maintenance"&&<><label>نوع الصيانة<select name="category" value={category} onChange={e=>choose(e.target.value)}>{Object.entries(categories).map(([k,l])=><option value={k} key={k}>{l}</option>)}</select></label>{category==="other"&&<Field name="other" title="نوع الصيانة الآخر"/>}</>}
 {["maintenance","fault","accident"].includes(mode)&&<label>التفاصيل<textarea required name="description" maxLength={2000}/></label>}
 {mode.startsWith("review:")&&<Field name="response" title="رد الإدارة"/>}
 {["new","reading","oil","maintenance","fault","accident"].includes(mode)&&<label>{mode==="new"?"عقد السيارة (اختياري)":mode==="reading"?"صورة العداد":mode==="oil"?"فاتورة الزيت":"صور مرفقة"}<input type="file" name="files" required={["reading","oil"].includes(mode)} multiple={["fault","accident"].includes(mode)} accept={["new","oil"].includes(mode)?"application/pdf,image/jpeg,image/png,image/webp":"image/jpeg,image/png,image/webp"}/></label>}
 <input type="hidden" name="request_id" defaultValue={crypto.randomUUID()}/><div className="fleet-modal-actions"><button type="submit" disabled={busy}>{busy?"جارٍ الحفظ…":"حفظ"}</button> <button type="button" disabled={busy} onClick={()=>reset("")}>إلغاء</button></div>{fault&&<p role="alert">{fault}</p>}</form></div>}
 {car&&history.data?.map(r=><article key={r.id}><b>{kinds[r.kind]} · {String(r.created_at).slice(0,10)}</b><p>{[r.details.description,r.details.category&&categories[r.details.category],r.details.other,r.details.km!=null?r.details.km+" كم":"",r.details.oil_type,r.details.cost!=null?r.details.cost+" ر.س":"",r.response].filter(Boolean).join(" · ")}</p>{r.files.map((f:string,i:number)=><a key={f} href={"/api/v1/vehicles/"+id+"/files/"+f} target="_blank" rel="noopener">مرفق {i+1} </a>)}{manager&&r.status==="open"&&<button onClick={()=>reset("review:"+r.id)}>الرد وإغلاق الطلب</button>}</article>)}</main>;
}
