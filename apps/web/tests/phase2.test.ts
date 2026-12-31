import test from "node:test";
import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import path from "node:path";
import { dispatch } from "../server/api";
import { migrate, one, store } from "../server/db";
import { clientIp, hasScope, hashPassword, type Auth } from "../server/identity";

test("phase2: client IP trust rules", () => {
  const req = (headers: Record<string, string>) =>
    new Request("http://localhost/", { headers });
  const saved = { ...process.env };
  try {
    delete process.env.VERCEL; delete process.env.TRUST_PROXY;
    // Forwarded headers from an untrusted source are ignored.
    assert.equal(clientIp(req({ "x-forwarded-for": "1.2.3.4" })), "");
    assert.equal(clientIp(req({ "x-vercel-forwarded-for": "1.2.3.4" })), "");
    process.env.TRUST_PROXY = "1";
    assert.equal(clientIp(req({ "x-forwarded-for": "1.2.3.4, 5.6.7.8" })), "1.2.3.4");
    assert.equal(clientIp(req({ "x-forwarded-for": "not-an-ip" })), "");
    delete process.env.TRUST_PROXY; process.env.VERCEL = "1";
    assert.equal(clientIp(req({ "x-vercel-forwarded-for": "9.9.9.9", "x-forwarded-for": "1.1.1.1" })), "9.9.9.9");
    // Production carried TRUST_PROXY=0, which silently disabled every
    // per-IP limit on Vercel (ip_hash=none). Platform headers win
    // there regardless; a client-supplied x-forwarded-for never does.
    process.env.TRUST_PROXY = "0";
    assert.equal(clientIp(req({ "x-vercel-forwarded-for": "9.9.9.9" })), "9.9.9.9");
    assert.equal(clientIp(req({ "x-real-ip": "8.8.8.8", "x-forwarded-for": "1.1.1.1" })), "8.8.8.8");
    assert.equal(clientIp(req({ "x-forwarded-for": "1.1.1.1" })), "");
  } finally {
    process.env = saved;
  }
});

test("phase2: owner holds every scope, partial admin only granted ones", () => {
  const base = { id: "x", device: "", session: "", change_required: false, locale: "ar" } as const;
  const owner: Auth = { ...base, role: "owner" };
  const partial: Auth = { ...base, role: "admin", permissions: ["vehicles"] };
  const noRow: Auth = { ...base, role: "admin" };
  const employee: Auth = { ...base, role: "employee", permissions: ["vehicles"] };
  assert.equal(hasScope(owner, "salaries"), true);
  assert.equal(hasScope(partial, "vehicles"), true);
  assert.equal(hasScope(partial, "salaries"), false);
  assert.equal(hasScope(noRow, "dashboard"), false);
  assert.equal(hasScope(employee, "vehicles"), false);
});

test("phase2: iPhone build number is unified", () => {
  const root = path.join(process.cwd(), "..", "..");
  const pubspec = readFileSync(path.join(root, "apps/iphone/pubspec.yaml"), "utf8");
  const version = readFileSync(path.join(root, "apps/iphone/lib/data/app_version.dart"), "utf8");
  const session = readFileSync(path.join(root, "apps/iphone/lib/data/session.dart"), "utf8");
  const codemagic = readFileSync(path.join(root, "codemagic.yaml"), "utf8");
  const pubspecBuild = pubspec.match(/^version: [^+]+\+(\d+)/m)?.[1];
  const codeBuild = version.match(/const appBuild = (\d+);/)?.[1];
  assert.ok(pubspecBuild && pubspecBuild === codeBuild, `${pubspecBuild} vs ${codeBuild}`);
  assert.ok(version.includes(`+${codeBuild}'`), "appVersion carries the same build");
  assert.ok(session.includes("'version':appVersion"), "login sends the real version");
  assert.ok(!codemagic.includes("BUILD_NUMBER"), "Codemagic must not override the build number");
});

test("phase2: sessions expire and slide, scopes gate routes, OTP stays honest", async (t) => {
  delete process.env.DATABASE_URL;
  // PGlite needs ~41MB; os.tmpdir() is a small tmpfs shared by
  // every parallel test file, which exhausts it (bare WASM
  // ErrnoError). Keep the throwaway DB on disk under the
  // gitignored .local/ and remove it after close.
  const localRoot = path.resolve(process.cwd(), "..", "..", ".local");
  mkdirSync(localRoot, { recursive: true });
  const dbDir = mkdtempSync(path.join(localRoot, "phase2-"));
  process.env.LOCAL_DATABASE_DIR = dbDir;
  delete process.env.TAWKED_API_KEY;
  await migrate(); await migrate();
  const db = await store();
  t.after(async () => { await db.close(); rmSync(dbDir, { recursive: true, force: true }); });
  const password = "phase2-password-1";
  const hash = await hashPassword(password);
  const mk = async (no: string, phone: string, role: string) =>
    one(db, "INSERT INTO users(employee_no,name,phone,employee_type,role,password_hash,change_required,account_ready) VALUES($1,$2,$3,'administrative',$4,$5,false,true) RETURNING id",
      [no, no, phone, role, hash]);
  const owner = await mk("P2O", "+966590000101", "owner");
  const partial = await mk("P2A", "+966590000102", "admin");
  const staff = await mk("P2E", "+966590000103", "employee");
  await db.query("INSERT INTO admin_permissions(user_id,scopes) VALUES($1,$2)", [partial.id, ["vehicles"]]);

  const request = async (p: string, method = "GET", payload?: any, headers: Record<string, string> = {}) => {
    const req = new Request("http://localhost/api/v1/" + p, {
      method, headers: { "content-type": "application/json", ...headers },
      body: method === "GET" ? undefined : JSON.stringify(payload ?? {}),
    });
    const res = await dispatch(req, p.split("?")[0].split("/"));
    return { status: res.status, data: await res.json().catch(() => ({})) };
  };
  const login = async (phone: string, headers: Record<string, string> = {}) => {
    const r = await request("auth/mobile", "POST", { phone, password }, headers);
    assert.equal(r.status, 200, JSON.stringify(r.data));
    return { authorization: "Bearer " + r.data.token, "x-installation": r.data.installation };
  };

  // Force-update gate answers before login.
  const version = await request("app/version");
  assert.equal(version.status, 200);
  assert.equal(typeof version.data.min_ios_build, "number");

  // Partial admin: vehicles yes, dashboard/people/salaries-all no.
  const partialAuth = await login("+966590000102");
  assert.equal((await request("vehicles", "GET", undefined, partialAuth)).status, 200);
  assert.equal((await request("dashboard", "GET", undefined, partialAuth)).status, 403);
  assert.equal((await request("employees", "GET", undefined, partialAuth)).status, 403);
  assert.equal((await request("audit", "GET", undefined, partialAuth)).status, 403);
  assert.deepEqual((await request("me", "GET", undefined, partialAuth)).data.admin_permissions, ["vehicles"]);

  // Owner is never locked out and can grant scopes; partial admin cannot mint admins.
  const ownerAuth = await login("+966590000101");
  assert.equal((await request("dashboard", "GET", undefined, ownerAuth)).status, 200);
  const created = await request("employees", "POST",
    { name: "Scoped", phone: "+966590000104", employee_type: "administrative", role: "admin", password, admin_permissions: ["people"] }, ownerAuth);
  assert.equal(created.status, 200, JSON.stringify(created.data));
  assert.deepEqual(created.data.admin_permissions, ["people"]);
  const scopedAuth = await login("+966590000104");
  assert.equal((await request("employees", "GET", undefined, scopedAuth)).status, 200);
  const escalation = await request("employees", "POST",
    { name: "Escalation", phone: "+966590000105", employee_type: "administrative", role: "admin", password }, scopedAuth);
  assert.equal(escalation.status, 403);
  const selfGrant = await request("employees/" + created.data.id, "PATCH",
    { admin_permissions: ["people", "salaries"] }, scopedAuth);
  assert.equal(selfGrant.status, 403);

  // Session expiry is real, and active use slides it back to ~30 days.
  const staffAuth = await login("+966590000103");
  await db.query("UPDATE sessions SET expires_at=now()-interval '1 minute' WHERE user_id=$1 AND revoked_at IS NULL", [staff.id]);
  assert.equal((await request("me", "GET", undefined, staffAuth)).status, 401);
  const staffAuth2 = await login("+966590000103", { "x-installation": staffAuth["x-installation"] });
  await db.query("UPDATE sessions SET expires_at=now()+interval '10 days' WHERE user_id=$1 AND revoked_at IS NULL", [staff.id]);
  assert.equal((await request("me", "GET", undefined, staffAuth2)).status, 200);
  const renewed = await one(db, "SELECT expires_at>now()+interval '29 days' AS ok FROM sessions WHERE user_id=$1 AND revoked_at IS NULL", [staff.id]);
  assert.equal(renewed.ok, true);

  // Password recovery is app-only: a web caller (no x-app-platform
  // header, as the mobile clients send) is refused before the
  // paused/lookup/SMS steps, whatever the sending switch says.
  delete process.env.TAWKED_OTP_ENABLED;
  const web = await request("auth/password-reset/request", "POST", { phone: "+966590000199" });
  assert.equal(web.status, 403);
  assert.equal(web.data.error, "app_only");
  const app = { "x-app-platform": "ios" };
  // OTP emergency stop: sending is paused by default, before any
  // lookup or Tawked call, with a clear Arabic message.
  const paused = await request("auth/password-reset/request", "POST", { phone: "+966590000199" }, app);
  assert.equal(paused.status, 503);
  assert.equal(paused.data.error, "otp_sending_paused");
  assert.equal(paused.data.message, "خدمة إرسال رموز التحقق متوقفة مؤقتاً");
  process.env.TAWKED_OTP_ENABLED = "1";
  const webEnabled = await request("auth/password-reset/request", "POST", { phone: "+966590000103" });
  assert.equal(webEnabled.status, 403);
  assert.equal(webEnabled.data.error, "app_only");
  // OTP: unregistered number keeps the owner's explicit answer, a
  // registered one reaches the SMS step (503 here: no Tawked key in tests).
  const unknown = await request("auth/password-reset/request", "POST", { phone: "+966590000199" }, app);
  assert.equal(unknown.status, 404);
  assert.equal(unknown.data.error, "user_not_found");
  const known = await request("auth/password-reset/request", "POST", { phone: "+966590000103" }, app);
  assert.equal(known.status, 503);
  // Atomic check-and-consume: five parallel requests for the owner
  // account, only one may pass the 1/minute cooldown and reach the
  // SMS step (503 here: no Tawked key); the rest are rate limited
  // without consuming anything.
  const parallel = await Promise.all(Array.from({ length: 5 }, () =>
    request("auth/password-reset/request", "POST", { phone: "+966590000101" }, app)));
  assert.equal(parallel.filter(r => r.status === 503).length, 1,
    JSON.stringify(parallel.map(r => r.status)));
  assert.equal(parallel.filter(r => r.status === 429).length, 4);
  const ownerDay = await one(db,
    "SELECT attempts FROM login_limits WHERE key=$1",
    ["reset-send-day:user:" + owner.id]);
  assert.equal(ownerDay.attempts, 1);

  // Login lockout is per phone+IP: failures from one address do not
  // lock the owner out from another.
  process.env.VERCEL = "1";
  try {
    const attacker = { "x-vercel-forwarded-for": "203.0.113.7" };
    for (let i = 0; i < 12; i++) {
      const r = await request("auth/mobile", "POST", { phone: "+966590000103", password: "wrong-password" }, attacker);
      assert.equal(r.status, 401);
    }
    const blocked = await request("auth/mobile", "POST", { phone: "+966590000103", password }, attacker);
    assert.equal(blocked.status, 429);
    const ownerIp = await login("+966590000103",
      { "x-vercel-forwarded-for": "198.51.100.9", "x-installation": staffAuth["x-installation"] });
    assert.ok(ownerIp.authorization);
  } finally {
    delete process.env.VERCEL;
  }
  void owner;
});
