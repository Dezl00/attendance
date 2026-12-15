import { z } from "zod";
import { one, requireThat, type DB } from "./db";

const minutes=z.number().int().min(0).max(1440);
const clock=z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/);
export const daysOff=z.array(z.number().int().min(0).max(6)).max(7).refine(v=>new Set(v).size===v.length);
export const breakFields={
  break_mode:z.enum(["none","duration","window"]), break_minutes:minutes,break_threshold:minutes,
  break_start:clock,break_end:clock
};
export const workFields={
  ...breakFields,late_mode:z.enum(["full","excess"]),payroll_day:z.number().int().min(1).max(31),
  week_start:z.number().int().min(0).max(6),days_off:daysOff,absence_delay:minutes,
  overtime_min:minutes,overtime_step:z.union([z.literal(1),z.literal(15),z.literal(30),z.literal(60)]),
  count_early:z.boolean(),ordinary_enabled:z.boolean(),sick_enabled:z.boolean(),sick_proof:z.boolean()
};
type Rules=Record<string,any>;
export const validBreak=(v:Rules)=>v.break_mode!=="window"||v.break_start<v.break_end;
export const stamp=(day:string,time:string)=>Date.parse(day+"T"+time.slice(0,5)+":00+03:00");
const mins=(ms:number)=>Math.max(0,Math.floor(ms/60000));
export function hours(start:Date,end:Date,day:string,startTime="06:00",endTime="15:00",p:Rules={}) {
  const first=stamp(day,startTime),last=stamp(day,endTime);
  const a=Math.max(first,+start),b=Math.min(last,+end),duration=mins(b-a);
  const deduction=p.break_mode==="none"||duration<(p.break_threshold??0)?0:
    p.break_mode==="window"?mins(Math.min(b,stamp(day,p.break_end))-Math.max(a,stamp(day,p.break_start))):p.break_minutes??60;
  const extra=mins(+end-Math.max(+start,last))+(p.count_early?mins(Math.min(+end,first)- +start):0);
  const step=p.overtime_step??1;
  return {actual:mins(+end- +start),net:Math.max(0,duration-deduction),extra:extra<(p.overtime_min??0)?0:Math.floor(extra/step)*step};
}
export function lateness(at:Date,day:string,p:Rules,startTime="06:00") {
  const raw=Math.ceil((+at-stamp(day,startTime))/60000),grace=p.grace_enabled?p.grace_minutes:0;
  return p.late_enabled&&raw>grace?raw-(p.late_mode==="excess"?grace:0):0;
}
export async function planFor(db:DB,id:string,day:string,site:string|null,policy:Rules):Promise<Rules> {
  const plan=await one(db,"SELECT * FROM work_plan($1,$2,$3,$4)",[id,day,site,policy.id]);
  return {...plan,break_rules:plan.break_rules??{}};
}
export async function assertOpen(db:DB,from:string,to=from) {
  await db.query("LOCK TABLE payroll_periods IN SHARE MODE");
  requireThat(!await one(db,"SELECT id FROM payroll_periods WHERE state='closed' AND starts<=$2 AND ends>=$1 LIMIT 1",[from,to]),409,"payroll_closed");
}
