import { createHash } from "node:crypto";
import { readFile, readdir } from "node:fs/promises";
import path from "node:path";
import { Pool } from "pg";

export interface DB {
  query<T extends Record<string, any> = Record<string, any>>(sql: string, values?: any[]): Promise<{ rows: T[] }>;
}
interface Store extends DB { transaction<T>(work: (tx: DB) => Promise<T>): Promise<T>; close(): Promise<void> }

async function connect(): Promise<Store> {
  if (process.env.DATABASE_URL) {
    const pool = new Pool({ connectionString: process.env.DATABASE_URL, max: 5 });
    return {
      query: (q, v) => pool.query(q, v),
      async transaction(work) {
        const c = await pool.connect();
        try { await c.query("BEGIN"); const result = await work(c); await c.query("COMMIT"); return result; }
        catch (e) { await c.query("ROLLBACK"); throw e; } finally { c.release(); }
      },
      close: () => pool.end(),
    };
  }
  if (!process.env.LOCAL_DATABASE_DIR) throw new Error("Set DATABASE_URL or an explicit LOCAL_DATABASE_DIR for single-process development.");
  const { PGlite } = await import("@electric-sql/pglite");
  const db = new PGlite(process.env.LOCAL_DATABASE_DIR);
  await db.waitReady;
  return { query: (q, v) => db.query(q, v), transaction: work => db.transaction(tx => work(tx)), close: () => db.close() };
}
const shared = globalThis as typeof globalThis & { attendanceStore?: Promise<Store> };
export function store() { return shared.attendanceStore ??= connect().catch(e => { delete shared.attendanceStore; throw e; }); }
export async function migrate() {
  const directory = path.join(process.cwd(), "database");
  const files = (await readdir(directory)).filter(name => /^\d+_.+\.sql$/.test(name)).sort();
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
