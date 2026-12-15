import { addDays,dateOf,iso } from "./schedule";
export function periodRange(kind:string,today:string,payroll=1,week=6):[string,string] {
  const date=dateOf(today),y=date.getUTCFullYear(),m=date.getUTCMonth();
  const day=(offset:number)=>iso(addDays(date,offset));
  const month=(offset:number,d=1)=>iso(new Date(Date.UTC(y,m+offset,Math.min(d,new Date(Date.UTC(y,m+offset+1,0)).getUTCDate()))));
  const before=(d:string)=>iso(addDays(dateOf(d),-1));
  const delta=(date.getUTCDay()+7-week)%7;
  const cycle=(today<month(0,payroll)?-1:0)-(kind==="previous_cycle"?1:0);
  switch(kind){
    case "yesterday":return [day(-1),day(-1)];
    case "week":return [day(-delta),today];
    case "previous_week":return [day(-delta-7),day(-delta-1)];
    case "weekly":return [day(-6),today];
    case "monthly":return [month(0),today];
    case "previous_month":return [month(-1),before(month(0))];
    case "thirty":return [day(-29),today];
    case "cycle":case "previous_cycle":return [month(cycle,payroll),before(month(cycle+1,payroll))];
    default:return [today,today];
  }
}
