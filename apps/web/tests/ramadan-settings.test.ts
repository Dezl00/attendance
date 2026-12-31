import test from "node:test";
import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, rmSync } from "node:fs";
import path from "node:path";
import { dispatch } from "../server/api";
import { migrate, one, store } from "../server/db";
import { hashPassword } from "../server/identity";

// Ramadan owner toggles: each switch PATCHes only its own flag.
// Regression: the upsert proposed a row with NULL for the omitted
// flag, violating NOT NULL (23502) before ON CONFLICT, so every
// toggle answered 503 service_unavailable.
test("ramadan settings: single-flag toggles work, owner only", async (t) => {
  delete process.env.DATABASE_URL;
  // PGlite needs ~41MB; os.tmpdir() is a small tmpfs shared by every
  // parallel test file, which exhausts it (bare WASM ErrnoError).
  // Keep the throwaway DB on disk under the gitignored .local/ and
  // remove it after close so runs do not accumulate.
  const localRoot = path.resolve(process.cwd(), "..", "..", ".local");
  mkdirSync(localRoot, { recursive: true });
  const dbDir = mkdtempSync(path.join(localRoot, "ramadan-"));
  process.env.LOCAL_DATABASE_DIR = dbDir;
  await migrate();
  const db = await store();
  t.after(async () => { await db.close(); rmSync(dbDir, { recursive: true, force: true }); });
  const password = "ramadan-password-1";
  const hash = await hashPassword(password);
  const mk = async (no: string, phone: string, role: string) =>
    one(db, "INSERT INTO users(employee_no,name,phone,employee_type,role,password_hash,change_required,account_ready) VALUES($1,$2,$3,'administrative',$4,$5,false,true) RETURNING id",
      [no, no, phone, role, hash]);
  await mk("RMO", "+966590000801", "owner");
  await mk("RME", "+966590000802", "employee");

  const request = async (p: string, method = "GET", payload?: any,
    headers: Record<string, string> = {}) => {
    const req = new Request("http://localhost/api/v1/" + p, {
      method, headers: { "content-type": "application/json", ...headers },
      body: method === "GET" ? undefined : JSON.stringify(payload ?? {}),
    });
    const res = await dispatch(req, p.split("/"));
    return { status: res.status, data: await res.json().catch(() => ({})) };
  };
  const login = async (phone: string) => {
    const r = await request("auth/mobile", "POST", { phone, password });
    assert.equal(r.status, 200, JSON.stringify(r.data));
    return { authorization: "Bearer " + r.data.token,
      "x-installation": r.data.installation };
  };
  const ownerAuth = await login("+966590000801");
  const staffAuth = await login("+966590000802");

  // Defaults off, visible on the public version route.
  let v = await request("app/version");
  assert.equal(v.data.ramadan_icon, false);
  assert.equal(v.data.ramadan_splash, false);

  // Non-owner refused.
  assert.equal((await request("app/ramadan-settings", "PATCH",
    { ramadan_icon: true }, staffAuth)).status, 403);

  // Toggle one flag at a time, exactly like the mobile switches.
  let r = await request("app/ramadan-settings", "PATCH",
    { ramadan_icon: true }, ownerAuth);
  assert.equal(r.status, 200, JSON.stringify(r.data));
  assert.deepEqual(
    { icon: r.data.ramadan_icon, splash: r.data.ramadan_splash },
    { icon: true, splash: false });

  r = await request("app/ramadan-settings", "PATCH",
    { ramadan_splash: true }, ownerAuth);
  assert.equal(r.status, 200, JSON.stringify(r.data));
  assert.deepEqual(
    { icon: r.data.ramadan_icon, splash: r.data.ramadan_splash },
    { icon: true, splash: true });

  r = await request("app/ramadan-settings", "PATCH",
    { ramadan_icon: false }, ownerAuth);
  assert.equal(r.status, 200, JSON.stringify(r.data));
  assert.deepEqual(
    { icon: r.data.ramadan_icon, splash: r.data.ramadan_splash },
    { icon: false, splash: true });

  v = await request("app/version");
  assert.equal(v.data.ramadan_icon, false);
  assert.equal(v.data.ramadan_splash, true);
});
