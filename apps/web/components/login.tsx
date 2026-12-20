"use client";

import Link from "next/link";
import { Breadcrumb } from "./common";
import { useState, type FormEvent } from "react";
import { Eye, EyeOff, Globe2, LogIn, Moon, Sun } from "lucide-react";
import { api } from "../lib/client";
import { Logo, Notice } from "./common";
import { useWorkspace } from "./workspace";

export function LoginForm(){
  const {tr,t,locale,switchLocale,switchTheme,dark}=useWorkspace();const [busy,setBusy]=useState(false),[error,setError]=useState(""),[visible,show]=useState(false);
  async function submit(e:FormEvent<HTMLFormElement>){
    e.preventDefault();if(busy)return;setBusy(true);setError("");
    const form=new FormData(e.currentTarget);
    try{const {user}=await api("auth/login","POST",Object.fromEntries(form));location.replace(user.change_required?"/account":user.role==="employee"?"/":"/admin");}
    catch(err){setError(err instanceof TypeError?"service_unavailable":(err as Error).message);setBusy(false);}
  }
  return <main className="login-layout"><header className="topbar"><Logo showName={false}/><div className="login-controls"><button className="language-toggle" aria-label={t.language} title={t.language} onClick={switchLocale}><Globe2 size={18}/></button><button className="theme-toggle" aria-label={dark?"Light mode":"Dark mode"} title={dark?"Light mode":"Dark mode"} onClick={event=>switchTheme({x:event.clientX,y:event.clientY})}>{dark?<Sun size={18}/>:<Moon size={18}/>}</button></div></header>
    <section className="login-card"><Breadcrumb title={tr("login")} home="/login"/><p className="muted">{tr("attendance")}</p>
      <form onSubmit={submit} className="form">
        <label>{tr("phone")}<input name="phone" type="tel" dir="ltr" autoComplete="username" placeholder="+966 5…" required maxLength={34}/></label>
        <label>{tr("password")}<span className="password-field"><input name="password" dir="auto" type={visible?"text":"password"} autoComplete="current-password" required maxLength={128}/>
        <button type="button" className="icon-button" aria-label={tr(visible?"hide":"show")} onClick={()=>show(!visible)}>{visible?<EyeOff size={18}/>:<Eye size={18}/>}</button></span></label>
        <Notice code={error}/><button className="primary login-submit" disabled={busy} aria-busy={busy} aria-label={busy?tr("loading"):tr("login")}>
          {busy?<span className="button-spinner" aria-hidden="true"/>:<><LogIn size={19}/>{tr("login")}</>}
        </button>
      </form>
      <nav className="login-legal-links" aria-label={locale==="ar"?"المعلومات القانونية":"Legal"}>
        <Link href="/privacy">{locale==="ar"?"سياسة الخصوصية":"Privacy policy"}</Link>
        <Link href="/terms">{locale==="ar"?"الشروط والأحكام":"Terms of use"}</Link>
      </nav>
    </section></main>;
}
