import test from "node:test";
import assert from "node:assert/strict";
import { dangerReasons, scrubSensitiveText, spokenDates } from "../server/beyond-bot";

const op = (method: string, path: string, body: Record<string, unknown> = {}) =>
  ({ method, path, query: {}, body, summary: "" });
const id = "123e4567-e89b-12d3-a456-426614174000";

test("phase1: danger classification covers admin promotion, disable, sensitive fields, approvals", () => {
  assert.ok(dangerReasons([op("POST", "employees", { role: "admin" })], "en").length);
  assert.ok(dangerReasons([op("PATCH", `employees/${id}`, { role: "admin" })], "en").length);
  assert.ok(dangerReasons([op("PATCH", `employees/${id}`, { role: "employee" })], "en").length);
  assert.ok(dangerReasons([op("PATCH", `employees/${id}`, { active: false })], "en").length);
  for (const field of ["phone", "email", "bank_account", "national_id", "passport_number"]) {
    assert.ok(
      dangerReasons([op("PATCH", `employees/${id}`, { [field]: "x" })], "en").length,
      field,
    );
  }
  assert.ok(dangerReasons([op("POST", `corrections/${id}/review`, { approve: true })], "en").length);
  assert.ok(dangerReasons([op("POST", `leaves/${id}/review`, { approve: true })], "en").length);
  // Ordinary writes stay ordinary (single-tap confirmation, no re-auth).
  assert.deepEqual(dangerReasons([op("PATCH", `employees/${id}`, { department: "x" })], "en"), []);
  assert.deepEqual(dangerReasons([op("POST", "employees", { name: "x", phone: "0590123456" })], "en"), []);
  assert.deepEqual(dangerReasons([op("PATCH", `projects/${id}`, { active: false })], "en"), []);
  assert.deepEqual(dangerReasons([op("POST", `leaves/${id}/review`, { approve: false })], "en"), []);
});

test("phase1: sensitive values are masked in stored/shown text", () => {
  assert.equal(
    scrubSensitiveText("غير رقم فلان إلى 0590123456"),
    "غير رقم فلان إلى ••••3456",
  );
  assert.equal(
    scrubSensitiveText("mail me at person@example.com"),
    "mail me at ••••@example.com",
  );
  // Short numbers (amounts, plates, counts) are not masked.
  assert.equal(scrubSensitiveText("راتب 5000 وعدد 90"), "راتب 5000 وعدد 90");
});

test("spoken dates use long form with ميلادياً, written format untouched elsewhere", () => {
  assert.equal(spokenDates("انتهى في 20/12/2026", "ar"), "انتهى في 20 ديسمبر 2026 ميلادياً");
  assert.equal(spokenDates("من 2026-12-20 إلى 5/1/2027", "ar"),
    "من 20 ديسمبر 2026 ميلادياً إلى 5 يناير 2027 ميلادياً");
  assert.equal(spokenDates("20/12/2026", "en"), "20/12/2026");
  assert.equal(spokenDates("رقم 20/13/2026", "ar"), "رقم 20/13/2026");
});
