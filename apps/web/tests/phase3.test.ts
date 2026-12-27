import test from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { likePattern, migrate, one, pruneEphemeral, store } from "../server/db";
import { hashPassword } from "../server/identity";
import { sendUserNotification } from "../server/notifications";
import { reportFilter } from "../server/reports";
import { prepareUploads } from "../server/api";

test("phase3: report export spans are capped, JSON stays paged-wide", () => {
  const params = (q: string) => new URLSearchParams(q);
  // A year of JSON is fine (paged), a year-long all-employee PDF is not.
  assert.equal(reportFilter(params("from=2026-01-01&to=2026-12-31&format=json")).format, "json");
  assert.throws(
    () => reportFilter(params("from=2026-01-01&to=2026-12-31&format=pdf")),
    (e: any) => e.code === "narrow_range",
  );
  // Single-employee year export and a half-year team export pass.
  const employee = "00000000-0000-4000-8000-000000000001";
  assert.equal(reportFilter(params(`from=2026-01-01&to=2026-12-31&format=pdf&employee=${employee}`)).format, "pdf");
  assert.equal(reportFilter(params("from=2026-01-01&to=2026-06-30&format=xlsx")).format, "xlsx");
  assert.throws(
    () => reportFilter(params("from=2025-01-01&to=2026-12-31&format=json")),
    (e: any) => e.code === "invalid_range",
  );
});

test("phase3: pool timeouts and route maxDuration are configured", () => {
  const db = readFileSync(path.join(process.cwd(), "server/db.ts"), "utf8");
  for (const key of ["connectionTimeoutMillis", "statement_timeout", "lock_timeout", "idle_in_transaction_session_timeout"])
    assert.ok(db.includes(key), key);
  const route = readFileSync(path.join(process.cwd(), "app/api/v1/[...path]/route.ts"), "utf8");
  assert.ok(route.includes("maxDuration=300"));
  const facts = readFileSync(path.join(process.cwd(), "server/facts.ts"), "utf8");
  assert.ok(!facts.includes("UPDATE events SET place_name"), "report GET must not write");
  assert.ok(facts.includes("Promise.all"), "geocoding is parallel, not serial");
});

test("phase3: notifications commit with the write, FCM runs after", async (t) => {
  delete process.env.DATABASE_URL;
  delete process.env.FIREBASE_SERVICE_ACCOUNT_JSON;
  process.env.LOCAL_DATABASE_DIR = mkdtempSync(path.join(tmpdir(), "phase3-"));
  await migrate();
  const db = await store(); t.after(() => db.close());
  const hash = await hashPassword("phase3-password-1");
  const user = await one(db,
    "INSERT INTO users(employee_no,name,phone,employee_type,role,password_hash,change_required,account_ready) VALUES('P3E','P3E','+966590000201','administrative','employee',$1,false,true) RETURNING id",
    [hash]);
  await db.query("INSERT INTO push_tokens(user_id,token,platform) VALUES($1,$2,'android')",
    [user.id, "x".repeat(64)]);

  // Rollback: the inbox row disappears with the write and no FCM
  // delivery is attempted for a notification that never committed.
  await assert.rejects(db.transaction(async tx => {
    await sendUserNotification(tx, user.id, { title: "rollback", body: "x" });
    throw new Error("boom");
  }));
  assert.equal((await one(db, "SELECT count(*)::int n FROM notifications WHERE title='rollback'")).n, 0);

  // Commit: FCM is unconfigured, so delivery fails after commit;
  // the transaction still succeeds and the inbox row is kept.
  await db.transaction(async tx => {
    await sendUserNotification(tx, user.id, { title: "committed", body: "x" });
  });
  assert.equal((await one(db, "SELECT count(*)::int n FROM notifications WHERE title='committed'")).n, 1);

  // Uploads prepare outside any transaction (local mode echoes data).
  const actor = { id: user.id, role: "employee" } as any;
  const prepared = await prepareUploads(["leaves"],
    { attachment_data: "data:image/png;base64,iVBORw0KGgo=", attachment_type: "image/png" }, actor);
  assert.equal(prepared.attachment, "data:image/png;base64,iVBORw0KGgo=");
  const skipped = await prepareUploads(["leaves"],
    { attachment_data: "not-a-data-url", attachment_type: "image/png" }, actor);
  assert.equal(skipped.attachment, undefined);
  // An admin cannot park orphan leave uploads: the route is
  // employee-only, so preparation is a no-op for other roles.
  const gated = await prepareUploads(["leaves"],
    { attachment_data: "data:image/png;base64,iVBORw0KGgo=", attachment_type: "image/png" },
    { id: user.id, role: "admin", permissions: [] } as any);
  assert.deepEqual(gated, {});

  // Retention: old dedup/rate-limit rows go, recent rows stay.
  await db.query("INSERT INTO login_limits VALUES('old-key',1,now()-interval '2 days')");
  await db.query("INSERT INTO login_limits VALUES('new-key',1,now())");
  await db.query(
    "INSERT INTO attendance_reminders(user_id,work_day,kind) VALUES($1,CURRENT_DATE-100,'in'),($1,CURRENT_DATE,'out')",
    [user.id]);
  await pruneEphemeral(db);
  assert.equal((await one(db, "SELECT count(*)::int n FROM login_limits WHERE key='old-key'")).n, 0);
  assert.equal((await one(db, "SELECT count(*)::int n FROM login_limits WHERE key='new-key'")).n, 1);
  assert.equal((await one(db, "SELECT count(*)::int n FROM attendance_reminders WHERE user_id=$1", [user.id])).n, 1);

  // migrate() is memoized per process and its fast path is a no-op
  // once everything is applied.
  await migrate(); await migrate();
});

test("phase3: LIKE wildcards in search text match literally", () => {
  assert.equal(likePattern("50%_\\"), "%50\\%\\_\\\\%");
  assert.equal(likePattern("plain"), "%plain%");
});

test("phase3: migration 047 adds the missing hot-path indexes", () => {
  const sql = readFileSync(
    path.join(process.cwd(), "database/047_phase3_indexes.sql"), "utf8");
  for (const name of ["devices_key_hash_live_idx", "sessions_user_created_idx",
    "events_user_client_idx", "audit_subject_id_idx"])
    assert.ok(sql.includes(name), name);
});
