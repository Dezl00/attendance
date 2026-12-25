import { createHash } from "node:crypto";
import { Problem, requireThat } from "./db";

const types:Record<string,string>={"application/pdf":"pdf","image/jpeg":"jpg","image/jpg":"jpg","image/png":"png","image/webp":"webp"};
function settings(){
  const {CLOUDINARY_CLOUD_NAME:cloud,CLOUDINARY_API_KEY:key,CLOUDINARY_API_SECRET:secret}=process.env;
  requireThat(cloud && key && secret,503,"attachment_storage_unavailable");
  return {base:`https://api.cloudinary.com/v1_1/${encodeURIComponent(cloud)}/image`,key,secret};
}
function signed(params:Record<string,string>,secret:string){
  const value=Object.keys(params).sort().map(k=>`${k}=${params[k]}`).join("&");
  return createHash("sha256").update(value+secret).digest("hex");
}
export async function storeAttachment(data:string|undefined,mime:string|undefined,group:string,owner:string){
  if(!data)return null;
  requireThat(mime && types[mime] && data.startsWith(`data:${mime};base64,`),422,"invalid_attachment");
  if(process.env.LOCAL_DATABASE_DIR && !process.env.DATABASE_URL && !process.env.CLOUDINARY_CLOUD_NAME && !process.env.CLOUDINARY_API_KEY && !process.env.CLOUDINARY_API_SECRET)return data;
  const {base,key,secret}=settings();
  const params:Record<string,string>={
    asset_folder:(process.env.CLOUDINARY_ASSET_FOLDER||"attendance-app")+"/"+group,
    public_id:owner+"/"+createHash("sha256").update(data).digest("hex"),
    timestamp:String(Math.floor(Date.now()/1000)),type:"authenticated",overwrite:"false",format:types[mime],
  };
  if(mime!=="application/pdf")params.transformation="c_limit,w_1600,h_1600,q_auto:good";
  const form=new FormData();
  for(const [k,v] of Object.entries({...params,api_key:key,signature:signed(params,secret),file:data}))form.set(k,v);
  const response=await fetch(base+"/upload",{method:"POST",body:form,signal:AbortSignal.timeout(25000)});
  if(!response.ok)throw new Problem(503,"attachment_upload_failed");
  const asset=await response.json();
  requireThat(asset.public_id===params.public_id && asset.format===types[mime],503,"attachment_upload_failed");
  return "cloud:"+asset.public_id;
}
export async function attachmentBytes(value:string,mime:string){
  mime=mime==="image/jpg"?"image/jpeg":mime;
  requireThat(value && types[mime],404,"not_found");
  if(value.startsWith("data:"))return Buffer.from(value.slice(value.indexOf(",")+1),"base64");
  requireThat(value.startsWith("cloud:"),404,"not_found");
  // The stored mime can disagree with the format Cloudinary kept (for
  // example after the upload transformation), so try every format.
  const formats=[...new Set([types[mime],"jpg","png","webp","pdf"])];
  const urls=formats.flatMap(format=>[
    signedDeliveryUrl(value,format,"image","w_1080,q_auto:eco"),
    downloadUrl(value,mime,undefined,format),
    signedDeliveryUrl(value,format,"image"),
    ...(format==="pdf"?[signedDeliveryUrl(value,format,"raw")]:[]),
  ]);
  const statuses:number[]=[];
  const attempts=urls.map(async target=>{
    const response=await fetch(target,{cache:"no-store",signal:AbortSignal.timeout(8000)});
    if(!response.ok){statuses.push(response.status);throw new Error(String(response.status));}
    return Buffer.from(await response.arrayBuffer());
  });
  attempts.push((async()=>{
    const {base,key,secret}=settings();
    const info=await fetch(`${base}/resources/image/authenticated/${encodeURIComponent(value.slice(6))}`,{
      headers:{Authorization:"Basic "+Buffer.from(`${key}:${secret}`).toString("base64")},
      cache:"no-store",signal:AbortSignal.timeout(8000),
    });
    if(!info.ok){statuses.push(info.status);throw new Error(String(info.status));}
    const asset=await info.json();
    const target=asset.secure_url||asset.url;
    if(!target)throw new Error("no_url");
    const response=await fetch(target,{cache:"no-store",signal:AbortSignal.timeout(8000)});
    if(!response.ok){statuses.push(response.status);throw new Error(String(response.status));}
    return Buffer.from(await response.arrayBuffer());
  })());
  try{return await Promise.any(attempts);}catch{/* all attempts failed */}
  throw new Problem(503,"attachment_unavailable_"+statuses.join("_"));
}

function signedDeliveryUrl(value:string,format:string,resource:string,transformation?:string){
  const {secret}=settings(),cloud=process.env.CLOUDINARY_CLOUD_NAME;
  const publicId=value.slice(6),toSign=(transformation?transformation+"/":"")+`${publicId}.${format}`;
  const signature=createHash("sha1").update(toSign+secret).digest("base64").replace(/\+/g,"-").replace(/\//g,"_").slice(0,8);
  return `https://res.cloudinary.com/${encodeURIComponent(cloud!)}/${resource}/authenticated/s--${signature}--/${transformation?transformation+"/":""}${publicId}.${format}`;
}
function downloadUrl(value:string,mime:string,filename?:string,format=types[mime]){
  const {base,key,secret}=settings(),now=Math.floor(Date.now()/1000);
  const params={...(filename?{attachment:"true",target_filename:filename.replace(/[^\p{L}\p{N}_-]/gu,"_").slice(0,100)}:{}),public_id:value.slice(6),format,type:"authenticated",timestamp:String(now),expires_at:String(now+120)};
  const query=new URLSearchParams({...params,api_key:key,signature:signed(params,secret)});
  return base+"/download?"+query;
}

export async function serveAttachment(value:string,mime:string,name:string,req:Request){
  console.error("attachment request",mime,name,Boolean(value),value?.slice(0,6));
  mime=mime==="image/jpg"?"image/jpeg":mime;
  requireThat(value && types[mime],404,"not_found");
  const url=new URL(req.url),download=url.searchParams.get("download")==="1";
  const headers={"Cache-Control":"private, no-store","Referrer-Policy":"no-referrer"};
  if(value.startsWith("cloud:")){
    if(url.searchParams.get("delivery")==="1"){
      const bytes=await attachmentBytes(value,mime);
      return Response.json({data:`data:${mime};base64,${bytes.toString("base64")}`},{headers});
    }
    const bytes=await attachmentBytes(value,mime);
    return new Response(new Uint8Array(bytes),{headers:{...headers,"Content-Type":mime,"Content-Disposition":(download?"attachment":"inline")+"; filename*=UTF-8''"+encodeURIComponent(name||"attachment"),"X-Content-Type-Options":"nosniff","Content-Security-Policy":"sandbox"}});
  }
  if(url.searchParams.get("delivery")==="1")return Response.json({data:value},{headers});
  return new Response(new Uint8Array(await attachmentBytes(value,mime)),{headers:{...headers,"Content-Type":mime,"Content-Disposition":(download?"attachment":"inline")+"; filename*=UTF-8''"+encodeURIComponent(name||"attachment"),"X-Content-Type-Options":"nosniff","Content-Security-Policy":"sandbox"}});
}
