"use client";
import { SearchSelect } from "./search-select";
import {useWorkspace} from "./workspace";
import {AdminLayout, Busy, useDebounced} from "./admin-ui";
import { Breadcrumb } from "./common";
import {useEffect,useRef,useState,type FormEvent,type KeyboardEvent as ReactKeyboardEvent,type ClipboardEvent as ReactClipboardEvent} from "react";
import {api,ApiError,useData,usePrefetch,type Row} from "../lib/client";
import {useSession} from "./session";
import {Archive,Car,Eye,FileText,Gauge,Pencil,Plus,RotateCcw,Search,MoreHorizontal,Settings,Trash2,TriangleAlert,Upload,UserRound,Wrench,X} from "lucide-react";
import "./requests-ui.css";
import "./vehicles.css";

function vehicleLabels(ar:boolean){
const states:Record<string,string>={all:"الكل",ok:"سليم",near:"قرب",late:"متأخر",unknown:"تحتاج بيانات"};
const kinds:Record<string,string>={reading:"قراءة العداد",oil:"تغيير زيت",maintenance:"طلب صيانة",fault:"بلاغ عطل",accident:"بلاغ حادث",assignment:"إسناد",mileage:"تصحيح العداد",edit:"تعديل بيانات السيارة",archive:"أرشفة السيارة",restore:"إلغاء الأرشفة",delete:"حذف السيارة",settings:"إعدادات السيارة",created:"إضافة السيارة"};
const categories:Record<string,string>={tires:"كفرات",battery:"بطارية",brakes:"فرامل",oil:"زيت",other:"أخرى"};
return ar?{states,kinds,categories}:{
  states:{all:"All",ok:"Good",near:"Due soon",late:"Overdue",unknown:"Missing data"} as Record<string,string>,
  kinds:{reading:"Odometer reading",oil:"Oil change",maintenance:"Maintenance",fault:"Report issue",accident:"Report accident",assignment:"Assignment",mileage:"Correct mileage",edit:"Edit vehicle",archive:"Archive vehicle",restore:"Restore vehicle",delete:"Delete vehicle",settings:"Vehicle settings",created:"Vehicle added"} as Record<string,string>,
  categories:{tires:"Tires",battery:"Battery",brakes:"Brakes",oil:"Oil",other:"Other"} as Record<string,string>
 };
}
function useFleetText(){
 const {locale}=useWorkspace();
 return (arabic:string,english:string)=>locale==="ar"?arabic:english;
}
const actionIcons:Record<string,typeof Car>={reading:Gauge,maintenance:Wrench,fault:TriangleAlert,accident:Car,edit:Pencil,oil:Gauge,mileage:Gauge,assignment:UserRound,settings:Settings,archive:Archive,delete:Trash2};
function Field({name,title,type="text",required=true,value,dir}:{name:string;title:string;type?:string;required?:boolean;value?:string|number;dir?:string}){
 return <label className="fleet-field"><span title={title}>{title}</span><input name={name} type={type} required={required} defaultValue={value} dir={dir} min={type==="number"?0:undefined} step={name==="cost"?"0.01":undefined}/></label>;
}
function plateParts(plate:string){
 const letters=(plate.match(/[A-Za-z\u0600-\u06FF]/g)||[]).slice(0,3);
 const digits=(plate.replace(/[٠-٩]/g,d=>String("٠١٢٣٤٥٦٧٨٩".indexOf(d))).match(/[0-9]/g)||[]).slice(0,4);
 return {letters,digits};
}
function PlateBoxes({plate,small=false}:{plate:string;small?:boolean}){
 const {letters,digits}=plateParts(plate||"");
 if(!letters.length&&!digits.length)return <span className="fleet-plate-empty">—</span>;
 return <span className={"fleet-plate"+(small?" is-small":"")} dir="ltr" aria-label={plate}>
  {letters.map((c,i)=><span key={"l"+i}>{c}</span>)}
  {letters.length>0&&digits.length>0&&<i aria-hidden="true"/>}
  {digits.map((c,i)=><span key={"d"+i}>{c}</span>)}
 </span>;
}
function PlateInput({name,title,initial}:{name:string;title:string;initial?:string}){
 const t=useFleetText();
 const start=plateParts(initial||"");
 const [cells,setCells]=useState<string[]>([...start.letters,...Array(3-start.letters.length).fill(""),...start.digits,...Array(4-start.digits.length).fill("")]);
 const refs=useRef<(HTMLInputElement|null)[]>([]);
 const value=[cells.slice(0,3).join(""),cells.slice(3).join("")].filter(Boolean).join(" ");
 const clean=(index:number,raw:string)=>{
  const ch=raw.replace(/[٠-٩]/g,d=>String("٠١٢٣٤٥٦٧٨٩".indexOf(d))).slice(-1);
  if(index<3)return /[A-Za-z\u0600-\u06FF]/.test(ch)?ch.toUpperCase():"";
  return /[0-9]/.test(ch)?ch:"";
 };
 const setCell=(index:number,raw:string)=>{
  const ch=clean(index,raw);
  setCells(prev=>{const next=[...prev];next[index]=ch;return next;});
  if(ch&&index<6)refs.current[index+1]?.focus();
 };
 const onKey=(index:number,event:ReactKeyboardEvent<HTMLInputElement>)=>{
  if(event.key==="Backspace"&&!cells[index]&&index>0){event.preventDefault();refs.current[index-1]?.focus();}
  if(event.key==="ArrowLeft"&&index<6)refs.current[index+1]?.focus();
  if(event.key==="ArrowRight"&&index>0)refs.current[index-1]?.focus();
 };
 const onPaste=(event:ReactClipboardEvent<HTMLInputElement>)=>{
  event.preventDefault();
  const {letters,digits}=plateParts(event.clipboardData.getData("text"));
  setCells([...letters,...Array(3-letters.length).fill(""),...digits,...Array(4-digits.length).fill("")]);
  refs.current[Math.min(6,letters.length+digits.length)]?.focus();
 };
 return <div className="fleet-field fleet-plate-field">
  <span>{title}</span>
  <div className="fleet-plate-input" dir="ltr" role="group" aria-label={title}>
   {cells.map((cell,index)=><span key={index} className="fleet-plate-cell-wrap">
    {index===3&&<i aria-hidden="true"/>}
    <input ref={el=>{refs.current[index]=el;}} value={cell}
     inputMode={index<3?"text":"numeric"} autoComplete="off" autoCapitalize="characters"
     aria-label={(index<3?t("حرف","Letter"):t("رقم","Digit"))+" "+(index<3?index+1:index-2)}
     placeholder={index<3?"A":"0"}
     onChange={event=>setCell(index,event.target.value)}
     onKeyDown={event=>onKey(index,event)} onPaste={onPaste}
     onFocus={event=>event.target.select()}/>
   </span>)}
  </div>
  <input type="hidden" name={name} value={value}/>
  <small>{t("حتى 3 حروف و4 أرقام في صف واحد — مش لازم تكمّلهم كلهم","Up to 3 letters and 4 digits in one row — you do not need to fill them all")}</small>
 </div>;
}
async function attachments(form:FormData,t:(a:string,b:string)=>string){
 const files=form.getAll("files").filter((f):f is File=>f instanceof File&&f.size>0);
 if(files.length>4 || files.some(f=>f.size>3200000)||files.reduce((n,f)=>n+f.size,0)>3200000)throw Error(t("أقصى حجم إجمالي للمرفقات 3.2 ميجابايت","Attachments cannot exceed 3.2 MB in total"));
 return Promise.all(files.map(async f=>({name:f.name,mime:f.type,data:await new Promise<string>((resolve,reject)=>{const r=new FileReader();r.onload=()=>resolve(String(r.result));r.onerror=reject;r.readAsDataURL(f)})})));
}
function Person({initial,initialName}:{initial?:string;initialName?:string}){
 const t=useFleetText(),[selected,setSelected]=useState(initial??""),[name,setName]=useState(initialName);
 const [menuOpen,setMenuOpen]=useState(false);
 const [term,setTerm]=useState(""),q=useDebounced(term);
 const people=useData<Row[]>("vehicles/people?q="+encodeURIComponent(q));
 return <label className="fleet-field"><span>{t("إسناد إلى","Assign to")}</span>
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
  <label className="fleet-upload-button"><input type="file" name="files" required={required} multiple={multiple} accept={accept} onChange={event=>setNames(Array.from(event.currentTarget.files||[]).map(file=>file.name).join("، "))}/><Upload size={20} aria-hidden="true"/><span><b>{names||t("اختيار ملف","Choose file")}</b><small>{names?t("تم اختيار المرفق","Attachment selected"):t("صورة أو PDF — حتى 3.2 ميجابايت","Image or PDF — up to 3.2 MB")}</small></span></label>
 </div>;
}
export function Vehicles({standalone=false}:{standalone?:boolean}){
 const t=useFleetText(),{locale}=useWorkspace(),{states,kinds,categories}=vehicleLabels(locale==="ar");
 const sessionUser=useSession().user,manager=sessionUser.role==="owner"||(sessionUser.admin_permissions??[]).includes("vehicles");
 const [state,filter]=useState("all"),[page,setPage]=useState(1),[historyPage,setHistoryPage]=useState(1),[archived,setArchived]=useState(false),[id,select]=useState(""),[mode,setMode]=useState(""),[category,choose]=useState("tires"),[fault,error]=useState(""),[busy,saving]=useState(false);
 const [menuOpen,setMenuOpen]=useState(false);
 const [term,setTerm]=useState(""),q=useDebounced(term);
 const dialogRef=useRef<HTMLFormElement>(null);
 const listPath=(tab:string,at:number)=>"vehicles?state="+(tab==="archived"?"all":tab)+"&page="+at+"&archived="+(tab==="archived"?"archived":"active")+"&q="+encodeURIComponent(q);
 const prefetch=usePrefetch(),tab=archived?"archived":state;
 const list=useData(listPath(tab,page)),history=useData<Row[]>(id?"vehicles/"+id+"/events?page="+historyPage:null);
 // The last answer stays on screen while the next one loads, so nothing jumps.
 const lastList=useRef<any>(null),lastCar=useRef<Row|undefined>(undefined);
 if(list.data)lastList.current=list.data;
 const shown:any=list.data??lastList.current;
 const found:Row|undefined=list.data?.rows.find((x:Row)=>x.id===id);
 if(found)lastCar.current=found;
 const car:any=found??(!list.data&&lastCar.current?.id===id?lastCar.current:undefined);
 useEffect(()=>{
  if(manager&&list.data)for(const other of ["all","ok","near","late","unknown","archived"])if(other!==tab)prefetch(listPath(other,1));
 },[list.data]);
 const [phone,setPhone]=useState(false);
 useEffect(()=>{
  const mq=window.matchMedia("(max-width:640px)"),update=()=>setPhone(mq.matches);
  update();mq.addEventListener("change",update);
  return()=>mq.removeEventListener("change",update);
 },[]);
 const assignedTotal=list.data?Object.values(list.data.counts||{}).reduce((sum:number,n:any)=>sum+(Number(n)||0),0):null;
 const singleVehicle=!manager&&phone&&!q&&assignedTotal===1&&list.data?.rows.length===1;
 const decidingSingle=!manager&&phone&&!list.data&&!list.error;
 useEffect(()=>{
  if(singleVehicle&&list.data?.rows[0]&&id!==list.data.rows[0].id)select(list.data.rows[0].id);
 },[singleVehicle,list.data,id]);
 useEffect(()=>{
  if(mode)dialogRef.current?.querySelector<HTMLElement>('input:not([type="hidden"],.picker-value),.picker-trigger,textarea')?.focus();
 },[mode]);
 const viewing=!!car&&!singleVehicle;
 useEffect(()=>{
  if(!mode&&!viewing)return;
  const previousOverflow=document.body.style.overflow;
  document.body.style.overflow="hidden";
  return()=>{document.body.style.overflow=previousOverflow};
 },[mode,viewing]);
 useEffect(()=>{
  if(mode||menuOpen||!viewing)return;
  const closeOnEscape=(event:KeyboardEvent)=>{if(event.key==="Escape")select("");};
  window.addEventListener("keydown",closeOnEscape);
  return()=>window.removeEventListener("keydown",closeOnEscape);
 },[mode,menuOpen,viewing]);
 useEffect(()=>{
  if(!mode)return;
  const closeOnEscape=(event:KeyboardEvent)=>{if(event.key==="Escape"&&!busy){setMode("");error("")}};
  window.addEventListener("keydown",closeOnEscape);
  return()=>window.removeEventListener("keydown",closeOnEscape);
 },[mode,busy]);
 const fieldNames:Record<string,string>={make:t("نوع السيارة","Make"),model:t("الموديل","Model"),color:t("لون السيارة","Vehicle color"),plate:t("رقم اللوحة","License plate"),confirm_plate:t("رقم اللوحة للتأكيد","Plate confirmation"),vin:t("رقم الهيكل","VIN"),insurer:t("شركة التأمين","Insurer"),insurance_end:t("انتهاء التأمين","Insurance expiry"),oil_interval:t("فترة تغيير الزيت","Oil change interval"),oil_notice:t("تنبيه الزيت","Oil reminder"),insurance_notice:t("تنبيه التأمين","Insurance reminder"),oil_km:t("عداد آخر تغيير زيت","Mileage at last oil change"),km:t("قراءة العداد","Odometer reading"),assignee:t("الإسناد إلى","Assign to"),contract:t("عقد السيارة","Vehicle contract"),description:t("التفاصيل","Details"),response:t("رد الإدارة","Management response"),category:t("نوع الصيانة","Maintenance type"),other:t("نوع الصيانة الآخر","Other maintenance type"),oil_type:t("نوع الزيت","Oil type"),cost:t("التكلفة","Cost"),date:t("التاريخ","Date"),files:t("المرفقات","Attachments")};
 const describeError=(e:unknown)=>{
  if(e instanceof ApiError){
   if(e.code==="invalid_fields"&&e.fields.length)return t("راجع الحقول دي: ","Please check these fields: ")+e.fields.map(f=>fieldNames[f.split(".")[0]]||f).join(t("، ",", "));
   const known:Record<string,string>={invalid_mileage:t("قراءة العداد مش منطقية: لازم تكون أكبر من أو تساوي عداد آخر تغيير زيت، ومش أقل من القراءة الحالية.","The odometer reading does not make sense: it must be at least the mileage at the last oil change and not below the current reading."),mileage_jump_too_large:t("القراءة أكبر من الحالية بأكتر من 10,000 كم — راجع الرقم، يمكن فيه صفر زيادة.","The reading is over 10,000 km above the current one — check for an extra zero."),invalid_assignee:t("الموظف المختار للإسناد غير متاح — اختر موظفاً آخر أو اتركها بدون إسناد.","The selected employee is not available — pick another or leave unassigned."),invalid_attachment:t("المرفق غير مقبول — لازم يكون صورة JPG/PNG/WebP أو PDF.","The attachment is not accepted — use a JPG/PNG/WebP image or PDF."),plate_confirmation_mismatch:t("رقم اللوحة اللي كتبته مش مطابق للوحة السيارة — راجعه وحاول تاني.","The plate you entered does not match this vehicle — check it and try again."),vehicle_archived:t("السيارة مؤرشفة — ألغِ الأرشفة الأول عشان تقدر تعدّل عليها.","This vehicle is archived — restore it first to make changes."),forbidden:t("مش مسموح لك بالإجراء ده.","You are not allowed to do this."),not_found:t("السيارة مش موجودة — يمكن اتحذفت. حدّث الصفحة.","Vehicle not found — it may have been deleted. Refresh the page.")};
   if(known[e.code])return known[e.code];
  }
  return e instanceof Error&&e.message&&!e.message.includes("_")?e.message:t("تعذر الحفظ — راجع البيانات وحاول تاني","Could not save — check the data and try again");
 };
 async function submit(e:FormEvent<HTMLFormElement>){
  e.preventDefault();if(busy)return;const f=new FormData(e.currentTarget),v=Object.fromEntries(f);
  if(["new","edit"].includes(mode)&&!String(v.plate||"").trim()){error(t("اكتب رقم اللوحة: حرف واحد على الأقل أو رقم واحد على الأقل.","Enter the plate: at least one letter or one digit."));return;}
  if(mode==="delete"&&!String(v.confirm_plate||"").trim()){error(t("اكتب رقم اللوحة في المربعات للتأكيد قبل الحذف.","Enter the plate in the boxes to confirm before deleting."));return;}
  if(mode==="new"&&v.oil_km&&Number(v.km)<Number(v.oil_km)){error(t("العداد الحالي أقل من عداد آخر تغيير زيت — راجع الرقمين.","Current mileage is below the mileage at the last oil change — check both numbers."));return;}
  saving(true);error("");
  try{
   const files=await attachments(f,t);
   if(mode==="new")await api("vehicles","POST",{make:v.make,model:v.model,color:v.color||null,plate:v.plate,vin:v.vin,insurer:v.insurer,insurance_end:v.insurance_end,km:Number(v.km),oil_notice:Number(v.oil_notice),insurance_notice:Number(v.insurance_notice),oil_interval:Number(v.oil_interval),oil_km:v.oil_km?Number(v.oil_km):null,assignee:v.assignee||null,contract:files[0]});
   else if(mode==="edit")await api("vehicles/"+id+"/edit","POST",{make:v.make,model:v.model,color:v.color||null,plate:v.plate,vin:v.vin,contract:files[0]});
   else if(mode==="archive")await api("vehicles/"+id+"/archive","POST",{archived:!car.archived_at});
   else if(mode==="delete"){await api("vehicles/"+id+"/delete","POST",{confirm_plate:v.confirm_plate});select("");}
   else if(mode==="mileage")await api("vehicles/"+id+"/mileage","POST",{km:Number(v.km),oil_km:v.oil_km?Number(v.oil_km):null});
   else if(mode==="assignment")await api("vehicles/"+id+"/assignment","POST",{assignee:v.assignee||null});
   else if(mode==="settings")await api("vehicles/"+id+"/settings","POST",{insurer:v.insurer,insurance_end:v.insurance_end,oil_notice:Number(v.oil_notice),insurance_notice:Number(v.insurance_notice),oil_interval:Number(v.oil_interval)});
   else if(mode.startsWith("review:"))await api("vehicles/"+id+"/review","POST",{event:mode.slice(7),response:v.response});
   else await api("vehicles/"+id+"/events","POST",{...v,kind:mode,id:v.request_id,files,km:v.km?Number(v.km):undefined,cost:v.cost?Number(v.cost):undefined});
   setMode("");list.reload();history.reload();
  }catch(e){error(describeError(e))}finally{saving(false)}
 }
 const reset=(s:string)=>{setMode(s);error("");choose("tires");setMenuOpen(false)};
 const open=(v:Row)=>{select(v.id);setHistoryPage(1);reset("")};
 const pill=(v:Row)=><span className="fleet-pill" data-state={v.archived_at?"archived":v.state}>{v.archived_at?t("مؤرشفة","Archived"):states[v.state]}</span>;
 const nextOil=(v:Row)=>{
  if(v.oil_km==null)return "—";
  const left=v.oil_km+v.oil_interval-v.km;
  return <span className={"fleet-due"+(left<=0?" is-late":left<=v.oil_notice?" is-near":"")}>{left<=0?t("متأخر ","Overdue ")+fmt(-left):t("باقي ","In ")+fmt(left)} {t("كم","km")}</span>;
 };
 const insurance=(v:Row)=>v.insurance_end&&v.insurance_end!=="2099-12-31"?<bdi dir="ltr">{v.insurance_end}</bdi>:"—";
 const tabs=["all","ok","near","late","unknown","archived"];
 const count=(k:string)=>!shown?"":k==="archived"?shown.archived_count:k==="all"?Object.values(shown.counts||{}).reduce((sum:number,n:any)=>sum+(Number(n)||0),0):shown.counts[k]??0;
 const showTab=(k:string)=>{setArchived(k==="archived");filter(k==="archived"?"all":k);setPage(1);select("")};
 const fmt=(n:unknown)=>typeof n==="number"?n.toLocaleString("en-US"):String(n??"—");
 const when=(v:unknown)=>v?new Intl.DateTimeFormat(locale==="ar"?"ar-EG-u-nu-latn":"en-GB",{timeZone:"Asia/Riyadh",day:"numeric",month:"long",year:"numeric",hour:"numeric",minute:"2-digit"}).format(new Date(String(v))):"";
 const eventLines=(r:Row):string[]=>{
  const d=r.details||{},lines:string[]=[];
  const none=t("بدون إسناد","Unassigned");
  if(r.kind==="assignment")lines.push(t("من: ","From: ")+(r.from_name||none),t("إلى: ","To: ")+(r.to_name||none));
  else if(r.kind==="created"){
   lines.push(t("اللوحة: ","Plate: ")+d.plate);
   if(manager)lines.push(t("رقم الهيكل: ","VIN: ")+d.vin,t("التأمين: ","Insurance: ")+d.insurer+t(" حتى "," until ")+d.insurance_end);
   lines.push(t("العداد عند الإضافة: ","Mileage when added: ")+fmt(d.km)+t(" كم"," km")+(d.oil_km!=null?t(" · آخر تغيير زيت عند "," · last oil change at ")+fmt(d.oil_km)+t(" كم"," km"):""));
   lines.push(t("الإسناد عند الإضافة: ","Assigned when added: ")+(r.assignee_name||none));
   if(d.contract)lines.push(t("تم إرفاق عقد السيارة","Vehicle contract attached"));
  }
  else if(r.kind==="edit"||r.kind==="settings"){
   const labels:Record<string,string>={make:t("نوع السيارة","Make"),model:t("الموديل","Model"),color:t("لون السيارة","Vehicle color"),plate:t("اللوحة","Plate"),vin:t("رقم الهيكل","VIN"),insurer:t("شركة التأمين","Insurer"),insurance_end:t("انتهاء التأمين","Insurance expiry"),oil_interval:t("فترة تغيير الزيت (كم)","Oil interval (km)"),oil_notice:t("تنبيه الزيت قبل (كم)","Oil reminder (km)"),insurance_notice:t("تنبيه التأمين قبل (أيام)","Insurance reminder (days)")};
   for(const k of Object.keys(labels))if(d.from&&d.to&&String(d.from[k]??"")!==String(d.to[k]??""))lines.push(labels[k]+": "+(d.from[k]??"—")+" ← "+(d.to[k]??"—"));
   if(d.contract_replaced)lines.push(t("تم استبدال عقد السيارة","Vehicle contract replaced"));
   if(!lines.length)lines.push(t("تم الحفظ بدون تغيير في البيانات","Saved with no data changes"));
  }
  else if(r.kind==="reading"){
   if(d.correction)lines.push(t("تصحيح العداد من ","Mileage corrected from ")+fmt(d.from_km)+t(" إلى "," to ")+fmt(d.km)+t(" كم"," km"));
   else lines.push(t("قراءة العداد: ","Odometer reading: ")+fmt(d.km)+t(" كم"," km"));
   if(d.oil_km!=null)lines.push(t("عداد آخر تغيير زيت: ","Mileage at last oil change: ")+fmt(d.oil_km)+t(" كم"," km"));
  }
  else if(r.kind==="oil"){
   lines.push(t("العداد عند التغيير: ","Mileage at change: ")+fmt(d.km)+t(" كم"," km"));
   if(d.oil_type)lines.push(t("نوع الزيت: ","Oil type: ")+d.oil_type);
   if(d.cost!=null)lines.push(t("التكلفة: ","Cost: ")+fmt(d.cost)+t(" ر.س"," SAR"));
   if(d.date)lines.push(t("تاريخ التغيير: ","Change date: ")+d.date);
  }
  else if(r.kind==="archive"||r.kind==="restore"){
   if(r.assignee_name)lines.push(t("كانت مسندة إلى: ","Was assigned to: ")+r.assignee_name);
  }
  else{
   if(d.category)lines.push(t("النوع: ","Type: ")+(categories[d.category]||d.category)+(d.other?" — "+d.other:""));
   if(d.description)lines.push(d.description);
   if(d.km!=null)lines.push(t("العداد: ","Mileage: ")+fmt(d.km)+t(" كم"," km"));
  }
  return lines;
 };
 useEffect(()=>{
  if(!menuOpen)return;
  const close=(e:MouseEvent)=>{if(!(e.target as HTMLElement).closest(".fleet-menu-wrap"))setMenuOpen(false);};
  const esc=(e:KeyboardEvent)=>{if(e.key==="Escape")setMenuOpen(false);};
  document.addEventListener("mousedown",close);window.addEventListener("keydown",esc);
  return()=>{document.removeEventListener("mousedown",close);window.removeEventListener("keydown",esc);};
 },[menuOpen]);
 const detail=car?<section className="fleet-detail">
   <div className="fleet-detail-head">
    <div className="fleet-detail-title">
     <div><h2>{car.make} {car.model}</h2>
      <span className="fleet-detail-sub"><PlateBoxes plate={car.plate} small/>
       <span className="fleet-pill" data-state={car.archived_at?"archived":car.state}>{car.archived_at?t("مؤرشفة","Archived"):states[car.state]}</span></span></div>
    </div>
    <div className="fleet-icon-actions">{manager&&<>
     <button type="button" className="fleet-icon-btn" title={kinds.edit} aria-label={kinds.edit} onClick={()=>reset("edit")}><Pencil size={18} aria-hidden="true"/></button>
     <button type="button" className="fleet-icon-btn is-delete" title={kinds.delete} aria-label={kinds.delete} onClick={()=>reset("delete")}><Trash2 size={18} aria-hidden="true"/></button>
     <span className="fleet-menu-wrap">
      <button type="button" className="fleet-icon-btn" title={t("المزيد","More")} aria-label={t("المزيد","More")} aria-haspopup="menu" aria-expanded={menuOpen} onClick={()=>setMenuOpen(!menuOpen)}><MoreHorizontal size={18} aria-hidden="true"/></button>
      {menuOpen&&<span className="fleet-menu" role="menu">
       <button type="button" role="menuitem" onClick={()=>reset("mileage")}><Gauge size={16} aria-hidden="true"/>{kinds.mileage}</button>
       <button type="button" role="menuitem" onClick={()=>reset("archive")}>{car.archived_at?<RotateCcw size={16} aria-hidden="true"/>:<Archive size={16} aria-hidden="true"/>}{car.archived_at?kinds.restore:kinds.archive}</button>
      </span>}
     </span></>}
     {!singleVehicle&&<button type="button" className="fleet-icon-btn" title={t("إغلاق","Close")} aria-label={t("إغلاق","Close")} onClick={()=>select("")}><X size={18} aria-hidden="true"/></button>}
    </div>
   </div>
   <dl className="fleet-info">
    {manager&&<><div><dt>{t("المسند إليه","Assigned to")}</dt><dd>{car.assignee_name||"—"}</dd></div>
    <div><dt>{t("رقم الهيكل","VIN")}</dt><dd dir="ltr">{car.vin}</dd></div>
    <div><dt>{t("التأمين","Insurer")}</dt><dd>{car.insurer}</dd></div>
    <div><dt>{t("انتهاء التأمين","Insurance expiry")}</dt><dd>{car.insurance_end}</dd></div></>}
    <div><dt>{t("لون السيارة","Vehicle color")}</dt><dd>{car.color||"—"}</dd></div>
    <div><dt>{t("العداد الحالي","Current mileage")}</dt><dd>{fmt(car.km)} {t("كم","km")}</dd></div>
    <div><dt>{t("تغيير الزيت القادم","Next oil change")}</dt><dd>{car.oil_km==null?t("غير محدد","Not set"):fmt(car.oil_km+car.oil_interval)+" "+t("كم","km")}</dd></div>
    <div><dt>{t("موعد قراءة العداد","Next reading")}</dt><dd>{car.reading_due}</dd></div>
    {manager&&car.contract_name&&<div><dt>{t("العقد","Contract")}</dt><dd><a href={"/api/v1/vehicles/"+id+"/contract"} target="_blank" rel="noopener"><FileText size={15} aria-hidden="true"/>{t("عرض العقد","View contract")}</a></dd></div>}
   </dl>
   <div className="fleet-actions">
    {(manager?["reading","maintenance","fault","accident","oil","assignment","settings"]:["reading","maintenance","fault","accident"]).map(k=>{const Icon=actionIcons[k];return <button key={k} onClick={()=>reset(k)}><Icon size={16} aria-hidden="true"/>{kinds[k]}</button>;})}
   </div>
   <h3 className="fleet-history-title">{t("سجل السيارة","Vehicle history")}</h3>
   <div className="fleet-history">
    {history.data?.length===0&&<p className="fleet-muted">{t("لا توجد أحداث بعد","No events yet")}</p>}
    {history.data?.map(r=><article key={r.id}>
     <span className="fleet-dot" data-state={r.status==="open"?"near":"ok"} aria-hidden="true"/>
     <div>
      <span className="fleet-history-head"><b>{kinds[r.kind]||r.kind}</b>
       <span className="fleet-pill" data-state={r.status==="open"?"near":"ok"}>{r.status==="open"?t("مفتوح","Open"):t("تم","Done")}</span></span>
      <time>{when(r.created_at)}{r.actor_name?t(" · بواسطة "," · by ")+r.actor_name:""}</time>
      {eventLines(r).map((line,i)=><p key={i}>{line}</p>)}
      {r.response&&<p className="fleet-response">{t("رد الإدارة: ","Management response: ")}{r.response}
       {(r.reviewer_name||r.reviewed_at)&&<small>{r.reviewer_name?t("بواسطة ","by ")+r.reviewer_name:""}{r.reviewed_at?" · "+when(r.reviewed_at):""}</small>}</p>}
      <span className="fleet-files">{r.files.map((f:string,i:number)=><a key={f} href={"/api/v1/vehicles/"+id+"/files/"+f} target="_blank" rel="noopener"><FileText size={14} aria-hidden="true"/>{t("مرفق ","Attachment ")}{i+1}</a>)}</span>
      {manager&&r.status==="open"&&<button className="fleet-review" onClick={()=>reset("review:"+r.id)}>{t("الرد وإغلاق الطلب","Respond and close request")}</button>}
     </div>
    </article>)}
   </div>
   {(historyPage>1||history.data?.length===30)&&<div className="fleet-pager"><button disabled={historyPage===1} onClick={()=>setHistoryPage(historyPage-1)}>{t("أحداث أحدث","Newer events")}</button><button disabled={history.data?.length!==30} onClick={()=>setHistoryPage(historyPage+1)}>{t("أحداث أقدم","Older events")}</button></div>}
  </section>:null;
 const view=<div className="fleet">
  <header className="fleet-head">
   <div><Breadcrumb title={singleVehicle?t("سيارتي","My vehicle"):t("السيارات","Vehicles")} home={manager?"/admin":"/"}/>
   {!singleVehicle&&<p>{t("الأسطول، التأمين، الزيت وقراءات العداد في مكان واحد","Fleet, insurance, oil and odometer readings in one place")}</p>}</div>
   {manager&&<button className="fleet-primary" onClick={()=>reset("new")}><Plus size={18} aria-hidden="true"/>{t("إضافة سيارة","Add vehicle")}</button>}
  </header>
  {singleVehicle?detail:decidingSingle?<Busy/>:<>
  <div className="requests-bar">
   {manager?<div className="requests-tabs" role="group" aria-label={t("تصفية حسب الحالة","Filter by status")}>
    {tabs.map(k=><button type="button" key={k} aria-pressed={tab===k} onPointerEnter={()=>prefetch(listPath(k,1))} onClick={()=>showTab(k)}>
     <span>{k==="archived"?t("المؤرشفة","Archived"):states[k]}</span><b>{count(k)}</b></button>)}
   </div>:<span/>}
   <label className="fleet-search"><Search size={17} aria-hidden="true"/>
    <input value={term} onChange={e=>{setTerm(e.target.value);setPage(1);}} placeholder={t("ابحث باللوحة أو السيارة أو الموظف…","Search plate, vehicle or employee…")} aria-label={t("بحث السيارات","Search vehicles")}/>
    {term&&<button type="button" aria-label={t("مسح البحث","Clear search")} onClick={()=>setTerm("")}><X size={15} aria-hidden="true"/></button>}
   </label>
  </div>
  {list.error&&<p className="fleet-alert" role="alert">{list.error}</p>}
  {!shown?(!list.error&&<Busy/>):
   <div className="requests-table-box" aria-busy={!list.data}><table className="requests-table fleet-list">
    <thead><tr>
     <th scope="col">{t("السيارة","Vehicle")}</th>
     <th scope="col" className="wide-only col-plate">{t("اللوحة","Plate")}</th>
     <th scope="col" className="wide-only">{t("المسند إليه","Assigned to")}</th>
     <th scope="col" className="wide-only extra col-km">{t("العداد","Mileage")}</th>
     <th scope="col" className="wide-only col-oil">{t("تغيير الزيت","Oil change")}</th>
     {manager&&<th scope="col" className="wide-only extra col-date">{t("انتهاء التأمين","Insurance")}</th>}
     <th scope="col" className="col-state">{t("الحالة","Status")}</th>
     <th scope="col" className="actions-col">{t("الإجراءات","Actions")}</th>
    </tr></thead>
    <tbody>{shown.rows.length?shown.rows.map((v:Row)=>{const name=v.make+" "+v.model;return <tr key={v.id}>
     <td><b className="cell-line">{name}</b><span className="cell-sub"><bdi>{v.plate}</bdi></span></td>
     <td className="wide-only"><PlateBoxes plate={v.plate} small/></td>
     <td className="wide-only">{v.assignee_name||<span className="fleet-muted">{t("بدون إسناد","Unassigned")}</span>}</td>
     <td className="wide-only extra">{fmt(v.km)} {t("كم","km")}</td>
     <td className="wide-only">{nextOil(v)}</td>
     {manager&&<td className="wide-only extra">{insurance(v)}</td>}
     <td>{pill(v)}</td>
     <td><div className="row-actions">
      <button type="button" className="icon-action" title={t("عرض التفاصيل","View details")} aria-label={t("عرض التفاصيل","View details")+" · "+name} onClick={()=>open(v)}><Eye size={16} aria-hidden="true"/></button>
      {manager&&<button type="button" className="icon-action" title={kinds.edit} aria-label={kinds.edit+" · "+name} onClick={()=>{open(v);reset("edit")}}><Pencil size={16} aria-hidden="true"/></button>}
     </div></td>
    </tr>}):<tr><td className="requests-empty" colSpan={manager?8:7}>{!list.data?"":q?t("لا توجد نتائج — جرّب كلمة بحث مختلفة","No results — try another search"):archived?t("لا توجد سيارات مؤرشفة","No archived vehicles"):t("لا توجد سيارات","No vehicles")}</td></tr>}</tbody>
   </table></div>}
  {(page>1||shown?.more)&&<div className="fleet-pager"><button disabled={page===1} onClick={()=>setPage(page-1)}>{t("السابق","Previous")}</button><span>{page}</span><button disabled={!list.data?.more} onClick={()=>setPage(page+1)}>{t("التالي","Next")}</button></div>}
  {viewing&&<div className="fleet-modal-backdrop fleet-view" role="presentation" onMouseDown={event=>{if(event.target===event.currentTarget)select("")}}>
   <div className="fleet-modal is-wide" role="dialog" aria-modal="true" aria-label={car.make+" "+car.model}><div className="fleet-modal-body">{detail}</div></div>
  </div>}
  </>}
  {mode&&(mode==="new"||car)&&<div className="fleet-modal-backdrop" role="presentation" onMouseDown={event=>{if(event.target===event.currentTarget&&!busy)reset("")}}>
   <form ref={dialogRef} key={mode+id} className={"fleet-modal"+(mode==="new"?" is-wide":"")} role="dialog" aria-modal="true" aria-labelledby="fleet-form-title" tabIndex={-1} onSubmit={submit}>
    <header className="fleet-modal-head">
     <div><h2 id="fleet-form-title">{mode==="new"?t("إضافة سيارة","Add vehicle"):mode==="archive"&&car?.archived_at?kinds.restore:mode.startsWith("review:")?t("الرد على الطلب","Respond to request"):kinds[mode]||t("تحديث السيارة","Update vehicle")}</h2>
     {car&&mode!=="new"&&<p>{car.make} {car.model} · {car.plate}</p>}</div>
     <button type="button" className="fleet-modal-close" aria-label={t("إغلاق","Close")} disabled={busy} onClick={()=>reset("")}><X size={19} aria-hidden="true"/></button>
    </header>
    <div className="fleet-modal-body">
     {mode==="new"&&<>
      <section className="fleet-form-section"><h3>{t("بيانات السيارة","Vehicle details")}</h3>
       <div className="fleet-form-grid">
        <Field name="make" title={t("نوع السيارة","Make")}/>
        <Field name="model" title={t("الموديل","Model")}/>
        <Field name="color" title={t("لون السيارة","Vehicle color")} required={false}/>
       </div>
       <PlateInput name="plate" title={t("رقم اللوحة","License plate")}/>
       <Field name="vin" title={t("رقم الهيكل","VIN")} dir="ltr"/>
      </section>
      <section className="fleet-form-section"><h3>{t("العداد والزيت","Mileage and oil")}</h3>
       <div className="fleet-form-grid">
        <Field name="km" title={t("العداد الحالي (كم)","Current mileage (km)")} type="number"/>
        <Field name="oil_km" title={t("عداد آخر تغيير زيت (كم)","Mileage at last oil change (km)")} type="number" required={false}/>
        <Field name="oil_interval" title={t("فترة تغيير الزيت بالكيلومتر","Oil change interval (km)")} type="number" value={5000}/>
        <Field name="oil_notice" title={t("تنبيه الزيت قبل (كم)","Oil reminder (km ahead)")} type="number" value={200}/>
       </div>
      </section>
      <section className="fleet-form-section"><h3>{t("التأمين","Insurance")}</h3>
       <div className="fleet-form-grid">
        <Field name="insurer" title={t("شركة التأمين","Insurer")}/>
        <Field name="insurance_end" title={t("انتهاء التأمين","Insurance expiry")} type="date"/>
        <Field name="insurance_notice" title={t("تنبيه التأمين قبل (أيام)","Insurance reminder (days ahead)")} type="number" value={30}/>
       </div>
      </section>
      <section className="fleet-form-section"><h3>{t("الإسناد والعقد","Assignment and contract")}</h3>
       <Person/>
       <FileField title={t("عقد السيارة","Vehicle contract")} accept="application/pdf,image/jpeg,image/png,image/webp"/>
      </section>
     </>}
     {mode==="edit"&&<>
      <div className="fleet-form-grid">
       <Field name="make" title={t("نوع السيارة","Make")} value={car.make}/>
       <Field name="model" title={t("الموديل","Model")} value={car.model}/>
       <Field name="color" title={t("لون السيارة","Vehicle color")} value={car.color||""} required={false}/>
      </div>
      <PlateInput name="plate" title={t("رقم اللوحة","License plate")} initial={car.plate}/>
      <Field name="vin" title={t("رقم الهيكل","VIN")} value={car.vin} dir="ltr"/>
     </>}
     {mode==="archive"&&<p className="fleet-note">{car.archived_at?t("سيتم إلغاء أرشفة السيارة وعودتها للقائمة والتنبيهات.","The vehicle will be restored to the list and alerts."):t("سيتم إخفاء السيارة من القائمة وإيقاف تنبيهاتها، مع الاحتفاظ بسجلها. يمكنك إلغاء الأرشفة لاحقاً.","The vehicle will be hidden and its alerts stopped, keeping its history. You can restore it later.")}</p>}
     {mode==="delete"&&<>
      <p className="fleet-note is-danger" role="alert">{t("حذف نهائي لا يمكن التراجع عنه، وسيُحذف سجل السيارة ومرفقاتها. أدخل رقم اللوحة في المربعات للتأكيد.","Permanent deletion that cannot be undone, including history and attachments. Enter the plate in the boxes to confirm.")}</p>
      <PlateBoxes plate={car.plate}/>
      <PlateInput name="confirm_plate" title={t("رقم اللوحة للتأكيد","Plate to confirm")}/>
     </>}
     {mode==="settings"&&<div className="fleet-form-grid">
      <Field name="insurer" title={t("شركة التأمين","Insurer")} value={car.insurer}/>
      <Field name="insurance_end" title={t("انتهاء التأمين","Insurance expiry")} type="date" value={car.insurance_end}/>
      <Field name="oil_interval" title={t("فترة تغيير الزيت بالكيلومتر","Oil change interval (km)")} type="number" value={car.oil_interval}/>
      <Field name="oil_notice" title={t("تنبيه الزيت قبل (كم)","Oil reminder (km ahead)")} type="number" value={car.oil_notice}/>
      <Field name="insurance_notice" title={t("تنبيه التأمين قبل (أيام)","Insurance reminder (days ahead)")} type="number" value={car.insurance_notice}/>
     </div>}
     {mode==="assignment"&&<Person initialName={car.assignee_name} initial={car.assignee}/>}
     {mode==="mileage"&&<div className="fleet-form-grid"><Field name="km" title={t("قراءة العداد الصحيحة","Correct odometer reading")} type="number" value={car.km}/><Field name="oil_km" title={t("عداد آخر تغيير زيت","Mileage at last oil change")} type="number" required={false} value={car.oil_km??undefined}/></div>}
     {["reading","oil"].includes(mode)&&<div className="fleet-form-grid"><Field name="km" title={t("قراءة العداد","Odometer reading")} type="number"/>{mode==="oil"&&<><Field name="date" title={t("تاريخ التغيير","Change date")} type="date"/><Field name="oil_type" title={t("نوع الزيت","Oil type")}/><Field name="cost" title={t("التكلفة","Cost")} type="number"/></>}</div>}
     {mode==="maintenance"&&<div className="fleet-form-grid"><label className="fleet-field"><span>{t("نوع الصيانة","Maintenance type")}</span><SearchSelect name="category" value={category} onChange={e=>choose(e.target.value)}>{Object.entries(categories).map(([k,l])=><option value={k} key={k}>{l}</option>)}</SearchSelect></label>{category==="other"&&<Field name="other" title={t("نوع الصيانة الآخر","Other maintenance type")}/>}</div>}
     {["maintenance","fault","accident"].includes(mode)&&<label className="fleet-field fleet-form-full"><span>{t("التفاصيل","Details")}</span><textarea required name="description" maxLength={2000}/></label>}
     {mode.startsWith("review:")&&<Field name="response" title={t("رد الإدارة","Management response")}/>}
     {["edit","reading","oil","maintenance","fault","accident"].includes(mode)&&<FileField title={mode==="edit"?t("عقد السيارة","Vehicle contract"):mode==="reading"?t("صورة العداد","Odometer photo"):mode==="oil"?t("فاتورة الزيت","Oil invoice"):t("صور مرفقة","Photos")} required={["reading","oil"].includes(mode)} multiple={["fault","accident"].includes(mode)} accept={["edit","oil"].includes(mode)?"application/pdf,image/jpeg,image/png,image/webp":"image/jpeg,image/png,image/webp"}/>}
     {fault&&<p className="fleet-alert" role="alert">{fault}</p>}
    </div>
    <input type="hidden" name="request_id" defaultValue={crypto.randomUUID()}/>
    <div className="fleet-modal-actions">
     <button type="button" disabled={busy} onClick={()=>reset("")}>{t("إلغاء","Cancel")}</button>
     <button type="submit" className={mode==="delete"?"fleet-danger-btn":"fleet-primary"} disabled={busy}>{busy?t("جارٍ الحفظ…","Saving…"):mode==="delete"?t("حذف نهائي","Delete permanently"):t("حفظ","Save")}</button>
    </div>
   </form>
  </div>}
 </div>;
 return standalone&&manager?<AdminLayout>{view}</AdminLayout>:view;
}
