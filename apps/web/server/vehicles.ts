import { randomUUID } from "node:crypto";
import { z } from "zod";
import { hasScope, requireScope, type Auth } from "./identity";
import { audit, likePattern, one, requireThat, type DB } from "./db";
import { sendUserNotification } from "./notifications";
import { serveAttachment, scheduleAttachmentCleanup, storeAttachment, MAX_ATTACHMENT_DATA_CHARS } from "./attachments";
import { riyadhDay } from "../lib/schedule";
import { renderReportFile,type ReportDocument } from "./report-files";

const label=z.string().trim().min(1).max(160);
const mileage=z.number().int().min(0).max(100000000);
const upload=z.object({name:label,mime:z.enum(["image/jpeg","image/png","image/webp","application/pdf"]),data:z.string().max(MAX_ATTACHMENT_DATA_CHARS)});
const colorInput=z.string().trim().max(60).nullable().optional();
const vehicleInput=z.object({make:label,model:label,color:colorInput,plate:label,vin:label,insurer:label,insurance_end:z.iso.date(),oil_interval:mileage.positive(),oil_notice:mileage.default(200),insurance_notice:z.number().int().min(0).max(366).default(30),oil_km:mileage.nullable(),km:mileage,assignee:z.uuid().nullable(),contract:upload.optional()});
const eventInput=z.object({id:z.uuid(),kind:z.enum(["reading","oil","maintenance","fault","accident"]),km:mileage.optional(),category:z.enum(["tires","battery","brakes","oil","other"]).optional(),other:label.optional(),description:z.string().trim().max(2000).optional(),oil_type:label.optional(),cost:z.number().nonnegative().max(10000000).optional(),date:z.iso.date().optional(),files:z.array(upload).max(4).default([])}).refine(e=>e.files.reduce((sum,f)=>sum+f.data.length,0)<=6_000_000,{message:"files_too_large"});
async function eligible(db:DB,id:string|null){
  if(id)requireThat(await one(db,"SELECT id FROM users WHERE id=$1 AND active AND deleted_at IS NULL",[id]),422,"invalid_assignee");
}
async function alert(db:DB,car:Record<string,any>,title:string,reason:string,cycle:string,only?:string){
  const recipients=only?[{id:only}]:(await db.query("SELECT id FROM users WHERE active AND deleted_at IS NULL AND (role IN ('admin','owner') OR id=$1)",[car.assignee])).rows;
  for(const {id} of recipients){
    const claimed=await one(db,"INSERT INTO vehicle_alerts VALUES($1,$2,$3,$4) ON CONFLICT DO NOTHING RETURNING vehicle",[car.id,id,reason,cycle]);
    if(claimed)await sendUserNotification(db,id,{destination:"vehicles",title,body:car.plate});
  }
}
async function statusAlerts(db:DB,car:Record<string,any>){
  if(car.oil_km!=null){
    const due=car.oil_km+car.oil_interval,remaining=due-car.km;
    if(remaining<=car.oil_notice)await alert(db,car,remaining<=0?"حان تغيير الزيت":"اقترب موعد تغيير الزيت",remaining<=0?"oil_late":"oil_near",String(due));
  }
  const remaining=(Date.parse(String(car.insurance_end).slice(0,10))-Date.parse(riyadhDay()))/86400000;
  if(remaining<=car.insurance_notice)await alert(db,car,remaining<0?"انتهى تأمين السيارة":"اقترب انتهاء التأمين",remaining<0?"insurance_late":"insurance_near",String(car.insurance_end));
}
export async function dailyVehicleAlerts(db:DB){
  const day=riyadhDay();
  const rows=(await db.query("SELECT id,plate,assignee,insurance_notice,insurance_end::text,reading_due::text,km,oil_km,oil_interval,oil_notice FROM vehicles WHERE archived_at IS NULL AND (insurance_end<=$1::date+insurance_notice OR (assignee IS NOT NULL AND reading_due<=$1::date) OR (oil_km IS NOT NULL AND km>=oil_km+oil_interval-oil_notice))",[day])).rows;
  for(const car of rows){
    await statusAlerts(db,car);
    if(car.assignee && car.reading_due<=day)await alert(db,car,"مطلوب تحديث قراءة العداد","reading",day,car.assignee);
  }
}
export async function vehicleApi(db:DB,a:Auth,req:Request,parts:string[],body:unknown,prepared:{contract?:string|null;files?:(string|null)[]}={}){
  const [,id,action,child]=parts,method=req.method, url=new URL(req.url),manager=hasScope(a,"vehicles");
  const ok=(v:unknown)=>Response.json(v,{headers:{"Cache-Control":"private, no-store"}});
  if(id==="people" && method==="GET"){requireScope(a,"vehicles");return ok((await db.query("SELECT id,name FROM users WHERE active AND deleted_at IS NULL AND name ILIKE $1 ESCAPE '\\' ORDER BY name,id LIMIT 50",[likePattern((url.searchParams.get("q")||"").slice(0,100))])).rows);}
  if(!id && method==="GET"){
    const state=z.enum(["all","ok","near","late","unknown"]).parse(url.searchParams.get("state")||"all");
    const insurance=z.enum(["all","expired","near","valid"]).parse(url.searchParams.get("insurance")||"all");
    const oil=z.enum(["all","unknown","late","near","ok"]).parse(url.searchParams.get("oil")||"all");
    const page=z.coerce.number().int().min(1).max(100000).parse(url.searchParams.get("page")||1);
    const archived=manager?z.enum(["active","archived","all"]).parse(url.searchParams.get("archived")||"active"):"active";
    const q=(url.searchParams.get("q")||"").trim().slice(0,80).replace(/[\\%_]/g,ch=>"\\"+ch);
    const scope="($1::boolean OR assignee=$2)";
    const rows=await db.query(`SELECT id,make,model,color,plate,CASE WHEN $1 THEN vin END vin,CASE WHEN $1 THEN assignee END assignee,(SELECT name FROM users WHERE id=assignee) assignee_name,CASE WHEN $1 THEN insurer END insurer,CASE WHEN $1 THEN insurance_end::text END insurance_end,oil_interval,oil_notice,CASE WHEN $1 THEN insurance_notice END insurance_notice,oil_km,km,reading_due::text,state,CASE WHEN $1 THEN contract_name END contract_name,archived_at::text FROM vehicle_status WHERE ${scope} AND ($8='all' OR ($8='archived')=(archived_at IS NOT NULL)) AND ($9='' OR plate ILIKE '%'||$9||'%' ESCAPE '\\' OR make ILIKE '%'||$9||'%' ESCAPE '\\' OR model ILIKE '%'||$9||'%' ESCAPE '\\' OR color ILIKE '%'||$9||'%' ESCAPE '\\' OR EXISTS(SELECT 1 FROM users u WHERE u.id=assignee AND u.name ILIKE '%'||$9||'%' ESCAPE '\\')) AND ($3='all' OR state=$3) AND ($4='all' OR CASE WHEN insurance_end<$6::date THEN 'expired' WHEN insurance_end<=$6::date+insurance_notice THEN 'near' ELSE 'valid' END=$4) AND ($5='all' OR CASE WHEN oil_km IS NULL THEN 'unknown' WHEN oil_km+oil_interval<=km THEN 'late' WHEN oil_km+oil_interval-km<=oil_notice THEN 'near' ELSE 'ok' END=$5) ORDER BY plate,id LIMIT 31 OFFSET $7`,[manager,a.id,state,insurance,oil,riyadhDay(),(page-1)*30,archived,q]);
    if(url.searchParams.get("format")==="pdf"){
      const locale=url.searchParams.get("locale")==="en"?"en":"ar",ar=locale==="ar";
      const all=await db.query(`SELECT make,model,color,plate,CASE WHEN $1 THEN vin END vin,(SELECT name FROM users WHERE id=assignee) assignee_name,CASE WHEN $1 THEN insurer END insurer,CASE WHEN $1 THEN insurance_end::text END insurance_end,oil_interval,oil_km,km,state,archived_at::text FROM vehicle_status WHERE ${scope} AND ($8='all' OR ($8='archived')=(archived_at IS NOT NULL)) AND ($9='' OR plate ILIKE '%'||$9||'%' ESCAPE '\\' OR make ILIKE '%'||$9||'%' ESCAPE '\\' OR model ILIKE '%'||$9||'%' ESCAPE '\\' OR color ILIKE '%'||$9||'%' ESCAPE '\\' OR EXISTS(SELECT 1 FROM users u WHERE u.id=assignee AND u.name ILIKE '%'||$9||'%' ESCAPE '\\')) AND ($3='all' OR state=$3) AND ($4='all' OR CASE WHEN insurance_end<$6::date THEN 'expired' WHEN insurance_end<=$6::date+insurance_notice THEN 'near' ELSE 'valid' END=$4) AND ($5='all' OR CASE WHEN oil_km IS NULL THEN 'unknown' WHEN oil_km+oil_interval<=km THEN 'late' WHEN oil_km+oil_interval-km<=oil_notice THEN 'near' ELSE 'ok' END=$5) ORDER BY plate,id LIMIT 500`,[manager,a.id,state,insurance,oil,riyadhDay(),0,archived,q]);
      const issuer=await one(db,"SELECT name FROM users WHERE id=$1",[a.id]);
      const states:Record<string,[string,string]>={ok:["سليم","OK"],near:["قرب","Near"],late:["متأخر","Late"],unknown:["تحتاج بيانات","Needs data"]};
      const doc:ReportDocument={title:ar?"تقرير السيارات":"Vehicles report",locale,range:riyadhDay(),
        generatedAt:new Date().toISOString(),issuer:issuer?.name?.trim().split(/\s+/u).slice(0,2).join(" "),
        details:[[ar?"نوع التقرير":"Report type",ar?"تقرير السيارات":"Vehicles report"],
          [ar?"عدد السيارات":"Vehicles",String(all.rows.length)],[ar?"التاريخ":"Date",riyadhDay()]],
        keys:["plate","vehicle","vin","assignee","km","oil","insurer","insurance_end","state"],
        columns:ar?["اللوحة","السيارة","رقم الهيكل VIN","المسند إليه","العداد","تغيير الزيت","شركة التأمين","انتهاء التأمين","الحالة"]
          :["Plate","Vehicle","VIN","Assignee","Odometer","Oil change","Insurer","Insurance end","Status"],
        rows:all.rows.map((r:any)=>{
          const remaining=r.oil_km==null?null:r.oil_km+r.oil_interval-r.km;
          return [r.plate,[r.make,r.model,r.color].filter(Boolean).join(" "),
            r.vin&&!String(r.vin).startsWith("غير مسجل")?r.vin:null,
            r.assignee_name??null,r.km,
            remaining==null?null:remaining>=0?(ar?"باقي ":"")+remaining+(ar?" كم":" km left")
              :(ar?"متأخر ":"")+(-remaining)+(ar?" كم":" km overdue"),
            r.insurer&&r.insurer!=="غير مسجل"?r.insurer:null,
            r.insurance_end&&r.insurance_end!=="2099-12-31"?r.insurance_end:null,
            r.archived_at?(ar?"مؤرشفة":"Archived"):(states[r.state]??[r.state,r.state])[ar?0:1]];
        })};
      const bytes=await renderReportFile(doc,"pdf");
      return new Response(bytes as BodyInit,{headers:{"Content-Type":"application/pdf",
        "Content-Disposition":'attachment; filename="vehicles.pdf"',"Cache-Control":"private, no-store"}});
    }
    const counts=await db.query(`SELECT state,count(*)::int n FROM vehicle_status WHERE ${scope} AND archived_at IS NULL GROUP BY state`,[manager,a.id]);
    const archivedCount=await db.query(`SELECT count(*)::int n FROM vehicle_status WHERE ${scope} AND archived_at IS NOT NULL`,[manager,a.id]);
    return ok({rows:rows.rows.slice(0,30),more:rows.rows.length>30,counts:Object.fromEntries(counts.rows.map(r=>[r.state,r.n])),archived_count:archivedCount.rows[0].n});
  }
  if(!id && method==="POST"){
    requireScope(a,"vehicles"); const v=vehicleInput.parse(body);await eligible(db,v.assignee);
    requireThat(v.oil_km==null||v.km>=v.oil_km,422,"invalid_mileage");
    const contract=prepared.contract!==undefined?prepared.contract:v.contract?await storeAttachment(v.contract.data,v.contract.mime,"vehicles/contracts",a.id):null;
    const car=await one(db,"INSERT INTO vehicles(make,model,color,plate,vin,insurer,insurance_end,oil_interval,oil_km,km,assignee,reading_due,contract,contract_type,contract_name,oil_notice,insurance_notice) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12::date+7,$13,$14,$15,$16,$17) RETURNING id,color,plate,assignee,insurance_end::text,km,oil_km,oil_interval,oil_notice,insurance_notice",[v.make,v.model,v.color||null,v.plate.toUpperCase(),v.vin.toUpperCase(),v.insurer,v.insurance_end,v.oil_interval,v.oil_km,v.km,v.assignee,riyadhDay(),contract,v.contract?.mime,v.contract?.name,v.oil_notice,v.insurance_notice]);
    await db.query("INSERT INTO vehicle_events(id,vehicle,actor,kind,details,status) VALUES($1,$2,$3,'created',$4,'done')",[randomUUID(),car.id,a.id,JSON.stringify({make:v.make,model:v.model,color:v.color||null,plate:v.plate.toUpperCase(),vin:v.vin.toUpperCase(),insurer:v.insurer,insurance_end:v.insurance_end,km:v.km,oil_km:v.oil_km,oil_interval:v.oil_interval,assignee:v.assignee,contract:!!v.contract})]);
    if(car.assignee)await alert(db,car,"تم إسناد سيارة إليك","assignment",randomUUID(),car.assignee);
    await statusAlerts(db,car);return ok({id:car.id});
  }
  const car=await one(db,`SELECT id,make,model,color,plate,vin,assignee,insurer,insurance_end::text,km,oil_interval,oil_km,oil_notice,insurance_notice,archived_at,contract FROM vehicles WHERE id=$1 AND ($2 OR (assignee=$3 AND archived_at IS NULL)) ${method==="GET"?"":"FOR UPDATE"}`,[z.uuid().parse(id),manager,a.id]);
  requireThat(car,404,"not_found");
  if(!action && method==="GET")return ok(await one(db,"SELECT id,make,model,color,plate,CASE WHEN $2 THEN vin END vin,CASE WHEN $2 THEN assignee END assignee,(SELECT name FROM users WHERE id=assignee) assignee_name,CASE WHEN $2 THEN insurer END insurer,CASE WHEN $2 THEN insurance_end::text END insurance_end,oil_interval,oil_notice,CASE WHEN $2 THEN insurance_notice END insurance_notice,oil_km,km,reading_due::text,state,CASE WHEN $2 THEN contract_name END contract_name,archived_at::text FROM vehicle_status WHERE id=$1 AND ($2 OR (assignee=$3 AND archived_at IS NULL))",[id,manager,a.id]));
  if(action==="edit" && method==="POST"){
    requireScope(a,"vehicles");const v=z.object({make:label,model:label,color:colorInput,plate:label,vin:label,contract:upload.optional()}).parse(body);
    const contract=prepared.contract!==undefined?prepared.contract:v.contract?await storeAttachment(v.contract.data,v.contract.mime,"vehicles/contracts",a.id):null;
    await db.query("UPDATE vehicles SET make=$2,model=$3,plate=$4,vin=$5,contract=COALESCE($6,contract),contract_type=COALESCE($7,contract_type),contract_name=COALESCE($8,contract_name),color=CASE WHEN $9 THEN $10 ELSE color END WHERE id=$1",[id,v.make,v.model,v.plate.toUpperCase(),v.vin.toUpperCase(),contract,v.contract?.mime??null,v.contract?.name??null,v.color!==undefined,v.color||null]);
    if(contract&&car.contract&&car.contract!==contract)scheduleAttachmentCleanup(db,car.contract);
    await db.query("INSERT INTO vehicle_events(id,vehicle,actor,kind,details,status) VALUES($1,$2,$3,'edit',$4,'done')",[randomUUID(),id,a.id,JSON.stringify({from:{make:car.make,model:car.model,color:car.color,plate:car.plate,vin:car.vin},to:{make:v.make,model:v.model,color:v.color!==undefined?v.color||null:car.color,plate:v.plate.toUpperCase(),vin:v.vin.toUpperCase()},contract_replaced:!!v.contract})]);
    return ok({ok:true});
  }
  if(action==="archive" && method==="POST"){
    requireScope(a,"vehicles");const {archived}=z.object({archived:z.boolean()}).parse(body);
    if(archived!==!!car.archived_at){
      await db.query("UPDATE vehicles SET archived_at=CASE WHEN $2 THEN now() ELSE NULL END WHERE id=$1",[id,archived]);
      await db.query("INSERT INTO vehicle_events(id,vehicle,actor,kind,details,status) VALUES($1,$2,$3,$4,$5,'done')",[randomUUID(),id,a.id,archived?"archive":"restore",JSON.stringify({assignee:car.assignee})]);
      if(archived&&car.assignee)await alert(db,car,"تمت أرشفة السيارة المسندة إليك","archive",randomUUID(),car.assignee);
    }
    return ok({ok:true,archived});
  }
  if(action==="delete" && method==="POST"){
    requireScope(a,"vehicles");const {confirm_plate}=z.object({confirm_plate:label}).parse(body);
    requireThat(confirm_plate.toUpperCase()===String(car.plate).toUpperCase(),422,"plate_confirmation_mismatch");
    const assets=(await db.query<{asset:string}>("SELECT asset FROM vehicle_files WHERE event IN (SELECT id FROM vehicle_events WHERE vehicle=$1)",[id])).rows.map(r=>r.asset);
    await db.query("DELETE FROM vehicle_alerts WHERE vehicle=$1",[id]);
    await db.query("DELETE FROM vehicle_files WHERE event IN (SELECT id FROM vehicle_events WHERE vehicle=$1)",[id]);
    await db.query("DELETE FROM vehicle_events WHERE vehicle=$1",[id]);
    await db.query("DELETE FROM vehicles WHERE id=$1",[id]);
    await audit(db,a.id,"vehicle_deleted",id,{plate:car.plate});
    for(const value of new Set([car.contract,...assets]))scheduleAttachmentCleanup(db,value);
    return ok({ok:true,deleted:true});
  }
  requireThat(!car.archived_at||action==="events"&&method==="GET"||action==="files"||action==="contract",422,"vehicle_archived");
  if(action==="settings" && method==="POST"){
    requireScope(a,"vehicles");const v=vehicleInput.pick({insurer:true,insurance_end:true,oil_interval:true,oil_notice:true,insurance_notice:true}).parse(body);
    await db.query("UPDATE vehicles SET insurer=$2,insurance_end=$3,oil_interval=$4,oil_notice=$5,insurance_notice=$6 WHERE id=$1",[id,v.insurer,v.insurance_end,v.oil_interval,v.oil_notice,v.insurance_notice]);
    await db.query("INSERT INTO vehicle_events(id,vehicle,actor,kind,details,status) VALUES($1,$2,$3,'settings',$4,'done')",[randomUUID(),id,a.id,JSON.stringify({from:{insurer:car.insurer,insurance_end:car.insurance_end,oil_interval:car.oil_interval,oil_notice:car.oil_notice,insurance_notice:car.insurance_notice},to:v})]);
    await statusAlerts(db,{...car,...v});return ok({ok:true});
  }
  if(action==="assignment" && method==="POST"){
    requireScope(a,"vehicles");const {assignee}=z.object({assignee:z.uuid().nullable()}).parse(body);await eligible(db,assignee);
    if(car.assignee!==assignee){
      const event=randomUUID();
      await db.query("UPDATE vehicles SET assignee=$2,reading_due=$3::date+7 WHERE id=$1",[id,assignee,riyadhDay()]);
      await db.query("INSERT INTO vehicle_events(id,vehicle,actor,kind,details,status) VALUES($1,$2,$3,'assignment',$4,'done')",[event,id,a.id,JSON.stringify({from:car.assignee,to:assignee})]);
      if(car.assignee)await alert(db,car,"انتهى إسناد السيارة","assignment",event,car.assignee);
      if(assignee)await alert(db,car,"تم إسناد سيارة إليك","assignment",event,assignee);
    }
    return ok({ok:true});
  }
  if(action==="mileage" && method==="POST"){
    requireScope(a,"vehicles");const v=z.object({km:mileage,oil_km:mileage.nullable().optional()}).parse(body);
    const oilKm=v.oil_km===undefined?car.oil_km:v.oil_km;
    requireThat(oilKm==null||v.km>=oilKm,422,"invalid_mileage");
    await db.query("UPDATE vehicles SET km=$2,oil_km=$3,reading_due=$4::date+7 WHERE id=$1",[id,v.km,oilKm,riyadhDay()]);
    await db.query("INSERT INTO vehicle_events(id,vehicle,actor,kind,details,status) VALUES($1,$2,$3,'reading',$4,'done')",[randomUUID(),id,a.id,JSON.stringify({km:v.km,correction:true,from_km:car.km,from_oil_km:car.oil_km,oil_km:oilKm})]);
    await statusAlerts(db,{...car,km:v.km,oil_km:oilKm});return ok({ok:true});
  }
  if(action==="contract" && method==="GET"){
    requireScope(a,"vehicles");const file=await one(db,"SELECT contract,contract_type,contract_name FROM vehicles WHERE id=$1",[id]);
    return serveAttachment(file.contract,file.contract_type,file.contract_name,req);
  }
  if(action==="events" && method==="GET"){
    const page=z.coerce.number().int().min(1).max(100000).parse(url.searchParams.get("page")||1);
    const rows=(await db.query(`SELECT e.id,e.kind,e.details,e.status,e.response,e.created_at,e.reviewed_at,
      (SELECT name FROM users WHERE id=e.actor) actor_name,
      (SELECT name FROM users WHERE id=e.reviewed_by) reviewer_name,
      (SELECT name FROM users WHERE id::text=e.details->>'from') from_name,
      (SELECT name FROM users WHERE id::text=e.details->>'to') to_name,
      (SELECT name FROM users WHERE id::text=e.details->>'assignee') assignee_name,
      ARRAY(SELECT f.id FROM vehicle_files f WHERE f.event=e.id) files
      FROM vehicle_events e WHERE vehicle=$1 AND ($2 OR e.actor=$3) ORDER BY e.created_at DESC,e.id DESC LIMIT 30 OFFSET $4`,[id,manager,a.id,(page-1)*30])).rows;
    // VIN/insurance/contract facts live in created/edit/settings
    // event details; a non-manager never receives them, even in
    // history rows they can otherwise see.
    if(!manager)for(const row of rows){
      const scrub=(value:any):any=>{
        if(!value||typeof value!=="object")return value;
        const copy={...value};
        for(const key of ["vin","insurer","insurance_end","insurance_notice","contract","contract_replaced"])delete copy[key];
        if(copy.from)copy.from=scrub(copy.from);
        if(copy.to)copy.to=scrub(copy.to);
        return copy;
      };
      row.details=scrub(row.details);
    }
    return ok(rows);
  }
  if(action==="files" && method==="GET"){
    const file=await one(db,"SELECT f.asset,f.mime,f.name FROM vehicle_files f JOIN vehicle_events e ON e.id=f.event WHERE f.id=$1 AND e.vehicle=$2 AND ($3 OR e.actor=$4)",[z.uuid().parse(child),id,manager,a.id]);
    requireThat(file,404,"not_found");
    return serveAttachment(file.asset,file.mime,file.name,req);
  }
  if(action==="review" && method==="POST"){
    requireScope(a,"vehicles");const {event,response}=z.object({event:z.uuid(),response:label}).parse(body);
    const row=await one(db,"UPDATE vehicle_events SET status='done',response=$3,reviewed_by=$4,reviewed_at=now() WHERE id=$1 AND vehicle=$2 AND status='open' RETURNING actor",[event,id,response,a.id]);requireThat(row,409,"already_reviewed");
    await alert(db,car,"تم الرد على طلب السيارة","review",event,row.actor);return ok({ok:true});
  }
  requireThat(action==="events" && method==="POST",404,"not_found");
  const e=eventInput.parse(body);
  if(await one(db,"SELECT id FROM vehicle_events WHERE id=$1 AND actor=$2 AND vehicle=$3",[e.id,a.id,id]))return ok({id:e.id});
  if(e.kind==="oil" || e.kind==="reading"){
    requireThat(e.km!=null && e.km>=car.km,422,"invalid_mileage");
    if(e.kind==="reading"){requireThat(e.km-car.km<=10000,422,"mileage_jump_too_large");requireThat(e.files.length===1 && e.files[0].mime.startsWith("image/"),422,"meter_photo_required");}
    else {
      requireThat(e.oil_type && e.date && e.date<=riyadhDay() && e.cost!=null && e.files.length===1,422,"oil_details_required");
      // Oil changes obey the same odometer-jump bound as readings: a
      // typo'd extra digit used to poison km/oil_km permanently.
      requireThat(e.km-car.km<=10000,422,"mileage_jump_too_large");
    }
    await db.query("UPDATE vehicles SET km=$2,oil_km=CASE WHEN $3 THEN $2 ELSE oil_km END,reading_due=$4::date+7 WHERE id=$1",[id,e.km,e.kind==="oil",riyadhDay()]);
    car.km=e.km;if(e.kind==="oil")car.oil_km=e.km;
  }else{
    requireThat(e.description,422,"details_required");
    if(e.kind==="maintenance")requireThat(e.category && (e.category!=="other" || e.other),422,"category_required");
  }
  const {files,...details}=e;
  await db.query("INSERT INTO vehicle_events(id,vehicle,actor,kind,details,status) VALUES($1,$2,$3,$4,$5,$6)",[e.id,id,a.id,e.kind,JSON.stringify(details),["reading","oil"].includes(e.kind)?"done":"open"]);
  for(let i=0;i<files.length;i++){
    const f=files[i];
    const asset=prepared.files?.[i]??await storeAttachment(f.data,f.mime,"vehicles/"+e.kind,a.id);
    await db.query("INSERT INTO vehicle_files(event,name,mime,asset) VALUES($1,$2,$3,$4)",[e.id,f.name,f.mime,asset]);
  }
  if(e.kind!=="reading")await alert(db,car,({oil:"تم تغيير الزيت",maintenance:"طلب صيانة",fault:"بلاغ عطل",accident:"بلاغ حادث"})[e.kind],"event",e.id);
  await statusAlerts(db,car);return ok({id:e.id});
}
