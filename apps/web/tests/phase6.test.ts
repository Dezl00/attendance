import test from "node:test";
import assert from "node:assert/strict";
import { existsSync, mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { dispatch } from "../server/api";
import { migrate, one, store } from "../server/db";
import { hashPassword } from "../server/identity";

// Phase 6 (CI / tests / Android signing) regression guards. The OTP and
// bot-permission tests close the coverage gaps the audit named; the
// config test pins the CI/signing decisions so a future edit cannot
// silently reintroduce debug-signed releases, unpinned toolchains, or
// an iOS workflow building the Android codebase.

const repoRoot = path.resolve(process.cwd(), "..", "..");
const read = (rel: string) => readFileSync(path.join(repoRoot, rel), "utf8");

test("phase6: CI and signing configuration stays pinned and fail-closed", () => {
  const codemagic = read("codemagic.yaml");
  assert.match(codemagic, /flutter: 3\.47\.9/);
  assert.match(codemagic, /xcode: 26\.2/);
  assert.match(codemagic, /cocoapods: 1\.16\.2/);
  assert.doesNotMatch(codemagic, /flutter: stable|xcode: latest|cocoapods: default/);
  // ios-unsigned builds the real iPhone codebase, gated on analyze+test.
  assert.match(codemagic, /working_directory: apps\/iphone/);
  assert.doesNotMatch(codemagic, /cd apps\/mobile/);
  assert.ok((codemagic.match(/flutter analyze --no-pub/g) ?? []).length >= 2);
  assert.ok((codemagic.match(/flutter test --no-pub/g) ?? []).length >= 2);
  assert.match(codemagic, /flutter pub get --enforce-lockfile/);
  // Current iPhone release (MapLibre build on TestFlight).
  assert.match(read("apps/iphone/pubspec.yaml"), /version: 1\.0\.3\+88/);

  const gradle = read("apps/mobile/android/app/build.gradle.kts");
  assert.match(gradle, /isMinifyEnabled = true/);
  assert.match(gradle, /isShrinkResources = true/);
  assert.match(gradle, /proguard-rules\.pro/);
  // Debug signing only behind the explicit preview opt-in, never as a
  // silent fallback for a missing key.properties.
  assert.match(gradle, /allowDebugReleaseSigning/);
  assert.doesNotMatch(gradle, /else signingConfig = signingConfigs\.getByName\("debug"\)/);
  assert.ok(existsSync(path.join(repoRoot, "apps/mobile/android/app/proguard-rules.pro")));

  for (const app of ["apps/mobile", "apps/iphone"]) {
    const pubspec = read(`${app}/pubspec.yaml`);
    assert.match(pubspec, /sdk: ">=3\.9\.2 <4\.0\.0"/, app);
    assert.match(pubspec, /flutter_lints: \^6\.0\.0/, app);
    assert.match(read(`${app}/analysis_options.yaml`),
      /include: package:flutter_lints\/flutter\.yaml/, app);
  }

  const pkg = JSON.parse(read("apps/web/package.json"));
  for (const devOnly of ["tsx", "@electric-sql/pglite", "tailwindcss",
    "@tailwindcss/postcss", "@types/pg", "@types/leaflet", "@types/pdfkit"]) {
    assert.ok(pkg.devDependencies[devOnly], `${devOnly} must be a devDependency`);
    assert.equal(pkg.dependencies[devOnly], undefined, devOnly);
  }

  // Android workflows pin Java 21: MapLibre requires it, so a silent
  // downgrade to 17 would break the Android build.
  for (const rel of [".github/workflows/android-aab.yml",
    ".github/workflows/android-preview.yml",
    ".github/workflows/shorebird-android.yml"]) {
    const wf = read(rel);
    assert.match(wf, /java-version: '21'/, `${rel} must pin Java 21`);
    assert.doesNotMatch(wf, /java-version: '?17'?/, `${rel} must not use Java 17`);
  }

  // Workflow files: when present (they need the workflows permission to
  // land), actions are SHA-pinned and the AAB build is manual + gated.
  const ciPath = path.join(repoRoot, ".github/workflows/ci.yml");
  if (existsSync(ciPath)) {
    const ci = read(".github/workflows/ci.yml");
    assert.match(ci, /pnpm typecheck/);
    assert.match(ci, /pnpm test/);
    assert.match(ci, /apps\/iphone/);
    for (const rel of [".github/workflows/ci.yml",
      ".github/workflows/android-aab.yml",
      ".github/workflows/android-preview.yml",
      ".github/workflows/shorebird-android.yml",
      ".github/workflows/codeql.yml"]) {
      const wf = read(rel);
      assert.doesNotMatch(wf, /uses: [^\s]+@v\d+\s*$/m,
        `${rel} must pin actions by SHA, not tag`);
    }
    const aab = read(".github/workflows/android-aab.yml");
    assert.doesNotMatch(aab, /^\s+push:/m, "AAB must not build on every push");
    assert.match(aab, /flutter analyze --no-pub/);
    assert.match(aab, /flutter test --no-pub/);
  }
});

test("phase6: OTP full flow and bot negative permissions", async (t) => {
  delete process.env.DATABASE_URL;
  process.env.LOCAL_DATABASE_DIR = mkdtempSync(path.join(tmpdir(), "phase6-"));
  process.env.TAWKED_API_KEY = "phase6-test-key";
  // Tawked is stubbed at the fetch boundary: no network, no real SMS.
  // The only accepted code is 123456.
  const realFetch = globalThis.fetch;
  globalThis.fetch = (async (url: any, init: any) => {
    const body = JSON.parse(init?.body ?? "{}");
    if (String(url).endsWith("/verify/start")) {
      return Response.json({ id: "phase6-verification" });
    }
    if (String(url).endsWith("/verify/check")) {
      return body.code === "123456"
        ? Response.json({ verified: true, status: "verified" })
        : Response.json({ verified: false, status: "invalid" });
    }
    // Fail closed: nothing in this test may reach the real network.
    return Response.json({ error: "unexpected_fetch" }, { status: 503 });
  }) as typeof fetch;
  process.env.TAWKED_OTP_ENABLED = "1";
  t.after(() => {
    globalThis.fetch = realFetch;
    delete process.env.TAWKED_API_KEY;
    delete process.env.TAWKED_OTP_ENABLED;
  });

  await migrate();
  const db = await store(); t.after(() => db.close());
  const password = "phase6-password-1";
  const hash = await hashPassword(password);
  const mk = async (no: string, phone: string, role: string) =>
    one(db, "INSERT INTO users(employee_no,name,phone,employee_type,role,password_hash,change_required,account_ready) VALUES($1,$2,$3,'administrative',$4,$5,false,true) RETURNING id",
      [no, no, phone, role, hash]);
  const owner = await mk("P6O", "+966590000601", "owner");
  const peopleAdmin = await mk("P6A", "+966590000602", "admin");
  const vehiclesAdmin = await mk("P6V", "+966590000603", "admin");
  const revokedAdmin = await mk("P6R", "+966590000604", "admin");
  const staff = await mk("P6E", "+966590000605", "employee");
  await db.query("INSERT INTO admin_permissions(user_id,scopes) VALUES($1,$2),($3,$4),($5,$6)",
    [peopleAdmin.id, ["people"], vehiclesAdmin.id, ["vehicles"],
     revokedAdmin.id, ["people"]]);
  await db.query(
    "INSERT INTO beyond_bot_permissions(actor,can_use,can_write,can_danger,can_live,can_sensitive) VALUES($1,false,false,false,false,false)",
    [revokedAdmin.id]);

  const request = async (p: string, method = "GET", payload?: any,
    headers: Record<string, string> = {}) => {
    const req = new Request("http://localhost/api/v1/" + p, {
      method, headers: { "content-type": "application/json", ...headers },
      body: method === "GET" ? undefined : JSON.stringify(payload ?? {}),
    });
    const res = await dispatch(req, p.split("?")[0].split("/"));
    return { status: res.status, data: await res.json().catch(() => ({})) };
  };
  const login = async (phone: string, pw = password,
    headers: Record<string, string> = {}) => {
    const r = await request("auth/mobile", "POST", { phone, password: pw }, headers);
    assert.equal(r.status, 200, JSON.stringify(r.data));
    return { authorization: "Bearer " + r.data.token, "x-installation": r.data.installation };
  };

  // --- Bot negative permissions -------------------------------------
  const staffAuth = await login("+966590000605");
  assert.equal((await request("beyond-bot", "POST",
    { kind: "chat", message: "كم عدد الموظفين؟" }, staffAuth)).status, 403,
    "employee must not reach the bot");

  const vehiclesAuth = await login("+966590000603");
  assert.equal((await request("beyond-bot", "POST",
    { kind: "chat", message: "كم عدد الموظفين؟" }, vehiclesAuth)).status, 403,
    "admin without the people scope must not read people data via the bot");

  const peopleAuth = await login("+966590000602");
  assert.equal((await request("beyond-bot", "POST",
    { kind: "live_token" }, peopleAuth)).status, 403,
    "admin with no bot permission row defaults to no Live");

  const revokedAuth = await login("+966590000604");
  assert.equal((await request("beyond-bot", "POST",
    { kind: "chat", message: "كم عدد الموظفين؟" }, revokedAuth)).status, 403,
    "can_use=false must block chat");
  assert.equal((await request("beyond-bot", "POST",
    { kind: "live_tool", message: "كم عدد الموظفين؟" }, revokedAuth)).status, 403,
    "can_use=false must block Live tools");

  // --- OTP full flow --------------------------------------------------
  // Password recovery is app-only: a request without the app platform
  // header (web browser/scanner) is refused before any code is sent.
  const phone = "+966590000605";
  const webAttempt = await request("auth/password-reset/request", "POST", { phone });
  assert.equal(webAttempt.status, 403, JSON.stringify(webAttempt.data));
  assert.equal(webAttempt.data.error, "app_only");

  const appHeaders = { "x-app-platform": "ios" };
  const sent = await request("auth/password-reset/request", "POST", { phone },
    appHeaders);
  assert.equal(sent.status, 200, JSON.stringify(sent.data));

  const wrong = await request("auth/password-reset/verify", "POST",
    { phone, code: "000000" }, appHeaders);
  assert.equal(wrong.status, 422);
  assert.equal(wrong.data.error, "invalid_code");

  const verified = await request("auth/password-reset/verify", "POST",
    { phone, code: "123456" }, appHeaders);
  assert.equal(verified.status, 200, JSON.stringify(verified.data));
  assert.ok(verified.data.reset_token);

  const badToken = await request("auth/password-reset/confirm", "POST",
    { phone, reset_token: "not-the-token", password: "phase6-password-2" },
    appHeaders);
  assert.equal(badToken.status, 422);

  const confirmed = await request("auth/password-reset/confirm", "POST",
    { phone, reset_token: verified.data.reset_token, password: "phase6-password-2" },
    appHeaders);
  assert.equal(confirmed.status, 200, JSON.stringify(confirmed.data));

  // Token is single-use, old password is dead, new password works, and
  // the pre-reset session was revoked.
  const reuse = await request("auth/password-reset/confirm", "POST",
    { phone, reset_token: verified.data.reset_token, password: "phase6-password-3" },
    appHeaders);
  assert.ok([409, 422].includes(reuse.status), `reuse status ${reuse.status}`);
  assert.equal((await request("me", "GET", undefined, staffAuth)).status, 401);
  assert.equal((await request("auth/mobile", "POST",
    { phone, password })).status, 401);
  await login(phone, "phase6-password-2",
    { "x-installation": staffAuth["x-installation"] });

  void owner; void staff;
});
