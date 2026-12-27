import { createCipheriv, createDecipheriv, createHash, randomBytes, scryptSync, timingSafeEqual } from "node:crypto";
import { gunzipSync, gzipSync } from "node:zlib";
import { audit, digest, one, Problem, requireThat, store } from "./db";
import { clientIp } from "./identity";

// Encrypted full-database backup to Cloudinary (authenticated raw
// asset), run by the every-3-days job and emailed as a ZIP. The
// caller presents the backup token and the encryption passphrase in
// headers; neither is stored server-side. Only the token's SHA-256
// hash lives in the BACKUP_TOKEN_SHA256 environment variable —
// never in this public repository. Without it the endpoint fails
// closed (503) instead of falling back to a baked-in hash.
const KEEP = 20;

// File format v2: "BKB2" | salt(16) | iv(12) | ciphertext | tag(16),
// key = scrypt(passphrase, salt, 32, N=32768, r=8, p=1).
// Legacy v1 files are iv(12) | ciphertext | tag(16) with
// key = sha256(passphrase); decryptBackup still reads them, so
// every backup taken before this change stays restorable with the
// same passphrase.
const MAGIC = Buffer.from("BKB2", "ascii");
const SCRYPT = { N: 32768, r: 8, p: 1, maxmem: 128 * 1024 * 1024 };
export function encryptBackup(plain: Buffer, pass: string): Buffer {
  const salt = randomBytes(16), iv = randomBytes(12);
  const cipher = createCipheriv("aes-256-gcm", scryptSync(pass, salt, 32, SCRYPT), iv);
  return Buffer.concat([MAGIC, salt, iv, cipher.update(plain), cipher.final(), cipher.getAuthTag()]);
}
export function decryptBackup(file: Buffer, pass: string): Buffer {
  if (file.subarray(0, 4).equals(MAGIC)) {
    const salt = file.subarray(4, 20), iv = file.subarray(20, 32);
    const decipher = createDecipheriv("aes-256-gcm", scryptSync(pass, salt, 32, SCRYPT), iv);
    decipher.setAuthTag(file.subarray(file.length - 16));
    return Buffer.concat([decipher.update(file.subarray(32, file.length - 16)), decipher.final()]);
  }
  const iv = file.subarray(0, 12);
  const decipher = createDecipheriv("aes-256-gcm", createHash("sha256").update(pass).digest(), iv);
  decipher.setAuthTag(file.subarray(file.length - 16));
  return Buffer.concat([decipher.update(file.subarray(12, file.length - 16)), decipher.final()]);
}

function settings() {
  const { CLOUDINARY_CLOUD_NAME: cloud, CLOUDINARY_API_KEY: key, CLOUDINARY_API_SECRET: secret } = process.env;
  requireThat(cloud && key && secret, 503, "backup_storage_unavailable");
  return { cloud: cloud!, key: key!, secret: secret!, base: `https://api.cloudinary.com/v1_1/${encodeURIComponent(cloud!)}/raw` };
}
function signed(params: Record<string, string>, secret: string) {
  const value = Object.keys(params).sort().map(k => `${k}=${params[k]}`).join("&");
  return createHash("sha256").update(value + secret).digest("hex");
}

// Fixed-window limits in the shared login_limits table (pruned
// daily). Failed token guesses are capped per IP and globally; a
// valid token may start at most 12 runs a day, so a leaked token
// cannot burn Cloudinary quota in a loop. The scheduled job runs
// once every 3 days, far below every cap.
async function limitState(key: string, windowMinutes: number): Promise<number> {
  const db = await store();
  const row = await one(db,
    "SELECT attempts FROM login_limits WHERE key=$1 AND since>now()-($2||' minutes')::interval",
    [key, String(windowMinutes)]);
  return row?.attempts ?? 0;
}
async function consumeLimit(key: string, windowMinutes: number) {
  const db = await store();
  await db.query(`INSERT INTO login_limits VALUES($1,1,now()) ON CONFLICT(key) DO UPDATE SET
    attempts=CASE WHEN login_limits.since<now()-($2||' minutes')::interval THEN 1 ELSE login_limits.attempts+1 END,
    since=CASE WHEN login_limits.since<now()-($2||' minutes')::interval THEN now() ELSE login_limits.since END`,
    [key, String(windowMinutes)]);
}

export async function runBackup(req: Request) {
  const expected = (process.env.BACKUP_TOKEN_SHA256 ?? "").trim().toLowerCase();
  requireThat(/^[0-9a-f]{64}$/.test(expected), 503, "backup_token_unconfigured");
  const ip = clientIp(req);
  const failKeys = [...(ip ? ["backup:fail-ip:" + digest(ip)] : []), "backup:fail:global"];
  for (const key of failKeys)
    requireThat(await limitState(key, 15) < (key.endsWith("global") ? 120 : 10), 429, "rate_limited");
  const token = req.headers.get("x-backup-token") ?? "";
  const presented = createHash("sha256").update(token).digest();
  if (!timingSafeEqual(presented, Buffer.from(expected, "hex"))) {
    for (const key of failKeys) await consumeLimit(key, 15);
    throw new Problem(404, "not_found");
  }
  const pass = req.headers.get("x-backup-pass") ?? "";
  requireThat(pass.length >= 20, 422, "backup_pass_required");
  requireThat(await limitState("backup:run:global", 24 * 60) < 12, 429, "rate_limited");
  await consumeLimit("backup:run:global", 24 * 60);

  // One repeatable-read, read-only snapshot: every table is read as
  // of the same instant, so a write landing mid-dump cannot leave
  // the backup with a child row whose parent is missing (or the
  // reverse). Encryption and upload happen after the transaction
  // closes, so no connection is held during third-party calls.
  const db = await store();
  const { dump, rowCount, tableCount } = await db.transaction(async tx => {
    await tx.query("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY");
    const tables = (await tx.query(
      "SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename")).rows.map(r => r.tablename as string);
    const dump: Record<string, unknown[]> = {};
    let rowCount = 0;
    for (const table of tables) {
      const rows = (await tx.query(`SELECT * FROM "${table.replaceAll('"', '""')}"`)).rows;
      dump[table] = rows;
      rowCount += rows.length;
    }
    return { dump, rowCount, tableCount: tables.length };
  });
  const plain = gzipSync(Buffer.from(JSON.stringify({
    created_at: new Date().toISOString(),
    format: "beyond-attendance-json-gzip-aes256gcm-scrypt-v2",
    tables: dump,
  })));
  const encrypted = encryptBackup(plain, pass);

  const stamp = new Date().toISOString().slice(0, 19).replace(/[-:T]/g, "").replace(/(\d{8})(\d{6})/, "$1-$2");
  const name = `beyond-backup-${stamp}`;
  const publicId = `attendance-backups/${name}`;
  const { key, secret, base } = settings();
  const params: Record<string, string> = {
    asset_folder: "attendance-backups", public_id: publicId, format: "enc",
    timestamp: String(Math.floor(Date.now() / 1000)), type: "authenticated", overwrite: "true",
  };
  const form = new FormData();
  for (const [k, v] of Object.entries({ ...params, api_key: key, signature: signed(params, secret) })) form.set(k, v);
  form.set("file", new Blob([new Uint8Array(encrypted)], { type: "application/octet-stream" }), `${name}.enc`);
  const upload = await fetch(base + "/upload", { method: "POST", body: form, signal: AbortSignal.timeout(60000) });
  if (!upload.ok) throw new Problem(503, "backup_upload_failed_" + upload.status);
  const asset = await upload.json();

  // Retention: keep the newest KEEP backups, delete the rest in
  // verified batches. A failure here never fails the backup that
  // just succeeded, but it is reported in the response (and the
  // audit row) instead of vanishing silently.
  let kept = 1, deleted = 0, retentionError: string | null = null;
  try {
    const auth = { Authorization: "Basic " + Buffer.from(`${key}:${secret}`).toString("base64") };
    const resources: { public_id: string; created_at: string }[] = [];
    let cursor = "";
    for (let page = 0; page < 5; page++) {
      const list = await fetch(
        `${base}/resources/raw/authenticated?prefix=${encodeURIComponent("attendance-backups/")}&max_results=500` +
        (cursor ? `&next_cursor=${encodeURIComponent(cursor)}` : ""),
        { headers: auth, signal: AbortSignal.timeout(15000) });
      if (!list.ok) throw new Error("list_failed_" + list.status);
      const body = await list.json();
      resources.push(...(body.resources ?? []));
      cursor = body.next_cursor ?? "";
      if (!cursor) break;
    }
    resources.sort((a, b) =>
      String(b.created_at).localeCompare(String(a.created_at)) ||
      String(b.public_id).localeCompare(String(a.public_id)));
    kept = Math.min(resources.length, KEEP);
    const old = resources.slice(KEEP).map(r => r.public_id);
    for (let i = 0; i < old.length; i += 100) {
      const batch = old.slice(i, i + 100);
      const query = new URLSearchParams({ type: "authenticated" });
      for (const id of batch) query.append("public_ids[]", id);
      const del = await fetch(`${base}/resources/raw/upload?${query}`, {
        method: "DELETE", headers: auth, signal: AbortSignal.timeout(15000),
      });
      if (!del.ok) throw new Error("delete_failed_" + del.status);
      const outcome = (await del.json())?.deleted ?? {};
      const gone = batch.filter(id => outcome[id] === "deleted" || outcome[id] === "not_found").length;
      deleted += gone;
      if (gone < batch.length) retentionError = `delete_unconfirmed_${batch.length - gone}`;
    }
  } catch (error) {
    retentionError = error instanceof Error ? error.message : "retention_failed";
    console.error("[backup-retention]", retentionError);
  }

  try {
    await audit(db, null, "backup_run", publicId,
      { tables: tableCount, rows: rowCount, size_bytes: encrypted.length, kept, deleted, retention_error: retentionError });
  } catch (error) {
    console.error("[backup-audit]", error instanceof Error ? error.message : "failed");
  }

  const now = Math.floor(Date.now() / 1000);
  const dl = { public_id: publicId, format: "enc", type: "authenticated", timestamp: String(now), expires_at: String(now + 86400) };
  const downloadUrl = `${base}/download?` + new URLSearchParams({ ...dl, api_key: key, signature: signed(dl, secret) });
  return {
    ok: true, name: `${name}.enc`, public_id: asset.public_id ?? publicId,
    size_bytes: encrypted.length, tables: tableCount, rows: rowCount,
    kept, deleted, retention_error: retentionError, download_url: downloadUrl,
    file_base64: encrypted.length <= 8_000_000 ? encrypted.toString("base64") : undefined,
  };
}

// Restore-side helper (also exercised by tests): decrypt either
// format and gunzip back to the JSON dump.
export function readBackup(file: Buffer, pass: string): unknown {
  return JSON.parse(gunzipSync(decryptBackup(file, pass)).toString("utf8"));
}
