import { api } from "./client";

type FirebasePush={apps:unknown[];initializeApp:(options:Record<string,string>)=>unknown;messaging:()=>{
  getToken:(options:{vapidKey:string;serviceWorkerRegistration:ServiceWorkerRegistration})=>Promise<string>;
  onMessage:(callback:(payload:{data?:{destination?:string};notification?:{title?:string;body?:string;image?:string}})=>void)=>()=>void;
}};
declare global { interface Window { firebase?:FirebasePush } }
const sdkVersion="13.3.0";
let foregroundUnsubscribe:(()=>void)|undefined;
function script(src:string){return new Promise<void>((resolve,reject)=>{
  const existing=document.querySelector<HTMLScriptElement>(`script[src="${src}"]`);if(existing?.dataset.loaded==="true"){resolve();return;}
  const element=existing??document.createElement("script");element.src=src;element.async=true;element.onload=()=>{element.dataset.loaded="true";resolve();};element.onerror=()=>reject(new Error("notification_setup_failed"));
  if(!existing)document.head.append(element);
});}
export async function enableWebPush(){
  if(!("Notification" in window)||!("serviceWorker" in navigator))throw new Error("notifications_not_supported");
  const permission=await Notification.requestPermission();if(permission!=="granted")throw new Error("notification_permission_denied");
  const config=await fetch("/api/firebase-config",{cache:"no-store"}).then(r=>r.json()) as Record<string,string>;
  if(!config.projectId||!config.vapidKey)throw new Error("firebase_web_not_configured");
  const {vapidKey,...firebaseOptions}=config;
  const worker=await navigator.serviceWorker.register("/sw.js");
  await script(`https://www.gstatic.com/firebasejs/${sdkVersion}/firebase-app-compat.js`);
  await script(`https://www.gstatic.com/firebasejs/${sdkVersion}/firebase-messaging-compat.js`);
  const firebase=window.firebase;if(!firebase)throw new Error("notification_setup_failed");
  if(!firebase.apps.length)firebase.initializeApp(firebaseOptions);
  const token=await firebase.messaging().getToken({vapidKey,serviceWorkerRegistration:worker});
  if(!token)throw new Error("notification_setup_failed");
  await api("push/token","POST",{token,platform:"web"});
  localStorage.setItem("beyond-push-token",token);
  foregroundUnsubscribe?.();
  foregroundUnsubscribe=firebase.messaging().onMessage(payload=>{
    if(payload.data?.destination==="vehicles")window.dispatchEvent(new Event("vehicle-assignment"));
    const title=payload.notification?.title??"Beyond Attendance",body=payload.notification?.body??"";
    if(Notification.permission==="granted")void worker.showNotification(title,{body,icon:"/pwa-192.png"}).catch(()=>{});
  });
}
