import { z } from "zod";
import { likePattern, type DB } from "./db";

const size=30;
// The admin request tables: filtered in the database. Corrections carry
// the recorded times beside the requested ones.
function filters(url:URL,table:"corrections"|"leave_requests"|"complaints"){
  const status=z.enum(["review","approved","rejected","all"]).parse(url.searchParams.get("status")||"review");
  const page=z.coerce.number().int().min(1).max(100000).parse(url.searchParams.get("page")||1);
  const employee=url.searchParams.get("employee");
  const values=[likePattern((url.searchParams.get("q")||"").trim().slice(0,80)),employee?z.uuid().parse(employee):null];
  const scope="FROM "+table+" c JOIN users u ON u.id=c.user_id WHERE u.name ILIKE $1 ESCAPE '\\' AND ($2::uuid IS NULL OR c.user_id=$2::uuid)";
  return {status,page,values,scope};
}
async function result(db:DB,rows:unknown[],scope:string,values:unknown[]){
  const counts={review:0,approved:0,rejected:0};
  for(const row of (await db.query<{status:keyof typeof counts;n:number}>("SELECT c.status,count(*)::int n "+scope+" GROUP BY c.status",values)).rows)counts[row.status]=row.n;
  return {rows:rows.slice(0,size),counts,more:rows.length>size};
}
const order="ORDER BY CASE WHEN $3='review' THEN c.created_at END ASC,c.created_at DESC,c.id";
export async function correctionsPage(db:DB,url:URL){
  const {status,page,values,scope}=filters(url,"corrections");
  // An approved request keeps the times it replaced; the others are
  // compared with the record as it is now.
  const rows=(await db.query(`SELECT c.id,c.user_id,u.name,c.work_day::text,c.reason,c.status,c.response,c.requested_in,c.requested_out,
      CASE c.status WHEN 'approved' THEN c.before_in ELSE r.in_at END old_in,
      CASE c.status WHEN 'approved' THEN c.before_out ELSE r.out_at END old_out,
      c.created_at,c.reviewed_at,(SELECT name FROM users WHERE id=c.reviewer) reviewer_name
    ${scope.replace(" WHERE "," LEFT JOIN attendance r ON r.user_id=c.user_id AND r.work_day=c.work_day WHERE ")}
      AND ($3='all' OR c.status=$3)
    ${order}
    LIMIT ${size+1} OFFSET $4`,[...values,status,(page-1)*size])).rows;
  return result(db,rows,scope,values);
}
export async function leavesPage(db:DB,url:URL){
  const {status,page,values,scope}=filters(url,"leave_requests");
  const rows=(await db.query(`SELECT c.id,c.user_id,u.name,c.kind,c.start_day::text,c.end_day::text,c.reason,c.status,c.response,c.attachment_name,
      c.created_at,c.reviewed_at,(SELECT name FROM users WHERE id=c.reviewer) reviewer_name
    ${scope} AND ($3='all' OR c.status=$3)
    ${order}
    LIMIT ${size+1} OFFSET $4`,[...values,status,(page-1)*size])).rows;
  return result(db,rows,scope,values);
}
// The tabs are shared with the other request pages; a handled complaint
// is stored as "resolved".
export async function complaintsPage(db:DB,url:URL){
  const {status,page,values,scope}=filters(url,"complaints");
  const stored=status==="approved"?"resolved":status;
  const rows=(await db.query(`SELECT c.id,c.user_id,u.name,c.subject,c.message,c.status,c.response,c.attachment_name,
      c.created_at,c.reviewed_at,(SELECT name FROM users WHERE id=c.reviewer) reviewer_name
    ${scope} AND ($3='all' OR c.status=$3)
    ${order.replace("$3='review'","$3::text='review'")}
    LIMIT ${size+1} OFFSET $4`,[...values,stored,(page-1)*size])).rows;
  const counts={review:0,approved:0,rejected:0};
  for(const row of (await db.query<{status:"review"|"resolved"|"rejected";n:number}>("SELECT c.status,count(*)::int n "+scope+" GROUP BY c.status",values)).rows)counts[row.status==="resolved"?"approved":row.status]=row.n;
  return {rows:rows.slice(0,size),counts,more:rows.length>size};
}
