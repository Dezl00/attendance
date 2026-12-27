import { createHash } from "node:crypto";
import { readFile, readdir } from "node:fs/promises";
import path from "node:path";
import { Pool } from "pg";

export interface DB {
  query<T extends Record<string, any> = Record<string, any>>(sql: string, values?: any[]): Promise<{ rows: T[] }>;
  // Present only inside a transaction: queue external side effects
  // (FCM, geocoding, Cloudinary cleanup) to run AFTER commit, so a
  // slow third party never holds a pooled connection or a row lock,
  // and a rollback never sends a notification for a write that
  // did not happen. Outside a transaction it is absent and callers
  // run the effect immediately.
  defer?(task: () => Promise<void>): void;
}
// Run queued post-commit effects; one failure never masks the
// committed result or blocks the remaining effects.
export async function runDeferred(tasks: (() => Promise<void>)[]) {
  for (const task of tasks) {
    try { await task(); }
    catch (error) { console.error("[deferred]", error instanceof Error ? error.message : "failed"); }
  }
}
interface Store extends DB { transaction<T>(work: (tx: DB) => Promise<T>): Promise<T>; close(): Promise<void> }

async function connect(): Promise<Store> {
  if (process.env.DATABASE_URL) {
    const pool = new Pool({
      connectionString: process.env.DATABASE_URL, max: 5,
      // A stuck query or a forgotten transaction must release its
      // connection instead of starving the small pool forever.
      connectionTimeoutMillis: 5000,
      idleTimeoutMillis: 30000,
      statement_timeout: 120000,
      query_timeout: 125000,
      lock_timeout: 10000,
      idle_in_transaction_session_timeout: 30000,
    });
    pool.on("error", error => console.error("[db-pool]", error.message));
    return {
      query: (q, v) => pool.query(q, v),
      async transaction(work) {
        const c = await pool.connect();
        const deferred: (() => Promise<void>)[] = [];
        const tx: DB = { query: (q, v) => c.query(q, v), defer: task => { deferred.push(task); } };
        try {
          await c.query("BEGIN");
          const result = await work(tx);
          await c.query("COMMIT");
          c.release();
          await runDeferred(deferred);
          return result;
        } catch (e) {
          try { await c.query("ROLLBACK"); } finally { c.release(); }
          throw e;
        }
      },
      close: () => pool.end(),
    };
  }
  if (!process.env.LOCAL_DATABASE_DIR) throw new Error("Set DATABASE_URL or an explicit LOCAL_DATABASE_DIR for single-process development.");
  // PGlite is a devDependency: this branch is local development/tests
  // only. Production sets DATABASE_URL and never reaches this import.
  const { PGlite } = await import("@electric-sql/pglite");
  const db = new PGlite(process.env.LOCAL_DATABASE_DIR);
  await db.waitReady;
  return {
    query: (q, v) => db.query(q, v),
    async transaction(work) {
      const deferred: (() => Promise<void>)[] = [];
      const result = await db.transaction(tx => work({
        query: (q, v) => tx.query(q, v), defer: task => { deferred.push(task); },
      }));
      await runDeferred(deferred);
      return result;
    },
    close: () => db.close(),
  };
}
const shared = globalThis as typeof globalThis & { attendanceStore?: Promise<Store> };
export function store() { return shared.attendanceStore ??= connect().catch(e => { delete shared.attendanceStore; throw e; }); }
// Escape LIKE/ILIKE wildcards in user search text so "%" and "_"
// match literally instead of scanning as patterns.
export const likePattern = (value: string) =>
  "%" + value.replace(/[\\%_]/g, ch => "\\" + ch) + "%";

// Bounded retention for rows whose only job is short-lived dedup or
// rate limiting. Attendance events, audit (immutable by trigger),
// sessions and devices (referenced by events) are never pruned here.
export async function pruneEphemeral(db: DB) {
  const batch = async (sql: string) => {
    try { await db.query(sql); }
    catch (error) { console.error("[prune]", error instanceof Error ? error.message : "failed"); }
  };
  await batch("DELETE FROM attendance_reminder_deliveries WHERE work_day < CURRENT_DATE - 90");
  await batch("DELETE FROM attendance_reminders WHERE work_day < CURRENT_DATE - 90");
  await batch("DELETE FROM login_limits WHERE since < now() - interval '1 day'");
  await batch("DELETE FROM password_resets WHERE expires_at < now() - interval '7 days'");
  // Phase 7 retention: only rows whose job is dedup/rate-limiting or
  // long-dead delivery state. Attendance events (GPS evidence), the
  // audit trail (immutable by trigger) and devices are company
  // records and are never pruned here; sessions referenced by events
  // cannot be deleted either, so only unreferenced dead sessions go.
  await batch("DELETE FROM write_rate_limits WHERE window_start < now() - interval '2 days'");
  await batch("DELETE FROM beyond_bot_rate WHERE window_start < now() - interval '2 days'");
  await batch("DELETE FROM beyond_bot_chat_idempotency WHERE created_at < now() - interval '7 days'");
  await batch("DELETE FROM beyond_bot_live_mints WHERE minted_at < now() - interval '1 day'");
  await batch(`DELETE FROM sessions s WHERE (s.revoked_at IS NOT NULL OR s.expires_at < now())
    AND s.created_at < now() - interval '90 days'
    AND NOT EXISTS (SELECT 1 FROM events e WHERE e.session_id = s.id)`);
  await batch("DELETE FROM notifications WHERE read_at IS NOT NULL AND read_at < now() - interval '365 days'");
}

const migrationState = globalThis as typeof globalThis & {
  attendanceMigrations?: Map<string, Promise<void>>;
};
export function migrate(): Promise<void> {
  // One run per process per database. The key is a digest, never the
  // connection string itself.
  const key = digest(process.env.DATABASE_URL ?? process.env.LOCAL_DATABASE_DIR ?? "");
  const runs = migrationState.attendanceMigrations ??= new Map();
  let run = runs.get(key);
  if (!run) {
    run = runMigrations().catch(error => { runs.delete(key); throw error; });
    runs.set(key, run);
  }
  return run;
}
async function runMigrations() {
  const directory = path.join(process.cwd(), "database");
  const files = (await readdir(directory)).filter(name => /^\d+_.+\.sql$/.test(name)).sort();
  // Fast path for cold starts: one unlocked query proves every
  // migration is already applied, so no file reads, no transaction
  // and no exclusive lock before authentication. The full path
  // below still verifies checksums whenever anything is pending.
  const db0 = await store();
  try {
    const applied = new Set((await db0.query("SELECT version FROM schema_migrations")).rows.map(row => Number(row.version)));
    if (files.every(name => applied.has(Number(name.split("_")[0])))) return;
  } catch { /* schema_migrations does not exist yet: full path */ }
  const migrations = await Promise.all(files.map(async name => ({
    version:Number(name.split("_")[0]),sql:await readFile(path.join(directory,name),"utf8"),
  })));
  // Settling the legacy offline queue now needs the schedule tables before the v20 constraint.
  migrations.sort((a,b)=>(a.version===20?24.5:a.version)-(b.version===20?24.5:b.version));
  const db = await store();
  await db.transaction(async tx => {
    await tx.query("CREATE TABLE IF NOT EXISTS schema_migrations (version int PRIMARY KEY, checksum text NOT NULL)");
    await tx.query("LOCK TABLE schema_migrations IN EXCLUSIVE MODE");
    const applied = new Map((await tx.query("SELECT version,checksum FROM schema_migrations")).rows.map(row=>[row.version,row.checksum]));
    for (const {version,sql} of migrations) {
      const previous = applied.get(version);
      const checksum = digest(sql.replaceAll("\r\n","\n"));
      if (previous !== undefined) { if (previous !== checksum) throw new Error(`Migration ${version} checksum mismatch`); continue; }
      if (version === 20) {
        const { settlePendingOfflineEvents } = await import("./attendance");
        await settlePendingOfflineEvents(tx);
      }
      // Split only at statement boundaries, preserving the PL/pgSQL function body.
      // Full-line comments are stripped first: a semicolon inside a comment
      // (migration 045) otherwise splits into an invalid statement and the
      // whole migration transaction rolls back. The checksum above still
      // covers the original file, so applied migrations are unaffected.
      const executable = sql.split("\n").filter(line => !/^\s*--/.test(line)).join("\n");
      for (const statement of executable.match(/(?:\$\$[\s\S]*?\$\$|[^;$]|\$(?!\$))+;/g) ?? []) await tx.query(statement);
      await tx.query("INSERT INTO schema_migrations VALUES($1,$2)",[version,checksum]);
    }
  });
}
export const digest = (value: string) => createHash("sha256").update(value).digest("hex");
export async function audit(db: DB, actor: string | null, action: string, subject?: string, detail: unknown = {}) {
  await db.query("INSERT INTO audit(actor,action,subject,detail) VALUES($1,$2,$3,$4::jsonb)",[actor,action,subject ?? null,JSON.stringify(detail)]);
}
export class Problem extends Error { constructor(public status: number, public code: string) { super(code); } }
export function requireThat(test: unknown, status: number, code: string): asserts test { if (!test) throw new Problem(status,code); }
export const one = async (db: DB, q: string, v: unknown[] = []) => (await db.query(q,v)).rows[0];
