"use client";
import { SearchSelect } from "./search-select";

import Link from "next/link";
import { CircleAlert, CircleCheck, CircleX, FileText, Search } from "lucide-react";
import { useViewState } from "./session";
import { useData, type Row } from "../lib/client";
import { dateOf, format } from "../lib/schedule";
import { useWorkspace } from "./workspace";
import { AdminPage, Field, Grid, Pager, QueryState, types, useDebounced, useLabels } from "./admin-ui";

type Overview={rows:Row[];counts:{active:number;soon:number;expired:number};professions:string[];more:boolean};

function ContractBadge({row}:{row:Row}){
  const t=useLabels(),status=String(row.status??"missing"),Icon=status==="active"?CircleCheck:status==="soon"?CircleAlert:status==="expired"?CircleX:FileText;
  return <span className={`contract-status contract-status--${status}`}><Icon size={14} aria-hidden="true"/><span>{t(`contract_${status}`)}</span>
    {status==="soon"&&row.days_remaining!=null&&<small><bdi>{row.days_remaining}</bdi> {t("day_count")}</small>}
  </span>;
}

export function ContractsPage(){
  const t=useLabels(),{locale}=useWorkspace();
  const [search,setSearch]=useViewState("contracts.search",""),[profession,setProfession]=useViewState("contracts.profession",""),[status,setStatus]=useViewState("contracts.status",""),[page,setPage]=useViewState("contracts.page",1);
  const term=useDebounced(search),params=new URLSearchParams({q:term,profession,status,page:String(page)});
  const query=useData<Overview>("contracts?"+params.toString());
  const data=query.data;
  const cards=[
    {key:"active",label:t("contracts_active"),value:data?.counts.active??"—",Icon:CircleCheck},
    {key:"soon",label:t("contracts_soon"),value:data?.counts.soon??"—",Icon:CircleAlert},
    {key:"expired",label:t("contracts_expired"),value:data?.counts.expired??"—",Icon:CircleX},
  ];
  const dateLabel=(value:unknown)=>typeof value==="string"&&value?format(dateOf(value),locale,{year:"numeric",month:"short",day:"numeric"}):"—";
  return <AdminPage title={t("contracts")} actions={<span className="contract-window-note">{t("contract_expiry_hint")}</span>}>
    <section className="contract-stats" aria-label={t("contracts")}>
      {cards.map(({key,label,value,Icon})=><article key={key} className={`contract-stat contract-stat--${key}`}>
        <span className="contract-stat-icon"><Icon size={18} aria-hidden="true"/></span><span className="contract-stat-label">{label}</span><strong>{value}</strong>
      </article>)}
    </section>
    <section className="admin-card contract-filters" aria-label={t("filter")}>
      <Field label={t("contract_search")}><span className="contract-search"><Search size={16} aria-hidden="true"/><input type="search" value={search} onChange={event=>{setSearch(event.target.value);setPage(1);}} placeholder={t("contract_search")}/></span></Field>
      <Field label={t("contract_profession")}><SearchSelect value={profession} onChange={event=>{setProfession(event.target.value);setPage(1);}}>
        <option value="">{t("all_professions")}</option>{(data?.professions??[]).map(value=><option key={value} value={value}>{types.includes(value)?t(value):value}</option>)}
      </SearchSelect></Field>
      <Field label={t("contract_status_filter")}><SearchSelect value={status} onChange={event=>{setStatus(event.target.value);setPage(1);}}>
        <option value="">{t("all_contract_statuses")}</option>{(["active","soon","expired","pending","missing"] as const).map(value=><option key={value} value={value}>{t(`contract_${value}`)}</option>)}
      </SearchSelect></Field>
    </section>
    <section className="admin-card contract-table-card"><QueryState query={query}>
      <Grid variant="contracts" headers={["name","national_id","contract_start","contract_end","status"].map(t)} rows={(data?.rows??[]).map(row=>[
        <Link prefetch={false} key={row.id} href={`/admin/employees/${row.id}`}>{row.name}</Link>,
        row.national_id?<bdi key="national-id">{row.national_id}</bdi>:"—",
        <time key="start" dateTime={row.contract_start||undefined}>{dateLabel(row.contract_start)}</time>,
        <time key="end" dateTime={row.contract_end||undefined}>{dateLabel(row.contract_end)}</time>,
        <ContractBadge key="status" row={row}/>,
      ])}/>
      <Pager page={page} setPage={setPage} more={!!data?.more}/>
    </QueryState></section>
  </AdminPage>;
}
