import test from "node:test";
import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import path from "node:path";
import { dispatch } from "../server/api";
import { migrate, one, store } from "../server/db";
import { hashPassword } from "../server/identity";
import { grounded, hasWriteIntent, humanizeReply } from "../server/beyond-bot";

// Phase 7 (mediums: bot / server / mobile) regression guards.

const repoRoot = path.resolve(process.cwd(), "..", "..");
const read = (rel: string) => readFileSync(path.join(repoRoot, rel), "utf8");

test("phase7: bot grounding is semantic, not just numeric presence", () => {
  const evidence = [{ text: "أحمد: 5 أيام، سارة: 3 أيام" }];
  // A sum needs a total word; a bare invented sum is rejected.
  assert.equal(grounded("المجموع 8 أيام", evidence, ""), true);
  assert.equal(grounded("عندهم 8 أيام", evidence, ""), false);
  // A percentage needs a percent marker and same-item numbers.
  const ratio = [{ text: "حضر 5 من 8" }];
  assert.equal(grounded("النسبة 62.5%", ratio, ""), true);
  assert.equal(grounded("القيمة 62.5", ratio, ""), false);
  // Cross-item derivation is not allowed.
  const two = [{ text: "أحمد: 5" }, { text: "سارة: 3" }];
  assert.equal(grounded("المجموع 8", two, ""), false);
  // Attribution: a number beside a quoted name must come from an
  // evidence item that contains that name.
  const named = [{ text: "«أحمد» غاب 5" }, { text: "«سارة» غابت 3" }];
  assert.equal(grounded("«أحمد» غاب 3", named, ""), false);
  assert.equal(grounded("«أحمد» غاب 5", named, ""), true);
});

test("phase7: humanize keeps emails and URLs intact", () => {
  const out = humanizeReply("راسل first_last@example.com أو https://beyondgro.com/a_b", "ar");
  assert.match(out, /first_last@example\.com/);
  assert.match(out, /https:\/\/beyondgro\.com\/a_b/);
  assert.doesNotMatch(humanizeReply("الحالة check_in_done", "ar"), /check_in_done/);
});

test("phase7: write intent covers transfer/rename/reset verbs", () => {
  for (const text of ["حوّل أحمد لقسم تاني", "بدّل اسم المشروع",
    "transfer him", "rename the project", "reset his password",
    "unlock the account", "mark him present"]) {
    assert.equal(hasWriteIntent(text), true, text);
  }
  assert.equal(hasWriteIntent("كم عدد الموظفين؟"), false);
});

test("phase7: security headers, SW and openapi exposure are pinned", () => {
  const next = read("apps/web/next.config.ts");
  assert.match(next, /Strict-Transport-Security/);
  assert.match(next, /Content-Security-Policy/);
  assert.match(next, /frame-ancestors 'none'/);
  assert.doesNotMatch(next, /includeSubDomains; preload/);
  const sw = read("apps/web/public/sw.js");
  assert.match(sw, /CACHE = "beyond-attendance-shell-v5"/);
  assert.match(sw, /url\.origin !== self\.location\.origin/);
  const stub = JSON.parse(read("apps/web/public/openapi.json"));
  assert.deepEqual(stub.paths, {}, "public openapi must not carry the spec");
  assert.match(JSON.stringify(stub), /\/api\/v1\/openapi/);
  const spec = JSON.parse(read("apps/web/server/openapi.json"));
  assert.ok(spec.paths && Object.keys(spec.paths).length >= 10);
});

test("phase7: mobile pins (permissions context, scaler, open_url, glass)", () => {
  for (const app of ["apps/iphone", "apps/mobile"]) {
    const main = read(`${app}/lib/main.dart`);
    assert.match(main, /value\.user != null/, app);
    assert.match(main, /maxScaleFactor: 1\.3/, app);
    assert.match(main, /maxWidth: 720/, app);
    assert.match(read(`${app}/lib/data/session.dart`),
      /requestFirstRunPermissions\(\)/, app);
    assert.match(read(`${app}/lib/ui/vehicles.dart`),
      /void setVehiclesArabic/, app);
    assert.doesNotMatch(read(`${app}/lib/ui/vehicles.dart`),
      /_vAr = Localizations/, app);
  }
  assert.match(read("apps/mobile/lib/i18n.dart"), /'Apply': 'تطبيق'/);
  assert.match(read("apps/mobile/lib/i18n.dart"), /'Export PDF': 'تصدير PDF'/);
  assert.match(read("apps/mobile/lib/i18n.dart"), /'Export Excel': 'تصدير Excel'/);
  const swift = read("apps/iphone/ios/Runner/AppDelegate.swift");
  assert.match(swift, /url_not_allowed/);
  assert.match(swift, /apps\.apple\.com/);
  const kotlin = read(
    "apps/mobile/android/app/src/main/kotlin/com/beyondtrack/attendance/MainActivity.kt");
  assert.match(kotlin, /url_not_allowed/);
  assert.match(kotlin, /play\.google\.com/);
  const glass = read(
    "apps/iphone/packages/native_glass_navbar/lib/glass_controls.dart");
  assert.doesNotMatch(glass, /EagerGestureRecognizer/);
  assert.match(glass, /TapGestureRecognizer/);
  // Current release build numbers (iPhone TestFlight / Android Play).
  assert.match(read("apps/iphone/pubspec.yaml"), /version: 1\.0\.3\+88/);
  assert.match(read("apps/mobile/pubspec.yaml"), /version: 1\.0\.3\+54/);
  // Arabic mic permission strings exist and are registered.
  assert.match(read("apps/iphone/ios/Runner/ar.lproj/InfoPlist.strings"),
    /NSMicrophoneUsageDescription/);
  assert.match(read("apps/iphone/ios/Runner.xcodeproj/project.pbxproj"),
    /InfoPlist\.strings in Resources/);
});

test("phase7: server mediums end to end", async (t) => {
  delete process.env.DATABASE_URL;
  // PGlite needs ~41MB; os.tmpdir() is a small tmpfs shared by every
  // parallel test file, which exhausts it (bare WASM ErrnoError).
  // Keep the throwaway DB on disk under the gitignored .local/ and
  // remove it after close so runs do not accumulate.
  const localRoot = path.join(repoRoot, ".local");
  mkdirSync(localRoot, { recursive: true });
  const dbDir = mkdtempSync(path.join(localRoot, "phase7-"));
  process.env.LOCAL_DATABASE_DIR = dbDir;
  await migrate();
  const db = await store();
  t.after(async () => { await db.close(); rmSync(dbDir, { recursive: true, force: true }); });
  const password = "phase7-password-1";
  const hash = await hashPassword(password);
  const mk = async (no: string, phone: string, role: string) =>
    one(db, "INSERT INTO users(employee_no,name,phone,employee_type,role,password_hash,change_required,account_ready) VALUES($1,$2,$3,'administrative',$4,$5,false,true) RETURNING id",
      [no, no, phone, role, hash]);
  const owner = await mk("P7O", "+966590000701", "owner");
  const admin = await mk("P7A", "+966590000702", "admin");
  const staff = await mk("P7E", "+966590000703", "employee");
  await db.query("INSERT INTO admin_permissions(user_id,scopes) VALUES($1,$2)",
    [admin.id, ["people", "reviews", "vehicles", "notifications"]]);

  const request = async (p: string, method = "GET", payload?: any,
    headers: Record<string, string> = {}) => {
    const req = new Request("http://localhost/api/v1/" + p, {
      method, headers: { "content-type": "application/json", ...headers },
      body: method === "GET" ? undefined : JSON.stringify(payload ?? {}),
    });
    const res = await dispatch(req, p.split("?")[0].split("/"));
    return { status: res.status, data: await res.json().catch(() => ({})) };
  };
  const login = async (phone: string) => {
    const r = await request("auth/mobile", "POST", { phone, password });
    assert.equal(r.status, 200, JSON.stringify(r.data));
    return { authorization: "Bearer " + r.data.token,
      "x-installation": r.data.installation };
  };
  const ownerAuth = await login("+966590000701");
  const adminAuth = await login("+966590000702");
  const staffAuth = await login("+966590000703");

  // OpenAPI: admin-only, employee refused.
  assert.equal((await request("openapi", "GET", undefined, staffAuth)).status, 403);
  const spec = await request("openapi", "GET", undefined, ownerAuth);
  assert.equal(spec.status, 200);
  assert.ok(spec.data.paths);

  // Leave: over-long, far-future and overlapping requests refused.
  const day = (offset: number) =>
    new Date(Date.now() + offset * 86400000).toISOString().slice(0, 10);
  assert.equal((await request("leaves", "POST",
    { kind: "ordinary", start_day: day(10), end_day: day(220), reason: "x" },
    staffAuth)).status, 422, "leave over 180 days");
  assert.equal((await request("leaves", "POST",
    { kind: "ordinary", start_day: day(400), end_day: day(401), reason: "x" },
    staffAuth)).status, 422, "leave starting over a year out");
  const leave = await request("leaves", "POST",
    { kind: "ordinary", start_day: day(10), end_day: day(12), reason: "x" },
    staffAuth);
  assert.equal(leave.status, 200, JSON.stringify(leave.data));
  assert.equal((await request("leaves", "POST",
    { kind: "ordinary", start_day: day(12), end_day: day(14), reason: "x" },
    staffAuth)).status, 409, "overlapping pending leave");

  // Self-review: a non-owner admin cannot approve their own leave;
  // the owner (sole approver) still can.
  // Leave creation is employee-only via the API, so seed the admin's
  // own request directly (the bot/admin paths can create one).
  const adminLeaveRow = await one(db,
    `INSERT INTO leave_requests(user_id,kind,start_day,end_day,reason)
     VALUES($1,'ordinary',$2,$3,'x') RETURNING id`,
    [admin.id, day(20), day(21)]);
  const adminLeave = { data: { id: adminLeaveRow.id } };
  assert.equal((await request(`leaves/${adminLeave.data.id}/review`, "POST",
    { approve: true, response: "ok" }, adminAuth)).status, 403,
    "admin self-review must be refused");
  assert.equal((await request(`leaves/${adminLeave.data.id}/review`, "POST",
    { approve: true, response: "ok" }, ownerAuth)).status, 200);

  // Corrections: future day and >24h span refused.
  assert.equal((await request("corrections", "POST",
    { work_day: day(3), reason: "x" }, staffAuth)).status, 422,
    "future correction");
  const past = new Date(Date.now() - 3 * 86400000);
  const inAt = new Date(past); inAt.setUTCHours(5, 0, 0, 0);
  const outAt = new Date(inAt.getTime() + 30 * 3600000);
  assert.equal((await request("corrections", "POST", {
    work_day: inAt.toISOString().slice(0, 10),
    requested_in: inAt.toISOString(), requested_out: outAt.toISOString(),
    reason: "x",
  }, staffAuth)).status, 422, "correction span over 24h");

  // Write rate limit: a saturated bucket refuses with 429.
  await db.query(
    `INSERT INTO write_rate_limits(actor,bucket,window_start,n)
     VALUES($1,'notifications/send',date_trunc('hour',now()),20)`,
    [owner.id]);
  const limited = await request("notifications/send", "POST",
    { title: "t", body: "b", audience: "all" }, ownerAuth);
  assert.equal(limited.status, 429, JSON.stringify(limited.data));

  // Migration 048 objects exist; orphan state is impossible via FK.
  for (const table of ["write_rate_limits", "beyond_bot_chat_idempotency",
    "beyond_bot_live_mints", "beyond_bot_daily_cap"]) {
    const row = await one(db,
      "SELECT to_regclass($1) AS reg", [table]);
    assert.ok(row.reg, table);
  }
  await assert.rejects(db.query(
    `INSERT INTO beyond_bot_conversation_state(actor,conversation_id,state)
     VALUES($1,gen_random_uuid(),'{}')`, [owner.id]));

  void staff;
});
