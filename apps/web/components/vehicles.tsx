"use client";
import { SearchSelect } from "./search-select";
import {useWorkspace} from "./workspace";
import {AdminLayout, Busy, useDebounced} from "./admin-ui";
import { Breadcrumb } from "./common";
import {useEffect,useRef,useState,type FormEvent} from "react";
import {api,useData,type Row} from "../lib/client";
import {useSession} from "./session";
import "./vehicles.css";

function vehicleLabels(ar:boolean){
const states:Record<string,string>={all:"الكل",ok:"سليم",near:"قرب",late:"متأخر",unknown:"تحتاج بيانات"};
const kinds:Record<string,string>={reading:"قراءة العداد",oil:"تغيير زيت",maintenance:"طلب صيانة",fault:"بلاغ عطل",accident:"بلاغ حادث",assignment:"إسناد",mileage:"تصحيح العداد",edit:"تعديل بيانات السيارة",archive:"أرشفة السيارة",restore:"إلغاء الأرشفة",delete:"حذف السيارة"};
const categories:Record<string,string>={tires:"كفرات",battery:"بطارية",brakes:"فرامل",oil:"زيت",other:"أخرى"};
return ar?{states,kinds,categories}:{
  states:{all:"All",ok:"Good",near:"Due soon",late:"Overdue",unknown:"Missing data"} as Record<string,string>,
  kinds:{reading:"Odometer reading",oil:"Oil change",maintenance:"Maintenance",fault:"Report issue",accident:"Report accident",assignment:"Assignment",mileage:"Correct mileage",edit:"Edit vehicle",archive:"Archive vehicle",restore:"Restore vehicle",delete:"Delete vehicle"} as Record<string,string>,
  categories:{tires:"Tires",battery:"Battery",brakes:"Brakes",oil:"Oil",other:"Other"} as Record<string,string>
 };
}
function useFleetText(){
 const {locale}=useWorkspace();
 return (arabic:string,english:string)=>locale==="ar"?arabic:english;
}
function Field({name,title,type="text",required=true,value}:{name:string;title:string;type?:string;required?:boolean;value?:string|number}){
 return <label className="fleet-field"><span title={title}>{title}</span><input name={name} type={type} required={required} defaultValue={value} min={type==="number"?0:undefined} step={name==="cost"?"0.01":undefined}/></label>;
}
async function attachments(form:FormData,t:(a:string,b:string)=>string){
 const files=form.getAll("files").filter((f):f is File=>f instanceof File&&f.size>0);
 if(files.length>4 || files.some(f=>f.size>3200000)||files.reduce((n,f)=>n+f.size,0)>3200000)throw Error(t("أقصى حجم إجمالي للمرفقات 3.2 ميجابايت","Attachments cannot exceed 3.2 MB in total"));
 return Promise.all(files.map(async f=>({name:f.name,mime:f.type,data:await new Promise<string>((resolve,reject)=>{const r=new FileReader();r.onload=()=>resolve(String(r.result));r.onerror=reject;r.readAsDataURL(f)})})));
}
function Person({initial,initialName}:{initial?:string;initialName?:string}){
 const t=useFleetText(),[selected,setSelected]=useState(initial??""),[name,setName]=useState(initialName);
 const [term,setTerm]=useState(""),q=useDebounced(term);
 const people=useData<Row[]>("vehicles/people?q="+encodeURIComponent(q));
 return <label className="fleet-field">{t("إسناد إلى","Assign to")}
   <SearchSelect name="assignee" value={selected} onSearch={setTerm} loading={term!==q||(!people.error&&!people.data)}
     onChange={e=>{setSelected(e.target.value);setName(people.data?.find(p=>p.id===e.target.value)?.name)}}>
     <option value="">{t("بدون إسناد","Unassigned")}</option>
     {selected&&!people.data?.some(p=>p.id===selected)&&<option value={selected}>{name??"…"}</option>}
     {people.data?.map(p=><option key={p.id} value={p.id}>{p.name}</option>)}
   </SearchSelect>
   {people.error&&<span role="alert">{t("تعذر تحميل الأسماء","Could not load names")}</span>}
 </label>;
}
function FileField({title,required=false,multiple=false,accept}:{title:string;required?:boolean;multiple?:boolean;accept:string}){
 const t=useFleetText();
 const [names,setNames]=useState("");
 return <div className="fleet-upload fleet-form-full">
  <span className="fleet-field-title">{title}{required?"":t(" · اختياري"," · optional")}</span>
  <label className="fleet-upload-button"><input type="file" name="files" required={required} multiple={multiple} accept={accept} onChange={event=>setNames(Array.from(event.currentTarget.files||[]).map(file=>file.name).join("، "))}/><span className="fleet-upload-icon" aria-hidden="true">↑</span><span><b>{names||t("اختيار ملف","Choose file")}</b><small>{names?t("تم اختيار المرفق","Attachment selected"):t("صورة أو PDF","Image or PDF")}</small></span></label>
 </div>;
}
export function Vehicles({standalone=false}:{standalone?:boolean}){
 const t=useFleetText(),{locale}=useWorkspace(),{states,kinds,categories}=vehicleLabels(locale==="ar");
 const manager=useSession().user.role!=="employee";
 const [state,filter]=useState("all"),[page,setPage]=useState(1),[historyPage,setHistoryPage]=useState(1),[archived,setArchived]=useState(false),[id,select]=useState(""),[mode,setMode]=useState(""),[category,choose]=useState("tires"),[fault,error]=useState(""),[busy,saving]=useState(false);
 const dialogRef=useRef<HTMLFormElement>(null);
 const list=useData("vehicles?state="+state+"&page="+page+"&archived="+(archived?"archived":"active")),history=useData<Row[]>(id?"vehicles/"+id+"/events?page="+historyPage:null);
 const car=list.data?.rows.find((x:Row)=>x.id===id);
 useEffect(()=>{
  if(!mode)return;
  const previousOverflow=document.body.style.overflow;
  document.body.style.overflow="hidden";
  dialogRef.current?.querySelector<HTMLElement>('input:not([type="hidden"],.picker-value),.picker-trigger,textarea')?.focus();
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
   const files=await attachments(f,t);
   if(mode==="new")await api("vehicles","POST",{...v,km:Number(v.km),oil_notice:Number(v.oil_notice),insurance_notice:Number(v.insurance_notice),oil_interval:Number(v.oil_interval),oil_km:v.oil_km?Number(v.oil_km):null,assignee:v.assignee||null,contract:files[0]});
   else if(mode==="edit")await api("vehicles/"+id+"/edit","POST",{make:v.make,model:v.model,plate:v.plate,vin:v.vin,contract:files[0]});
   else if(mode==="archive")await api("vehicles/"+id+"/archive","POST",{archived:!car.archived_at});
   else if(mode==="delete"){await api("vehicles/"+id+"/delete","POST",{confirm_plate:v.confirm_plate});select("");}
   else if(mode==="mileage")await api("vehicles/"+id+"/mileage","POST",{km:Number(v.km),oil_km:v.oil_km?Number(v.oil_km):null});
   else if(mode==="assignment")await api("vehicles/"+id+"/assignment","POST",{assignee:v.assignee||null});
   else if(mode==="settings")await api("vehicles/"+id+"/settings","POST",{insurer:v.insurer,insurance_end:v.insurance_end,oil_notice:Number(v.oil_notice),insurance_notice:Number(v.insurance_notice),oil_interval:Number(v.oil_interval)});
   else if(mode.startsWith("review:"))await api("vehicles/"+id+"/review","POST",{event:mode.slice(7),response:v.response});
   else await api("vehicles/"+id+"/events","POST",{...v,kind:mode,id:v.request_id,files,km:v.km?Number(v.km):undefined,cost:v.cost?Number(v.cost):undefined});
   setMode("");list.reload();history.reload();
  }catch(e){error(e instanceof Error?e.message:t("تعذر الحفظ","Could not save"))}finally{saving(false)}
 }
 const reset=(s:string)=>{setMode(s);error("");choose("tires")};
 const view=<div className="fleet"><header><Breadcrumb title={t("السيارات","Vehicles")} home={manager?"/admin":"/"}/>{manager&&<button onClick={()=>reset("new")}>{t("إضافة سيارة","Add vehicle")}</button>}</header>
 {manager&&<div className="fleet-stats"><button aria-pressed={archived} onClick={()=>{setArchived(!archived);setPage(1);select("");reset("")}}>{t("المؤرشفة","Archived")}</button>{["ok","near","late"].map(k=><button key={k} data-state={k} aria-pressed={state===k} onClick={()=>{filter(k===state?"all":k);setPage(1);select("");reset("")}}>{states[k]} <b>{list.data?(list.data.counts[k]??0):"—"}</b></button>)}</div>}
 {list.error&&<p role="alert">{list.error}</p>}
 {!list.data&&!list.error?<Busy/>:<div className="fleet-table"><table><thead><tr><th>{t("السيارة","Vehicle")}</th><th>{t("اللوحة","Plate")}</th><th>{t("المسند إليه","Assigned to")}</th><th>{t("الحالة","Status")}</th></tr></thead><tbody>{list.data?.rows.map((v:Row)=><tr key={v.id}><td><button onClick={()=>{select(v.id);setHistoryPage(1);reset("")}}>{v.make} {v.model}</button></td><td>{v.plate}</td><td>{v.assignee_name||"—"}</td><td><span data-state={v.state}>{states[v.state]}</span></td></tr>)}</tbody></table></div>}
 {list.data?.rows.length===0&&<p>{t("لا توجد سيارات مطابقة","No matching vehicles")}</p>}
 {(page>1||list.data?.more)&&<div><button disabled={page===1} onClick={()=>setPage(page-1)}>{t("السابق","Previous")}</button><button disabled={!list.data?.more} onClick={()=>setPage(page+1)}>{t("التالي","Next")}</button></div>}
 {car&&<section><h2>{car.make} {car.model} · {car.plate}{car.archived_at?t(" · مؤرشفة"," · Archived"):""}</h2><p>{t("رقم الهيكل ","VIN ")}{car.vin}{t(" · التأمين "," · Insurer ")}{car.insurer}{t(" حتى "," until ")}{car.insurance_end}</p><p>{t("العداد ","Mileage ")}{car.km}{t(" كم · التغيير القادم "," km · Next change ")}{car.oil_km==null?t("غير محدد","Not set"):car.oil_km+car.oil_interval}{t(" · موعد القراءة "," · Next reading ")}{car.reading_due}</p>
 {manager&&car.contract_name&&<a href={"/api/v1/vehicles/"+id+"/contract"} target="_blank" rel="noopener">{t("عرض العقد","View contract")}</a>}
 <div className="fleet-actions">{["reading","maintenance","fault","accident",...(manager?["edit","oil","mileage","assignment","settings","archive","delete"]:[])].map(k=><button key={k} onClick={()=>reset(k)}>{k==="archive"&&car.archived_at?kinds.restore:kinds[k]||t("إعدادات السيارة","Vehicle settings")}</button>)}</div></section>}
 {mode&&(mode==="new"||car)&&<div className="fleet-modal-backdrop" role="presentation" onMouseDown={event=>{if(event.target===event.currentTarget&&!busy)reset("")}}><form ref={dialogRef} key={mode+id} className="fleet-modal" role="dialog" aria-modal="true" aria-labelledby="fleet-form-title" tabIndex={-1} onSubmit={submit}>
 <header className="fleet-modal-head"><h2 id="fleet-form-title">{mode==="new"?t("إضافة سيارة","Add vehicle"):mode==="archive"&&car?.archived_at?kinds.restore:kinds[mode]||t("تحديث السيارة","Update vehicle")}</h2><button type="button" className="fleet-modal-close" aria-label={t("إغلاق","Close")} disabled={busy} onClick={()=>reset("")}>×</button></header>
 {["new","edit"].includes(mode)&&<div className="fleet-form-grid">
  {[["make",t("نوع السيارة","Make")],["model",t("الموديل","Model")],["plate",t("رقم اللوحة","License plate")],["vin",t("رقم الهيكل","VIN")]].map(([name,title])=><Field key={name} name={name} title={title} value={mode==="edit"?car[name]:undefined}/>)}
  {mode==="new"&&<><Field name="km" title={t("العداد الحالي","Current mileage")} type="number"/><Field name="oil_km" title={t("عداد آخر تغيير زيت","Mileage at last oil change")} type="number" required={false}/></>}
 </div>}
 {mode==="archive"&&<p>{car.archived_at?t("سيتم إلغاء أرشفة السيارة وعودتها للقائمة والتنبيهات.","The vehicle will be restored to the list and alerts."):t("سيتم إخفاء السيارة من القائمة وإيقاف تنبيهاتها، مع الاحتفاظ بسجلها. يمكنك إلغاء الأرشفة لاحقاً.","The vehicle will be hidden and its alerts stopped, keeping its history. You can restore it later.")}</p>}
 {mode==="delete"&&<><p role="alert">{t("حذف نهائي لا يمكن التراجع عنه، وسيُحذف سجل السيارة ومرفقاتها. اكتب رقم اللوحة للتأكيد: ","Permanent deletion that cannot be undone, including history and attachments. Type the plate to confirm: ")}{car.plate}</p><Field name="confirm_plate" title={t("رقم اللوحة","License plate")}/></>}
 {["new","settings"].includes(mode)&&<div className="fleet-form-grid">
  <Field name="insurer" title={t("شركة التأمين","Insurer")} value={mode==="settings"?car.insurer:undefined}/><Field name="insurance_end" title={t("انتهاء التأمين","Insurance expiry")} type="date" value={mode==="settings"?car.insurance_end:undefined}/>
  <Field name="oil_interval" title={t("فترة تغيير الزيت بالكيلومتر","Oil change interval (km)")} type="number" value={mode==="settings"?car.oil_interval:5000}/><Field name="oil_notice" title={t("تنبيه الزيت قبل (كم)","Oil reminder (km ahead)")} type="number" value={mode==="settings"?car.oil_notice:200}/>
  <Field name="insurance_notice" title={t("تنبيه التأمين قبل (أيام)","Insurance reminder (days ahead)")} type="number" value={mode==="settings"?car.insurance_notice:30}/>
 </div>}
 {["new","assignment"].includes(mode)&&<Person initialName={mode==="assignment"?car.assignee_name:undefined} initial={mode==="assignment"?car.assignee:undefined}/>}
 {mode==="mileage"&&<div className="fleet-form-grid"><Field name="km" title={t("قراءة العداد الصحيحة","Correct odometer reading")} type="number" value={car.km}/><Field name="oil_km" title={t("عداد آخر تغيير زيت","Mileage at last oil change")} type="number" required={false} value={car.oil_km??undefined}/></div>}
 {["reading","oil"].includes(mode)&&<div className="fleet-form-grid"><Field name="km" title={t("قراءة العداد","Odometer reading")} type="number"/>{mode==="oil"&&<><Field name="date" title={t("تاريخ التغيير","Change date")} type="date"/><Field name="oil_type" title={t("نوع الزيت","Oil type")}/><Field name="cost" title={t("التكلفة","Cost")} type="number"/></>}</div>}
 {mode==="maintenance"&&<div className="fleet-form-grid"><label className="fleet-field"><span>{t("نوع الصيانة","Maintenance type")}</span><SearchSelect name="category" value={category} onChange={e=>choose(e.target.value)}>{Object.entries(categories).map(([k,l])=><option value={k} key={k}>{l}</option>)}</SearchSelect></label>{category==="other"&&<Field name="other" title={t("نوع الصيانة الآخر","Other maintenance type")}/>}</div>}
 {["maintenance","fault","accident"].includes(mode)&&<label className="fleet-field fleet-form-full"><span>{t("التفاصيل","Details")}</span><textarea required name="description" maxLength={2000}/></label>}
 {mode.startsWith("review:")&&<Field name="response" title={t("رد الإدارة","Management response")}/>}
 {["new","edit","reading","oil","maintenance","fault","accident"].includes(mode)&&<FileField title={["new","edit"].includes(mode)?t("عقد السيارة","Vehicle contract"):mode==="reading"?t("صورة العداد","Odometer photo"):mode==="oil"?t("فاتورة الزيت","Oil invoice"):t("صور مرفقة","Photos")} required={["reading","oil"].includes(mode)} multiple={["fault","accident"].includes(mode)} accept={["new","edit","oil"].includes(mode)?"application/pdf,image/jpeg,image/png,image/webp":"image/jpeg,image/png,image/webp"}/>}
 <input type="hidden" name="request_id" defaultValue={crypto.randomUUID()}/><div className="fleet-modal-actions"><button type="submit" disabled={busy}>{busy?t("جارٍ الحفظ…","Saving…"):t("حفظ","Save")}</button> <button type="button" disabled={busy} onClick={()=>reset("")}>{t("إلغاء","Cancel")}</button></div>{fault&&<p role="alert">{fault}</p>}</form></div>}
 {car&&history.data?.map(r=><article key={r.id}><b>{kinds[r.kind]} · {String(r.created_at).slice(0,10)}</b><p>{[r.details.description,r.details.category&&categories[r.details.category],r.details.other,r.details.km!=null?r.details.km+t(" كم"," km"):"",r.details.oil_type,r.details.cost!=null?r.details.cost+t(" ر.س"," SAR"):"",r.response].filter(Boolean).join(" · ")}</p>{r.files.map((f:string,i:number)=><a key={f} href={"/api/v1/vehicles/"+id+"/files/"+f} target="_blank" rel="noopener">{t("مرفق ","Attachment ")}{i+1} </a>)}{manager&&r.status==="open"&&<button onClick={()=>reset("review:"+r.id)}>{t("الرد وإغلاق الطلب","Respond and close request")}</button>}</article>)}{(historyPage>1||history.data?.length===30)&&<div><button disabled={historyPage===1} onClick={()=>setHistoryPage(historyPage-1)}>{t("أحداث أحدث","Newer events")}</button><button disabled={history.data?.length!==30} onClick={()=>setHistoryPage(historyPage+1)}>{t("أحداث أقدم","Older events")}</button></div>}</div>;
 return standalone&&manager?<AdminLayout>{view}</AdminLayout>:view;
}
