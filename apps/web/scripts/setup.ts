import { migrate, store, one, audit } from "../server/db";
import { hashPassword, passwordInput, phoneInput } from "../server/identity";

async function main() {
  await migrate();
  if (process.argv.includes("--owner")) {
    const phone = phoneInput.parse(process.env.BOOTSTRAP_PHONE);
    const password = passwordInput.parse(process.env.BOOTSTRAP_PASSWORD);
    const name = process.env.BOOTSTRAP_NAME?.trim();
    if (!name) throw new Error("BOOTSTRAP_NAME required");
    await (await store()).transaction(async db => {
      await db.query("LOCK TABLE users IN EXCLUSIVE MODE");
      if (await one(db,"SELECT id FROM users WHERE role='owner'")) throw new Error("Owner already exists");
      const owner=await one(db,"INSERT INTO users(employee_no,name,phone,employee_type,role,password_hash,change_required) VALUES('OWNER',$1,$2,'administrative','owner',$3,false) RETURNING id",[name,phone,await hashPassword(password)]);
      await audit(db,owner.id,"owner_bootstrapped",owner.id);
    });
  }
  console.log("Database setup complete.");
}
main().catch(e=>{console.error(e.message);process.exitCode=1;}).finally(async()=>{await (await store()).close();});
