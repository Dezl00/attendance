// Pure logic for the admin header employee search. The whole
// employee index is fetched once per session and filtered here,
// synchronously, so typing never waits on the network.

export interface HeaderEmployee {
  id: string;
  name: string;
  phone: string | null;
  national_id: string | null;
  residence_expiry: string | null;
  contract_end: string | null;
  job_title: string | null;
  department: string | null;
  employee_type: string;
  email: string | null;
  active: boolean;
}

// Same near-expiry window the contracts and iqama urgent actions use.
export const EXPIRY_SOON_DAYS = 65;

export type ExpiryKind = "valid" | "soon" | "expired";
export interface ExpiryStatus { kind: ExpiryKind; days: number }

// `date` and `today` are ISO days (YYYY-MM-DD). Anything else
// (empty, free text) has no status and shows no badge.
export function expiryStatus(date: string | null | undefined, today: string): ExpiryStatus | null {
  const day = typeof date === "string" ? date.slice(0, 10) : "";
  if (!/^\d{4}-\d{2}-\d{2}$/.test(day) || !/^\d{4}-\d{2}-\d{2}$/.test(today)) return null;
  const days = Math.round((Date.parse(day + "T00:00:00Z") - Date.parse(today + "T00:00:00Z")) / 86_400_000);
  if (!Number.isFinite(days)) return null;
  return { kind: days < 0 ? "expired" : days <= EXPIRY_SOON_DAYS ? "soon" : "valid", days };
}

// Arabic-insensitive matching: drop diacritics/tatweel, unify
// ة/ه, ي/ى, إ/أ/آ/ا, ؤ/و, ئ/ي, and strip a leading ال from
// each word so "شوبكي" finds "الشوبكى".
export function normalizeSearchText(value: string): string {
  return value
    .normalize("NFKD")
    .replace(/[ً-ٰٟـ]/g, "")
    .replace(/[إأآ]/g, "ا")
    .replace(/ة/g, "ه")
    .replace(/ى/g, "ي")
    .replace(/ؤ/g, "و")
    .replace(/ئ/g, "ي")
    .toLowerCase()
    .split(/\s+/)
    .map(word => word.length > 3 && word.startsWith("ال") ? word.slice(2) : word)
    .join(" ")
    .trim();
}

const digitsOnly = (value: string) => value.replace(/\D/g, "");

// Name matches first (names starting with the query before names
// merely containing it), then phone matches for digit queries;
// alphabetical inside each group. The index arrives name-sorted,
// so a stable partition keeps that order without re-sorting.
export function filterHeaderEmployees(employees: HeaderEmployee[], query: string): HeaderEmployee[] {
  const term = normalizeSearchText(query);
  if (!term) return [];
  const digits = digitsOnly(query);
  const starts: HeaderEmployee[] = [], wordStarts: HeaderEmployee[] = [],
    contains: HeaderEmployee[] = [], byPhone: HeaderEmployee[] = [];
  for (const employee of employees) {
    const name = normalizeSearchText(employee.name);
    if (name.startsWith(term)) starts.push(employee);
    else if (name.split(" ").some(word => word.startsWith(term))) wordStarts.push(employee);
    else if (name.includes(term)) contains.push(employee);
    else if (digits.length >= 3 && employee.phone && digitsOnly(employee.phone).includes(digits)) byPhone.push(employee);
  }
  return [...starts, ...wordStarts, ...contains, ...byPhone];
}
