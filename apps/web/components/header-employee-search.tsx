"use client";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { Search, X } from "lucide-react";
import { useEffect, useMemo, useRef, useState } from "react";
import { api, usePrefetch } from "../lib/client";
import { expiryStatus, filterHeaderEmployees, type HeaderEmployee } from "../lib/header-search";
import { translate } from "../lib/ui-text";
import { useSession } from "./session";
import { useWorkspace } from "./workspace";
import "./header-employee-search.css";

// One index fetch per session, kept at module level so SPA
// navigation never refetches it. Typing filters locally and
// synchronously — no request per keystroke, no polling. A
// silent refresh happens only when the index is older than
// five minutes and the field is focused again, and any
// employee mutation invalidates it immediately.
const STALE_MS = 5 * 60_000;
let indexCache: { userId: string; rows: HeaderEmployee[]; time: number } | null = null;
let indexPending: { userId: string; promise: Promise<HeaderEmployee[]> } | null = null;

function loadIndex(userId: string): Promise<HeaderEmployee[]> {
  if (indexPending?.userId === userId) return indexPending.promise;
  const promise = api<HeaderEmployee[]>("employees?view=header-search").then(rows => {
    indexCache = { userId, rows, time: Date.now() };
    return rows;
  }).finally(() => { if (indexPending?.promise === promise) indexPending = null; });
  indexPending = { userId, promise };
  return promise;
}

if (typeof window !== "undefined") {
  window.addEventListener("attendance:changed", event => {
    const path = (event as CustomEvent<string>).detail ?? "";
    if (path.startsWith("employees") || path.startsWith("auth/")) indexCache = null;
  });
}

const labels = {
  ar: {
    placeholder: "ابحث باسم الموظف...", clear: "مسح البحث",
    loading: "جارٍ تحميل بيانات الموظفين...", failed: "تعذّر تحميل بيانات الموظفين", retry: "إعادة المحاولة",
    none: "لا يوجد موظف بهذا الاسم", one: "نتيجة واحدة", two: "نتيجتان", many: "نتائج",
    phone: "رقم الجوال", iqama: "رقم الإقامة", iqamaExpiry: "انتهاء الإقامة", contractEnd: "انتهاء العقد",
    job: "المسمى الوظيفي", department: "القسم", type: "نوع الموظف", account: "حالة الحساب",
    email: "البريد الإلكتروني", active: "نشط", inactive: "غير نشط", view: "عرض الملف",
    valid: "ساري", soon: "قارب على الانتهاء", expired: "منتهي",
    remaining: (days: number) => `متبقي ${days} يوم`, since: (days: number) => `منتهي منذ ${days} يوم`,
  },
  en: {
    placeholder: "Search by employee name...", clear: "Clear search",
    loading: "Loading employee data...", failed: "Could not load employee data", retry: "Retry",
    none: "No employee with this name", one: "1 result", two: "2 results", many: "results",
    phone: "Mobile number", iqama: "Residence no.", iqamaExpiry: "Residence expiry", contractEnd: "Contract end",
    job: "Job title", department: "Department", type: "Employee type", account: "Account status",
    email: "Email", active: "Active", inactive: "Inactive", view: "View profile",
    valid: "Valid", soon: "Expiring soon", expired: "Expired",
    remaining: (days: number) => `${days} days remaining`, since: (days: number) => `Expired ${days} days ago`,
  },
} as const;

function ExpiryField({ label, date, today, text }: {
  label: string; date: string | null; today: string; text: typeof labels.ar | typeof labels.en;
}) {
  const status = expiryStatus(date, today);
  return <div>
    <dt>{label}</dt>
    <dd>
      {status
        ? <span className="hsearch-expiry">
            <span dir="ltr">{String(date).slice(0, 10)}</span>
            <span className={"hsearch-pill " + status.kind}>{text[status.kind]}</span>
          </span>
        : "—"}
      {status?.kind === "soon" && <small className="hsearch-days">{text.remaining(status.days)}</small>}
      {status?.kind === "expired" && <small className="hsearch-days">{text.since(-status.days)}</small>}
    </dd>
  </div>;
}

export function HeaderEmployeeSearch() {
  const { user } = useSession();
  const { locale, today } = useWorkspace();
  const ar = locale === "ar", text = labels[locale];
  const allowed = user.role === "owner" || (user.admin_permissions ?? []).includes("people");
  const [term, setTerm] = useState(""), [open, setOpen] = useState(false);
  const [rows, setRows] = useState<HeaderEmployee[] | null>(
    () => indexCache?.userId === user.id ? indexCache.rows : null);
  const [failed, setFailed] = useState(false);
  const root = useRef<HTMLDivElement>(null), input = useRef<HTMLInputElement>(null);
  const prefetch = usePrefetch(), router = useRouter(), path = usePathname();

  const load = (silent = false) => {
    if (!silent) setFailed(false);
    loadIndex(user.id)
      .then(next => { setRows(next); setFailed(false); })
      .catch(() => { if (!silent) setFailed(true); });
  };

  // Warm the index in the background once the page settles, so
  // the first keystroke already filters locally.
  useEffect(() => {
    if (!allowed) return;
    if (indexCache?.userId === user.id) { setRows(indexCache.rows); return; }
    const idle = (window as { requestIdleCallback?: typeof window.requestIdleCallback }).requestIdleCallback;
    const handle = idle ? idle(() => load(true), { timeout: 2000 }) : window.setTimeout(() => load(true), 600);
    return () => { if (idle) window.cancelIdleCallback(handle as number); else window.clearTimeout(handle as number); };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [allowed, user.id]);

  useEffect(() => { setOpen(false); setTerm(""); }, [path]);

  useEffect(() => {
    if (!open) return;
    const outside = (event: Event) => {
      if (!root.current?.contains(event.target as Node)) setOpen(false);
    };
    document.addEventListener("pointerdown", outside);
    document.addEventListener("focusin", outside);
    return () => {
      document.removeEventListener("pointerdown", outside);
      document.removeEventListener("focusin", outside);
    };
  }, [open]);

  const results = useMemo(
    () => rows && term.trim() ? filterHeaderEmployees(rows, term) : [],
    [rows, term]);

  if (!allowed) return null;

  const focus = () => {
    setOpen(true);
    if (!rows) load();
    else if (indexCache && Date.now() - indexCache.time > STALE_MS) load(true);
  };
  const count = results.length === 1 ? text.one
    : results.length === 2 ? text.two
    : `${results.length} ${text.many}`;

  return <div className="hsearch-wrap" ref={root}
    onKeyDown={event => {
      if (event.key === "Escape") { setOpen(false); input.current?.blur(); }
      if (event.key === "Enter" && results[0]) {
        setOpen(false);
        router.push("/admin/employees/" + results[0].id);
      }
    }}>
    <label className="hsearch-field">
      <Search size={17} aria-hidden="true" />
      <input ref={input} type="text" value={term} placeholder={text.placeholder}
        aria-label={text.placeholder} autoComplete="off"
        onFocus={focus}
        onChange={event => { setTerm(event.target.value); setOpen(true); if (!rows && !failed) load(); }} />
      {term && <button type="button" className="hsearch-clear" aria-label={text.clear}
        onClick={() => { setTerm(""); input.current?.focus(); }}><X size={16} /></button>}
    </label>

    {open && term.trim() && <div className="hsearch-drop" role="listbox" aria-label={text.placeholder}>
      {!rows
        ? failed
          ? <div className="hsearch-empty" role="alert">{text.failed}
              <button type="button" className="hsearch-retry" onClick={() => load()}>{text.retry}</button>
            </div>
          : <div className="hsearch-empty">{text.loading}</div>
        : results.length === 0
          ? <div className="hsearch-empty">{text.none}</div>
          : <>
              <div className="hsearch-count">{count}</div>
              <div className="hsearch-results">
                {results.map(employee => {
                  const sub = [employee.job_title, employee.department].filter(Boolean).join(" · ")
                    || translate(employee.employee_type, locale);
                  const field = (label: string, value: string | null, ltr = false, wide = false) =>
                    <div key={label} className={wide ? "hsearch-wide" : undefined}>
                      <dt>{label}</dt>
                      <dd>{value
                        ? ltr ? <bdi dir="ltr">{value}</bdi> : value
                        : "—"}</dd>
                    </div>;
                  return <article className="hsearch-card" key={employee.id}>
                    <div className="hsearch-cardtop">
                      <span className="hsearch-ava" aria-hidden="true">{employee.name.trim().slice(0, 1)}</span>
                      <div className="hsearch-identity">
                        <div className="hsearch-name">{employee.name}</div>
                        <div className="hsearch-sub">{sub}</div>
                      </div>
                      <span className={"hsearch-pill " + (employee.active ? "valid" : "expired")}>
                        {employee.active ? text.active : text.inactive}
                      </span>
                    </div>
                    <dl className="hsearch-grid">
                      {field(text.phone, employee.phone, true)}
                      {field(text.iqama, employee.national_id, true)}
                      <ExpiryField label={text.iqamaExpiry} date={employee.residence_expiry} today={today} text={text} />
                      <ExpiryField label={text.contractEnd} date={employee.contract_end} today={today} text={text} />
                      {field(text.job, employee.job_title)}
                      {field(text.department, employee.department)}
                      {field(text.type, translate(employee.employee_type, locale))}
                      {field(text.account, employee.active ? text.active : text.inactive)}
                      {field(text.email, employee.email, true, true)}
                    </dl>
                    <Link className="hsearch-open" href={"/admin/employees/" + employee.id}
                      onMouseEnter={() => prefetch("employees/" + employee.id)}
                      onFocus={() => prefetch("employees/" + employee.id)}
                      onClick={() => setOpen(false)}>{text.view}</Link>
                  </article>;
                })}
              </div>
            </>}
    </div>}
  </div>;
}
