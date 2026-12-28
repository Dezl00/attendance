import { createHash } from "node:crypto";
import { Problem, requireThat, store, type DB } from "./db";

// One size contract for every upload route. The request body cap in
// api.ts (6.3M chars) is the outer bound; a single attachment data
// URL may use at most 4.5M chars (~3.3MB decoded) and an employee
// contract 6.0M chars (~4.4MB decoded), so every declared limit is
// actually reachable inside the body cap.
export const MAX_ATTACHMENT_DATA_CHARS = 4_500_000;
export const MAX_CONTRACT_DATA_CHARS = 6_000_000;
export const MAX_ATTACHMENT_BYTES = 4_500_000;
const MAX_DOWNLOAD_BYTES = 12_000_000;

const types: Record<string, string> = {
  "application/pdf": "pdf",
  "image/jpeg": "jpg",
  "image/jpg": "jpg",
  "image/png": "png",
  "image/webp": "webp",
  "application/msword": "doc",
  "application/vnd.openxmlformats-officedocument.wordprocessingml.document": "docx",
};
// Word documents are not images: Cloudinary stores them as raw
// assets. Everything else (including PDF) keeps the historical
// image resource type so existing assets stay reachable.
const resourceOf = (mime: string) =>
  mime === "application/msword" ||
  mime === "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    ? "raw"
    : "image";

// Magic-byte sniffing: the declared mime is never trusted on its
// own, on upload or on download. A thumbnail (JPEG) can therefore
// never be served where a PDF was asked for, and a renamed file
// cannot smuggle another type past the allow-list.
export function detectMime(bytes: Buffer): string | null {
  if (bytes.length >= 5 && bytes.subarray(0, 5).toString("latin1") === "%PDF-")
    return "application/pdf";
  if (bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff)
    return "image/jpeg";
  if (bytes.length >= 8 && bytes.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])))
    return "image/png";
  if (bytes.length >= 12 && bytes.subarray(0, 4).toString("latin1") === "RIFF" &&
      bytes.subarray(8, 12).toString("latin1") === "WEBP")
    return "image/webp";
  if (bytes.length >= 8 && bytes.subarray(0, 8).equals(Buffer.from([0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1])))
    return "application/msword";
  if (bytes.length >= 4 && bytes[0] === 0x50 && bytes[1] === 0x4b && bytes[2] === 0x03 && bytes[3] === 0x04)
    return "application/vnd.openxmlformats-officedocument.wordprocessingml.document";
  return null;
}
const normalize = (mime: string) => (mime === "image/jpg" ? "image/jpeg" : mime);
// What a download may legitimately be, given the stored mime: a PDF
// must be a PDF, a Word file must be that Word format, and an image
// may be any image format (the upload transformation can re-encode
// it); the detected type is what gets served.
function acceptable(storedMime: string, detected: string | null): detected is string {
  if (!detected) return false;
  if (storedMime.startsWith("image/")) return detected.startsWith("image/");
  return detected === storedMime;
}

function settings(resource = "image") {
  const { CLOUDINARY_CLOUD_NAME: cloud, CLOUDINARY_API_KEY: key, CLOUDINARY_API_SECRET: secret } = process.env;
  requireThat(cloud && key && secret, 503, "attachment_storage_unavailable");
  return { base: `https://api.cloudinary.com/v1_1/${encodeURIComponent(cloud!)}/${resource}`, key: key!, secret: secret! };
}
function signed(params: Record<string, string>, secret: string) {
  const value = Object.keys(params).sort().map(k => `${k}=${params[k]}`).join("&");
  return createHash("sha256").update(value + secret).digest("hex");
}

export async function storeAttachment(data: string | undefined, mime: string | undefined, group: string, owner: string) {
  if (!data) return null;
  requireThat(mime && types[mime] && data.startsWith(`data:${mime};base64,`), 422, "invalid_attachment");
  const encoded = data.slice(data.indexOf(",") + 1);
  requireThat(encoded.length <= MAX_CONTRACT_DATA_CHARS && /^[A-Za-z0-9+/]+={0,2}$/.test(encoded), 422, "invalid_attachment");
  const bytes = Buffer.from(encoded, "base64");
  requireThat(bytes.length > 0 && bytes.length <= MAX_ATTACHMENT_BYTES, 422, "invalid_attachment");
  requireThat(detectMime(bytes) === normalize(mime!), 422, "invalid_attachment");
  if (process.env.LOCAL_DATABASE_DIR && !process.env.DATABASE_URL && !process.env.CLOUDINARY_CLOUD_NAME && !process.env.CLOUDINARY_API_KEY && !process.env.CLOUDINARY_API_SECRET) return data;
  const resource = resourceOf(mime!);
  const { base, key, secret } = settings(resource);
  const params: Record<string, string> = {
    asset_folder: (process.env.CLOUDINARY_ASSET_FOLDER || "attendance-app") + "/" + group,
    public_id: owner + "/" + createHash("sha256").update(data).digest("hex"),
    timestamp: String(Math.floor(Date.now() / 1000)), type: "authenticated", overwrite: "false", format: types[mime!],
  };
  if (mime!.startsWith("image/")) params.transformation = "c_limit,w_1600,h_1600,q_auto:good";
  const form = new FormData();
  for (const [k, v] of Object.entries({ ...params, api_key: key, signature: signed(params, secret), file: data })) form.set(k, v);
  const response = await fetch(base + "/upload", { method: "POST", body: form, signal: AbortSignal.timeout(25000) });
  if (!response.ok) throw new Problem(503, "attachment_upload_failed");
  const asset = await response.json();
  requireThat(asset.public_id === params.public_id && asset.format === types[mime!], 503, "attachment_upload_failed");
  return "cloud:" + asset.public_id;
}

function signedDeliveryUrl(value: string, format: string, resource: string, transformation?: string) {
  const { secret } = settings(resource), cloud = process.env.CLOUDINARY_CLOUD_NAME;
  const publicId = value.slice(6), toSign = (transformation ? transformation + "/" : "") + `${publicId}.${format}`;
  const signature = createHash("sha1").update(toSign + secret).digest("base64").replace(/\+/g, "-").replace(/\//g, "_").slice(0, 8);
  return `https://res.cloudinary.com/${encodeURIComponent(cloud!)}/${resource}/authenticated/s--${signature}--/${transformation ? transformation + "/" : ""}${publicId}.${format}`;
}
function downloadUrl(value: string, format: string, resource: string) {
  const { base, key, secret } = settings(resource), now = Math.floor(Date.now() / 1000);
  const params = { public_id: value.slice(6), format, type: "authenticated", timestamp: String(now), expires_at: String(now + 120) };
  const query = new URLSearchParams({ ...params, api_key: key, signature: signed(params, secret) });
  return base + "/download?" + query;
}

// Ordered, type-correct candidates. The first entry is the fast
// path (a 1080px preview for images, the signed download for
// documents); fallbacks run one at a time only when the previous
// candidate failed or its magic bytes did not match the stored
// type. No parallel race, so no quota is burned on losing requests
// and no thumbnail can win over the real document.
function candidates(value: string, mime: string, original = false): string[] {
  if (mime === "application/pdf") return [
    downloadUrl(value, "pdf", "image"),
    signedDeliveryUrl(value, "pdf", "image"),
    signedDeliveryUrl(value, "pdf", "raw"),
    downloadUrl(value, "pdf", "raw"),
  ];
  if (mime.startsWith("image/")) {
    const format = types[mime];
    const others = ["jpg", "png", "webp"].filter(f => f !== format);
    if (original) return [
      signedDeliveryUrl(value, format, "image"),
      downloadUrl(value, format, "image"),
      ...others.map(f => signedDeliveryUrl(value, f, "image")),
    ];
    return [
      signedDeliveryUrl(value, format, "image", "w_1080,q_auto:eco"),
      downloadUrl(value, format, "image"),
      signedDeliveryUrl(value, format, "image"),
      ...others.map(f => signedDeliveryUrl(value, f, "image")),
    ];
  }
  const format = types[mime];
  return [downloadUrl(value, format, "raw"), signedDeliveryUrl(value, format, "raw")];
}

async function fetchCapped(url: string, headers?: Record<string, string>): Promise<Buffer> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 8000);
  try {
    const response = await fetch(url, { cache: "no-store", headers, signal: controller.signal });
    if (!response.ok) throw new Error(String(response.status));
    const declared = Number(response.headers.get("content-length") ?? 0);
    if (declared > MAX_DOWNLOAD_BYTES) throw new Error("too_large");
    if (!response.body) {
      const bytes = Buffer.from(await response.arrayBuffer());
      if (bytes.length > MAX_DOWNLOAD_BYTES) throw new Error("too_large");
      return bytes;
    }
    const reader = response.body.getReader();
    const chunks: Uint8Array[] = [];
    let total = 0;
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.length;
      if (total > MAX_DOWNLOAD_BYTES) { controller.abort(); throw new Error("too_large"); }
      chunks.push(value);
    }
    return Buffer.concat(chunks);
  } finally { clearTimeout(timer); }
}

export async function attachmentBytes(value: string, mime: string, original = false): Promise<{ bytes: Buffer; mime: string }> {
  mime = normalize(mime);
  requireThat(value && types[mime], 404, "not_found");
  if (value.startsWith("data:")) {
    const bytes = Buffer.from(value.slice(value.indexOf(",") + 1), "base64");
    const detected = detectMime(bytes);
    requireThat(acceptable(mime, detected), 503, "attachment_unavailable");
    return { bytes, mime: detected };
  }
  requireThat(value.startsWith("cloud:"), 404, "not_found");
  const statuses: string[] = [];
  for (const target of candidates(value, mime, original)) {
    try {
      const bytes = await fetchCapped(target);
      const detected = detectMime(bytes);
      if (acceptable(mime, detected)) return { bytes, mime: detected };
      statuses.push("type_mismatch");
    } catch (error) {
      statuses.push(error instanceof Error ? error.message : "failed");
    }
  }
  // Last resort: ask the Admin API where the asset actually lives
  // (covers legacy uploads whose format/resource drifted), then
  // fetch that URL with the same magic-byte check.
  for (const resource of ["image", "raw"]) {
    try {
      const { base, key, secret } = settings(resource);
      const info = await fetchCapped(
        `${base}/resources/${resource}/authenticated/${encodeURIComponent(value.slice(6))}`,
        { Authorization: "Basic " + Buffer.from(`${key}:${secret}`).toString("base64") });
      const asset = JSON.parse(info.toString("utf8"));
      const target = asset.secure_url || asset.url;
      if (!target) continue;
      const bytes = await fetchCapped(target);
      const detected = detectMime(bytes);
      if (acceptable(mime, detected)) return { bytes, mime: detected };
      statuses.push("type_mismatch");
    } catch (error) {
      statuses.push(error instanceof Error ? error.message : "failed");
    }
  }
  throw new Problem(503, "attachment_unavailable_" + statuses.join("_"));
}

// Assets are content-addressed per owner, so the same file can be
// referenced by several rows. Destroy only when no row anywhere
// still points at it.
const REFERENCE_COLUMNS: [string, string][] = [
  ["leave_requests", "attachment_data"],
  ["complaints", "attachment_data"],
  ["vehicles", "contract"],
  ["vehicle_files", "asset"],
  ["users", "contract_file_data"],
];
export async function deleteAttachmentIfUnreferenced(value: string | null | undefined): Promise<boolean> {
  if (!value?.startsWith("cloud:")) return false;
  const db = await store();
  for (const [table, column] of REFERENCE_COLUMNS) {
    const row = (await db.query(`SELECT 1 AS found FROM "${table}" WHERE "${column}"=$1 LIMIT 1`, [value])).rows[0];
    if (row) return false;
  }
  const publicId = value.slice(6);
  for (const resource of ["image", "raw"]) {
    const { base, key, secret } = settings(resource);
    const params = { public_id: publicId, type: "authenticated", timestamp: String(Math.floor(Date.now() / 1000)) };
    const form = new FormData();
    for (const [k, v] of Object.entries({ ...params, api_key: key, signature: signed(params, secret) })) form.set(k, v);
    const response = await fetch(base + "/destroy", { method: "POST", body: form, signal: AbortSignal.timeout(15000) });
    if (!response.ok) throw new Problem(503, "attachment_delete_failed_" + response.status);
    const result = (await response.json())?.result;
    if (result === "ok") return true;
    // "not found" under this resource type: try the other one.
  }
  return false;
}
// Queue orphan cleanup after the surrounding transaction commits
// (db.defer), so a rollback never deletes a still-referenced file
// and Cloudinary latency never holds the transaction open.
export function scheduleAttachmentCleanup(db: DB, value: string | null | undefined) {
  if (!value?.startsWith("cloud:")) return;
  const task = async () => { await deleteAttachmentIfUnreferenced(value); };
  if (db.defer) db.defer(task);
  else void task().catch(error => console.error("[attachment-cleanup]", error instanceof Error ? error.message : "failed"));
}

export async function serveAttachment(value: string, mime: string, name: string, req: Request) {
  mime = normalize(mime);
  requireThat(value && types[mime], 404, "not_found");
  const url = new URL(req.url), download = url.searchParams.get("download") === "1";
  const headers = { "Cache-Control": "private, no-store", "Referrer-Policy": "no-referrer" };
  // Preview delivery for the mobile viewer: authorization already
  // happened in the route that resolved this attachment, so hand
  // back a signed direct Cloudinary preview URL and let the app
  // download it in one hop instead of proxying base64 through here.
  // The signature is unguessable and the asset stays authenticated;
  // save/share use delivery without preview and get original bytes.
  if (url.searchParams.get("delivery") === "1" && url.searchParams.get("preview") === "1" &&
      mime.startsWith("image/") && value.startsWith("cloud:"))
    return Response.json({
      url: signedDeliveryUrl(value, types[mime], "image", "w_1080,q_auto:eco"),
      mime, preview: true,
    }, { headers });
  const original = url.searchParams.get("delivery") === "1" && url.searchParams.get("preview") !== "1";
  const { bytes, mime: detected } = await attachmentBytes(value, mime, original);
  if (url.searchParams.get("delivery") === "1")
    return Response.json({ data: `data:${detected};base64,${bytes.toString("base64")}` }, { headers });
  return new Response(new Uint8Array(bytes), {
    headers: {
      ...headers, "Content-Type": detected,
      "Content-Disposition": (download ? "attachment" : "inline") + "; filename*=UTF-8''" + encodeURIComponent(name || "attachment"),
      "X-Content-Type-Options": "nosniff", "Content-Security-Policy": "sandbox",
    },
  });
}
