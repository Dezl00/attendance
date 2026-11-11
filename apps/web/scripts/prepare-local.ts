import { randomBytes } from "node:crypto";
import { mkdir,writeFile,access } from "node:fs/promises";
import path from "node:path";
import { audit,migrate,one,store } from "../server/db";
import { hashPassword } from "../server/identity";

// Creates a blank local installation and one random bootstrap account.
// This command refuses to alter a previously initialized installation.
async function main(){
  if(process.env.DATABASE_URL)throw Error("Use db:setup --owner with environment-provided credentials for a remote database.");
  const root=path.resolve(process.cwd(),"../.."),local=path.join(root,".local");
  await mkdir(local,{recursive:true});
  const envFile=path.join(process.cwd(),".env.local");
  try{await access(envFile);throw Error(".env.local already exists. Use the documented setup commands.");}
  catch(e){if((e as NodeJS.ErrnoException).code!=="ENOENT")throw e;}
  process.env.LOCAL_DATABASE_DIR=path.join(local,"database");
  await migrate();
  const db=await store(),phone=process.env.BOOTSTRAP_PHONE??"+966590000001",password=randomBytes(24).toString("base64url");
  await db.transaction(async tx=>{
    await tx.query("LOCK TABLE users IN EXCLUSIVE MODE");
    if(await one(tx,"SELECT id FROM users LIMIT 1"))throw Error("Local database already has accounts.");
    const u=await one(tx,"INSERT INTO users(employee_no,name,phone,employee_type,role,password_hash,change_required) VALUES('OWNER',$1,$2,'administrative','owner',$3,false) RETURNING id",[process.env.BOOTSTRAP_NAME??"المسؤول الرئيسي",phone,await hashPassword(password)]);
    await audit(tx,u.id,"owner_bootstrapped",u.id);
  });
  await writeFile(envFile,"LOCAL_DATABASE_DIR="+process.env.LOCAL_DATABASE_DIR.replaceAll("\\","/")+"\nPUBLIC_ORIGIN=http://localhost:3000\n");
  await writeFile(path.join(local,"login.txt"),"Beyond Attendance local administrator\nPhone "+phone+"\nPassword "+password+"\n",{mode:0o600});
  console.log("Created blank local database. Credentials are in .local/login.txt at the project root.");
}
main().catch(e=>{console.error(e.message);process.exitCode=1;}).finally(async()=>{await (await store()).close();});
