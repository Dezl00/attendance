import { ensureNotificationSchema } from "../../server/notifications";
import { headers } from "next/headers";
import { redirect } from "next/navigation";
import { AppShell } from "../../components/app-shell";
import { SessionProvider,type Profile } from "../../components/session";
import { authenticate,sessionFields } from "../../server/identity";
import { one,store,Problem } from "../../server/db";

export default async function WorkspaceLayout({ children }: { children: React.ReactNode }) {
  const request=new Request("http://localhost/",{headers:await headers()});
  if(!request.headers.get("cookie")?.includes("ba-session="))redirect("/login");
  let profile:Profile,device:string,expires:number;
  try{
    const db=await store(),auth=await authenticate(db,request);
    await ensureNotificationSchema();
    profile=await one(db,"SELECT "+sessionFields+",EXISTS(SELECT 1 FROM vehicles WHERE assignee=$1) AS has_vehicles FROM users WHERE id=$1",[auth.id]) as Profile;
    profile.admin_permissions=auth.permissions??[];
    device=auth.device;expires=+new Date(auth.expires_at);
  }catch(err){if(err instanceof Problem && err.status===401)redirect("/login");throw err;}
  return <SessionProvider initial={profile} device={device} expires={expires}><AppShell>{children}</AppShell></SessionProvider>;
}
