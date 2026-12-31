"use client";
import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { Eye, LogOut, Monitor, Smartphone, SmartphoneNfc } from "lucide-react";
import { api, useData, usePrefetch, type Row } from "../lib/client";
import { useWorkspace } from "./workspace";
import { useSession } from "./session";
import { ActionForm, AdminPage, formatStamp, Pager, QueryState, useDebounced, useLabels } from "./admin-ui";
import { Modal } from "./requests-ui";
import "./admin-devices.css";

const DeviceIcon=({platform,size=16}:{platform?:string;size?:number})=>platform==="web"
  ?<Monitor size={size} aria-hidden="true"/>:<Smartphone size={size} aria-hidden="true"/>;

// Browsers are stored under their full user agent; show "Chrome · Windows".
function deviceName(label:string){
  if(!label.startsWith("Mozilla/"))return label;
  const find=(names:[RegExp,string][])=>names.find(([pattern])=>pattern.test(label))?.[1];
  return [find([[/Edg/,"Edge"],[/OPR\//,"Opera"],[/Firefox|FxiOS/,"Firefox"],[/Chrome|CriOS/,"Chrome"],[/Safari/,"Safari"]]),
    find([[/iPhone/,"iPhone"],[/iPad/,"iPad"],[/Android/,"Android"],[/Windows/,"Windows"],[/Mac OS/,"Mac"],[/Linux/,"Linux"]])].filter(Boolean).join(" · ")||label;
}
export function DeviceDetails({employee,protectedOwner=false}:{employee:string;protectedOwner?:boolean}) {
  const t=useLabels(),{locale}=useWorkspace(),ar=locale==="ar",query=useData<{devices:Row[];sessions:Row[];role:string;allow_multiple_devices:boolean}>("employees/"+employee+"/devices");
  const [action,setAction]=useState(""),[deviceError,setDeviceError]=useState("");
  const devices=query.data?.devices??[],sessions=query.data?.sessions??[];
  return <section className="device-panel">
    <QueryState query={query}>
      <div className="device-summary"><span>{t("active_sessions")} <b>{sessions.filter(s=>s.active).length}</b></span>
        {!protectedOwner&&<div className="device-summary-actions">
          <button type="button" onClick={()=>setAction("revoke")}>{t("revoke")}</button><button type="button" onClick={()=>setAction("unbind")}>{t("unbind")}</button></div>}</div>
      {action&&<ActionForm button="confirm" onSave={async()=>{await api("employees/"+employee+"/"+action,"POST");setAction("");query.reload();}} after={<button type="button" onClick={()=>setAction("")}>{t("cancel")}</button>}>
        <p>{t(action)} · {t("confirm_device")}</p></ActionForm>}
      {deviceError&&<p role="alert">{t(deviceError)}</p>}
      {!protectedOwner&&query.data?.role==="employee"&&<label className="device-multi"><input type="checkbox" checked={query.data.allow_multiple_devices} onChange={event=>void api("employees/"+employee+"/devices","PATCH",{allow:event.target.checked}).then(()=>{setDeviceError("");query.reload()}).catch(e=>setDeviceError(e.message))}/><span>{ar?"السماح بتسجيل الدخول من أجهزة متعددة":"Allow sign-in from multiple devices"}</span></label>}
      <ul className="device-list">{devices.map(d=><li key={d.id} data-off={!!d.unbound_at}>
        <span className="device-icon"><DeviceIcon platform={d.platform} size={18}/></span>
        <div><strong><bdi>{deviceName(d.label)}</bdi></strong>
          <small><bdi dir="ltr">{[d.platform,d.version,d.ip].filter(Boolean).join(" · ")}</bdi></small>
          <small>{t("last_seen")} {formatStamp(d.last_seen,locale)} · {t("linked_at")} {formatStamp(d.linked_at,locale)}</small></div>
        <span className={"home-badge"+(d.unbound_at?"":" tone-good")}>{t(d.unbound_at?"unlinked":"linked")}</span>
      </li>)}</ul>
      {!devices.length&&<p className="device-none">{ar?"لا يوجد جهاز مربوط":"No linked device"}</p>}
      {sessions.length>0&&<details className="device-sessions"><summary>{t("sessions")} ({sessions.length})</summary>
        <ul>{sessions.map(s=><li key={s.id}><span>{formatStamp(s.created_at,locale)}</span>
          <span className={"home-badge"+(s.active?" tone-good":"")}>{t(s.active?"active":"inactive")}</span></li>)}</ul></details>}
    </QueryState></section>;
}

type Tab=""|"signed"|"linked"|"none";
const tabs:[Tab,"all"|"signed"|"linked"|"none",string,string][]=[
  ["","all","الكل","All"],["signed","signed","متصل الآن","Signed in"],["linked","linked","جهاز مربوط","Linked"],["none","none","بدون جهاز","No device"]];
type Page={rows:Row[];counts:Record<"all"|"signed"|"linked"|"none",number>;more:boolean};

export function DevicesPage() {
  const t=useLabels(),{locale}=useWorkspace(),ar=locale==="ar",{user}=useSession(),prefetch=usePrefetch();
  const [tab,setTab]=useState<Tab>(""),[page,setPage]=useState(1),[search,setSearch]=useState(""),[selected,setSelected]=useState<string[]>([]);
  const [details,setDetails]=useState<Row|null>(null),[confirm,setConfirm]=useState<{action:string;ids:string[];name?:string}|null>(null);
  const [error,setError]=useState(""),[busy,setBusy]=useState(false);
  const term=useDebounced(search.trim());
  const path=(value:Tab,at:number)=>"employees?"+new URLSearchParams({view:"device-page",device:value,q:term,page:String(at)});
  const query=useData<Page>(path(tab,page));
  const last=useRef<Page|null>(null);
  if(query.data)last.current=query.data;
  const shown=query.data??last.current,stale=!query.data&&!query.error;
  useEffect(()=>{if(query.data)for(const [value] of tabs)if(value!==tab)prefetch(path(value,1));},[query.data]);
  const rows=shown?.rows??[],locked=(row:Row)=>row.role==="owner"||row.id===user.id;
  const eligible=rows.filter(row=>!locked(row)),all=eligible.length>0&&eligible.every(row=>selected.includes(row.id));
  const actions:Record<string,string>=ar?
    {enable:"تفعيل الحسابات",disable:"تعطيل الحسابات",alternate_device:"السماح بجهاز بديل",revoke:"إنهاء الجلسات",delete:"حذف الحسابات"}:
    {enable:"Enable accounts",disable:"Disable accounts",alternate_device:"Allow replacement device",revoke:"End sessions",delete:"Delete accounts"};
  const reset=()=>{setPage(1);setSelected([]);};
  async function run(action:string,ids:string[]) {
    setBusy(true);setError("");
    try {
      const result=await api<{updated:number;skipped:number}>("employees/bulk","POST",{action,ids});
      if(result.skipped)setError((ar?"عدد الحسابات المحمية التي تم تجاوزها ":"Protected accounts skipped ")+result.skipped);
    }catch(e){setError(t((e as Error).message));}
    setConfirm(null);setBusy(false);setSelected([]);query.reload();
  }
  const ask=(action:string,ids:string[],name?:string)=>["delete","revoke","alternate_device"].includes(action)?setConfirm({action,ids,name}):void run(action,ids);
  const lastDevice=(row:Row)=>row.device_label
    ?<span className="device-name" data-off={!!row.device_unbound_at}><DeviceIcon platform={row.device_platform}/><bdi>{deviceName(row.device_label)}</bdi></span>
    :<span className="device-none">{ar?"لا يوجد جهاز":"No device"}</span>;
  return <AdminPage title={t("devices")}><div className="requests">
    <div className="requests-bar">
      <div className="requests-tabs" role="group" aria-label={ar?"تصفية الأجهزة":"Device filter"}>{tabs.map(([value,key,arabic,english])=>
        <button type="button" key={key} aria-pressed={tab===value} onPointerEnter={()=>prefetch(path(value,1))} onClick={()=>{setTab(value);reset();}}>
          <span>{ar?arabic:english}</span><b>{shown?.counts[key]??""}</b></button>)}</div>
      <input type="search" value={search} maxLength={80} aria-label={t("employee_search")} placeholder={t("employee_search")} onChange={e=>{setSearch(e.target.value);reset();}}/>
    </div>
    {error&&<p role="alert">{error}</p>}
    {selected.length>0&&<div className="device-bulk"><strong>{ar?"المحدد":"Selected"} {selected.length}</strong>
      {Object.entries(actions).map(([key,label])=><button key={key} type="button" className={key==="delete"?"danger":undefined} disabled={busy} onClick={()=>ask(key,selected)}>{label}</button>)}
      <button type="button" disabled={busy} onClick={()=>setSelected([])}>{t("cancel")}</button></div>}
    {!shown||query.error?<QueryState query={query}>{null}</QueryState>:<>
      <div className="requests-table-box" aria-busy={stale}>
        <table className="requests-table device-table">
          <colgroup><col className="col-check"/><col/><col className="wide-only col-device"/><col className="wide-only col-seen"/><col className="wide-only col-sessions"/><col className="col-switch"/><col className="actions-col"/></colgroup>
          <thead><tr>
            <th scope="col"><input type="checkbox" aria-label={ar?"تحديد الكل":"Select all"} disabled={!eligible.length} checked={all} onChange={()=>setSelected(all?[]:eligible.map(row=>row.id))}/></th>
            <th scope="col">{ar?"المستخدم":"User"}</th><th scope="col" className="wide-only">{ar?"آخر جهاز":"Last device"}</th>
            <th scope="col" className="wide-only">{ar?"آخر ظهور":"Last seen"}</th><th scope="col" className="wide-only">{t("sessions")}</th>
            <th scope="col">{ar?"الحساب":"Account"}</th><th scope="col">{ar?"الإجراءات":"Actions"}</th></tr></thead>
          <tbody>{rows.length?rows.map(row=><tr key={row.id}>
            <td><input type="checkbox" aria-label={t("select")+" "+row.name} disabled={busy||locked(row)} checked={selected.includes(row.id)} onChange={e=>setSelected(ids=>e.target.checked?[...ids,row.id]:ids.filter(id=>id!==row.id))}/></td>
            <td><Link prefetch={false} className="cell-line" href={"/admin/employees/"+row.id}>{row.name}</Link><span className="cell-sub">{lastDevice(row)}</span></td>
            <td className="wide-only">{lastDevice(row)}</td>
            <td className="wide-only">{row.device_last_seen?formatStamp(row.device_last_seen,locale):"—"}</td>
            <td className="wide-only"><span className={"home-badge"+(row.active_sessions?" tone-good":"")}>{row.active_sessions??0}</span></td>
            <td><button type="button" role="switch" className="device-switch" aria-checked={!!row.active} aria-label={t(row.active?"disable_account":"enable_account")+" "+row.name} title={t(row.active?"active":"inactive")}
              disabled={!row.account_ready||busy||locked(row)} onClick={()=>void api("employees/"+row.id,"PATCH",{active:!row.active}).then(()=>query.reload()).catch(e=>setError(t(e.message)))}/></td>
            <td><div className="row-actions">
              <button type="button" className="icon-action" title={ar?"عرض الأجهزة والجلسات":"View devices"} aria-label={(ar?"عرض الأجهزة والجلسات · ":"View devices · ")+row.name} onClick={()=>setDetails(row)}><Eye size={16}/></button>
              <button type="button" className="icon-action" title={actions.alternate_device} aria-label={actions.alternate_device+" · "+row.name} disabled={busy||locked(row)} onClick={()=>ask("alternate_device",[row.id],row.name)}><SmartphoneNfc size={16}/></button>
              <button type="button" className="icon-action reject" title={actions.revoke} aria-label={actions.revoke+" · "+row.name} disabled={busy||locked(row)||!row.active_sessions} onClick={()=>ask("revoke",[row.id],row.name)}><LogOut size={16}/></button>
            </div></td>
          </tr>):<tr><td className="requests-empty" colSpan={7}>{stale?"":t("empty")}</td></tr>}</tbody>
        </table>
      </div>
      <Pager page={page} setPage={value=>{setPage(value);setSelected([]);}} more={shown.more}/>
    </>}
    {confirm&&<Modal label={actions[confirm.action]} onClose={()=>setConfirm(null)}>
      {confirm.action==="alternate_device"&&<p>{ar?"سيتم إنهاء الجلسات الحالية وإلغاء ربط الأجهزة القديمة، ثم يُسمح لكل حساب بجهاز واحد بديل.":"Active sessions will end and old devices will be unlinked. Each account can then link one replacement device."}</p>}
      <p>{confirm.name??(ar?"عدد الحسابات المحددة · ":"Selected accounts · ")+confirm.ids.length}</p>
      <div className="request-dialog-actions"><button type="button" className="home-button primary" disabled={busy} onClick={()=>void run(confirm.action,confirm.ids)}>{t("confirm")}</button>
        <button type="button" className="home-button" autoFocus disabled={busy} onClick={()=>setConfirm(null)}>{t("cancel")}</button></div>
    </Modal>}
    {details&&<Modal key={details.id} label={details.name} onClose={()=>{setDetails(null);query.reload();}}>
      <DeviceDetails employee={details.id} protectedOwner={details.role==="owner"&&details.id!==user.id}/></Modal>}
  </div></AdminPage>;
}
