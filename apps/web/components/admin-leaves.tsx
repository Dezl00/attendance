"use client";
import { useRef } from "react";
import Link from "next/link";
import { useWorkspace } from "./workspace";
import { formatStamp } from "./admin-ui";
import { useReviewDecision } from "./review-decision";
import { RequestsPage, RowActions, statusNames, tones, useDetails, type Column, type Details } from "./requests-ui";

type Leave={
  id:string;user_id:string;name:string;kind:"ordinary"|"sick";start_day:string;end_day:string;reason:string;
  status:"review"|"approved"|"rejected";response:string|null;attachment_name:string|null;
  created_at:string;reviewed_at:string|null;reviewer_name:string|null;
};
const length=(l:Leave)=>Math.round((Date.parse(l.end_day)-Date.parse(l.start_day))/86_400_000)+1;

export function LeaveReviews(){
  const {locale}=useWorkspace(),ar=locale==="ar";
  const reload=useRef(()=>{});
  const review=useReviewDecision(()=>reload.current()),details=useDetails(review);
  const kind=(l:Leave)=>l.kind==="sick"?(ar?"مرضية":"Sick"):(ar?"عادية":"Ordinary");
  const day=(value:string)=><bdi dir="ltr">{value}</bdi>;
  const state=(l:Leave)=><span className={"home-badge tone-"+tones[l.status]}>{statusNames[l.status][ar?0:1]}</span>;
  const about=(l:Leave):Details=>({
    title:l.name,
    pending:l.status==="review"?{id:l.id,name:l.name,type:"leaves"}:undefined,
    fields:[
      [ar?"الحالة":"Status",state(l)],
      [ar?"نوع الإجازة":"Type",kind(l)],
      [ar?"من":"From",day(l.start_day)],
      [ar?"إلى":"To",day(l.end_day)],
      [ar?"المدة":"Days",length(l)],
      [ar?"التفاصيل":"Details",l.reason],
      ...(l.attachment_name?[[ar?"المرفق":"Attachment",<span key="file">
        <a href={`/api/v1/leaves/${l.id}/file`} target="_blank" rel="noopener">{ar?"عرض":"View"}</a>{" · "}
        <a href={`/api/v1/leaves/${l.id}/file?download=1`}>{ar?"تحميل":"Download"}</a></span>] as Details["fields"][number]]:[]),
      [ar?"أُرسل":"Sent",formatStamp(l.created_at,locale)],
      ...(l.status==="review"?[]:[
        [ar?"المراجع":"Reviewer",[l.reviewer_name,l.reviewed_at&&formatStamp(l.reviewed_at,locale)].filter(Boolean).join(" · ")||"—"],
        [ar?"الرد":"Response",l.response||"—"],
      ] as Details["fields"]),
    ],
  });
  const columns:Column<Leave>[]=[
    {title:ar?"الموظف":"Employee",width:"auto",cell:l=><><Link prefetch={false} className="cell-line" href={"/admin/employees/"+l.user_id}>{l.name}</Link><span className="cell-sub">{kind(l)} · {day(l.start_day)}</span></>},
    {title:ar?"النوع":"Type",width:"90px",wide:true,cell:kind},
    {title:ar?"من":"From",width:"110px",wide:true,cell:l=>day(l.start_day)},
    {title:ar?"إلى":"To",width:"110px",wide:true,cell:l=>day(l.end_day)},
    {title:ar?"الأيام":"Days",width:"60px",wide:true,cell:length},
    {title:ar?"التفاصيل":"Details",width:"24%",wide:true,cell:l=><span className="cell-line">{l.reason}</span>},
    {title:ar?"الحالة":"Status",width:"120px",wide:true,cell:state},
  ];
  return <RequestsPage<Leave> title={ar?"طلبات الإجازات":"Leave requests"} resource="leaves" columns={columns} reloadRef={reload}
    empty={ar?"لا توجد طلبات":"No requests"} actions={l=><RowActions details={about(l)} review={review} open={details.open}/>}
    dialogs={<>{details.dialog}{review.dialog}</>}/>;
}
