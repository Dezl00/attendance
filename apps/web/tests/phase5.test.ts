import test from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { createCipheriv, createHash, randomBytes, randomUUID } from "node:crypto";
import { gzipSync } from "node:zlib";
import { dispatch } from "../server/api";
import { migrate, one, store } from "../server/db";
import { hashPassword } from "../server/identity";
import { attachmentBytes, deleteAttachmentIfUnreferenced, detectMime, serveAttachment, storeAttachment } from "../server/attachments";
import { decryptBackup, encryptBackup, readBackup, runBackup } from "../server/backup";

const PDF = Buffer.concat([Buffer.from("%PDF-1.7\n"), Buffer.alloc(64, 1)]);
const JPEG = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(64, 2)]);
const WEBP = Buffer.concat([Buffer.from("RIFF"), Buffer.alloc(4), Buffer.from("WEBP"), Buffer.alloc(32, 3)]);
const DOCX = Buffer.concat([Buffer.from([0x50, 0x4b, 0x03, 0x04]), Buffer.alloc(64, 4)]);
const dataUrl = (mime: string, bytes: Buffer) => `data:${mime};base64,${bytes.toString("base64")}`;

test("phase5: magic bytes gate uploads and legacy data URLs", async () => {
  assert.equal(detectMime(PDF), "application/pdf");
  assert.equal(detectMime(JPEG), "image/jpeg");
  assert.equal(detectMime(WEBP), "image/webp");
  assert.equal(detectMime(DOCX),
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document");
  assert.equal(detectMime(Buffer.from("not a file at all")), null);

  process.env.LOCAL_DATABASE_DIR = mkdtempSync(path.join(tmpdir(), "phase5-unit-"));
  delete process.env.DATABASE_URL;
  for (const key of ["CLOUDINARY_CLOUD_NAME", "CLOUDINARY_API_KEY", "CLOUDINARY_API_SECRET"])
    delete process.env[key];
  // Local fallback stores the data URL, but only after the sniff.
  assert.equal(await storeAttachment(dataUrl("image/jpeg", JPEG), "image/jpeg", "leaves", "u1"),
    dataUrl("image/jpeg", JPEG));
  await assert.rejects(
    storeAttachment(dataUrl("image/jpeg", PDF), "image/jpeg", "leaves", "u1"),
    /invalid_attachment/);
  await assert.rejects(
    storeAttachment(dataUrl("application/pdf", JPEG), "application/pdf", "leaves", "u1"),
    /invalid_attachment/);

  const ok = await attachmentBytes(dataUrl("application/pdf", PDF), "application/pdf");
  assert.equal(ok.mime, "application/pdf");
  assert.ok(ok.bytes.equals(PDF));
  // A JPEG thumbnail stored against a PDF row is never served as PDF.
  await assert.rejects(attachmentBytes(dataUrl("application/pdf", JPEG), "application/pdf"),
    /attachment_unavailable/);
});

test("phase5: cloud download is sequential and type-correct", async (t) => {
  process.env.CLOUDINARY_CLOUD_NAME = "demo";
  process.env.CLOUDINARY_API_KEY = "key";
  process.env.CLOUDINARY_API_SECRET = "secret";
  const realFetch = globalThis.fetch;
  t.after(() => { globalThis.fetch = realFetch; });

  // PDF: first candidate answers with a JPEG thumbnail; it must be
  // rejected by magic bytes and the next candidate tried, in order,
  // with no parallel requests.
  const seen: string[] = [];
  let active = 0, maxActive = 0;
  globalThis.fetch = (async (url: any) => {
    active++; maxActive = Math.max(maxActive, active);
    await new Promise(resolve => setTimeout(resolve, 5));
    active--;
    seen.push(String(url));
    return new Response(new Uint8Array(seen.length === 1 ? JPEG : PDF), { status: 200 });
  }) as typeof fetch;
  const pdf = await attachmentBytes("cloud:owner/abc", "application/pdf");
  assert.equal(pdf.mime, "application/pdf");
  assert.ok(pdf.bytes.equals(PDF));
  assert.equal(seen.length, 2);
  assert.equal(maxActive, 1);
  assert.ok(!seen.some(url => url.includes("w_1080")), "no thumbnail candidate for PDF");

  // Image: the fast 1080px preview wins in one request, and the
  // detected (re-encoded) type is what gets served.
  seen.length = 0;
  globalThis.fetch = (async (url: any) => {
    seen.push(String(url));
    return new Response(new Uint8Array(WEBP), { status: 200 });
  }) as typeof fetch;
  const image = await attachmentBytes("cloud:owner/def", "image/jpeg");
  assert.equal(image.mime, "image/webp");
  assert.equal(seen.length, 1);
  assert.ok(seen[0].includes("w_1080"));
});

test("phase5: preview delivery returns a direct signed URL, original stays full", async (t) => {
  process.env.CLOUDINARY_CLOUD_NAME = "demo";
  process.env.CLOUDINARY_API_KEY = "key";
  process.env.CLOUDINARY_API_SECRET = "secret";
  const realFetch = globalThis.fetch;
  t.after(() => { globalThis.fetch = realFetch; });
  let fetches = 0;
  globalThis.fetch = (async () => { fetches++; return new Response(new Uint8Array(JPEG), { status: 200 }); }) as typeof fetch;
  const preview = await serveAttachment("cloud:owner/def", "image/jpeg", "a.jpg",
    new Request("https://x.test/api?delivery=1&preview=1"));
  const body = await preview.json();
  assert.equal(fetches, 0, "preview URL is issued without proxying bytes");
  assert.ok(body.url.startsWith("https://res.cloudinary.com/demo/image/authenticated/s--"));
  assert.ok(body.url.includes("w_1080,q_auto:eco"));
  assert.equal(body.preview, true);
  // Save/share delivery (no preview) fetches the original: the
  // first candidate carries no preview transformation.
  const seen: string[] = [];
  globalThis.fetch = (async (url: any) => { seen.push(String(url)); return new Response(new Uint8Array(JPEG), { status: 200 }); }) as typeof fetch;
  const original = await serveAttachment("cloud:owner/def", "image/jpeg", "a.jpg",
    new Request("https://x.test/api?delivery=1"));
  assert.ok((await original.json()).data.startsWith("data:image/jpeg;base64,"));
  assert.ok(!seen[0].includes("w_1080"), "original delivery never uses the preview transform");
});

test("phase5: backup v2 scrypt round-trip and legacy v1 still decrypts", () => {
  const pass = "phase5-test-passphrase-0123456789";
  const dump = { created_at: "2026-12-27T00:00:00.000Z", format: "x", tables: { users: [{ id: 1 }] } };
  const plain = gzipSync(Buffer.from(JSON.stringify(dump)));
  const v2 = encryptBackup(plain, pass);
  assert.equal(v2.subarray(0, 4).toString("ascii"), "BKB2");
  assert.deepEqual(readBackup(v2, pass), dump);
  assert.throws(() => decryptBackup(v2, pass + "x"));

  // Legacy format exactly as pre-phase-5 backups were written.
  const iv = randomBytes(12);
  const cipher = createCipheriv("aes-256-gcm", createHash("sha256").update(pass).digest(), iv);
  const v1 = Buffer.concat([iv, cipher.update(plain), cipher.final(), cipher.getAuthTag()]);
  assert.deepEqual(readBackup(v1, pass), dump);
});

test("phase5: backup endpoint token, rate limit, snapshot, retention", async (t) => {
  delete process.env.DATABASE_URL;
  process.env.LOCAL_DATABASE_DIR = mkdtempSync(path.join(tmpdir(), "phase5-"));
  await migrate();
  const db = await store(); t.after(() => db.close());
  const password = "phase5-password-1";
  const hash = await hashPassword(password);
  const owner = await one(db,
    "INSERT INTO users(employee_no,name,phone,employee_type,role,password_hash,change_required,account_ready) VALUES('P5O','P5 Owner','+966590000501','administrative','owner',$1,false,true) RETURNING id", [hash]);
  const staff = await one(db,
    "INSERT INTO users(employee_no,name,phone,employee_type,role,password_hash,change_required,account_ready) VALUES('P5E','P5 Staff','+966590000502','worker','employee',$1,false,true) RETURNING id", [hash]);

  const token = "phase5-backup-token";
  const pass = "phase5-backup-passphrase-0123456789";
  process.env.BACKUP_TOKEN_SHA256 = createHash("sha256").update(token).digest("hex");
  process.env.CLOUDINARY_CLOUD_NAME = "demo";
  process.env.CLOUDINARY_API_KEY = "key";
  process.env.CLOUDINARY_API_SECRET = "secret";
  process.env.TRUST_PROXY = "1";
  const realFetch = globalThis.fetch;
  t.after(() => { globalThis.fetch = realFetch; delete process.env.TRUST_PROXY; });

  let listStatus = 200;
  const destroyed: string[] = [];
  const deletedIds: string[] = [];
  globalThis.fetch = (async (url: any, init: any = {}) => {
    const target = String(url);
    if (target.endsWith("/raw/upload") && init.body?.get?.("format") === "enc")
      return Response.json({ public_id: "attendance-backups/x" });
    if (target.includes("/resources/raw/authenticated")) {
      if (listStatus !== 200) return new Response("no", { status: listStatus });
      const resources = Array.from({ length: 23 }, (_, i) => ({
        public_id: `attendance-backups/beyond-backup-202601${String(23 - i).padStart(2, "0")}-000000`,
        created_at: `2026-01-${String(23 - i).padStart(2, "0")}T00:00:00Z`,
      }));
      return Response.json({ resources });
    }
    if (init.method === "DELETE") {
      const ids = new URL(target).searchParams.getAll("public_ids[]");
      deletedIds.push(...ids);
      return Response.json({ deleted: Object.fromEntries(ids.map(id => [id, "deleted"])) });
    }
    if (target.endsWith("/destroy")) {
      destroyed.push(String(init.body.get("public_id")));
      return Response.json({ result: "ok" });
    }
    if (target.endsWith("/image/upload") || target.endsWith("/raw/upload")) {
      const publicId = String(init.body.get("public_id"));
      return Response.json({ public_id: publicId, format: String(init.body.get("format")) });
    }
    return new Response("unexpected " + target, { status: 500 });
  }) as typeof fetch;

  const backupRequest = (presented: string, ip: string) => new Request("http://localhost/api/v1/backup/run", {
    method: "POST",
    headers: { "x-backup-token": presented, "x-backup-pass": pass, "x-forwarded-for": ip },
  });
  // Ten wrong guesses from one IP, then even the right token is
  // rate-limited from that IP; another IP is unaffected.
  for (let i = 0; i < 10; i++)
    await assert.rejects(runBackup(backupRequest("wrong", "203.0.113.1")), /not_found/);
  await assert.rejects(runBackup(backupRequest(token, "203.0.113.1")), /rate_limited/);

  const result = await runBackup(backupRequest(token, "203.0.113.2"));
  assert.equal(result.ok, true);
  assert.equal(result.kept, 20);
  assert.equal(result.deleted, 3);
  assert.equal(result.retention_error, null);
  assert.equal(deletedIds.length, 3);
  assert.ok(result.tables > 10 && result.rows >= 2);
  const restored = readBackup(Buffer.from(result.file_base64!, "base64"), pass) as any;
  assert.equal(restored.format, "beyond-attendance-json-gzip-aes256gcm-scrypt-v2");
  assert.ok(restored.tables.users.some((u: any) => u.id === owner.id));
  const auditRow = await one(db, "SELECT detail FROM audit WHERE action='backup_run' ORDER BY id DESC LIMIT 1");
  assert.equal(auditRow.detail.retention_error, null);

  // Retention failure is reported, not silent, and the backup
  // itself still succeeds.
  listStatus = 500;
  const degraded = await runBackup(backupRequest(token, "203.0.113.2"));
  assert.equal(degraded.ok, true);
  assert.equal(degraded.retention_error, "list_failed_500");
  listStatus = 200;

  // No env hash: fail closed, no baked-in fallback.
  delete process.env.BACKUP_TOKEN_SHA256;
  await assert.rejects(runBackup(backupRequest(token, "203.0.113.2")), /backup_token_unconfigured/);
  process.env.BACKUP_TOKEN_SHA256 = createHash("sha256").update(token).digest("hex");

  // Employee contract goes to Cloudinary; replacing and then
  // deleting the employee destroys the orphaned assets after commit.
  const request = async (pathName: string, method = "GET", payload?: any, headers: Record<string, string> = {}) => {
    const req = new Request("http://localhost/api/v1/" + pathName, {
      method, headers: { "content-type": "application/json", ...headers },
      body: method === "GET" ? undefined : JSON.stringify(payload ?? {}),
    });
    const res = await dispatch(req, pathName.split("?")[0].split("/"));
    return { status: res.status, data: await res.json() };
  };
  const login = await request("auth/mobile", "POST", { phone: "+966590000501", password });
  assert.equal(login.status, 200, JSON.stringify(login.data));
  const auth = { authorization: "Bearer " + login.data.token, "x-installation": login.data.installation };

  const docxMime = "application/vnd.openxmlformats-officedocument.wordprocessingml.document";
  let upload = await request(`employees/${staff.id}/contract`, "POST",
    { file_name: "contract.docx", file_type: docxMime, file_data: dataUrl(docxMime, DOCX) }, auth);
  assert.equal(upload.status, 200, JSON.stringify(upload.data));
  let stored = (await one(db, "SELECT contract_file_data FROM users WHERE id=$1", [staff.id])).contract_file_data;
  assert.ok(String(stored).startsWith("cloud:"), stored);
  const firstAsset = String(stored).slice(6);

  // A renamed JPEG cannot pose as a contract PDF.
  upload = await request(`employees/${staff.id}/contract`, "POST",
    { file_name: "fake.pdf", file_type: "application/pdf", file_data: dataUrl("application/pdf", JPEG) }, auth);
  assert.equal(upload.status, 422, JSON.stringify(upload.data));

  upload = await request(`employees/${staff.id}/contract`, "POST",
    { file_name: "contract.pdf", file_type: "application/pdf", file_data: dataUrl("application/pdf", PDF) }, auth);
  assert.equal(upload.status, 200, JSON.stringify(upload.data));
  stored = (await one(db, "SELECT contract_file_data FROM users WHERE id=$1", [staff.id])).contract_file_data;
  const secondAsset = String(stored).slice(6);
  assert.ok(destroyed.includes(firstAsset), "replaced contract asset destroyed");

  // Referenced assets are never destroyed.
  await db.query(
    "INSERT INTO leave_requests(user_id,kind,start_day,end_day,reason,attachment_type,attachment_data) VALUES($1,'ordinary','2026-12-28','2026-12-28','x','application/pdf',$2)",
    [staff.id, stored]);
  assert.equal(await deleteAttachmentIfUnreferenced(stored), false);
  assert.ok(!destroyed.includes(secondAsset));
  await db.query("DELETE FROM leave_requests WHERE user_id=$1", [staff.id]);

  const removed = await request(`employees/${staff.id}`, "DELETE", {}, auth);
  assert.equal(removed.status, 200, JSON.stringify(removed.data));
  const after = await one(db, "SELECT contract_file_data,deleted_at FROM users WHERE id=$1", [staff.id]);
  assert.equal(after.contract_file_data, null);
  assert.ok(after.deleted_at);
  assert.ok(destroyed.includes(secondAsset), "deleted employee contract asset destroyed");

  // Vehicle delete: rows, audit entry, and both orphaned assets
  // (contract + event file) are cleaned up after commit.
  const car = await one(db,
    "INSERT INTO vehicles(make,model,plate,vin,insurer,insurance_end,oil_interval,km,reading_due,contract,contract_type,contract_name) VALUES('Toyota','Hilux','P5-1','VINP51','Ins','2027-01-01',5000,100,'2027-01-01','cloud:veh/contract','application/pdf','c.pdf') RETURNING id");
  const eventId = randomUUID();
  await db.query("INSERT INTO vehicle_events(id,vehicle,actor,kind,details,status) VALUES($1,$2,$3,'maintenance','{}','done')",
    [eventId, car.id, owner.id]);
  await db.query("INSERT INTO vehicle_files(event,name,mime,asset) VALUES($1,'f.jpg','image/jpeg','cloud:veh/file')", [eventId]);
  const carRemoved = await request(`vehicles/${car.id}/delete`, "POST", { confirm_plate: "P5-1" }, auth);
  assert.equal(carRemoved.status, 200, JSON.stringify(carRemoved.data));
  assert.equal(await one(db, "SELECT id FROM vehicles WHERE id=$1", [car.id]), undefined);
  assert.ok(await one(db, "SELECT id FROM audit WHERE action='vehicle_deleted' AND subject=$1", [car.id]));
  assert.ok(destroyed.includes("veh/contract") && destroyed.includes("veh/file"));
});
