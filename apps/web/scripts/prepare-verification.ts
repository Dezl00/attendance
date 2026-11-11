import { randomBytes } from "node:crypto";
import { mkdir,writeFile } from "node:fs/promises";
import path from "node:path";
import { migrate,one,store } from "../server/db";
import { hashPassword } from "../server/identity";

async function main(){
  const directory=path.resolve(process.cwd(),"../../.verification");
  process.env.LOCAL_DATABASE_DIR=path.join(directory,"qa-db");delete process.env.DATABASE_URL;
  await mkdir(directory,{recursive:true});await migrate();
  const phone="+966590000099",password=randomBytes(24).toString("hex"),db=await store();
  const exists=await one(db,"SELECT id FROM users WHERE role='owner'");
  if(exists)throw Error("Verification database already initialized");
  await db.query("INSERT INTO users(employee_no,name,phone,employee_type,role,password_hash,change_required) VALUES('QA-OWNER','مسؤول الاختبار',$1,'administrative','owner',$2,false)",[phone,await hashPassword(password)]);
  await writeFile(path.join(directory,"credentials.json"),JSON.stringify({phone,password}),{mode:0o600});
  console.log("Verification account created. Isolated data is under .verification.");
}
main().catch(e=>{console.error(e.message);process.exitCode=1;}).finally(async()=>{await (await store()).close();});
