// Reverse-geocode a check-in point to a human place/neighbourhood name (Arabic).
// Uses OpenStreetMap Nominatim; failures return null and never block attendance.
export async function placeName(latitude:number,longitude:number):Promise<string|null>{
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
