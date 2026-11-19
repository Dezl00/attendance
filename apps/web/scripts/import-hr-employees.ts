import ExcelJS from "exceljs";
import { migrate, one, store } from "../server/db";
import { hashPassword, phoneInput, secret } from "../server/identity";

const source=process.argv.find(x=>!x.startsWith("-")&&x.endsWith(".xlsx")) ?? "C:/Users/LENOVO/Desktop/ماستر داتا الاتش ار.xlsx";
const apply=process.argv.includes("--apply");
async function main(){
const workbook=new ExcelJS.Workbook();
await workbook.xlsx.readFile(source);
const sheet=workbook.worksheets.find(s=>s.name.trim()==="الموظفين");
if(!sheet)throw new Error("Sheet الموظفين was not found");
const header=sheet.getRow(1).values as unknown[];
const col=(label:string)=>header.findIndex(v=>String(v??"").trim()===label);
let invalidDates=0;
const columns={
  name:col("اسم الموظف"),work_email:col("البريد الإلكتروني للعمل"),department:col("القسم"),job_title:col("المنصب الوظيفي"),personal_email:col("بريد الكتروني خاص"),phone:col("هاتف خاص"),bank_account:col("الحساب البنكي"),nationality:col("الجنسية (البلد)"),national_id:col("رقم الهوية /الإقامة"),residence_expiry:col("تاريخ انتهاء الإقامة"),passport_number:col("رقم جواز السفر"),passport_expiry:col("تاريخ انتهاء الجواز"),gender:col("الجنس"),birth_date:col("تاريخ الميلاد"),residency_status:col("غير مقيم"),marital_status:col("الحالة الاجتماعية"),address_street:col("عنوان العمل/الشارع"),address_country:col("عنوان العمل/الدولة"),address_city:col("عنوان العمل/المدينة"),address_state:col("عنوان العمل/الولاية"),address_postal_code:col("عنوان العمل/الرمز البريدي"),contract_reference:col("مرجع العقد"),contract_start:col("تاريخ البدء"),contract_end:col("تاريخ الانتهاء"),contract_type:col("نوع العقد"),insurance_document_no:col("رقم وثيقة التامين"),insurance_expiry:col("تاريخ نهاية وثيقة التامين"),
};
if(Object.values(columns).some(v=>v<0))throw new Error("One or more expected HR columns are missing");
const text=(v:unknown)=>v==null?null:String(v).trim()||null;
const date=(v:unknown,display?:string)=>{
  if(v==null||v==="")return null;
  const d=v instanceof Date?v:Number.isFinite(Number(v))?new Date(Math.round((Number(v)-25569)*86400000)):new Date(String(v));
  if(!Number.isFinite(+d)){invalidDates++;return display?.trim()||String(v);}
  return d.toISOString().slice(0,10);
};
const digits=(v:unknown)=>String(v??"").replace(/[٠-٩]/g,c=>String(c.charCodeAt(0)-1632)).replace(/\D/g,"");
function phoneData(value:unknown){
  const raw=digits(value);
  const local=raw.startsWith("966")?raw.slice(3):raw.startsWith("0")?raw.slice(1):raw;
  if(!/^5\d{8}$/.test(local))return null;
  return {phone:phoneInput.parse("0"+local),password:"0"+local};
}
function employeeType(title:string|null,department:string|null){
  const value=(title??"")+" "+(department??"");
  if(/مهندس|engineer|safety/i.test(value))return "engineer";
  if(/مشرف|مدير|supervisor|manager|lead/i.test(value))return "supervisor";
  if(/إدار|مالي|محاسب|administrat|finance|account/i.test(value))return "administrative";
  return "worker";
}
const rows=[] as Array<{name:string;phone:string|null;password:string|null;employee_type:string;values:Record<string,unknown>}>;
const seenPhones=new Set<string>();let missingPhones=0,invalidPhones=0,duplicateRows=0;
for(let n=2;n<=sheet.rowCount;n++){
  const row=sheet.getRow(n),name=text(row.getCell(columns.name).text||row.getCell(columns.name).value);
  if(!name)continue;
  let phone=phoneData(row.getCell(columns.phone).text||row.getCell(columns.phone).value);
  if(phone&&seenPhones.has(phone.phone)){duplicateRows++;phone=null;}else if(phone)seenPhones.add(phone.phone);
  if(!phone){const raw=digits(row.getCell(columns.phone).text||row.getCell(columns.phone).value);if(raw)invalidPhones++;else missingPhones++;}
  const values:Record<string,unknown>={};
  for(const [key,index] of Object.entries(columns)){
    if(key==="name"||key==="phone")continue;
    const cell=row.getCell(index),raw=cell.value;
    values[key==="work_email"?"email":key]=key.endsWith("_expiry")||["birth_date","contract_start","contract_end"].includes(key)?date(raw,cell.text):text(cell.text||raw);
  }
  rows.push({name,phone:phone?.phone??null,password:phone?.password??null,employee_type:employeeType(text(row.getCell(columns.job_title).text||row.getCell(columns.job_title).value),text(row.getCell(columns.department).text||row.getCell(columns.department).value)),values});
}
console.log(JSON.stringify({source,employeesInSource:sheet.rowCount-1,employeesWithNames:rows.length,accountsWithUniquePhones:rows.filter(r=>r.phone).length,profilesWithoutAccounts:rows.filter(r=>!r.phone).length,missingPhones,invalidPhones,duplicatePhoneRows:duplicateRows,invalidDateValues:invalidDates,apply},null,2));
if(!apply){console.log("Preflight complete; rerun with --apply to import.");process.exit(0);}
await migrate();
const db=await store();
try{
let adminPhoneConflicts=0;
await db.transaction(async tx=>{
    for(const item of rows){
      let existing=item.phone?await one(tx,"SELECT id,role FROM users WHERE phone=$1 AND deleted_at IS NULL FOR UPDATE",[item.phone]):null;
      if(existing&&existing.role!=="employee"){
        item.phone=null;item.password=null;existing=null;adminPhoneConflicts++;
      }
      const fields=Object.keys(item.values),values=Object.values(item.values);
      if(existing){
        await tx.query(`UPDATE users SET name=$2,employee_type=$3,password_hash=$4,change_required=false,${fields.map((k,i)=>`${k}=$${i+5}`).join(",")} WHERE id=$1`,[existing.id,item.name,item.employee_type,await hashPassword(item.password??secret()),...values]);
      }else{
        const employeeNo=await one(tx,"SELECT lpad(nextval('internal_employee_number_seq')::text,8,'0') AS value");
        await tx.query(`INSERT INTO users(name,employee_no,phone,employee_type,role,active,account_ready,password_hash,change_required,${fields.join(",")})
          VALUES($1,$2,$3,$4,'employee',$5,$6,$7,false,${fields.map((_,i)=>`$${i+8}`).join(",")})`,[item.name,employeeNo.value,item.phone,item.employee_type,!!item.phone,!!item.phone,await hashPassword(item.password??secret()),...values]);
      }
    }
  });
  console.log(JSON.stringify({imported:rows.length,accountsWithPhones:rows.filter(r=>r.phone).length,profilesWithoutAccounts:rows.filter(r=>!r.phone).length,administratorPhoneConflicts:adminPhoneConflicts}));
}finally{await db.close();}
}
main().catch(error=>{console.error(error instanceof Error?error.message:String(error));process.exitCode=1;});
