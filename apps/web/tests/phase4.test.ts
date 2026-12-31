import test from "node:test";
import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import path from "node:path";
import { randomUUID } from "node:crypto";
import { dispatch } from "../server/api";
import { migrate, one, store } from "../server/db";
import { hashPassword, sessionFields } from "../server/identity";
import { OFFLINE_MAX_AGE_MS, offlineTimeProblem } from "../server/attendance";
import { riyadhDay } from "../lib/schedule";

test("phase4: offline age bound is 72h with a 5-minute future skew", () => {
  const now = new Date("2026-12-27T12:00:00Z");
  assert.equal(OFFLINE_MAX_AGE_MS, 72 * 60 * 60_000);
  assert.equal(offlineTimeProblem(new Date(+now - OFFLINE_MAX_AGE_MS), now), "");
  assert.equal(offlineTimeProblem(new Date(+now - OFFLINE_MAX_AGE_MS - 1), now), "offline_expired");
  assert.equal(offlineTimeProblem(new Date(+now + 5 * 60_000), now), "");
  assert.equal(offlineTimeProblem(new Date(+now + 5 * 60_000 + 1), now), "invalid_time");
  // The session profile never carries the sensitive HR fields.
  for (const key of ["bank_account", "national_id", "passport_number", "birth_date",
    "address_street", "personal_email", "insurance_document_no"])
    assert.ok(!sessionFields.split(",").includes(key), key);
});

test("phase4: mobile clients gate mock/reduced location and load details on demand", () => {
  for (const app of ["iphone", "mobile"]) {
    const session = readFileSync(path.join(process.cwd(), "..", app, "lib/data/session.dart"), "utf8");
    assert.ok(session.includes("position.isMocked"), app);
    assert.ok(session.includes("LocationAccuracyStatus.reduced"), app);
    const account = readFileSync(path.join(process.cwd(), "..", app, "lib/ui/account_screen.dart"), "utf8");
    assert.ok(account.includes("me/details"), app);
    const editor = readFileSync(path.join(process.cwd(), "..", app, "lib/ui/admin.dart"), "utf8");
    assert.ok(editor.includes("_detailLoaded"), app);
    const i18n = readFileSync(path.join(process.cwd(), "..", app, "lib/i18n.dart"), "utf8");
    for (const key of ["mock_location", "location_reduced", "offline_expired", "invalid_location"])
      assert.ok(i18n.includes(`'${key}'`), `${app} ${key}`);
  }
  const plist = readFileSync(path.join(process.cwd(), "../iphone/ios/Runner/Info.plist"), "utf8");
  // Apple ITMS-90683 requires the Always purpose string because referenced
  // location APIs may access it; the app still only requests When In Use.
  assert.ok(plist.includes("NSLocationAlwaysAndWhenInUseUsageDescription"));
  assert.ok(plist.includes("NSLocationWhenInUseUsageDescription"));
});

test("phase4: offline forgery bounds and sensitive-field trimming", async (t) => {
  delete process.env.DATABASE_URL;
  // PGlite needs ~41MB; os.tmpdir() is a small tmpfs shared by
  // every parallel test file, which exhausts it (bare WASM
  // ErrnoError). Keep the throwaway DB on disk under the
  // gitignored .local/ and remove it after close.
  const localRoot = path.resolve(process.cwd(), "..", "..", ".local");
  mkdirSync(localRoot, { recursive: true });
  const dbDir = mkdtempSync(path.join(localRoot, "phase4-"));
  process.env.LOCAL_DATABASE_DIR = dbDir;
  await migrate();
  const db = await store();
  t.after(async () => { await db.close(); rmSync(dbDir, { recursive: true, force: true }); });
  const password = "phase4-password-1";
  const hash = await hashPassword(password);
  const owner = await one(db,
    "INSERT INTO users(employee_no,name,phone,employee_type,role,password_hash,change_required,account_ready,bank_account,national_id) VALUES('P4O','P4 Owner','+966590000401','administrative','owner',$1,false,true,'SA00OWNER','1000000001') RETURNING id", [hash]);
  const staff = await one(db,
    "INSERT INTO users(employee_no,name,phone,employee_type,role,password_hash,change_required,account_ready,bank_account,national_id,passport_number,birth_date,address_street) VALUES('P4E','P4 Staff','+966590000402','worker','employee',$1,false,true,'SA00STAFF','1000000002','P123','1990-01-01','Secret Street') RETURNING id", [hash]);
  const request = async (pathName: string, method = "GET", payload?: any, headers: Record<string, string> = {}) => {
    const req = new Request("http://localhost/api/v1/" + pathName, {
      method, headers: { "content-type": "application/json", ...headers },
      body: method === "GET" ? undefined : JSON.stringify(payload ?? {}),
    });
    const res = await dispatch(req, pathName.split("?")[0].split("/"));
    return { status: res.status, data: await res.json(), headers: res.headers };
  };
  const expect = async (p: ReturnType<typeof request>, status = 200) => {
    const r = await p; assert.equal(r.status, status, JSON.stringify(r.data)); return r.data;
  };
  const ownerLogin = await expect(request("auth/mobile", "POST", { phone: "+966590000401", password }));
  const ownerAuth = { authorization: "Bearer " + ownerLogin.token, "x-installation": ownerLogin.installation };
  const staffLogin = await expect(request("auth/mobile", "POST", { phone: "+966590000402", password }));
  const staffAuth = { authorization: "Bearer " + staffLogin.token, "x-installation": staffLogin.installation };

  // Login and me carry no sensitive fields; me/details (own record) does.
  for (const profile of [ownerLogin.user, staffLogin.user,
    await expect(request("me", "GET", undefined, staffAuth)),
    (await expect(request("session/overview", "GET", undefined, staffAuth))).me]) {
    for (const key of ["bank_account", "national_id", "passport_number", "birth_date", "address_street"])
      assert.ok(!(key in profile), key);
  }
  const details = await expect(request("me/details", "GET", undefined, staffAuth));
  assert.equal(details.bank_account, "SA00STAFF");
  assert.equal(details.national_id, "1000000002");

  // The employees list (default and view=list) is trimmed; the
  // single record for a people-scope admin is not.
  for (const pathName of ["employees", "employees?view=list", "employees?view=devices"]) {
    const rows = await expect(request(pathName, "GET", undefined, ownerAuth));
    const row = rows.find((r: any) => r.id === staff.id);
    assert.ok(row, pathName);
    // national_id is in the list for the web residence-number column.
    for (const key of ["bank_account", "passport_number", "birth_date", "address_street"])
      assert.ok(!(key in row), `${pathName} ${key}`);
  }
  const single = await expect(request("employees/" + staff.id, "GET", undefined, ownerAuth));
  assert.equal(single.bank_account, "SA00STAFF");
  // An old mobile editor (list-based, HR fields empty) cannot wipe
  // stored sensitive fields; its other edits still apply.
  const wiped = await expect(request("employees/" + staff.id, "PATCH", {
    name: "P4 Staff Renamed", email: "", personal_email: "", department: "", job_title: "",
    bank_account: "", nationality: "", national_id: "", passport_number: "", birth_date: "",
    address_street: "", employee_type: "worker", role: "employee", active: true,
  }, ownerAuth));
  assert.equal(wiped.name, "P4 Staff Renamed");
  assert.equal(wiped.bank_account, "SA00STAFF");
  assert.equal(wiped.national_id, "1000000002");
  await expect(request("employees/" + staff.id, "GET", undefined, staffAuth), 403);

  // Offline evidence bounds.
  const project = await expect(request("projects", "POST",
    { name: "P4 Site", region: "R", code: "P4", latitude: 24.7, longitude: 46.7, radius: 500 }, ownerAuth));
  // Check-in closes 3 hours after the 06:00 shift start, so a
  // punch taken "30 minutes ago" is only legit before 09:30
  // Riyadh and this test used to pass or fail by time of day.
  // Anchor the legit offline punch to the most recent 07:00
  // Riyadh (shift start +1h, inside the window): under 24h old,
  // so inside the 72h offline bound and after the device link
  // backdated below.
  const legitAt = new Date(riyadhDay() + "T07:00:00+03:00");
  if (+legitAt > Date.now()) legitAt.setUTCDate(legitAt.getUTCDate() - 1);
  const legitDay = riyadhDay(legitAt);
  if (new Date(legitDay + "T12:00:00Z").getUTCDay() === 5)
    await expect(request("exceptions", "POST",
      { user_id: staff.id, work_day: legitDay, kind: "friday_work", reason: "phase4" }, ownerAuth));
  const punch = (over: Record<string, unknown> = {}) => ({
    id: randomUUID(), kind: "in", latitude: 24.7, longitude: 46.7, accuracy: 5,
    client_at: new Date().toISOString(), offline: true, ...over,
  });
  const send = (body: any) => expect(request("attendance/events", "POST", body, staffAuth));
  // The staff device was linked days ago, as in real use; evidence
  // from before a device was linked stays invalid.
  await db.query("UPDATE devices SET linked_at=now()-interval '2 days' WHERE user_id=$1", [staff.id]);
  // Older than 72 hours: rejected, and no attendance record appears.
  const old = await send(punch({ client_at: new Date(Date.now() - OFFLINE_MAX_AGE_MS - 60_000).toISOString() }));
  assert.equal(old.status, "rejected"); assert.equal(old.reason, "offline_expired");
  // Far-future device time: rejected.
  const future = await send(punch({ client_at: new Date(Date.now() + 60 * 60_000).toISOString() }));
  assert.equal(future.status, "rejected"); assert.equal(future.reason, "invalid_time");
  // Reported mock location: rejected even inside the geofence.
  const mocked = await send(punch({ mocked: true }));
  assert.equal(mocked.status, "rejected"); assert.equal(mocked.reason, "mock_location");
  // Null-island coordinates: rejected.
  const nullIsland = await send(punch({ latitude: 0, longitude: 0 }));
  assert.equal(nullIsland.status, "rejected"); assert.equal(nullIsland.reason, "invalid_location");
  // Past the check-in window (previous day 10:00 Riyadh, 4 hours
  // after shift start): rejected as checkin_closed, even though
  // the offline evidence itself is fresh and in-geofence.
  const late = await send(punch({ client_at: new Date(+legitAt - 21 * 3600_000).toISOString() }));
  assert.equal(late.status, "rejected"); assert.equal(late.reason, "checkin_closed");
  assert.equal((await one(db, "SELECT count(*)::int n FROM attendance WHERE user_id=$1", [staff.id])).n, 0);
  // A legitimate recent offline punch still syncs and is approved.
  const legit = await send(punch({ client_at: legitAt.toISOString() }));
  assert.equal(legit.status, "approved", JSON.stringify(legit));
  assert.equal(legit.project_id, project.id);

  // Vehicles: the assignee never receives VIN/insurance/contract;
  // the vehicles-scope manager (owner) still does.
  const car = await expect(request("vehicles", "POST", {
    make: "Toyota", model: "Hilux", plate: "ABC 1234", vin: "VINSECRET123",
    insurer: "Secret Insurance", insurance_end: "2027-06-01", oil_interval: 10000,
    oil_km: 1000, km: 2000, assignee: staff.id,
  }, ownerAuth));
  const staffCars = await expect(request("vehicles", "GET", undefined, staffAuth));
  assert.equal(staffCars.rows.length, 1);
  assert.equal(staffCars.rows[0].vin, null);
  assert.equal(staffCars.rows[0].insurer, null);
  assert.equal(staffCars.rows[0].insurance_end, null);
  assert.equal(staffCars.rows[0].contract_name, null);
  assert.equal(staffCars.rows[0].plate, "ABC 1234");
  const staffCar = await expect(request("vehicles/" + car.id, "GET", undefined, staffAuth));
  assert.equal(staffCar.vin, null); assert.equal(staffCar.insurer, null);
  const ownerCars = await expect(request("vehicles", "GET", undefined, ownerAuth));
  assert.equal(ownerCars.rows[0].vin, "VINSECRET123");
  assert.equal(ownerCars.rows[0].insurer, "Secret Insurance");
  const ownerCar = await expect(request("vehicles/" + car.id, "GET", undefined, ownerAuth));
  assert.equal(ownerCar.vin, "VINSECRET123");
  // History details are scrubbed for the assignee too.
  await db.query("INSERT INTO vehicle_events(id,vehicle,actor,kind,details,status) VALUES($1,$2,$3,'created',$4,'done')",
    [randomUUID(), car.id, staff.id, JSON.stringify({ plate: "ABC 1234", vin: "VINSECRET123", insurer: "Secret Insurance" })]);
  const staffEvents = await expect(request(`vehicles/${car.id}/events`, "GET", undefined, staffAuth));
  assert.ok(!JSON.stringify(staffEvents).includes("VINSECRET123"));
  assert.ok(!JSON.stringify(staffEvents).includes("Secret Insurance"));
  assert.ok(owner.id);
});
