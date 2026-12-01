// Shared by the authenticated app and the offline launch page.
(() => {
  let database;
  function open() {
    if (!database) database = new Promise((resolve,reject)=>{
      const r=indexedDB.open("beyond-attendance-v1",1);
      r.onupgradeneeded=()=>{r.result.createObjectStore("cache");r.result.createObjectStore("queue",{keyPath:"id"});};
      r.onsuccess=()=>resolve(r.result);r.onerror=()=>reject(r.error);
    });
    return database;
  }
  async function operation(table,mode,work) {
    const db=await open();return new Promise((resolve,reject)=>{
      const tx=db.transaction(table,mode),req=work(tx.objectStore(table));
      tx.oncomplete=()=>resolve(req.result);tx.onabort=()=>reject(tx.error);tx.onerror=()=>reject(tx.error);
    });
  }
  const cache=(key)=>operation("cache","readonly",s=>s.get(key));
  const put=(key,value)=>operation("cache","readwrite",s=>s.put(value,key));
  const queue=async(user)=>(await operation("queue","readonly",s=>s.getAll())).filter(e=>e.user_id===user).sort((a,b)=>a.client_at.localeCompare(b.client_at));
  const update=(event)=>operation("queue","readwrite",s=>s.put(event));
  async function flush(user) {
    for(const item of await queue(user)){
      if(item.state!=="waiting" && item.state!=="review")continue;
      const res=item.state==="review"
        ? await fetch("/api/v1/events/"+encodeURIComponent(item.id),{cache:"no-store"})
        : await fetch("/api/v1/attendance/events",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({...item,offline:true})});
      if(!res.ok)throw Error((await res.json()).error);
      const reply=await res.json();await update({...item,state:reply.status,reason:reply.reason});
    }
  }
  async function clear(user) {
    for(const e of await queue(user))await operation("queue","readwrite",s=>s.delete(e.id));
    await operation("cache","readwrite",s=>s.clear());
  }
  async function locate() {
    if(!navigator.geolocation)throw Error("gps_unavailable");
    return new Promise((resolve,reject)=>{
      let best,watch,timer,finished=false;
      const finish=(error)=>{if(finished)return;finished=true;clearTimeout(timer);if(watch!==undefined)navigator.geolocation.clearWatch(watch);if(error)reject(error);else if(best)resolve(best);else reject(Error("gps_unavailable"));};
      timer=setTimeout(()=>finish(),20000);
      watch=navigator.geolocation.watchPosition(p=>{const c=p.coords;if(!best||c.accuracy<best.accuracy)best={latitude:c.latitude,longitude:c.longitude,accuracy:c.accuracy};if(c.accuracy<=15)finish();},e=>{if(e.code===1)finish(Error("gps_denied"));},{enableHighAccuracy:true,maximumAge:0,timeout:20000});
    });
  }
  window.attendanceStore={cache,put,queue,update,flush,clear,locate};
})();
