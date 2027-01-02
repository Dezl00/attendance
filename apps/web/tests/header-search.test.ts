import test from "node:test";
import assert from "node:assert/strict";
import {
  expiryStatus, filterHeaderEmployees, normalizeSearchText, type HeaderEmployee,
} from "../lib/header-search";

const person = (name: string, phone: string | null = null): HeaderEmployee => ({
  id: name, name, phone, national_id: null, residence_expiry: null, contract_end: null,
  job_title: null, department: null, employee_type: "worker", email: null, active: true,
});

test("expiry badges: valid, soon within 65 days, expired, empty", () => {
  const today = "2027-01-02";
  assert.deepEqual(expiryStatus("2027-08-14", today), { kind: "valid", days: 224 });
  assert.deepEqual(expiryStatus("2027-03-08", today), { kind: "soon", days: 65 });
  assert.deepEqual(expiryStatus("2027-03-09", today), { kind: "valid", days: 66 });
  assert.deepEqual(expiryStatus("2027-01-02", today), { kind: "soon", days: 0 });
  assert.deepEqual(expiryStatus("2026-12-20", today), { kind: "expired", days: -13 });
  assert.equal(expiryStatus(null, today), null);
  assert.equal(expiryStatus("", today), null);
  assert.equal(expiryStatus("غير محدد", today), null);
});

test("arabic normalization ignores diacritics and unifies letter forms", () => {
  assert.equal(normalizeSearchText("الشوبكى"), normalizeSearchText("شوبكي"));
  assert.equal(normalizeSearchText("فاطمة"), normalizeSearchText("فاطمه"));
  assert.equal(normalizeSearchText("مُحَمَّد"), normalizeSearchText("محمد"));
  assert.equal(normalizeSearchText("إبراهيم"), normalizeSearchText("ابراهيم"));
});

test("filtering is instant, ordered, and also matches phone digits", () => {
  const rows = [
    person("أحمد محمد علي", "+966551112233"),
    person("خالد عمر", "+966559998877"),
    person("محمد أحمد علي", "+966551234567"),
    person("محمد سعيد حسن", "+966559876543"),
  ];
  // Names starting with the query come before names containing it.
  assert.deepEqual(
    filterHeaderEmployees(rows, "محمد").map(r => r.name),
    ["محمد أحمد علي", "محمد سعيد حسن", "أحمد محمد علي"]);
  assert.deepEqual(
    filterHeaderEmployees(rows, "الشوبكى").map(r => r.name), []);
  assert.deepEqual(
    filterHeaderEmployees(rows, "551234").map(r => r.name), ["محمد أحمد علي"]);
  assert.deepEqual(filterHeaderEmployees(rows, "  "), []);
  assert.deepEqual(filterHeaderEmployees(rows, "زكريا"), []);
});
