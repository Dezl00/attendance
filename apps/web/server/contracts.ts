import { latinDigits, riyadhDay } from "../lib/schedule";
import type { DB } from "./db";

export const contractExpiryWindow = 65;
export type ContractStatus = "active" | "soon" | "expired" | "pending" | "missing";

export function contractDate(value: unknown): string | null {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return null;
  const [year, month, day] = value.split("-").map(Number);
  const parsed = new Date(Date.UTC(year, month - 1, day));
  return parsed.toISOString().slice(0, 10) === value ? value : null;
}

export function contractDayDifference(target: string, base: string): number {
  const to = Date.parse(target + "T00:00:00Z"), from = Date.parse(base + "T00:00:00Z");
  return Math.round((to - from) / 86_400_000);
}

export function contractStatus(start: string | null, end: string | null, today: string): ContractStatus {
  if (!end) return "missing";
  const days = contractDayDifference(end, today);
  if (days < 0) return "expired";
  if (start && start > today) return "pending";
  if (days <= contractExpiryWindow) return "soon";
  return "active";
}

export async function contractOverview(db: DB, input: { query: string; profession: string; status: string; offset: number; today?: string }) {
  const today = input.today ?? riyadhDay();
  const result = await db.query<{id:string;name:string;employee_no:string;phone:string|null;national_id:string|null;employee_type:string;job_title:string|null;contract_start:string|null;contract_end:string|null}>(
    `SELECT id,name,employee_no,phone,national_id,employee_type,job_title,contract_start,contract_end
     FROM users WHERE deleted_at IS NULL AND role='employee' ORDER BY name,id`
  );
  const people = result.rows.map(person => {
    const start = contractDate(person.contract_start), end = contractDate(person.contract_end);
    const daysRemaining = end ? contractDayDifference(end, today) : null;
    return {
      id:person.id,name:person.name,employee_no:person.employee_no,national_id:person.national_id,
      profession:person.job_title?.trim() || person.employee_type,
      contract_start:start,contract_end:end,days_remaining:daysRemaining,
      status:contractStatus(start,end,today),
      searchable:[person.name,person.employee_no,person.phone,person.national_id].filter(Boolean).map(value=>latinDigits(String(value)).toLocaleLowerCase()),
    };
  });
  const counts={active:0,soon:0,expired:0};
  for (const person of people) if (person.status in counts) counts[person.status as keyof typeof counts]++;
  const professions=[...new Set(people.map(person=>person.profession).filter(Boolean))].sort((a,b)=>a.localeCompare(b));
  const term=latinDigits(input.query.trim()).toLocaleLowerCase();
  const filtered=people.filter(person=>(!term||person.searchable.some(value=>value.includes(term)))&&(!input.profession||person.profession===input.profession)&&(!input.status||person.status===input.status));
  const rows=filtered.slice(input.offset,input.offset+80).map(({searchable:_,...person})=>person);
  return {rows,counts,professions,more:filtered.length>input.offset+80};
}
