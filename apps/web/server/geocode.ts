// Reverse-geocode a check-in point to a human place/neighbourhood name (Arabic).
// Uses OpenStreetMap Nominatim; failures return null and never block attendance.
// Per server instance: a found name is not asked for again.
const found=new Map<string,string>();
export async function placeName(latitude:number,longitude:number):Promise<string|null>{
  const key=latitude.toFixed(4)+","+longitude.toFixed(4),hit=found.get(key);
  if(hit)return hit;
  const name=await lookup(latitude,longitude);
  if(name){if(found.size>=500)found.delete(found.keys().next().value!);found.set(key,name);}
  return name;
}
async function lookup(latitude:number,longitude:number):Promise<string|null>{
  try{
    const url=`https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=${latitude}&lon=${longitude}&zoom=16&accept-language=ar`;
    const res=await fetch(url,{headers:{"User-Agent":"BeyondAttendance/1.0 (beyondgro.com)"},signal:AbortSignal.timeout(2500)});
    if(!res.ok)return null;
    const data:any=await res.json();
    const a=data?.address??{};
    const area=a.suburb||a.neighbourhood||a.quarter||a.residential||a.village||a.town||a.city_district||null;
    const city=a.city||a.town||a.municipality||a.county||null;
    const parts=[area,city].filter((v,i,arr)=>v&&arr.indexOf(v)===i);
    if(parts.length)return parts.join("، ");
    return typeof data?.name==="string"&&data.name?data.name:null;
  }catch{return null;}
}
