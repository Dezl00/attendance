import type { Metadata, Viewport } from "next";
import { cookies } from "next/headers";
import Script from "next/script";
import { WorkspaceProvider } from "../components/workspace";
import { BrandSplash } from "../components/brand-splash";
import { RegisterWorker } from "../components/register-worker";
import { riyadhDay } from "../lib/schedule";
import "./globals.css";
import "./workspace-design.css";
import "../components/admin.css";
import "./admin-system.css";
import "./overview.css";
import "./flat.css";
import "./neutral.css";

export const metadata:Metadata={title:"Beyond Attendance",applicationName:"Beyond Attendance",manifest:"/manifest.webmanifest",
  icons:{icon:"/icon.svg",apple:"/apple-touch-icon.png"},robots:{index:false,follow:false},appleWebApp:{capable:true,title:"Beyond Attendance"}};
export const viewport:Viewport={width:"device-width",initialScale:1,viewportFit:"cover",themeColor:[{media:"(prefers-color-scheme: light)",color:"#ffffff"},{media:"(prefers-color-scheme: dark)",color:"#090909"}]};
export default async function Layout({children}:{children:React.ReactNode}){
  const prefs=await cookies(),locale=prefs.get("ba-lang")?.value==="en"?"en":"ar",theme=prefs.get("ba-theme")?.value;
  return <html lang={locale} dir={locale==="ar"?"rtl":"ltr"} data-theme={theme==="light"||theme==="dark"?theme:"system"}><body>
    <Script src="/attendance-store.js" strategy="beforeInteractive"/><RegisterWorker/>
    <WorkspaceProvider initialLocale={locale} initialDay={riyadhDay()}><BrandSplash>{children}</BrandSplash></WorkspaceProvider>
    </body></html>;
}
