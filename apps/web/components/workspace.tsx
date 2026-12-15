"use client";

import { createContext, useContext, useEffect, useRef, useState, type ReactNode } from "react";
import { messages, riyadhDay, type Locale } from "../lib/schedule";
import { translate } from "../lib/ui-text";

function useWorkspaceState(initialLocale: Locale, initialDay: string) {
  const [locale, setLocale] = useState(initialLocale);
  const [dark,setDark] = useState(false);
  const [today, setToday] = useState(initialDay);
  const [selectedDay, setSelectedDay] = useState(initialDay);
  const scrollPositions = useRef(new Map<string, number>());

  useEffect(() => {
    const media=matchMedia("(prefers-color-scheme: dark)");
    const update=()=>{const theme=document.documentElement.dataset.theme;setDark(theme==="dark"||(theme==="system"&&media.matches));};
    const observer=new MutationObserver(update);
    observer.observe(document.documentElement,{attributes:true,attributeFilter:["data-theme"]});
    media.addEventListener("change",update);update();
    function refreshDate() { setToday(riyadhDay()); }
    refreshDate();
    const timer = window.setInterval(refreshDate, 60000);
    document.addEventListener("visibilitychange", refreshDate);
    return () => { observer.disconnect();media.removeEventListener("change",update);clearInterval(timer); document.removeEventListener("visibilitychange", refreshDate); };
  }, []);

  function applyLocale(next:Locale) {
    document.documentElement.lang = next;
    document.documentElement.dir = next === "ar" ? "rtl" : "ltr";
    document.cookie = "ba-lang=" + next + "; Path=/; Max-Age=31536000; SameSite=Lax";
    setLocale(next);
  }

  const switchLocale = () => applyLocale(locale === "ar" ? "en" : "ar");
  function switchTheme(origin?:{x:number;y:number}){
    const next=dark?"light":"dark";
    const root=document.documentElement;
    if(origin){root.style.setProperty("--theme-origin-x",origin.x+"px");root.style.setProperty("--theme-origin-y",origin.y+"px");}
    const update=()=>{
      root.dataset.theme=next;
      document.cookie="ba-theme="+next+"; Path=/; Max-Age=31536000; SameSite=Lax";
      setDark(next==="dark");
    };
    const transition=(document as Document & {startViewTransition?:(callback:()=>void)=>{finished:Promise<void>}}).startViewTransition;
    if(!origin||!transition){update();return;}
    root.classList.add("theme-switching");
    transition.call(document,update).finished.then(
      ()=>root.classList.remove("theme-switching"),
      ()=>root.classList.remove("theme-switching"),
    );
  }
  return { locale, t: messages[locale], tr:(key:string)=>translate(key,locale), applyLocale, switchLocale, switchTheme,dark,today, selectedDay, setSelectedDay, scrollPositions };
}

const Workspace = createContext<ReturnType<typeof useWorkspaceState> | null>(null);

export function WorkspaceProvider({ initialLocale, initialDay, children }: {
  initialLocale: Locale; initialDay: string; children: ReactNode;
}) {
  const value = useWorkspaceState(initialLocale, initialDay);
  return <Workspace.Provider value={value}>{children}</Workspace.Provider>;
}

export function useWorkspace() {
  const workspace = useContext(Workspace);
  if (!workspace) throw new Error("WorkspaceProvider is required");
  return workspace;
}
