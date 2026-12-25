import { createCipheriv, createHash, randomBytes } from "node:crypto";
import { gzipSync } from "node:zlib";
import { Problem, requireThat, store } from "./db";

// Encrypted full-database backup to Cloudinary (authenticated raw asset).
// Caller must present the backup token (only its SHA-256 hash lives here)
// and the encryption passphrase in headers; neither is stored server-side.
const TOKEN_HASH = "f59b0a18d98f2679efac1397c0cfc8c1956c3e16d4c9f14ff35090fc60a044c7";
const KEEP = 20;

function settings() {
  const { CLOUDINARY_CLOUD_NAME: cloud, CLOUDINARY_API_KEY: key, CLOUDINARY_API_SECRET: secret } = process.env;
  requireThat(cloud && key && secret, 503, "backup_storage_unavailable");
  return { cloud: cloud!, key: key!, secret: secret!, base: `https://api.cloudinary.com/v1_1/${encodeURIComponent(cloud!)}/raw` };
}
function signed(params: Record<string, string>, secret: string) {
  const value = Object.keys(params).sort().map(k => `${k}=${params[k]}`).join("&");
  return createHash("sha256").update(value + secret).digest("hex");
}

export async function runBackup(req: Request) {
  const token = req.headers.get("x-backup-token") ?? "";
  requireThat(createHash("sha256").update(token).digest("hex") === TOKEN_HASH, 404, "not_found");
  const pass = req.headers.get("x-backup-pass") ?? "";
  requireThat(pass.length >= 20, 422, "backup_pass_required");

  const db = await store();
  const tables = (await db.query(
    "SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename")).rows.map(r => r.tablename as string);
  const dump: Record<string, unknown[]> = {};
  let rowCount = 0;
  for (const table of tables) {
    const rows = (await db.query(`SELECT * FROM "${table.replaceAll('"', '""')}"`)).rows;
    dump[table] = rows;
    rowCount += rows.length;
  }
  const plain = gzipSync(Buffer.from(JSON.stringify({
    created_at: new Date().toISOString(), format: "beyond-attendance-json-gzip-aes256gcm-v1", tables: dump,
  })));
  const iv = randomBytes(12);
  const cipher = createCipheriv("aes-256-gcm", createHash("sha256").update(pass).digest(), iv);
  const encrypted = Buffer.concat([iv, cipher.update(plain), cipher.final(), cipher.getAuthTag()]);

  const stamp = new Date().toISOString().slice(0, 16).replace(/[-:T]/g, "").replace(/(\d{8})(\d{4})/, "$1-$2");
  const name = `beyond-backup-${stamp}`;
  const publicId = `attendance-backups/${name}`;
  const { cloud, key, secret, base } = settings();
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

  // Retention: keep newest KEEP backups, delete older ones.
  let kept = 1, deleted = 0;
  try {
    const list = await fetch(`${base}/resources/raw/authenticated?prefix=${encodeURIComponent("attendance-backups/")}&max_results=100`, {
      headers: { Authorization: "Basic " + Buffer.from(`${key}:${secret}`).toString("base64") },
      signal: AbortSignal.timeout(15000),
    });
    if (list.ok) {
      const resources = ((await list.json()).resources ?? [])
        .sort((a: any, b: any) => String(b.created_at).localeCompare(String(a.created_at)));
      kept = Math.min(resources.length, KEEP);
      const old = resources.slice(KEEP).map((r: any) => r.public_id);
      if (old.length) {
        const query = new URLSearchParams({ type: "authenticated" });
        for (const id of old) query.append("public_ids[]", id);
        const del = await fetch(`${base}/resources/raw/upload?${query}`, {
          method: "DELETE",
          headers: { Authorization: "Basic " + Buffer.from(`${key}:${secret}`).toString("base64") },
          signal: AbortSignal.timeout(15000),
        });
        if (del.ok) deleted = old.length;
      }
    }
  } catch { /* retention is best-effort; the backup itself succeeded */ }

  const now = Math.floor(Date.now() / 1000);
  const dl = { public_id: publicId, format: "enc", type: "authenticated", timestamp: String(now), expires_at: String(now + 86400) };
  const downloadUrl = `${base}/download?` + new URLSearchParams({ ...dl, api_key: key, signature: signed(dl, secret) });
  return {
    ok: true, name: `${name}.enc`, public_id: asset.public_id ?? publicId,
    size_bytes: encrypted.length, tables: tables.length, rows: rowCount,
    kept, deleted, download_url: downloadUrl,
    file_base64: encrypted.length <= 8_000_000 ? encrypted.toString("base64") : undefined,
  };
}
